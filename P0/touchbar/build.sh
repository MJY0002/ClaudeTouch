#!/bin/sh
# Baut ClaudeTouchP0.app ohne Xcode (nur Command Line Tools) nach ./build/
set -e
cd "$(dirname "$0")"
OUT="$HOME/Library/Caches/ClaudeTouch/build"   # außerhalb von iCloud, sonst scheitert codesign
mkdir -p "$OUT"
APP="$OUT/ClaudeTouchP0.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
swiftc -O -import-objc-header Private.h main.swift Mascot.swift Config.swift Controls.swift -o "$APP/Contents/MacOS/ClaudeTouchP0"
cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>de.mjy.claudetouch.p0</string>
  <key>CFBundleName</key><string>ClaudeTouchP0</string>
  <key>CFBundleExecutable</key><string>ClaudeTouchP0</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
EOF
xattr -cr "$APP"
codesign --force --sign - "$APP"
echo "Gebaut: $APP"
swiftc -O ctl.swift -o "$OUT/ctl"
