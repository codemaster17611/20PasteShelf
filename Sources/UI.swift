import Cocoa
import QuartzCore
import ImageIO

enum ClipFilter: Int, CaseIterable {
    case all = 0
    case pinned = 1
    case text = 2
    case image = 3
    case link = 4

    var title: String {
        switch self {
        case .all: return "全部"
        case .pinned: return "已钉"
        case .text: return "文本"
        case .image: return "图片"
        case .link: return "链接"
        }
    }

    var symbol: String? {
        self == .pinned ? "pin.fill" : nil
    }
}

enum MinimalPalette {
    static func isDark(_ view: NSView?) -> Bool {
        let appearance = view?.window?.effectiveAppearance ?? view?.effectiveAppearance ?? NSApp.effectiveAppearance
        return appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
    }

    static let cardSurface = dynamic(
        light: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0),
        dark: NSColor(srgbRed: 0.145, green: 0.155, blue: 0.180, alpha: 1.0)
    )
    static let cardBorder = dynamic(
        light: NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.10),
        dark: NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.12)
    )
    static let primaryInk = dynamic(
        light: NSColor(srgbRed: 0.07, green: 0.08, blue: 0.11, alpha: 1.0),
        dark: NSColor(srgbRed: 0.96, green: 0.97, blue: 0.99, alpha: 1.0)
    )
    static let secondaryInk = dynamic(
        light: NSColor(srgbRed: 0.34, green: 0.37, blue: 0.43, alpha: 1.0),
        dark: NSColor(srgbRed: 0.68, green: 0.72, blue: 0.78, alpha: 1.0)
    )
    static let tertiaryInk = dynamic(
        light: NSColor(srgbRed: 0.46, green: 0.49, blue: 0.55, alpha: 1.0),
        dark: NSColor(srgbRed: 0.55, green: 0.59, blue: 0.66, alpha: 1.0)
    )
    static let searchFill = dynamic(
        light: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.95),
        dark: NSColor(srgbRed: 0.16, green: 0.17, blue: 0.20, alpha: 0.95)
    )
    static let searchBorder = dynamic(
        light: NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.12),
        dark: NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.14)
    )
    static let activeFilterFill = dynamic(
        light: NSColor(srgbRed: 0.10, green: 0.12, blue: 0.16, alpha: 1.0),
        dark: NSColor(srgbRed: 0.94, green: 0.95, blue: 0.98, alpha: 1.0)
    )
    static let activeFilterInk = dynamic(
        light: NSColor.white,
        dark: NSColor(srgbRed: 0.08, green: 0.09, blue: 0.12, alpha: 1.0)
    )
    static let linkInk = dynamic(
        light: NSColor(srgbRed: 0.04, green: 0.36, blue: 0.84, alpha: 1.0),
        dark: NSColor(srgbRed: 0.42, green: 0.69, blue: 1.0, alpha: 1.0)
    )
    static let accent = NSColor(srgbRed: 0.14, green: 0.45, blue: 0.98, alpha: 1.0)
    static let imageTint = NSColor(srgbRed: 0.07, green: 0.58, blue: 0.44, alpha: 1.0)
    static let codeTint = NSColor(srgbRed: 0.46, green: 0.33, blue: 0.88, alpha: 1.0)
    static let pathTint = NSColor(srgbRed: 0.84, green: 0.45, blue: 0.10, alpha: 1.0)
    static let textTint = NSColor(srgbRed: 0.36, green: 0.42, blue: 0.50, alpha: 1.0)

    static func resolve(_ color: NSColor, for view: NSView?) -> CGColor {
        var out = color.cgColor
        (view?.window?.effectiveAppearance ?? view?.effectiveAppearance ?? NSApp.effectiveAppearance)
            .performAsCurrentDrawingAppearance { out = color.cgColor }
        return out
    }
}

final class HorizontalScrollView: NSScrollView {
    override func scrollWheel(with event: NSEvent) {
        if abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) && abs(event.scrollingDeltaY) > 0.1 {
            let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 24
            var origin = contentView.bounds.origin
            let maxX = max(0, (documentView?.frame.width ?? 0) - contentView.bounds.width)
            origin.x = max(0, min(maxX, origin.x - delta))
            contentView.scroll(to: origin)
            reflectScrolledClipView(contentView)
        } else {
            super.scrollWheel(with: event)
        }
    }
}

final class AdaptiveView: NSView {
    var onAppearanceChange: ((NSView) -> Void)?
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onAppearanceChange?(self)
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        onAppearanceChange?(self)
    }
}

final class CleanButton: NSButton {
    private var tracking: NSTrackingArea?
    private var isHovered = false
    var isActive = false { didSet { refresh() } }
    var radius: CGFloat = 8
    var fillProvider: ((NSView, Bool, Bool) -> NSColor)? // (view, active, hovered)
    var tintProvider: ((NSView, Bool) -> NSColor)?       // (view, active)

    init(title: String = "", symbol: String? = nil, symbolSize: CGFloat = 13, weight: NSFont.Weight = .medium) {
        super.init(frame: .zero)
        self.title = title
        self.isBordered = false
        self.bezelStyle = .regularSquare
        self.wantsLayer = true
        self.focusRingType = .none
        if let symbol = symbol {
            let img = NSImage(systemSymbolName: symbol, accessibilityDescription: title.isEmpty ? symbol : title)
            self.image = img?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: symbolSize, weight: weight))
            self.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
            self.imageHugsTitle = !title.isEmpty
        } else {
            self.imagePosition = .noImage
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking = tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; refresh() }
    override func mouseExited(with event: NSEvent) { isHovered = false; refresh() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refresh() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); refresh() }

    func refresh() {
        layer?.cornerRadius = radius
        let bg: NSColor
        if let fill = fillProvider {
            bg = fill(self, isActive, isHovered)
        } else if isActive {
            bg = MinimalPalette.activeFilterFill
        } else if isHovered {
            bg = NSColor.labelColor.withAlphaComponent(0.09)
        } else {
            bg = .clear
        }
        layer?.backgroundColor = MinimalPalette.resolve(bg, for: self)

        let fg: NSColor
        if let tint = tintProvider {
            fg = tint(self, isActive)
        } else {
            fg = isActive ? MinimalPalette.activeFilterInk : MinimalPalette.secondaryInk
        }
        contentTintColor = fg
        if !title.isEmpty {
            attributedTitle = NSAttributedString(string: title, attributes: [
                .font: font ?? .systemFont(ofSize: 12, weight: .medium),
                .foregroundColor: fg,
            ])
        }
    }
}

final class MinimalCardView: NSView {
    private var tracking: NSTrackingArea?
    var isHovered = false {
        didSet {
            guard oldValue != isHovered else { return }
            updateChrome()
            animateTransform(pressed: false)
            onHoverChange?(isHovered)
        }
    }
    var isCardSelected = false {
        didSet {
            updateChrome()
            if !isHovered { animateTransform(pressed: false) }
        }
    }
    var accentColor: NSColor = MinimalPalette.textTint {
        didSet { accentStrip.layer?.backgroundColor = MinimalPalette.resolve(accentColor.withAlphaComponent(0.85), for: self) }
    }
    var onHoverChange: ((Bool) -> Void)?
    var onClick: (() -> Void)?

    let accentStrip = NSView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 13
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = false

        accentStrip.wantsLayer = true
        accentStrip.layer?.cornerRadius = 1.25
        addSubview(accentStrip)
        accentStrip.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            accentStrip.topAnchor.constraint(equalTo: topAnchor, constant: 1),
            accentStrip.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            accentStrip.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            accentStrip.heightAnchor.constraint(equalToConstant: 2.5),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking = tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func mouseDown(with event: NSEvent) {
        animateTransform(pressed: true)
        window?.trackEvents(matching: [.leftMouseUp, .leftMouseDragged], timeout: 5.0, mode: .eventTracking) { next, stop in
            guard let next = next else { stop.pointee = true; self.animateTransform(pressed: false); return }
            if next.type == .leftMouseUp {
                stop.pointee = true
                let loc = self.convert(next.locationInWindow, from: nil)
                self.animateTransform(pressed: false)
                if self.bounds.contains(loc) {
                    self.onClick?()
                }
            }
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateChrome()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateChrome()
    }

    private func animateTransform(pressed: Bool) {
        guard let layer = self.layer else { return }
        let targetScale: CGFloat = pressed ? 0.975 : (isHovered ? 1.016 : 1.0)
        let targetY: CGFloat = pressed ? -1.0 : (isHovered ? 3.5 : 0.0)
        let cx = bounds.midX, cy = bounds.midY
        var t = CATransform3DIdentity
        t = CATransform3DTranslate(t, cx, cy + targetY, 0)
        t = CATransform3DScale(t, targetScale, targetScale, 1)
        t = CATransform3DTranslate(t, -cx, -cy, 0)

        let spring = CASpringAnimation(keyPath: "transform")
        spring.fromValue = layer.presentation()?.transform ?? layer.transform
        spring.toValue = t
        spring.damping = 22
        spring.stiffness = 420
        spring.mass = 0.75
        spring.duration = spring.settlingDuration
        layer.transform = t
        layer.add(spring, forKey: "cardSpring")
    }

    func updateChrome() {
        guard let layer = self.layer else { return }
        let dark = MinimalPalette.isDark(self)
        layer.backgroundColor = MinimalPalette.resolve(MinimalPalette.cardSurface, for: self)
        accentStrip.layer?.backgroundColor = MinimalPalette.resolve(accentColor.withAlphaComponent(0.85), for: self)
        if isCardSelected {
            layer.borderWidth = 2.0
            layer.borderColor = MinimalPalette.accent.cgColor
            layer.shadowColor = MinimalPalette.accent.withAlphaComponent(dark ? 0.35 : 0.22).cgColor
            layer.shadowOpacity = 1
            layer.shadowRadius = 10
            layer.shadowOffset = NSSize(width: 0, height: -2)
        } else if isHovered {
            layer.borderWidth = 1.2
            layer.borderColor = MinimalPalette.accent.withAlphaComponent(0.45).cgColor
            layer.shadowColor = NSColor.black.withAlphaComponent(dark ? 0.42 : 0.14).cgColor
            layer.shadowOpacity = 1
            layer.shadowRadius = 12
            layer.shadowOffset = NSSize(width: 0, height: -4)
        } else {
            layer.borderWidth = 0.85
            layer.borderColor = MinimalPalette.resolve(MinimalPalette.cardBorder, for: self)
            layer.shadowColor = NSColor.black.withAlphaComponent(dark ? 0.28 : 0.07).cgColor
            layer.shadowOpacity = 1
            layer.shadowRadius = 6
            layer.shadowOffset = NSSize(width: 0, height: -2)
        }
    }
}

final class ClipCardItem: NSCollectionViewItem {
    static let reuseID = NSUserInterfaceItemIdentifier("ClipCardItem")

    private let card = MinimalCardView()
    private let appIconView = NSImageView()
    private let sourceLabel = NSTextField(labelWithString: "")
    private let typeTag = NSTextField(labelWithString: "")
    private let typeTagPill = NSView()
    private let bodyText = NSTextField(wrappingLabelWithString: "")
    private let bodyImage = NSImageView()
    private let footerMeta = NSTextField(labelWithString: "")
    private let shortcutLabel = NSTextField(labelWithString: "")
    private let pinBtn = CleanButton(symbol: "pin", symbolSize: 9.5, weight: .semibold)
    private let deleteBtn = CleanButton(symbol: "xmark", symbolSize: 9.5, weight: .bold)

    private(set) var clipID: UUID?
    private var isPinnedClip = false
    var onSelectAndPaste: (() -> Void)?
    var onTogglePin: ((UUID) -> Void)?
    var onDelete: ((UUID) -> Void)?

    override func loadView() {
        let wrapper = NSView(frame: NSRect(x: 0, y: 0, width: 224, height: 196))
        wrapper.wantsLayer = true
        wrapper.layer?.masksToBounds = false

        wrapper.addSubview(card)
        card.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: wrapper.topAnchor, constant: 6),
            card.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor, constant: 5),
            card.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor, constant: -5),
            card.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor, constant: -8),
        ])

        appIconView.imageScaling = .scaleProportionallyUpOrDown
        appIconView.wantsLayer = true
        appIconView.layer?.cornerRadius = 4
        appIconView.layer?.masksToBounds = true

        sourceLabel.font = .systemFont(ofSize: 11, weight: .medium)
        sourceLabel.textColor = MinimalPalette.secondaryInk
        sourceLabel.lineBreakMode = .byTruncatingTail
        sourceLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        typeTagPill.wantsLayer = true
        typeTagPill.layer?.cornerRadius = 5
        typeTag.font = .systemFont(ofSize: 9.5, weight: .semibold)
        typeTagPill.addSubview(typeTag)
        typeTag.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            typeTag.leadingAnchor.constraint(equalTo: typeTagPill.leadingAnchor, constant: 5),
            typeTag.trailingAnchor.constraint(equalTo: typeTagPill.trailingAnchor, constant: -5),
            typeTag.topAnchor.constraint(equalTo: typeTagPill.topAnchor, constant: 1.5),
            typeTag.bottomAnchor.constraint(equalTo: typeTagPill.bottomAnchor, constant: -1.5),
        ])

        pinBtn.radius = 9
        pinBtn.fillProvider = { _, active, hovered in
            if active { return NSColor.systemOrange.withAlphaComponent(hovered ? 0.28 : 0.16) }
            return hovered ? NSColor.systemOrange.withAlphaComponent(0.14) : NSColor.labelColor.withAlphaComponent(0.06)
        }
        pinBtn.tintProvider = { _, active in active ? .systemOrange : MinimalPalette.secondaryInk }
        pinBtn.target = self
        pinBtn.action = #selector(handleTogglePin)
        pinBtn.toolTip = "钉起来 (⌘P)"
        pinBtn.isHidden = true
        pinBtn.translatesAutoresizingMaskIntoConstraints = false
        pinBtn.widthAnchor.constraint(equalToConstant: 18).isActive = true
        pinBtn.heightAnchor.constraint(equalToConstant: 18).isActive = true
        pinBtn.refresh()

        deleteBtn.radius = 9
        deleteBtn.fillProvider = { _, _, hovered in
            hovered ? NSColor.systemRed.withAlphaComponent(0.16) : NSColor.labelColor.withAlphaComponent(0.06)
        }
        deleteBtn.tintProvider = { _, _ in MinimalPalette.secondaryInk }
        deleteBtn.target = self
        deleteBtn.action = #selector(handleDelete)
        deleteBtn.toolTip = "删除"
        deleteBtn.isHidden = true
        deleteBtn.translatesAutoresizingMaskIntoConstraints = false
        deleteBtn.widthAnchor.constraint(equalToConstant: 18).isActive = true
        deleteBtn.heightAnchor.constraint(equalToConstant: 18).isActive = true
        deleteBtn.refresh()

        let rightControls = NSStackView(views: [pinBtn, typeTagPill, deleteBtn])
        rightControls.orientation = .horizontal
        rightControls.alignment = .centerY
        rightControls.spacing = 4
        rightControls.detachesHiddenViews = true

        bodyText.maximumNumberOfLines = 6
        bodyText.lineBreakMode = .byTruncatingTail
        bodyText.cell?.wraps = true
        bodyText.cell?.usesSingleLineMode = false
        bodyText.isSelectable = false

        bodyImage.imageScaling = .scaleProportionallyUpOrDown
        bodyImage.wantsLayer = true
        bodyImage.layer?.cornerRadius = 8
        bodyImage.layer?.masksToBounds = true
        bodyImage.isHidden = true

        footerMeta.font = .systemFont(ofSize: 10.5, weight: .regular)
        footerMeta.textColor = MinimalPalette.tertiaryInk
        footerMeta.lineBreakMode = .byTruncatingTail

        shortcutLabel.font = .monospacedSystemFont(ofSize: 10.5, weight: .medium)
        shortcutLabel.textColor = MinimalPalette.tertiaryInk
        shortcutLabel.alignment = .right

        for v in [appIconView, sourceLabel, rightControls, bodyText, bodyImage, footerMeta, shortcutLabel] {
            card.addSubview(v)
            v.translatesAutoresizingMaskIntoConstraints = false
        }

        NSLayoutConstraint.activate([
            appIconView.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            appIconView.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            appIconView.widthAnchor.constraint(equalToConstant: 18),
            appIconView.heightAnchor.constraint(equalToConstant: 18),

            sourceLabel.centerYAnchor.constraint(equalTo: appIconView.centerYAnchor),
            sourceLabel.leadingAnchor.constraint(equalTo: appIconView.trailingAnchor, constant: 6),
            sourceLabel.trailingAnchor.constraint(lessThanOrEqualTo: rightControls.leadingAnchor, constant: -6),

            rightControls.centerYAnchor.constraint(equalTo: appIconView.centerYAnchor),
            rightControls.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),

            bodyText.topAnchor.constraint(equalTo: appIconView.bottomAnchor, constant: 9),
            bodyText.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            bodyText.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            bodyText.bottomAnchor.constraint(lessThanOrEqualTo: footerMeta.topAnchor, constant: -7),

            bodyImage.topAnchor.constraint(equalTo: appIconView.bottomAnchor, constant: 8),
            bodyImage.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            bodyImage.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            bodyImage.bottomAnchor.constraint(equalTo: footerMeta.topAnchor, constant: -7),

            footerMeta.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            footerMeta.trailingAnchor.constraint(lessThanOrEqualTo: shortcutLabel.leadingAnchor, constant: -6),
            footerMeta.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -9),

            shortcutLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            shortcutLabel.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -9),
        ])

        card.onHoverChange = { [weak self] hovered in
            guard let self = self else { return }
            self.deleteBtn.isHidden = !hovered
            self.typeTagPill.isHidden = hovered
            self.pinBtn.isHidden = !(hovered || self.isPinnedClip)
        }
        card.onClick = { [weak self] in
            self?.onSelectAndPaste?()
        }

        self.view = wrapper
    }

    override var isSelected: Bool {
        didSet { card.isCardSelected = isSelected }
    }

    @objc private func handleTogglePin() {
        if let id = clipID { onTogglePin?(id) }
    }

    @objc private func handleDelete() {
        if let id = clipID { onDelete?(id) }
    }

    private func updatePinVisual(hovered: Bool) {
        let symbolName = isPinnedClip ? "pin.fill" : "pin"
        let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: isPinnedClip ? "取消钉住" : "钉起来")
        pinBtn.image = img?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 9.5, weight: .semibold))
        pinBtn.isActive = isPinnedClip
        pinBtn.toolTip = isPinnedClip ? "取消钉住 (⌘P)" : "钉起来 (⌘P)"
        pinBtn.isHidden = !(hovered || isPinnedClip)
        pinBtn.refresh()
    }

    func setThumbnail(_ image: NSImage?, expectedID: UUID) {
        guard clipID == expectedID else { return }
        bodyImage.image = image
    }

    func configure(clip: Clip, index: Int, accentColor: NSColor, typeLabel: String,
                   isCode: Bool, isLink: Bool, icon: NSImage, isFallbackSymbol: Bool,
                   timeString: String, cachedThumbnail: NSImage?, requestThumbnail: (() -> Void)?) {
        clipID = clip.id
        isPinnedClip = clip.isPinned
        card.accentColor = accentColor
        card.isCardSelected = isSelected
        card.isHovered = false
        deleteBtn.isHidden = true
        typeTagPill.isHidden = false
        updatePinVisual(hovered: false)
        card.updateChrome()

        appIconView.image = icon
        appIconView.contentTintColor = isFallbackSymbol ? accentColor : nil
        sourceLabel.stringValue = "\(clip.source) · \(timeString)"

        typeTag.stringValue = typeLabel
        typeTag.textColor = accentColor
        typeTagPill.layer?.backgroundColor = MinimalPalette.resolve(accentColor.withAlphaComponent(0.14), for: card)
        shortcutLabel.stringValue = index < 9 ? "⌘\(index + 1)" : ""

        if clip.isImage {
            bodyText.isHidden = true
            bodyImage.isHidden = false
            bodyImage.image = cachedThumbnail
            if cachedThumbnail == nil { requestThumbnail?() }
            if let w = clip.imageWidth, let h = clip.imageHeight {
                footerMeta.stringValue = "\(w) × \(h)"
            } else {
                footerMeta.stringValue = "PNG"
            }
        } else {
            bodyImage.isHidden = true
            bodyImage.image = nil
            bodyText.isHidden = false
            bodyText.font = isCode
                ? .monospacedSystemFont(ofSize: 11.5, weight: .regular)
                : .systemFont(ofSize: 12.5, weight: .regular)
            bodyText.textColor = isLink ? MinimalPalette.linkInk : MinimalPalette.primaryInk
            let cleaned = clip.text
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\r\n", with: "\n")
            bodyText.stringValue = cleaned.isEmpty ? clip.text : String(cleaned.prefix(380))
            footerMeta.stringValue = "\(clip.text.count) 字"
        }
    }
}

final class QuickPreviewPanel: NSPanel {
    override var canBecomeKey: Bool { false }
}

extension AppDelegate {
    struct VisualKind {
        let title: String
        let accent: NSColor
        let symbol: String
        let isCode: Bool
        let isLink: Bool
    }

    func classify(_ clip: Clip) -> VisualKind {
        if clip.isImage {
            return VisualKind(title: "图片", accent: MinimalPalette.imageTint, symbol: "photo", isCode: false, isLink: false)
        }
        let trimmed = clip.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("https://") || trimmed.hasPrefix("http://") {
            return VisualKind(title: "链接", accent: MinimalPalette.linkInk, symbol: "link", isCode: false, isLink: true)
        }
        if (trimmed.hasPrefix("/") || trimmed.hasPrefix("~/")) && !trimmed.contains("\n") && trimmed.count < 260 {
            return VisualKind(title: "路径", accent: MinimalPalette.pathTint, symbol: "folder", isCode: false, isLink: false)
        }
        let codeTokens = ["func ", "import ", "def ", "const ", "class ", "return ", "=>", "#!/", "SELECT ", "git ", "python", "ssh ", "{"]
        if codeTokens.contains(where: { trimmed.contains($0) }) {
            return VisualKind(title: "代码", accent: MinimalPalette.codeTint, symbol: "chevron.left.forwardslash.chevron.right", isCode: true, isLink: false)
        }
        return VisualKind(title: "文本", accent: MinimalPalette.textTint, symbol: "text.alignleft", isCode: false, isLink: false)
    }

    func appIcon(for clip: Clip, fallbackSymbol: String) -> (NSImage, Bool) {
        if let bid = clip.sourceBundleID {
            if let cached = appIconCache.object(forKey: bid as NSString) { return (cached, false) }
            if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
                let icon = NSWorkspace.shared.icon(forFile: appURL.path)
                icon.size = NSSize(width: 20, height: 20)
                appIconCache.setObject(icon, forKey: bid as NSString)
                return (icon, false)
            }
        }
        let img = NSImage(systemSymbolName: fallbackSymbol, accessibilityDescription: nil) ?? NSImage()
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        return (img.withSymbolConfiguration(config) ?? img, true)
    }

    func cachedThumbnail(for clip: Clip) -> NSImage? {
        imageCache.object(forKey: clip.id.uuidString as NSString)
    }

    func loadThumbnailAsync(for clip: Clip, completion: @escaping (NSImage?) -> Void) {
        guard clip.isImage, let url = store.imageURL(for: clip) else { completion(nil); return }
        let key = clip.id.uuidString as NSString
        if let cached = imageCache.object(forKey: key) { completion(cached); return }
        thumbQueue.async { [weak self] in
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else {
                DispatchQueue.main.async { completion(nil) }; return
            }
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 440,
                kCGImageSourceCreateThumbnailWithTransform: true,
            ]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
                DispatchQueue.main.async { completion(nil) }; return
            }
            let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            self?.imageCache.setObject(img, forKey: key)
            DispatchQueue.main.async { completion(img) }
        }
    }

    func relativeTime(_ date: Date) -> String {
        let diff = Int(Date().timeIntervalSince(date))
        if diff < 45 { return "刚刚" }
        if diff < 3600 { return "\(diff / 60)m" }
        if diff < 86400 { return "\(diff / 3600)h" }
        let fmt = DateFormatter()
        fmt.dateFormat = "MM/dd"
        return fmt.string(from: date)
    }

    func makeUI() {
        panel = ClipboardPanel(contentRect: NSRect(x: 0, y: 0, width: 1360, height: 260),
                               styleMask: [.borderless], backing: .buffered, defer: false)
        panel.title = "拾贴"
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.delegate = self
        panel.onEscape = { [weak self] in self?.closePanel() }

        let root = NSVisualEffectView()
        root.material = .popover
        root.blendingMode = .behindWindow
        root.state = .active
        root.wantsLayer = true
        root.layer?.cornerRadius = 18
        root.layer?.cornerCurve = .continuous
        root.layer?.masksToBounds = true
        root.layer?.borderWidth = 0.8
        root.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor
        panel.contentView = root

        // Minimal segmented filter pills
        filterButtons = ClipFilter.allCases.map { filter in
            let b = CleanButton(title: filter.title, symbol: filter.symbol, symbolSize: 9.5, weight: .semibold)
            b.tag = filter.rawValue
            b.font = .systemFont(ofSize: 12, weight: .medium)
            b.radius = 12
            b.isActive = filter == .all
            b.target = self
            b.action = #selector(filterSelected(_:))
            b.translatesAutoresizingMaskIntoConstraints = false
            b.widthAnchor.constraint(equalToConstant: filter.symbol != nil ? 60 : 46).isActive = true
            b.heightAnchor.constraint(equalToConstant: 24).isActive = true
            b.refresh()
            return b
        }
        let filterStack = NSStackView(views: filterButtons)
        filterStack.orientation = .horizontal
        filterStack.spacing = 4

        // High-contrast crisp Search Pill
        let searchBox = AdaptiveView()
        searchBox.wantsLayer = true
        searchBox.layer?.cornerRadius = 14
        searchBox.layer?.borderWidth = 0.8
        searchBox.onAppearanceChange = { view in
            view.layer?.backgroundColor = MinimalPalette.resolve(MinimalPalette.searchFill, for: view)
            view.layer?.borderColor = MinimalPalette.resolve(MinimalPalette.searchBorder, for: view)
        }

        let glass = NSImageView(image: NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)!)
        glass.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
        glass.contentTintColor = MinimalPalette.secondaryInk

        search.placeholderAttributedString = NSAttributedString(
            string: "搜索…  (空格预览 · ↵ 粘贴)",
            attributes: [.font: NSFont.systemFont(ofSize: 12.5), .foregroundColor: MinimalPalette.tertiaryInk]
        )
        search.delegate = self
        search.font = .systemFont(ofSize: 12.5)
        search.textColor = MinimalPalette.primaryInk
        search.isBordered = false
        search.isBezeled = false
        search.drawsBackground = false
        search.focusRingType = .none
        search.lineBreakMode = .byTruncatingTail

        searchClearButton.imagePosition = .imageOnly
        searchClearButton.fillProvider = { _, _, _ in .clear }
        searchClearButton.tintProvider = { _, _ in MinimalPalette.tertiaryInk }
        searchClearButton.target = self
        searchClearButton.action = #selector(clearSearch(_:))
        searchClearButton.isHidden = true
        searchClearButton.refresh()

        searchBox.addSubview(glass)
        searchBox.addSubview(search)
        searchBox.addSubview(searchClearButton)
        glass.translatesAutoresizingMaskIntoConstraints = false
        search.translatesAutoresizingMaskIntoConstraints = false
        searchClearButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            searchBox.widthAnchor.constraint(equalToConstant: 250),
            searchBox.heightAnchor.constraint(equalToConstant: 28),
            glass.leadingAnchor.constraint(equalTo: searchBox.leadingAnchor, constant: 10),
            glass.centerYAnchor.constraint(equalTo: searchBox.centerYAnchor),
            search.leadingAnchor.constraint(equalTo: glass.trailingAnchor, constant: 6),
            search.trailingAnchor.constraint(equalTo: searchClearButton.leadingAnchor, constant: -4),
            search.centerYAnchor.constraint(equalTo: searchBox.centerYAnchor),
            searchClearButton.trailingAnchor.constraint(equalTo: searchBox.trailingAnchor, constant: -6),
            searchClearButton.centerYAnchor.constraint(equalTo: searchBox.centerYAnchor),
            searchClearButton.widthAnchor.constraint(equalToConstant: 18),
            searchClearButton.heightAnchor.constraint(equalToConstant: 18),
        ])

        headerCount.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        headerCount.textColor = MinimalPalette.secondaryInk

        permissionButton.imagePosition = .noImage
        permissionButton.font = .systemFont(ofSize: 11, weight: .medium)
        permissionButton.radius = 11
        permissionButton.fillProvider = { _, _, hovered in
            NSColor.systemOrange.withAlphaComponent(hovered ? 0.24 : 0.14)
        }
        permissionButton.tintProvider = { _, _ in .systemOrange }
        permissionButton.target = self
        permissionButton.action = #selector(openAccessibilitySettings(_:))
        permissionButton.isHidden = true
        permissionButton.translatesAutoresizingMaskIntoConstraints = false
        permissionButton.widthAnchor.constraint(equalToConstant: 122).isActive = true
        permissionButton.heightAnchor.constraint(equalToConstant: 23).isActive = true
        permissionButton.refresh()

        let gear = CleanButton(symbol: "slider.horizontal.3", symbolSize: 12.5, weight: .medium)
        gear.target = self; gear.action = #selector(showSettings(_:))
        gear.toolTip = "偏好设置"
        gear.translatesAutoresizingMaskIntoConstraints = false
        gear.widthAnchor.constraint(equalToConstant: 26).isActive = true
        gear.heightAnchor.constraint(equalToConstant: 26).isActive = true
        gear.refresh()

        let close = CleanButton(symbol: "xmark", symbolSize: 11.5, weight: .semibold)
        close.target = self; close.action = #selector(hideWindow(_:))
        close.toolTip = "关闭（Esc）"
        close.translatesAutoresizingMaskIntoConstraints = false
        close.widthAnchor.constraint(equalToConstant: 26).isActive = true
        close.heightAnchor.constraint(equalToConstant: 26).isActive = true
        close.refresh()

        let leftSpacer = NSView(); leftSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let rightSpacer = NSView(); rightSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let toolbar = NSStackView(views: [filterStack, leftSpacer, searchBox, rightSpacer, headerCount, permissionButton, gear, close])
        toolbar.orientation = .horizontal
        toolbar.alignment = .centerY
        toolbar.spacing = 8

        root.addSubview(toolbar)
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
            toolbar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            toolbar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            toolbar.heightAnchor.constraint(equalToConstant: 30),
        ])

        // Full-width horizontal card carousel
        let layout = NSCollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = NSSize(width: 224, height: 196)
        layout.minimumLineSpacing = 8
        layout.sectionInset = NSEdgeInsets(top: 6, left: 14, bottom: 8, right: 14)

        collection.collectionViewLayout = layout
        collection.isSelectable = true
        collection.allowsMultipleSelection = false
        collection.backgroundColors = [.clear]
        collection.dataSource = self
        collection.delegate = self
        collection.register(ClipCardItem.self, forItemWithIdentifier: ClipCardItem.reuseID)

        let scroll = HorizontalScrollView()
        scroll.documentView = collection
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasHorizontalScroller = true
        scroll.hasVerticalScroller = false
        scroll.autohidesScrollers = true

        root.addSubview(scroll)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: toolbar.bottomAnchor, constant: 5),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -5),
        ])

        emptyLabel.font = .systemFont(ofSize: 13, weight: .regular)
        emptyLabel.textColor = MinimalPalette.secondaryInk
        emptyLabel.alignment = .center
        emptyLabel.isHidden = true
        root.addSubview(emptyLabel)
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            emptyLabel.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
        ])

        buildSettings()
        buildQuickPreview()
    }

    func buildQuickPreview() {
        previewPanel = QuickPreviewPanel(contentRect: NSRect(x: 0, y: 0, width: 580, height: 380),
                                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        previewPanel.level = .floating
        previewPanel.isOpaque = false
        previewPanel.backgroundColor = .clear
        previewPanel.hasShadow = true
        previewPanel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        let bg = AdaptiveView()
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 16
        bg.layer?.cornerCurve = .continuous
        bg.layer?.masksToBounds = true
        bg.layer?.borderWidth = 1
        bg.onAppearanceChange = { view in
            view.layer?.backgroundColor = MinimalPalette.resolve(MinimalPalette.cardSurface, for: view)
            view.layer?.borderColor = MinimalPalette.resolve(MinimalPalette.cardBorder, for: view)
        }
        previewPanel.contentView = bg

        previewHeader.font = .systemFont(ofSize: 12, weight: .semibold)
        previewHeader.textColor = MinimalPalette.secondaryInk
        previewHeader.lineBreakMode = .byTruncatingTail

        let hint = NSTextField(labelWithString: "空格 / Esc 关闭 · ↵ 粘贴")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = MinimalPalette.tertiaryInk

        let topSpacer = NSView(); topSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let topBar = NSStackView(views: [previewHeader, topSpacer, hint])
        topBar.orientation = .horizontal
        topBar.alignment = .centerY

        previewScroll.hasVerticalScroller = true
        previewScroll.autohidesScrollers = true
        previewScroll.drawsBackground = false
        previewScroll.borderType = .noBorder
        previewTextView.frame = NSRect(x: 0, y: 0, width: 580, height: 320)
        previewTextView.minSize = NSSize(width: 0, height: 0)
        previewTextView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        previewTextView.isEditable = false
        previewTextView.isSelectable = true
        previewTextView.drawsBackground = false
        previewTextView.textContainerInset = NSSize(width: 6, height: 8)
        previewTextView.isVerticallyResizable = true
        previewTextView.isHorizontallyResizable = false
        previewTextView.autoresizingMask = [.width]
        previewTextView.textContainer?.widthTracksTextView = true
        previewTextView.textContainer?.containerSize = NSSize(width: 560, height: CGFloat.greatestFiniteMagnitude)
        previewScroll.documentView = previewTextView

        previewImageView.imageScaling = .scaleProportionallyUpOrDown
        previewImageView.wantsLayer = true
        previewImageView.layer?.cornerRadius = 8
        previewImageView.layer?.masksToBounds = true
        previewImageView.isHidden = true

        for v in [topBar, previewScroll, previewImageView] {
            bg.addSubview(v)
            v.translatesAutoresizingMaskIntoConstraints = false
        }
        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: bg.topAnchor, constant: 12),
            topBar.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 16),
            topBar.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -16),
            topBar.heightAnchor.constraint(equalToConstant: 20),

            previewScroll.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 10),
            previewScroll.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 14),
            previewScroll.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -14),
            previewScroll.bottomAnchor.constraint(equalTo: bg.bottomAnchor, constant: -14),

            previewImageView.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 10),
            previewImageView.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 14),
            previewImageView.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -14),
            previewImageView.bottomAnchor.constraint(equalTo: bg.bottomAnchor, constant: -14),
        ])
    }

    func showQuickPreview(for clip: Clip) {
        let kind = classify(clip)
        let screenFrame = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let width: CGFloat = clip.isImage ? min(720, screenFrame.width - 80) : min(620, screenFrame.width - 80)
        let height: CGFloat = max(220, clip.isImage
            ? min(480, screenFrame.height - panel.frame.height - 60)
            : min(380, screenFrame.height - panel.frame.height - 60))
        let x = panel.frame.midX - width / 2
        let y = panel.frame.maxY + 12
        let wasVisible = previewPanel.isVisible
        previewPanel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)

        if clip.isImage, let url = store.imageURL(for: clip) {
            previewHeader.stringValue = "\(clip.source) · 图片 \(clip.imageWidth ?? 0)×\(clip.imageHeight ?? 0)"
            previewScroll.isHidden = true
            previewImageView.isHidden = false
            previewImageView.image = cachedThumbnail(for: clip)
            let expectedID = clip.id
            thumbQueue.async { [weak self] in
                guard let full = NSImage(contentsOf: url) else { return }
                DispatchQueue.main.async {
                    guard let self = self, self.previewPanel.isVisible, self.selected()?.id == expectedID else { return }
                    self.previewImageView.image = full
                }
            }
        } else {
            previewHeader.stringValue = "\(clip.source) · \(kind.title) · \(clip.text.count) 字"
            previewImageView.isHidden = true
            previewImageView.image = nil
            previewScroll.isHidden = false
            let textWidth = max(200, width - 36)
            previewTextView.frame = NSRect(x: 0, y: 0, width: textWidth, height: max(140, height - 56))
            previewTextView.textContainer?.containerSize = NSSize(width: textWidth - 12, height: CGFloat.greatestFiniteMagnitude)
            previewTextView.font = kind.isCode
                ? .monospacedSystemFont(ofSize: 12.5, weight: .regular)
                : .systemFont(ofSize: 13.5, weight: .regular)
            previewTextView.textColor = MinimalPalette.primaryInk
            previewTextView.string = clip.text
            previewTextView.scrollToBeginningOfDocument(nil)
        }

        if !wasVisible {
            previewPanel.alphaValue = 0
            previewPanel.orderFront(nil)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.10
                previewPanel.animator().alphaValue = 1
            }
        }
    }

    func hideQuickPreview() {
        guard previewPanel.isVisible else { return }
        previewPanel.orderOut(nil)
    }

    func buildSettings() {
        login.target = self; login.action = #selector(toggleLogin(_:))
        pause.target = self; pause.action = #selector(togglePause(_:))
        pause.state = UserDefaults.standard.bool(forKey: "paused") ? .on : .off

        accessibilityStatusLabel.font = .systemFont(ofSize: 11.5)
        accessibilityStatusLabel.maximumNumberOfLines = 3
        accessibilityStatusLabel.lineBreakMode = .byWordWrapping

        let makeBtn: (String, Selector, Bool) -> CleanButton = { title, action, destructive in
            let b = CleanButton(title: title)
            b.target = self; b.action = action
            b.font = .systemFont(ofSize: 12.5, weight: .medium); b.radius = 8
            b.fillProvider = { _, _, hovered in
                if destructive { return NSColor.systemRed.withAlphaComponent(hovered ? 0.18 : 0.09) }
                return NSColor.labelColor.withAlphaComponent(hovered ? 0.12 : 0.06)
            }
            b.tintProvider = { _, _ in destructive ? .systemRed : MinimalPalette.primaryInk }
            b.translatesAutoresizingMaskIntoConstraints = false
            b.heightAnchor.constraint(equalToConstant: 32).isActive = true
            b.refresh()
            return b
        }

        let accessBtn = makeBtn("打开辅助功能设置…", #selector(openAccessibilitySettings(_:)), false)
        let clearBtn = makeBtn("清空全部历史…", #selector(clearHistory(_:)), true)
        let quitBtn = makeBtn("退出拾贴", #selector(quit), false)
        let d1 = NSBox(); d1.boxType = .separator
        let d2 = NSBox(); d2.boxType = .separator
        let heading = NSTextField(labelWithString: "拾贴 · 偏好设置")
        heading.font = .systemFont(ofSize: 14, weight: .semibold)
        let shortcuts = NSTextField(labelWithString: "点击/↵ 粘贴 · 空格预览 · ⌘P 钉住 · ⌘1-9 快贴 · ⌘C 仅复制 · ⌘⌫ 删除")
        shortcuts.font = .systemFont(ofSize: 10.5)
        shortcuts.textColor = MinimalPalette.tertiaryInk
        shortcuts.maximumNumberOfLines = 2

        let stack = NSStackView(views: [heading, shortcuts, login, pause, d1, accessibilityStatusLabel, accessBtn, d2, clearBtn, quitBtn])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        for v in [shortcuts, d1, d2, accessibilityStatusLabel, accessBtn, clearBtn, quitBtn] {
            v.translatesAutoresizingMaskIntoConstraints = false
            v.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        let controller = NSViewController()
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 274, height: 324))
        controller.view = view
        view.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -16),
        ])
        settings.contentViewController = controller
        settings.behavior = .transient
    }

    @objc func showSettings(_ sender: NSButton) {
        updateLogin()
        updatePermissionUI()
        settings.show(relativeTo: sender.bounds, of: sender, preferredEdge: .maxY)
    }

    @objc func hideWindow(_ sender: Any?) { closePanel() }
}
