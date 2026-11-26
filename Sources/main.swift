import Cocoa
import ServiceManagement
import Carbon
import ApplicationServices

final class ClipboardPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    var onEscape: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { onEscape?() }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSCollectionViewDataSource,
                         NSCollectionViewDelegate, NSTextFieldDelegate, NSWindowDelegate {
    let store: History
    var visible: [Clip] = []
    var activeFilter: ClipFilter = .all
    var selectedIndex: Int = 0
    var needsReload = true
    var status: NSStatusItem!
    var panel: ClipboardPanel!
    var previewPanel: QuickPreviewPanel!
    let previewHeader = NSTextField(labelWithString: "")
    let previewScroll = NSScrollView()
    let previewTextView = NSTextView()
    let previewImageView = NSImageView()
    let search = NSTextField()
    let searchClearButton = CleanButton(symbol: "xmark.circle.fill", symbolSize: 12)
    var filterButtons: [CleanButton] = []
    let collection = NSCollectionView()
    let emptyLabel = NSTextField(labelWithString: "")
    let headerCount = NSTextField(labelWithString: "")
    let permissionButton = CleanButton(title: "需重加辅助功能 →")
    let accessibilityStatusLabel = NSTextField(labelWithString: "")
    let settings = NSPopover()
    let login = NSButton(checkboxWithTitle: "登录时自动启动", target: nil, action: nil)
    let pause = NSButton(checkboxWithTitle: "暂停记录", target: nil, action: nil)
    let imageCache = NSCache<NSString, NSImage>()
    let appIconCache = NSCache<NSString, NSImage>()
    let thumbQueue = DispatchQueue(label: "com.pasteshelf.app.thumb", qos: .userInitiated)
    var lastChange = NSPasteboard.general.changeCount
    var timer: Timer?
    var permissionTimer: Timer?
    var targetApp: NSRunningApplication?
    var activationObserver: NSObjectProtocol?
    var eventMonitor: Any?
    var hotkey: EventHotKeyRef?
    var hotkeyHandler: EventHandlerRef?
    var saveError: String?
    var hotkeyAvailable = true
    var hasPromptedAccessibility = false
    var isClosing = false

    override init() {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PasteShelf", isDirectory: true)
        store = History(url: folder.appendingPathComponent("history.json"))
        imageCache.countLimit = 80
        appIconCache.countLimit = 60
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let existing = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        if let other = existing.first {
            other.activate(options: [.activateIgnoringOtherApps])
            NSApp.terminate(nil)
            return
        }
        NSApp.setActivationPolicy(.accessory)
        targetApp = NSWorkspace.shared.frontmostApplication
        buildMainMenu()
        buildMenuBar()
        buildPanel()
        registerHotkey()
        reload() // Warm up layout & thumbnail cache at launch so first Cmd+Shift+V is instant!
        for clip in store.items.prefix(12) where clip.isImage {
            loadThumbnailAsync(for: clip) { _ in }
        }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
            self?.targetApp = app
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(timer!, forMode: .common)
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, self.panel.isKeyWindow else { return event }
            let mods = event.modifierFlags.intersection([.option, .shift, .command, .control])
            if event.keyCode == UInt16(kVK_ANSI_V), mods == [.command, .shift] {
                self.closePanel()
                return nil
            }
            if mods == [.command], let chars = event.charactersIgnoringModifiers {
                if chars == "c" {
                    if let editor = self.panel.firstResponder as? NSTextView, editor.selectedRange().length > 0 {
                        return event
                    }
                    self.copyOnly(nil)
                    return nil
                }
                if chars == "p" {
                    self.togglePinSelected(nil)
                    return nil
                }
                if let digit = Int(chars), (1...9).contains(digit) {
                    self.pasteRow(digit - 1)
                    return nil
                }
                if event.keyCode == 51 {
                    self.deleteSelected(nil)
                    return nil
                }
            }
            let hasMarkedIME = (self.panel.firstResponder as? NSTextView)?.hasMarkedText() ?? false
            switch event.keyCode {
            case 53: // Esc: close preview first, else close panel
                if self.previewPanel.isVisible {
                    self.hideQuickPreview()
                } else {
                    self.closePanel()
                }
                return nil
            case 49: // Space: Quick Preview when search is empty and not composing IME
                if mods.isEmpty && self.search.stringValue.isEmpty && !hasMarkedIME {
                    self.toggleQuickPreview()
                    return nil
                }
                return event
            case 36, 76:
                if hasMarkedIME { return event }
                self.chooseSelected(nil)
                return nil
            case 123, 126:
                if hasMarkedIME { return event }
                if self.search.stringValue.isEmpty || event.keyCode == 126 {
                    self.moveSelection(-1)
                    return nil
                }
                return event
            case 124, 125:
                if hasMarkedIME { return event }
                if self.search.stringValue.isEmpty || event.keyCode == 125 {
                    self.moveSelection(1)
                    return nil
                }
                return event
            default:
                return event
            }
        }
        if !UserDefaults.standard.bool(forKey: "hasLaunched") {
            enableLoginAtFirstLaunch()
            UserDefaults.standard.set(true, forKey: "hasLaunched")
            showPanel()
        }
        updateLogin()
    }

    func buildMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu(); appItem.submenu = appMenu
        let quitItem = NSMenuItem(title: "退出拾贴", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self; appMenu.addItem(quitItem)
        let editItem = NSMenuItem(); main.addItem(editItem)
        let editMenu = NSMenu(title: "编辑"); editItem.submenu = editMenu
        for (title, action, key) in [("剪切", "cut:", "x"), ("复制", "copy:", "c"),
                                     ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")] {
            editMenu.addItem(withTitle: title, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        NSApp.mainMenu = main
    }

    func buildMenuBar() {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = status.button {
            button.image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: "拾贴：剪贴板历史")
            button.target = self; button.action = #selector(statusClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "拾贴 · ⌘⇧V 打开剪贴板历史 · 右键打开菜单"
        }
    }

    @objc func statusClicked(_ sender: Any?) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle: "打开剪贴板历史  ⌘⇧V", action: #selector(togglePanel), keyEquivalent: "")
            menu.addItem(.separator())
            menu.addItem(withTitle: "退出拾贴", action: #selector(quit), keyEquivalent: "q")
            for item in menu.items { item.target = self }
            status.menu = menu; status.button?.performClick(nil); status.menu = nil
        } else { togglePanel() }
    }

    func buildPanel() { makeUI() }

    func registerHotkey() {
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, data in
            guard let data = data else { return OSStatus(eventNotHandledErr) }
            let app = Unmanaged<AppDelegate>.fromOpaque(data).takeUnretainedValue()
            app.showPanel(); return noErr
        }, 1, &event, pointer, &hotkeyHandler)
        let id = EventHotKeyID(signature: 0x50535453, id: 1)
        let result = RegisterEventHotKey(UInt32(kVK_ANSI_V), UInt32(cmdKey | shiftKey), id,
                                         GetApplicationEventTarget(), 0, &hotkey)
        hotkeyAvailable = result == noErr
    }

    func extractImage(from pb: NSPasteboard) -> (Data, Int, Int)? {
        if let png = pb.data(forType: .png), let rep = NSBitmapImageRep(data: png) {
            return (png, rep.pixelsWide, rep.pixelsHigh)
        }
        if let tiff = pb.data(forType: .tiff),
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            return (png, rep.pixelsWide, rep.pixelsHigh)
        }
        return nil
    }

    func poll() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChange else { return }
        lastChange = pb.changeCount
        guard pause.state != .on else { return }
        let types = Set((pb.types ?? []).map { $0.rawValue })
        let front = NSWorkspace.shared.frontmostApplication
        let source = front?.localizedName ?? "未知应用"
        let bundleID = front?.bundleIdentifier

        let rawText = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let hasImageType = types.contains(NSPasteboard.PasteboardType.png.rawValue) ||
                           types.contains(NSPasteboard.PasteboardType.tiff.rawValue)

        var added = false
        if hasImageType && rawText.isEmpty, let (png, w, h) = extractImage(from: pb) {
            added = store.addImage(png, width: w, height: h, source: source, types: types, bundleID: bundleID)
        } else if let text = pb.string(forType: .string) {
            added = store.add(text, source: source, types: types, bundleID: bundleID)
        }

        if added {
            needsReload = true
            persist()
            if panel.isVisible { reload(keepingSelection: true) }
        }
    }

    func persist() {
        do { try store.save(); saveError = nil }
        catch { saveError = "保存失败：\(error.localizedDescription)" }
        updatePermissionUI()
    }

    func updatePermissionUI() {
        let trusted = AXIsProcessTrusted()
        permissionButton.isHidden = trusted
        accessibilityStatusLabel.stringValue = trusted
            ? "自动粘贴：已开启（单击卡片直接粘贴到光标）"
            : "自动粘贴未生效：请在「系统设置 → 隐私与安全性 → 辅助功能」勾选「拾贴」（更新后如失效，请先点「−」移除旧项再点「+」重新添加）"
        accessibilityStatusLabel.textColor = trusted ? MinimalPalette.secondaryInk : .systemOrange
    }

    @objc func filterSelected(_ sender: CleanButton) {
        activeFilter = ClipFilter(rawValue: sender.tag) ?? .all
        for b in filterButtons { b.isActive = (b.tag == activeFilter.rawValue) }
        hideQuickPreview()
        reload()
    }

    @objc func togglePanel() {
        if panel.isVisible && panel.isKeyWindow { closePanel() } else { showPanel() }
    }

    func toggleQuickPreview() {
        if previewPanel.isVisible {
            hideQuickPreview()
        } else if let clip = selected() {
            showQuickPreview(for: clip)
        }
    }

    func showPanel() {
        isClosing = false
        hideQuickPreview()
        if let app = NSWorkspace.shared.frontmostApplication,
           app.processIdentifier != ProcessInfo.processInfo.processIdentifier { targetApp = app }
        poll()

        let hadQuery = !search.stringValue.isEmpty || activeFilter != .all
        if hadQuery {
            search.stringValue = ""
            searchClearButton.isHidden = true
            activeFilter = .all
            for b in filterButtons { b.isActive = (b.tag == 0) }
            needsReload = true
        }
        if needsReload {
            reload()
            needsReload = false
        } else if !visible.isEmpty {
            selectIndex(0, scroll: true)
        }

        updateLogin()
        updatePermissionUI()

        if let screen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }) ?? NSScreen.main {
            let f = screen.visibleFrame
            let width = max(680, f.width - 20)
            let height: CGFloat = 260
            let targetFrame = NSRect(x: f.minX + 10, y: f.minY + 10, width: width, height: height)
            let startFrame = NSRect(x: targetFrame.origin.x, y: targetFrame.origin.y - 14, width: width, height: height)

            panel.setFrame(startFrame, display: false)
            panel.alphaValue = 0.72
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
            panel.makeFirstResponder(search)

            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.11
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.30, 1.0)
                panel.animator().alphaValue = 1.0
                panel.animator().setFrame(targetFrame, display: true)
            }
        }
        startPermissionWatcher()
    }

    func startPermissionWatcher() {
        permissionTimer?.invalidate()
        guard !AXIsProcessTrusted() else { return }
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] t in
            guard let self = self, self.panel.isVisible else { t.invalidate(); return }
            if AXIsProcessTrusted() {
                self.updatePermissionUI()
                t.invalidate()
            }
        }
    }

    func closePanel(restoreFocus: Bool = true, fast: Bool = false) {
        guard !isClosing else { return }
        isClosing = true
        permissionTimer?.invalidate()
        hideQuickPreview()
        settings.close()

        if fast {
            panel.orderOut(nil)
            isClosing = false
            if restoreFocus {
                targetApp?.activate(options: [.activateIgnoringOtherApps])
            }
            return
        }

        let currentOrigin = panel.frame.origin
        let endOrigin = NSPoint(x: currentOrigin.x, y: currentOrigin.y - 12)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.10
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0.0, 1.0, 1.0)
            panel.animator().alphaValue = 0
            panel.animator().setFrameOrigin(endOrigin)
        }, completionHandler: { [weak self] in
            guard let self = self else { return }
            self.panel.orderOut(nil)
            self.panel.alphaValue = 1
            self.isClosing = false
            if restoreFocus {
                self.targetApp?.activate(options: [.activateIgnoringOtherApps])
            }
        })
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { closePanel(); return false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPanel(); return true
    }

    func controlTextDidChange(_ obj: Notification) {
        searchClearButton.isHidden = search.stringValue.isEmpty
        hideQuickPreview()
        reload()
    }

    @objc func clearSearch(_ sender: Any?) {
        search.stringValue = ""
        searchClearButton.isHidden = true
        hideQuickPreview()
        reload()
        panel.makeFirstResponder(search)
    }

    func filteredItems() -> [Clip] {
        let base = store.search(search.stringValue)
        switch activeFilter {
        case .all: return base
        case .pinned: return base.filter { $0.isPinned }
        case .text: return base.filter { !$0.isImage }
        case .image: return base.filter { $0.isImage }
        case .link: return base.filter { classify($0).isLink }
        }
    }

    func reload(keepingSelection: Bool = false) {
        let selectedID = selected()?.id
        visible = filteredItems()
        collection.reloadData()
        if !visible.isEmpty {
            let idx = keepingSelection ? (visible.firstIndex { $0.id == selectedID } ?? 0) : 0
            selectIndex(idx, scroll: !keepingSelection)
        } else {
            selectedIndex = -1
        }
        emptyLabel.isHidden = !visible.isEmpty
        if store.items.isEmpty {
            emptyLabel.stringValue = "暂无记录，复制文字或截图后会自动出现在这里"
        } else if activeFilter == .pinned && search.stringValue.isEmpty {
            emptyLabel.stringValue = "暂无钉起来的记录，悬停卡片点图钉或按 ⌘P 钉住"
        } else {
            emptyLabel.stringValue = "没有匹配的内容"
        }
        updateCounter()
        needsReload = false
    }

    func selectIndex(_ idx: Int, scroll: Bool = true) {
        guard !visible.isEmpty else { selectedIndex = -1; return }
        selectedIndex = max(0, min(visible.count - 1, idx))
        let path = IndexPath(item: selectedIndex, section: 0)
        collection.selectionIndexPaths = [path]
        if scroll {
            collection.scrollToItems(at: [path], scrollPosition: .centeredHorizontally)
        }
        if previewPanel.isVisible, let clip = selected() {
            showQuickPreview(for: clip)
        }
    }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        visible.count
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: ClipCardItem.reuseID, for: indexPath) as! ClipCardItem
        let clip = visible[indexPath.item]
        let kind = classify(clip)
        let (icon, isFallback) = appIcon(for: clip, fallbackSymbol: kind.symbol)
        item.isSelected = (indexPath.item == selectedIndex)
        let cached = clip.isImage ? cachedThumbnail(for: clip) : nil
        item.configure(
            clip: clip,
            index: indexPath.item,
            accentColor: kind.accent,
            typeLabel: kind.title,
            isCode: kind.isCode,
            isLink: kind.isLink,
            icon: icon,
            isFallbackSymbol: isFallback,
            timeString: relativeTime(clip.date),
            cachedThumbnail: cached,
            requestThumbnail: clip.isImage && cached == nil ? { [weak self, weak item] in
                self?.loadThumbnailAsync(for: clip) { img in
                    item?.setThumbnail(img, expectedID: clip.id)
                }
            } : nil
        )
        item.onSelectAndPaste = { [weak self] in
            self?.pasteClip(clip)
        }
        item.onTogglePin = { [weak self] id in
            self?.togglePin(id)
        }
        item.onDelete = { [weak self] id in
            self?.deleteClip(id)
        }
        return item
    }

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        if let first = indexPaths.first { selectedIndex = first.item }
    }

    func selected() -> Clip? {
        guard selectedIndex >= 0 && selectedIndex < visible.count else { return nil }
        return visible[selectedIndex]
    }

    func updateCounter() {
        headerCount.stringValue = (search.stringValue.isEmpty && activeFilter == .all)
            ? "\(store.items.count) 条"
            : "\(visible.count)/\(store.items.count)"
    }

    func moveSelection(_ delta: Int) {
        guard !visible.isEmpty else { return }
        let base = selectedIndex >= 0 ? selectedIndex : 0
        selectIndex(base + delta, scroll: true)
    }

    func writeClipboard(_ clip: Clip) {
        let pb = NSPasteboard.general
        pb.clearContents()
        if clip.isImage, let url = store.imageURL(for: clip), let png = try? Data(contentsOf: url) {
            pb.setData(png, forType: .png)
            if let img = NSImage(data: png), let tiff = img.tiffRepresentation {
                pb.setData(tiff, forType: .tiff)
            }
        } else {
            pb.setString(clip.text, forType: .string)
        }
        lastChange = pb.changeCount
    }

    @objc func copyOnly(_ sender: Any?) {
        guard let clip = selected() else { return }
        writeClipboard(clip)
        closePanel(restoreFocus: true, fast: true)
    }

    @objc func chooseSelected(_ sender: Any?) {
        guard let clip = selected() else { return }
        pasteClip(clip)
    }

    func pasteRow(_ row: Int) {
        guard row >= 0 && row < visible.count else { return }
        pasteClip(visible[row])
    }

    func pasteClip(_ clip: Clip) {
        writeClipboard(clip)
        let target = targetApp
        closePanel(restoreFocus: true, fast: true)

        if !AXIsProcessTrusted() {
            if !hasPromptedAccessibility {
                hasPromptedAccessibility = true
                let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                _ = AXIsProcessTrustedWithOptions(opts)
            }
            return
        }

        let targetPID = target?.processIdentifier
        let deadline = Date().addingTimeInterval(0.25)

        func attemptPaste() {
            let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
            if targetPID == nil || frontPID == targetPID || Date() >= deadline {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
                    self.postCommandV()
                }
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.015) {
                    attemptPaste()
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) {
            attemptPaste()
        }
    }

    func postCommandV() {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false) else {
            return
        }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    @objc func openAccessibilitySettings(_ sender: Any?) {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self = self, !self.panel.isKeyWindow, !self.settings.isShown,
                  NSApp.modalWindow == nil, !self.isClosing else { return }
            self.closePanel(restoreFocus: false, fast: true)
        }
    }

    func togglePin(_ id: UUID) {
        store.togglePin(id)
        needsReload = true
        persist()
        reload(keepingSelection: true)
    }

    @objc func togglePinSelected(_ sender: Any?) {
        guard let clip = selected() else { return }
        togglePin(clip.id)
    }

    func deleteClip(_ id: UUID) {
        imageCache.removeObject(forKey: id.uuidString as NSString)
        store.remove(id)
        needsReload = true
        persist()
        reload(keepingSelection: true)
    }

    @objc func deleteSelected(_ sender: Any?) {
        guard let clip = selected() else { return }
        deleteClip(clip.id)
    }

    @objc func clearHistory(_ sender: Any?) {
        let hasPinned = store.items.contains { $0.isPinned }
        let alert = NSAlert()
        alert.messageText = hasPinned ? "清空剪贴板历史？" : "清空全部复制记录？"
        alert.informativeText = hasPinned
            ? "可选择保留「已钉」记录，或连同已钉记录一起清空。"
            : "此操作会删除本机保存的全部文字与图片历史记录。"
        alert.addButton(withTitle: "取消")
        if hasPinned {
            alert.addButton(withTitle: "仅清未钉记录")
            alert.addButton(withTitle: "全部清空")
        } else {
            alert.addButton(withTitle: "清空")
        }
        let resp = alert.runModal()
        if resp == .alertSecondButtonReturn {
            if !hasPinned { imageCache.removeAllObjects() }
            store.clear(keepPinned: hasPinned)
            needsReload = true
            persist()
            reload()
        } else if hasPinned && resp == .alertThirdButtonReturn {
            imageCache.removeAllObjects()
            store.clear(keepPinned: false)
            needsReload = true
            persist()
            reload()
        }
    }

    @objc func togglePause(_ sender: Any?) {
        UserDefaults.standard.set(pause.state == .on, forKey: "paused")
        lastChange = NSPasteboard.general.changeCount
        status.button?.image = NSImage(systemSymbolName: pause.state == .on ? "pause.circle" : "doc.on.clipboard",
                                       accessibilityDescription: "拾贴")
    }

    func enableLoginAtFirstLaunch() {
        do { try SMAppService.mainApp.register() }
        catch {}
    }

    func updateLogin() {
        let state = SMAppService.mainApp.status
        login.state = state == .enabled || state == .requiresApproval ? .on : .off
        login.title = state == .requiresApproval ? "自动启动（待系统批准）" : "登录时自动启动"
    }

    @objc func toggleLogin(_ sender: Any?) {
        do {
            if login.state == .on { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        } catch {
            let alert = NSAlert()
            alert.messageText = "无法更改自动启动"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
        updateLogin()
    }

    @objc func quit() { NSApp.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        permissionTimer?.invalidate()
        if let hotkey = hotkey { UnregisterEventHotKey(hotkey) }
        if let handler = hotkeyHandler { RemoveEventHandler(handler) }
        if let observer = activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        if let monitor = eventMonitor { NSEvent.removeMonitor(monitor) }
    }
}

if CommandLine.arguments.contains("--diagnostics") {
    let info: [String: Any] = [
        "loginStatus": SMAppService.mainApp.status.rawValue,
        "requiresAccessibility": true,
        "accessibilityTrusted": AXIsProcessTrusted(),
        "supportsImages": true,
        "selectionAction": "paste",
        "bundle": Bundle.main.bundleIdentifier ?? "",
        "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") ?? "",
    ]
    let data = try! JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys])
    print(String(data: data, encoding: .utf8)!)
} else {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
