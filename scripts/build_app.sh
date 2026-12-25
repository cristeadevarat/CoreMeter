#!/bin/bash
# Builds an arm64 release CoreMeter.app bundle (LSUIElement = true).
# Signing (matters for NSStatusItem autosaveName persistence across rebuilds):
#   COREMETER_SIGN_IDENTITY="CoreMeter Local Signing" ./scripts/build_app.sh
#   (unset) -> auto-uses "CoreMeter Local Signing" if present in Keychain, else ad-hoc (-).
set -euo pipefail
cd "$(dirname "$0")/.."

APP="CoreMeter.app"
BUNDLE_ID="com.local.CoreMeter"

swift build -c release --arch arm64 --product CoreMeterApp
BIN="$(swift build -c release --arch arm64 --show-bin-path)/CoreMeterApp"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/CoreMeter"

swift scripts/generate_icon.swift "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>com.local.CoreMeter</string>
    <key>CFBundleName</key><string>CoreMeter</string>
    <key>CFBundleDisplayName</key><string>CoreMeter</string>
    <key>CFBundleExecutable</key><string>CoreMeter</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleShortVersionString</key><string>1.0.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

IDENTITY="${COREMETER_SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ] && security find-identity -v -p codesigning 2>/dev/null | grep -q "CoreMeter Local Signing"; then
    IDENTITY="CoreMeter Local Signing"
fi

if [ -n "$IDENTITY" ]; then
    codesign --force --sign "$IDENTITY" --identifier "$BUNDLE_ID" "$APP"
    SIGN_DESC="certificate: $IDENTITY"
else
    codesign --force --sign - --identifier "$BUNDLE_ID" "$APP"
    SIGN_DESC="ad-hoc (-)"
    echo "Note: Ad-hoc signed. To persist menu bar autosaveName position across rebuilds,"
    echo "      create a self-signed Code Signing certificate named 'CoreMeter Local Signing'"
    echo "      in Keychain Access (Certificate Assistant -> Create a Certificate)."
fi

codesign --verify --verbose=1 "$APP"
echo "--- Signing details ---"
codesign -dvv "$APP" 2>&1 | grep -E "^(Authority|Signature|Identifier)=" || true
echo "Signing identity: $SIGN_DESC"
echo "Built $(pwd)/$APP"
