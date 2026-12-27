#!/bin/zsh
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
APP_SRC="$DIR/Ji8语音.app"
APP_DST="/Applications/Ji8语音.app"
LEGACY_DST_1="/Applications/骚包语音.app"
LEGACY_DST_2="/Applications/SaoBao.app"

echo "========================================"
echo "  Ji8语音 (Ji8 Voice) Installer"
echo "========================================"

if [[ ! -d "$APP_SRC" ]]; then
  echo "❌ Ji8语音.app not found next to install.command"
  exit 1
fi

echo "1/4 Stopping any running instance..."
killall Ji8Voice 2>/dev/null || true
killall SaoBaoVoice 2>/dev/null || true
killall SaoBao 2>/dev/null || true
sleep 0.5

echo "2/4 Installing Ji8语音.app to /Applications (removing legacy copies)..."
rm -rf "$APP_DST" "$LEGACY_DST_1" "$LEGACY_DST_2"
cp -R "$APP_SRC" "$APP_DST"

echo "3/4 Clearing quarantine attribute..."
xattr -dr com.apple.quarantine "$APP_DST" 2>/dev/null || true

echo "4/4 Launching Ji8语音..."
open "$APP_DST"

echo ""
echo "✅ Ji8语音已安装并启动！（100% 纯本地离线，零网络请求）"
echo "👉 三步开箱即用："
echo "   1. 在设置中一次性授予「辅助功能」「麦克风」「离线语音识别与听写」权限。"
echo "   2. 按住您设定的快捷键或鼠标侧键直接开说，松手秒上屏且自动还原原剪贴板！"
echo "   3. 手动修改过的错词与语音字数将自动通过 iCloud 同步到您的全部 Mac 及「鸡8输入法」。"
