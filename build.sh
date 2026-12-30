#!/bin/bash
# Builds TrayStats.app (Apple silicon and Intel) next to this script.
# With --zip, also makes TrayStats.zip for a release.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf TrayStats.app
mkdir -p TrayStats.app/Contents/{MacOS,Resources}
cp icon/compiled/* TrayStats.app/Contents/Resources/
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
for arch in arm64 x86_64; do
  swiftc -O -target "$arch-apple-macosx14.0" main.swift -o "$TMP/$arch"
done
lipo -create "$TMP/arm64" "$TMP/x86_64" -output TrayStats.app/Contents/MacOS/TrayStats
cat > TrayStats.app/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>TrayStats</string>
<key>CFBundleExecutable</key><string>TrayStats</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleIconName</key><string>AppIcon</string>
<key>CFBundleIdentifier</key><string>local.traystats</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0.1</string>
<key>CFBundleVersion</key><string>2</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - TrayStats.app
echo "Built $PWD/TrayStats.app"
if [[ "${1:-}" == "--zip" ]]; then
  rm -f TrayStats.zip
  ditto -c -k --norsrc --keepParent TrayStats.app TrayStats.zip
  echo "Built $PWD/TrayStats.zip"
fi
