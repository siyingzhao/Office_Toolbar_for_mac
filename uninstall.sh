#!/bin/bash
# 卸载 Office Toolbar：停止并删除后台监听、删除应用、缓存和设置。
# 不会动 Office 本身和你的文档。
set -uo pipefail

BUNDLE_ID="io.github.siyingzhao.officetoolbar"
LABEL="$BUNDLE_ID.agent"

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
pkill -x OfficeToolbar 2>/dev/null

rm -f  "$HOME/Library/LaunchAgents/$LABEL.plist"
rm -rf "$HOME/Applications/Office Toolbar.app"
rm -rf "$HOME/Library/Caches/$BUNDLE_ID"
defaults delete "$BUNDLE_ID" 2>/dev/null

echo "已卸载 Office Toolbar。"
echo "如果想一并清除系统里的权限记录，可以在“系统设置 → 隐私与安全性 → 辅助功能 / 自动化”里删除 Office Toolbar。"
