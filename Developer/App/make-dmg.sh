#!/bin/sh
# Erzeugt ClaudeTouch-<Version>.dmg neben der ZIP (ad-hoc signierte App, nicht notarisiert).
# Finder-Layout (Fenster, Symbolpositionen, Hintergrund) wird per osascript gesetzt; scheitert das,
# bleibt das DMG ohne .DS_Store-Layout, ist aber voll nutzbar.
set -e
cd "$(dirname "$0")"
VERSION=$(sed -n 's/^VERSION=//p' build.sh | head -1)
OUT="$HOME/Library/Caches/ClaudeTouch/build/release"
APP="$OUT/ClaudeTouch.app"
DMG="$OUT/ClaudeTouch-$VERSION.dmg"
VOL="ClaudeTouch"
TMP="${TMPDIR:-/tmp}/claudetouch-dmg.$$"
RW="$TMP/rw.dmg"
MNT=""

cleanup() {
  [ -n "$MNT" ] && hdiutil detach "$MNT" -quiet -force >/dev/null 2>&1 || true
  rm -rf "$TMP"
}
trap cleanup EXIT INT TERM

[ -d "$APP" ] || ./build.sh release
mkdir -p "$TMP/stage/.background"

cp -R "$APP" "$TMP/stage/ClaudeTouch.app"
ln -s /Applications "$TMP/stage/Applications"
# Retina-Hintergrund: 1x + 2x in einer mehrteiligen TIFF
tiffutil -cathidpicheck Support/dmg-background.png Support/dmg-background@2x.png \
  -out "$TMP/stage/.background/background.tiff" 2>/dev/null

SIZE_MB=$(( $(du -sm "$TMP/stage" | cut -f1) + 20 ))
hdiutil create -quiet -srcfolder "$TMP/stage" -volname "$VOL" -fs HFS+ -format UDRW \
  -size "${SIZE_MB}m" "$RW"
MNT=$(hdiutil attach "$RW" -readwrite -noverify -noautoopen | sed -n 's|.*\(/Volumes/.*\)$|\1|p' | head -1)
[ -n "$MNT" ] || { echo "Mounten fehlgeschlagen" >&2; exit 1; }
VOLNAME=$(basename "$MNT")

# Finder-Layout (Fenster 660x400, Symbolgröße 128, App links, Programme rechts)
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
    set background picture of opts to file ".background:background.tiff"
    set position of item "ClaudeTouch.app" of container window to {180, 170}
    set position of item "Applications" of container window to {480, 170}
    update without registering applications
    delay 2
    close
  end tell
end tell
OSA
then
  sync; sleep 2
else
  echo "WARNUNG: Finder-Layout fehlgeschlagen, DMG ohne Layout." >&2
fi

# Volume-Symbol (nach dem Finder-Layout, sonst verschwindet die Datei)
cp Support/AppIcon.icns "$MNT/.VolumeIcon.icns"
SetFile -a C "$MNT" 2>/dev/null || echo "Hinweis: SetFile fehlt, Volume-Icon evtl. nicht gesetzt" >&2
chmod -Rf go-w "$MNT" 2>/dev/null || true
sync
hdiutil detach "$MNT" -quiet || hdiutil detach "$MNT" -force -quiet
MNT=""
rm -f "$DMG"
hdiutil convert "$RW" -quiet -format UDZO -imagekey zlib-level=9 -o "$DMG"
echo "DMG: $DMG"
