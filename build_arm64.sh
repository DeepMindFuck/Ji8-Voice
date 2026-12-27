#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_DISPLAY_NAME="Ji8语音"
EXEC_NAME="Ji8Voice"
BUNDLE_ID="org.ji8.voice"
VERSION="1.1.0"
BUILD_NUM="110"
BUILD_DIR="$ROOT/build"
APP_DIR="$BUILD_DIR/${APP_DISPLAY_NAME}.app"
CONTENTS="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RES_DIR="$CONTENTS/Resources"

echo "==> Building ${APP_DISPLAY_NAME} v${VERSION} (Pure Apple Silicon ARM64 Offline Edition)"
rm -rf "$BUILD_DIR/SaoBao.app" "$BUILD_DIR/骚包语音.app" "$APP_DIR" "$BUILD_DIR/SaoBaoVoice" "$BUILD_DIR/${EXEC_NAME}" \
  "$BUILD_DIR"/SaoBao-v*-arm64.zip(N) "$BUILD_DIR"/Ji8-Voice-v*-arm64.zip(N)
mkdir -p "$MACOS_DIR" "$RES_DIR"

SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"

swiftc \
  -O \
  -whole-module-optimization \
  -parse-as-library \
  -target arm64-apple-macosx14.0 \
  -sdk "$SDK_PATH" \
  -Xlinker -dead_strip \
  -framework Cocoa \
  -framework SwiftUI \
  -framework AVFoundation \
  -framework Accelerate \
  -framework Speech \
  -framework Combine \
  -framework ServiceManagement \
  -framework ApplicationServices \
  "$ROOT"/Sources/VoiceCore/*.swift \
  "$ROOT"/Sources/*.swift \
  -o "$MACOS_DIR/$EXEC_NAME"

echo "==> Packaging app bundle"
if [[ -f "$ROOT/Resources/AppIcon.icns" ]]; then
  cp "$ROOT/Resources/AppIcon.icns" "$RES_DIR/AppIcon.icns"
fi

cat > "$CONTENTS/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_DISPLAY_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${EXEC_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_DISPLAY_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUM}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSMicrophoneUsageDescription</key>
    <string>Ji8语音需要访问麦克风以进行纯本地实时语音识别。</string>
    <key>NSSpeechRecognitionUsageDescription</key>
    <string>Ji8语音需要使用 Apple Silicon 本地语音识别以提供完全离线的隐私听写功能。</string>
</dict>
</plist>
EOF

echo "==> Ad-hoc code signing"
codesign --force --deep --sign - \
  --entitlements "$ROOT/Resources/Ji8Voice.entitlements" \
  "$APP_DIR"

chmod +x "$ROOT/install.command"

echo "==> Verifying binary architecture & Liquid Glass symbol"
file "$MACOS_DIR/$EXEC_NAME"
nm -u "$MACOS_DIR/$EXEC_NAME" | grep -E "NSGlassEffectView" || true
du -sh "$APP_DIR"

echo "==> Creating release zip"
STAGE="$BUILD_DIR/release-stage"
rm -rf "$STAGE"
mkdir -p "$STAGE"
cp -R "$APP_DIR" "$STAGE/"
cp "$ROOT/install.command" "$STAGE/"
OUT_ZIP="$BUILD_DIR/Ji8-Voice-v${VERSION}-arm64.zip"
(cd "$STAGE" && zip -9 -qry "$OUT_ZIP" "${APP_DISPLAY_NAME}.app" "install.command")
rm -rf "$STAGE"

ls -lh "$OUT_ZIP"
shasum -a 256 "$OUT_ZIP"
echo "✅ Build complete: $APP_DIR"
