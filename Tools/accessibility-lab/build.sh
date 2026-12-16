#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds "Accessibility Lab.app" outside the repository and prints its path. Nothing is installed; `--open [page]` opens it.
set -euo pipefail
cd "$(dirname "$0")"
BUILD="${LAB_BUILD:-$HOME/Library/Developer/TurnOver/accessibility-lab}"
APP="$BUILD/Accessibility Lab.app"
swift build -c release --scratch-path "$BUILD/build"
BIN=$(swift build -c release --scratch-path "$BUILD/build" --show-bin-path)
mkdir -p "$APP/Contents/MacOS"
cp "$BIN/AccessibilityLab" "$APP/Contents/MacOS/AccessibilityLab"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.turnover.accessibility-lab</string>
<key>CFBundleName</key><string>Accessibility Lab</string>
<key>CFBundleExecutable</key><string>AccessibilityLab</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
P
codesign --force --sign - "$APP" 2>/dev/null
echo "$APP"
if [ "${1:-}" = "--open" ]; then open -n "$APP" --args --page "${2:-toggles}"; fi
