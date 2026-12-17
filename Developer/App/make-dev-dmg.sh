#!/bin/sh
# Erzeugt ClaudeTouch-Dev-<Version>-untested.dmg aus dem Dev-Build (ad-hoc, nicht notarisiert).
# Nur Apple Silicon (wie ./build.sh ohne release).
set -e
cd "$(dirname "$0")"
VERSION=$(sed -n 's/^VERSION=//p' build.sh | head -1)
OUT="$HOME/Library/Caches/ClaudeTouch/build"
APP="$OUT/ClaudeTouch.app"
DMG="$OUT/ClaudeTouch-Dev-$VERSION-untested.dmg"
VOL="ClaudeTouch Dev"
TMP="${TMPDIR:-/tmp}/claudetouch-dev-dmg.$$"
RW="$TMP/rw.dmg"
MNT=""

cleanup() {
  [ -n "$MNT" ] && hdiutil detach "$MNT" -quiet -force >/dev/null 2>&1 || true
  rm -rf "$TMP"
}
trap cleanup EXIT INT TERM

[ -d "$APP" ] || ./build.sh
# Dev-Build muss „ClaudeTouch Dev“ heißen
/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' "$APP/Contents/Info.plist" 2>/dev/null | grep -q 'Dev' \
  || { echo "Fehler: $APP ist kein Dev-Build. Bitte ./build.sh (ohne release) ausführen." >&2; exit 1; }

mkdir -p "$TMP/stage/.background"
cp -R "$APP" "$TMP/stage/ClaudeTouch Dev.app"
ln -s /Applications "$TMP/stage/Applications"
# Kurzinfo für Tester
cat > "$TMP/stage/UNTESTED.txt" <<EOF
ClaudeTouch Dev $VERSION — UNTESTED BUILD
========================================
• Ad-hoc signiert, nicht von Apple notarisiert.
• Nur Apple Silicon (arm64).
• Eigene Bundle-ID: de.mjy.claudetouch.dev (parallel zur stabilen App).
• Lizenz (Credit + Rename): https://github.com/MJY0002/ClaudeTouch (LICENSE).
• Keine Garantie. Gatekeeper: Rechtsklick → Öffnen.
EOF

tiffutil -cathidpicheck Support/dmg-background.png Support/dmg-background@2x.png \
  -out "$TMP/stage/.background/background.tiff" 2>/dev/null || true

SIZE_MB=$(( $(du -sm "$TMP/stage" | cut -f1) + 20 ))
hdiutil create -quiet -srcfolder "$TMP/stage" -volname "$VOL" -fs HFS+ -format UDRW \
  -size "${SIZE_MB}m" "$RW"
MNT=$(hdiutil attach "$RW" -readwrite -noverify -noautoopen | sed -n 's|.*\(/Volumes/.*\)$|\1|p' | head -1)
[ -n "$MNT" ] || { echo "Mounten fehlgeschlagen" >&2; exit 1; }
VOLNAME=$(basename "$MNT")

if osascript <<OSA
tell application "Finder"
  tell disk "$VOLNAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 860, 520}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 128
    try
      set background picture of opts to file ".background:background.tiff"
    end try
    set position of item "ClaudeTouch Dev.app" of container window to {180, 170}
    set position of item "Applications" of container window to {480, 170}
    update without registering applications
    delay 2
    close
  end tell
end tell
OSA
then
  sync; sleep 1
else
  echo "WARNUNG: Finder-Layout fehlgeschlagen, DMG ohne Layout." >&2
fi

cp Support/AppIcon.icns "$MNT/.VolumeIcon.icns" 2>/dev/null || true
SetFile -a C "$MNT" 2>/dev/null || true
chmod -Rf go-w "$MNT" 2>/dev/null || true
sync
hdiutil detach "$MNT" -quiet || hdiutil detach "$MNT" -force -quiet
MNT=""
rm -f "$DMG"
hdiutil convert "$RW" -quiet -format UDZO -imagekey zlib-level=9 -o "$DMG"
echo "DMG: $DMG"
