#!/usr/bin/env bash
set -euo pipefail

APP_NAME="Fader"
BUILD_DIR=".build/release"
BUNDLE_DIR="dist/${APP_NAME}.app"

swift build -c release

rm -rf "${BUNDLE_DIR}"
mkdir -p "${BUNDLE_DIR}/Contents/MacOS" "${BUNDLE_DIR}/Contents/Resources"

cp "${BUILD_DIR}/${APP_NAME}" "${BUNDLE_DIR}/Contents/MacOS/${APP_NAME}"

cat > "${BUNDLE_DIR}/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>Fader</string>
    <key>CFBundleIdentifier</key>
    <string>com.larpbase.Fader</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Fader</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSAudioCaptureUsageDescription</key>
    <string>Fader needs System Audio Recording permission to control per-app volume, EQ, and output routing.</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>Fader uses Automation to control playback (play, pause, skip) in Spotify and Apple Music.</string>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>
            <string>com.larpbase.Fader</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>fader</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
EOF

codesign --force --deep --sign - "${BUNDLE_DIR}"

echo "Built ${BUNDLE_DIR}"
