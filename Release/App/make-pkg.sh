#!/bin/sh
# Erzeugt ClaudeTouch-<Version>.pkg (unsigniert, nicht notarisiert): installiert die App nach /Applications.
# Gatekeeper verlangt beim ersten Öffnen Rechtsklick > Öffnen (Systemeinstellungen > Datenschutz & Sicherheit > Trotzdem öffnen).
set -e
cd "$(dirname "$0")"
VERSION=$(sed -n 's/^VERSION=//p' build.sh | head -1)
OUT="$HOME/Library/Caches/ClaudeTouch/build/release"
APP="$OUT/ClaudeTouch.app"
PKG="$OUT/ClaudeTouch-$VERSION.pkg"
ID=de.mjy.claudetouch
TMP="${TMPDIR:-/tmp}/claudetouch-pkg.$$"
trap 'rm -rf "$TMP"' EXIT INT TERM

[ -d "$APP" ] || ./build.sh release
mkdir -p "$TMP/root" "$TMP/res"
cp -R "$APP" "$TMP/root/ClaudeTouch.app"

pkgbuild --root "$TMP/root" --identifier "$ID" --version "$VERSION" \
  --install-location /Applications --component-plist /dev/stdin "$TMP/component.pkg" <<PLIST >/dev/null
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><array><dict>
  <key>RootRelativeBundlePath</key><string>ClaudeTouch.app</string>
  <key>BundleIsRelocatable</key><false/>
  <key>BundleIsVersionChecked</key><false/>
  <key>BundleOverwriteAction</key><string>upgrade</string>
</dict></array></plist>
PLIST

cp Support/dmg-background@2x.png "$TMP/res/background.png"
cat > "$TMP/res/welcome.html" <<'HTML'
<html><body style="font-family:-apple-system,sans-serif">
<h2>ClaudeTouch</h2>
<p>Zeigt den Status von Claude Code auf der Touch Bar, mit Clawd als Maskottchen. Dieses Paket installiert ClaudeTouch nach <b>/Programme</b>.</p>
<p>Beim ersten Start unter Systemeinstellungen &gt; Datenschutz &amp; Sicherheit die Bedienungshilfen-Erlaubnis erteilen.</p>
<hr>
<p>Shows Claude Code status on the Touch Bar, with Clawd as mascot. This package installs ClaudeTouch into <b>/Applications</b>.</p>
<p>On first launch, grant the Accessibility permission under System Settings &gt; Privacy &amp; Security.</p>
</body></html>
HTML
LICENSE_XML=""
LICENSE_SRC=""
for c in ../../LICENSE ../LICENSE; do [ -f "$c" ] && LICENSE_SRC=$c && break; done
if [ -n "$LICENSE_SRC" ]; then cp "$LICENSE_SRC" "$TMP/res/license.txt"; LICENSE_XML='<license file="license.txt" mime-type="text/plain"/>'; fi

cat > "$TMP/distribution.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>ClaudeTouch</title>
  <organization>de.mjy</organization>
  <welcome file="welcome.html" mime-type="text/html"/>
  $LICENSE_XML
  <background file="background.png" mime-type="image/png" alignment="bottomleft" scaling="proportional"/>
  <options customize="never" require-scripts="false" hostArchitectures="arm64,x86_64"/>
  <volume-check><allowed-os-versions><os-version min="13.0"/></allowed-os-versions></volume-check>
  <choices-outline><line choice="default"><line choice="$ID"/></line></choices-outline>
  <choice id="default"/>
  <choice id="$ID" visible="false" title="ClaudeTouch"><pkg-ref id="$ID"/></choice>
  <pkg-ref id="$ID" version="$VERSION" onConclusion="none">component.pkg</pkg-ref>
</installer-gui-script>
XML

rm -f "$PKG"
productbuild --distribution "$TMP/distribution.xml" --resources "$TMP/res" --package-path "$TMP" "$PKG"
echo "PKG: $PKG (unsigniert: Rechtsklick > Öffnen nötig)"
