#!/bin/sh
# Baut ClaudeTouch.app mit den Command Line Tools (kein Xcode-Projekt nötig).
# Ausgabe außerhalb von iCloud, sonst scheitert codesign an iCloud-Dateiattributen.
#   ./build.sh                 -> Dev-Build (Debug-Fernsteuerung, eigene Bundle-ID), nur Apple Silicon
#   ./build.sh install         -> Dev-Build nach /Applications kopieren und starten
#   ./build.sh release         -> öffentliche Version: universal (arm64 + Intel), ohne Fernsteuerung, als ZIP
set -e
MODE=dev; [ "$1" = "release" ] && MODE=release
VERSION=0.1.0
MINOS=13.0
cd "$(dirname "$0")"
OUT="$HOME/Library/Caches/ClaudeTouch/build"
if [ "$MODE" = release ]; then
  BUNDLE_ID=de.mjy.claudetouch; NAME=ClaudeTouch; OUT="$OUT/release"
else
  BUNDLE_ID=de.mjy.claudetouch.dev; NAME="ClaudeTouch Dev"
fi
APP="$OUT/ClaudeTouch.app"
mkdir -p "$OUT"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

compile() {  # $1 = Architektur, $2 = Ausgabe, $3.. = Flags
  arch=$1; outf=$2; shift 2
  swiftc -O -swift-version 5 -target "$arch-apple-macos$MINOS" "$@" \
    -import-objc-header Support/Private.h Sources/*.swift -o "$outf"
}
BIN="$APP/Contents/MacOS/ClaudeTouch"
if [ "$MODE" = release ]; then
  compile arm64  "$OUT/bin-arm64"
  compile x86_64 "$OUT/bin-x86_64"
  lipo -create "$OUT/bin-arm64" "$OUT/bin-x86_64" -output "$BIN"
  rm -f "$OUT/bin-arm64" "$OUT/bin-x86_64"
else
  compile arm64 "$BIN" -D DEBUG_CHANNEL
fi

cp Support/claudetouch-hook "$APP/Contents/Resources/claudetouch-hook"
cp Support/claudetouch-statusline "$APP/Contents/Resources/claudetouch-statusline"
chmod 755 "$APP/Contents/Resources/claudetouch-hook" "$APP/Contents/Resources/claudetouch-statusline"
cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundleExecutable</key><string>ClaudeTouch</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>$MINOS</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>ClaudeTouch Source License · MJY · github.com/MJY0002/ClaudeTouch. Nicht mit Anthropic verbunden.</string>
</dict></plist>
EOF

# Steuerprogramm für Tests
[ "$MODE" = dev ] && swiftc -O Support/ctl.swift -o "$OUT/claudetouch-ctl"

xattr -cr "$APP"
# Feste Anforderung (Bundle-ID statt Datei-Hash): so überlebt die Bedienungshilfen-Erlaubnis jeden Neu-Build
codesign --force --sign - -r="designated => identifier \"$BUNDLE_ID\"" "$APP"
echo "Gebaut: $APP"

if [ "$MODE" = release ]; then
  ZIP="$OUT/ClaudeTouch-$VERSION.zip"
  rm -f "$ZIP"; ditto -c -k --keepParent "$APP" "$ZIP"
  echo "Release-ZIP: $ZIP"
fi

if [ "$1" = "install" ]; then
  DEST="/Applications/$NAME.app"
  osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
  for i in 1 2 3 4 5 6 7 8 9 10; do pgrep -x ClaudeTouch >/dev/null || break; sleep 0.3; done
  pkill -x ClaudeTouch 2>/dev/null || true
  rm -rf "$DEST"
  cp -R "$APP" "$DEST"
  open "$DEST"
  echo "Installiert: $DEST"
fi
