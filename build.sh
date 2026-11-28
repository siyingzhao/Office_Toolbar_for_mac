#!/bin/bash
# 编译 Office Toolbar 并安装到 ~/Applications/Office Toolbar.app。
# 如果已经装过后台监听（打开 Office 文档时自动启动），会顺带重新加载它。
#
# 用法：./build.sh            编译并安装
#       ./build.sh --no-install 只编译到 build/ 目录
set -euo pipefail
cd "$(dirname "$0")"

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "找不到 Swift 编译器。请先安装命令行工具：xcode-select --install" >&2
  exit 1
fi

NAME="Office Toolbar"
EXE="OfficeToolbar"
BUNDLE_ID="io.github.siyingzhao.officetoolbar"
LABEL="$BUNDLE_ID.agent"
APP="build/$NAME.app"

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"

# 图标：仓库里没有就现场生成
if [ ! -f Resources/AppIcon.icns ]; then
  mkdir -p Resources build/icon
  xcrun swiftc -O Tools/MakeIcon.swift -o build/icon/makeicon
  build/icon/makeicon build/icon/AppIcon.iconset >/dev/null
  iconutil -c icns build/icon/AppIcon.iconset -o Resources/AppIcon.icns
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

echo "正在编译…"
xcrun swiftc -O -swift-version 5 \
  -target "$(uname -m)-apple-macos14.0" \
  -o "$APP/Contents/MacOS/$EXE" \
  Sources/*.swift

cat > build/entitlements.plist <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.automation.apple-events</key><true/>
</dict></plist>
EOF
# 本地 ad-hoc 签名，不需要开发者账号
codesign --force --sign - --identifier "$BUNDLE_ID" --entitlements build/entitlements.plist "$APP"
echo "已编译：$APP"

[ "${1:-}" = "--no-install" ] && exit 0

DEST="$HOME/Applications/$NAME.app"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

# 先停掉旧的监听进程和工具栏，再替换
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
pkill -x "$EXE" 2>/dev/null || true
sleep 0.5
mkdir -p "$HOME/Applications"
rm -rf "$DEST"
cp -R "$APP" "$DEST"
echo "已安装到：$DEST"

if [ -f "$PLIST" ]; then
  launchctl bootstrap "gui/$(id -u)" "$PLIST" && echo "已重新加载后台监听"
else
  echo "第一次安装：请打开一次 \"$DEST\"，它会自动设置为打开 Office 文档时启动。"
fi
