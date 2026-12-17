# ClaudeTouch

<p align="center">
  <img src="Videos/github-hero.gif" alt="Clawd auf der Touch Bar — dieselben Zustände wie im Launch-Video (Idle → Denkt → Tool → Freigabe → Fertig)" width="520" />
</p>

Native macOS-App für MacBook Pro **mit Touch Bar**: laufende [Claude Code](https://docs.anthropic.com/en/docs/claude-code)-Sessions werden als Pixel-Figur **Clawd** auf der Leiste sichtbar — Idle, Denkt, Tool, Freigabe nötig, Fertig. Freigeben, ablehnen und Slash-Befehle ohne zurück in den Terminal-Tab zu springen.

**Download:** [Latest (stabil)](https://github.com/MJY0002/ClaudeTouch/releases/latest) · [Untested / Dev](https://github.com/MJY0002/ClaudeTouch/releases/tag/v0.1.0-untested.1)  
Voraussetzung: MacBook Pro mit Touch Bar · Apple Silicon für Untested · Bedienungshilfen erlauben · Gatekeeper: Rechtsklick → Öffnen.

**Lizenz:** [ClaudeTouch Source License](LICENSE) (Credit + Rename bei Änderungen) · Unabhängiges Projekt von **MJY**, nicht mit Anthropic verbunden. „Claude“ ist eine Marke von Anthropic, PBC. Keine Garantie. Keine OSI-Open-Source-Lizenz.

---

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

Untested-Builds sind **ad-hoc signiert, nicht notarisiert**, aktuell **nur Apple Silicon**, eigene Bundle-ID (`de.mjy.claudetouch.dev`) — parallel zur stabilen App.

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

---

ClaudeTouch Source License · **MJY** · [github.com/MJY0002/ClaudeTouch](https://github.com/MJY0002/ClaudeTouch)
