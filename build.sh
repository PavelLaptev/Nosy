#!/bin/bash
# Builds Nosy.app (Apple silicon and Intel) next to this script.
# With --zip, also makes Nosy.zip for a release.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf Nosy.app
mkdir -p Nosy.app/Contents/{MacOS,Resources}
cp icon/compiled/* Nosy.app/Contents/Resources/
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
for arch in arm64 x86_64; do
  swiftc -O -target "$arch-apple-macosx14.0" main.swift -o "$TMP/$arch"
done
lipo -create "$TMP/arm64" "$TMP/x86_64" -output Nosy.app/Contents/MacOS/Nosy
cat > Nosy.app/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Nosy</string>
<key>CFBundleExecutable</key><string>Nosy</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleIconName</key><string>AppIcon</string>
<key>CFBundleIdentifier</key><string>io.github.pavellaptev.nosy</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.1.1</string>
<key>CFBundleVersion</key><string>4</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - Nosy.app
echo "Built $PWD/Nosy.app"
if [[ "${1:-}" == "--zip" ]]; then
  rm -f Nosy.zip
  ditto -c -k --norsrc --keepParent Nosy.app Nosy.zip
  echo "Built $PWD/Nosy.zip"
fi
