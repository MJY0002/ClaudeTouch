#!/bin/sh
# Baut ClaudeTouch Dev, erzeugt DMG+PKG, optional GitHub Pre-Release „Untested“.
#
#   ./publish-untested.sh           # nur lokal bauen (DMG+PKG + SHA256)
#   ./publish-untested.sh upload    # bauen + gh release create --prerelease
#
# Voraussetzungen Upload: gh auth login, Netz, Repo MJY0002/ClaudeTouch
set -e
cd "$(dirname "$0")"
VERSION=$(sed -n 's/^VERSION=//p' build.sh | head -1)
OUT="$HOME/Library/Caches/ClaudeTouch/build"
DMG="$OUT/ClaudeTouch-Dev-$VERSION-untested.dmg"
PKG="$OUT/ClaudeTouch-Dev-$VERSION-untested.pkg"
# Nächstes freies Tag: v0.1.0-untested.1, .2, …
REPO="${GITHUB_REPO:-MJY0002/ClaudeTouch}"
STAMP=$(date -u +%Y-%m-%d)

echo "==> Dev-Build $VERSION"
./build.sh

echo "==> DMG"
./make-dev-dmg.sh

echo "==> PKG"
./make-dev-pkg.sh

echo "==> Checksums"
(
  cd "$OUT"
  shasum -a 256 "ClaudeTouch-Dev-$VERSION-untested.dmg" "ClaudeTouch-Dev-$VERSION-untested.pkg" \
    | tee "ClaudeTouch-Dev-$VERSION-untested.sha256"
)

echo "Lokal fertig:"
echo "  $DMG"
echo "  $PKG"
echo "  $OUT/ClaudeTouch-Dev-$VERSION-untested.sha256"

[ "$1" = "upload" ] || exit 0

command -v gh >/dev/null || { echo "gh fehlt." >&2; exit 1; }

N=1
while gh release view "v${VERSION}-untested.${N}" -R "$REPO" >/dev/null 2>&1; do
  N=$((N + 1))
done
TAG="v${VERSION}-untested.${N}"
TITLE="ClaudeTouch Dev $VERSION — Untested #$N"

NOTES=$(cat <<EOF
## Untested Dev build ($STAMP)

**Nicht stabil.** Frischer Stand aus \`Developer/\` — zum Ausprobieren neuer Features, nicht für den Alltag.

| | |
|---|---|
| App | **ClaudeTouch Dev** |
| Bundle-ID | \`de.mjy.claudetouch.dev\` |
| Architektur | Apple Silicon (arm64) only |
| Signatur | ad-hoc, **nicht notarisiert** |
| Lizenz | ClaudeTouch Source License — Credit + Rename (LICENSE / PKG-Pane) |

### Installation
1. DMG öffnen → App nach Programme ziehen **oder** PKG doppelklicken.
2. Gatekeeper: **Rechtsklick → Öffnen** (kein Apple-Developer-ID).
3. Systemeinstellungen → Datenschutz & Sicherheit → **Bedienungshilfen** für ClaudeTouch Dev.

Die stabile App (\`de.mjy.claudetouch\`, Release \`v0.1.0\`) bleibt unberührt.

### Checksums (SHA-256)
\`\`\`
$(cat "$OUT/ClaudeTouch-Dev-$VERSION-untested.sha256")
\`\`\`

### Was du rechtlich wissen solltest (keine Rechtsberatung)
- Credit/Rename-Lizenz: Nutzung ok; Credit „MJY“ + Projektlink behalten; veränderte Builds umbenennen; **keine Garantie**; keine OSI-Open-Source-Lizenz.
- „Claude“ ist eine Marke von Anthropic; dieses Projekt ist unabhängig und nicht endorsed.
- Ohne Notarisierung warnt macOS — das ist erwartet, kein „gehacktes“ Paket von uns behauptet.

### Playbook
\`\`\`bash
cd Developer/App && ./publish-untested.sh upload
\`\`\`
EOF
)

echo "==> GitHub Pre-Release $TAG → $REPO"
gh release create "$TAG" \
  -R "$REPO" \
  --prerelease \
  --title "$TITLE" \
  --notes "$NOTES" \
  "$DMG" "$PKG" "$OUT/ClaudeTouch-Dev-$VERSION-untested.sha256"

echo "Online: https://github.com/$REPO/releases/tag/$TAG"
