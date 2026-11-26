#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

RELEASE_MODE=false
for arg in "$@"; do
  if [[ "$arg" == "--release" ]]; then
    RELEASE_MODE=true
  fi
done

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' Info.plist)"
APP="$PWD/build/拾贴.app"
SDK="$(xcrun --show-sdk-path)"
SOURCES=(Sources/History.swift Sources/UI.swift Sources/main.swift)
FRAMEWORKS=(-framework Cocoa -framework ServiceManagement -framework Carbon -framework QuartzCore -framework ImageIO -framework ApplicationServices)

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$PWD/build/arch"
cp Info.plist "$APP/Contents/Info.plist"

if [[ -f "$PWD/Assets/AppIcon.icns" ]]; then
  cp "$PWD/Assets/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

echo "Compiling arm64..."
swiftc -O -sdk "$SDK" -target arm64-apple-macosx13.0 "${SOURCES[@]}" "${FRAMEWORKS[@]}" -o "$PWD/build/arch/PasteShelf-arm64"
echo "Compiling x86_64..."
swiftc -O -sdk "$SDK" -target x86_64-apple-macosx13.0 "${SOURCES[@]}" "${FRAMEWORKS[@]}" -o "$PWD/build/arch/PasteShelf-x86_64"
lipo -create "$PWD/build/arch/PasteShelf-arm64" "$PWD/build/arch/PasteShelf-x86_64" -output "$APP/Contents/MacOS/PasteShelf"
rm -rf "$PWD/build/arch"

SIGNING_IDENTITY="${PASTESHELF_SIGNING_IDENTITY:-}"
if [[ -z "$SIGNING_IDENTITY" ]]; then
  if [[ "$RELEASE_MODE" == "true" ]]; then
    SIGNING_IDENTITY="-"
  else
    SIGNING_IDENTITY="$(security find-identity -v -p codesigning | awk '/[0-9]+\) [0-9A-F]+/ {print $2; exit}')"
    SIGNING_IDENTITY="${SIGNING_IDENTITY:--}"
  fi
fi

if [[ "$SIGNING_IDENTITY" == "-" ]]; then
  codesign --force --deep --sign - --identifier "$BUNDLE_ID" "$APP"
else
  codesign --force --deep --options runtime --sign "$SIGNING_IDENTITY" --identifier "$BUNDLE_ID" "$APP"
fi

echo "Built Universal App: $APP"
lipo -info "$APP/Contents/MacOS/PasteShelf"

if [[ "$RELEASE_MODE" == "true" ]]; then
  RELEASE_DIR="$PWD/release"
  STAGE_DIR="$PWD/build/dmg_stage"
  DMG_PATH="$RELEASE_DIR/拾贴-v${VERSION}-macOS-Universal.dmg"
  mkdir -p "$RELEASE_DIR"
  rm -rf "$STAGE_DIR" "$DMG_PATH"
  mkdir -p "$STAGE_DIR"

  cp -R "$APP" "$STAGE_DIR/拾贴.app"
  ln -s /Applications "$STAGE_DIR/Applications"
  cat > "$STAGE_DIR/首次打开说明.txt" <<'TXT'
感谢使用「拾贴」(macOS 原生极简剪贴板)！

【安装方法】
将「拾贴.app」拖入右侧的「Applications（应用程序）」文件夹，然后从应用程序中打开即可。

【首次打开若提示“无法验证开发者 / 已损坏”】
由于当前为免费体验版（尚未购买苹果付费开发者公证），请打开「终端」执行下面这一行命令后重新打开：

    xattr -cr /Applications/拾贴.app

（或在「系统设置 → 隐私与安全性」底部点击「仍要打开」。）

【开启“单击直接粘贴到光标”】
首次使用时，点击面板右上角提示或在「系统设置 → 隐私与安全性 → 辅助功能」中勾选「拾贴」。

【常用快捷键】
- ⌘⇧V ：呼出 / 收起拾贴
- 空格 ：大图 / 全文快速预览（搜索框为空时）
- ⌘P  ：钉住 / 取消钉住到「已钉」分类
- ⌘1~9：直接粘贴前 9 条记录
- ←/→ ：切换卡片，回车（↵）直接粘贴
- ⌘C  ：仅复制到剪贴板
- ⌘⌫  ：删除选中卡片
- Esc ：关闭预览或收起面板
TXT

  hdiutil create -volname "拾贴 v${VERSION}" -srcfolder "$STAGE_DIR" -ov -format UDZO "$DMG_PATH"
  rm -rf "$STAGE_DIR"
  echo "Built DMG: $DMG_PATH"
fi
