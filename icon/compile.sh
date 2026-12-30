#!/bin/bash
# Compiles AppIcon.icon (open it in Icon Composer to edit) into icon/compiled.
# Needs full Xcode 26 or later. build.sh only copies the result, so it doesn't.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf compiled && mkdir compiled
PLIST=$(mktemp)
trap 'rm -f "$PLIST"' EXIT
xcrun actool AppIcon.icon --compile compiled --app-icon AppIcon --platform macosx \
  --minimum-deployment-target 14.0 --output-partial-info-plist "$PLIST" \
  --errors --warnings --output-format human-readable-text
ls -l compiled
