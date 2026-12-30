#!/bin/bash
# Builds TrayStats.app next to this script.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf TrayStats.app
mkdir -p TrayStats.app/Contents/MacOS
swiftc -O -target "$(uname -m)-apple-macosx14.0" main.swift -o TrayStats.app/Contents/MacOS/TrayStats
cat > TrayStats.app/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>TrayStats</string>
<key>CFBundleExecutable</key><string>TrayStats</string>
<key>CFBundleIdentifier</key><string>local.traystats</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - TrayStats.app
echo "Built $PWD/TrayStats.app"
