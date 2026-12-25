#!/bin/bash
# Builds LidAwake.app (menu bar toggle for lid-close sleep) into ~/Applications.
set -euo pipefail

SRC="$(cd "$(dirname "$0")" && pwd)"
APP="$HOME/Applications/LidAwake.app"
BUILD="$SRC/build"

rm -rf "$BUILD" "$APP"
mkdir -p "$BUILD" "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "==> Compiling"
swiftc -O -swift-version 5 \
  -target arm64-apple-macos13.0 \
  -framework Cocoa -framework ServiceManagement \
  -o "$BUILD/LidAwake" "$SRC/src/main.swift"

cp "$BUILD/LidAwake" "$APP/Contents/MacOS/LidAwake"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleName</key><string>LidAwake</string>
	<key>CFBundleDisplayName</key><string>LidAwake</string>
	<key>CFBundleExecutable</key><string>LidAwake</string>
	<key>CFBundleIdentifier</key><string>com.croigus.lidawake</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>1.0</string>
	<key>CFBundleVersion</key><string>1</string>
	<key>LSMinimumSystemVersion</key><string>13.0</string>
	<key>LSUIElement</key><true/>
	<key>NSHumanReadableCopyright</key><string>Local utility</string>
</dict>
</plist>
PLIST

echo "==> Signing (ad-hoc)"
codesign --force --sign - --identifier com.croigus.lidawake "$APP"

echo "==> Built: $APP"
