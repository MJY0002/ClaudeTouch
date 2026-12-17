#!/bin/sh
# Erzeugt ClaudeTouch-Dev-<Version>-untested.pkg (unsigniert, nicht notarisiert).
# Installiert „ClaudeTouch Dev.app“ nach /Applications. Nur Apple Silicon.
set -e
cd "$(dirname "$0")"
VERSION=$(sed -n 's/^VERSION=//p' build.sh | head -1)
OUT="$HOME/Library/Caches/ClaudeTouch/build"
APP="$OUT/ClaudeTouch.app"
PKG="$OUT/ClaudeTouch-Dev-$VERSION-untested.pkg"
ID=de.mjy.claudetouch.dev
TMP="${TMPDIR:-/tmp}/claudetouch-dev-pkg.$$"
trap 'rm -rf "$TMP"' EXIT INT TERM

# LICENSE: Repo-Root (zwei Ebenen hoch) oder Developer/
LICENSE_SRC=""
for c in ../../LICENSE ../LICENSE; do
  [ -f "$c" ] && LICENSE_SRC=$c && break
done

[ -d "$APP" ] || ./build.sh
/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' "$APP/Contents/Info.plist" 2>/dev/null | grep -q 'Dev' \
  || { echo "Fehler: $APP ist kein Dev-Build." >&2; exit 1; }

mkdir -p "$TMP/root" "$TMP/res"
cp -R "$APP" "$TMP/root/ClaudeTouch Dev.app"

pkgbuild --root "$TMP/root" --identifier "$ID" --version "$VERSION" \
  --install-location /Applications --component-plist /dev/stdin "$TMP/component.pkg" <<PLIST >/dev/null
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><array><dict>
  <key>RootRelativeBundlePath</key><string>ClaudeTouch Dev.app</string>
  <key>BundleIsRelocatable</key><false/>
  <key>BundleIsVersionChecked</key><false/>
  <key>BundleOverwriteAction</key><string>upgrade</string>
</dict></array></plist>
PLIST

cp Support/dmg-background@2x.png "$TMP/res/background.png" 2>/dev/null || true
cat > "$TMP/res/welcome.html" <<HTML
<html><body style="font-family:-apple-system,sans-serif;font-size:13px">
<h2>ClaudeTouch Dev $VERSION — Untested</h2>
<p><b>Dies ist kein stabiler Release.</b> Ad-hoc signiert, nicht notarisiert, nur Apple Silicon.
Eigene Bundle-ID (<code>de.mjy.claudetouch.dev</code>) — parallel zur stabilen App nutzbar.</p>
<p>Installiert <b>ClaudeTouch Dev</b> nach <b>/Programme</b>. Beim ersten Start:
Rechtsklick → Öffnen; Bedienungshilfen erlauben.</p>
<hr>
<p><b>This is not a stable release.</b> Ad-hoc signed, not notarized, Apple Silicon only.
Separate bundle ID — can sit next to the stable app.</p>
<p>ClaudeTouch Source License (credit MJY + rename derivatives) · Independent project, not affiliated with Anthropic.</p>
</body></html>
HTML

LICENSE_XML=""
if [ -n "$LICENSE_SRC" ]; then
  cp "$LICENSE_SRC" "$TMP/res/license.txt"
  LICENSE_XML='<license file="license.txt" mime-type="text/plain"/>'
else
  echo "WARNUNG: LICENSE nicht gefunden — PKG ohne License-Pane." >&2
fi

cat > "$TMP/distribution.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>ClaudeTouch Dev (Untested)</title>
  <organization>de.mjy</organization>
  <welcome file="welcome.html" mime-type="text/html"/>
  $LICENSE_XML
  <background file="background.png" mime-type="image/png" alignment="bottomleft" scaling="proportional"/>
  <options customize="never" require-scripts="false" hostArchitectures="arm64"/>
  <volume-check><allowed-os-versions><os-version min="13.0"/></allowed-os-versions></volume-check>
  <choices-outline><line choice="default"><line choice="$ID"/></line></choices-outline>
  <choice id="default"/>
  <choice id="$ID" visible="false" title="ClaudeTouch Dev"><pkg-ref id="$ID"/></choice>
  <pkg-ref id="$ID" version="$VERSION" onConclusion="none">component.pkg</pkg-ref>
</installer-gui-script>
XML

rm -f "$PKG"
productbuild --distribution "$TMP/distribution.xml" --resources "$TMP/res" --package-path "$TMP" "$PKG"
echo "PKG: $PKG (unsigniert: Rechtsklick > Öffnen nötig)"
