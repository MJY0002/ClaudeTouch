# ClaudeTouch

Native macOS-App: Claude-Code-Sessions als Clawd auf der Touch Bar.

**Lizenz:** [ClaudeTouch Source License](LICENSE) (Credit + Rename bei Änderungen) · Unabhängiges Projekt, nicht mit Anthropic verbunden. „Claude“ ist eine Marke von Anthropic, PBC. Keine Garantie. Keine OSI-Open-Source-Lizenz.

## Ordner

| Ordner | Bedeutung |
|---|---|
| **`Developer/`** | Aktive Arbeit. Hier wird entwickelt, gebaut, getestet. |
| **`Release/`** | Reifer Stand für `/Applications/ClaudeTouch.app`. Nur aktualisieren, wenn etwas **release-fertig** ist. |
| `Plan/`, `PRODUCT.md`, `P0/`, … | Gemeinsame Pläne und Nachweise (nicht „Code-Stand“). |

## Releases auf GitHub

| Kanal | Was | Wann |
|---|---|---|
| **Latest** (z. B. `v0.1.0`) | Stabile App `ClaudeTouch` | Nur nach Freigabe aus `Release/` |
| **Pre-release / Untested** (`vX.Y.Z-untested.N`) | **ClaudeTouch Dev** (DMG + PKG) | Auf Wunsch: frischer `Developer/`-Stand zum Ausprobieren |

Untested-Builds sind **ad-hoc signiert, nicht notarisiert**, aktuell **nur Apple Silicon**, eigene Bundle-ID (`de.mjy.claudetouch.dev`) — parallel zur stabilen App. Gatekeeper: Rechtsklick → Öffnen. Bedienungshilfen erlauben.

```bash
# Lokal DMG+PKG erzeugen
cd Developer/App && ./publish-untested.sh

# Bauen und als GitHub Pre-Release hochladen (braucht: gh auth login)
cd Developer/App && ./publish-untested.sh upload
```

## Arbeitsregel

1. **Immer in `Developer/` arbeiten**, außer der Auftrag lautet ausdrücklich „nach Release übernehmen“.
2. **Features erst vorschlagen**, dann nach deiner OK umsetzen (siehe `Developer/FEATURE-VORSCHLAEGE.md`).
3. Wenn ein Stand reif ist: `Developer/App` → `Release/App` übernehmen, Release bauen und nach `/Applications` installieren.

## Bauen

```bash
# Entwicklung (Bundle-ID …claudetouch.dev → „ClaudeTouch Dev“)
cd Developer/App && ./build.sh
cd Developer/App && ./build.sh install

# Release-Kandidat aus Developer testen
cd Developer/App && ./build.sh release

# Was wirklich shippt: aus Release/
cd Release/App && ./build.sh release
# dann ditto nach /Applications/ClaudeTouch.app + codesign de.mjy.claudetouch
```

Build-Ausgabe liegt unter `~/Library/Caches/ClaudeTouch/build/` (außerhalb von iCloud).
