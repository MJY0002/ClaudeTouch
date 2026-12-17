# GitHub Hero Prototypes — Messungen (2026-12-17)

Quelle: `Videos/export/ClaudeTouch-Launch-18s.mp4` (1080×1920) + `P0/fotos/*.png` (2008×60).

## Optionen

| ID | Asset | Größe | Format | Clawd bei ~900 px README-Breite | Dark/Light | Animation |
|---|---|---|---|---|---|---|
| A1 | `A-loop-clawd-3s-900.gif` | **2,0 MB** | GIF 900×467 · 3,2 s · 12 fps | Sehr gut (Nahaufnahme) | Dark OK; auf GH-Light als dunkler Block | Mehrwert, aber zu schwer |
| A2 | `A-loop-clawd-2s-720.gif` | **545 KB** | GIF 720×373 · 2,0 s · 8 fps | Sehr gut | Dark OK | Idle/Done lesbar |
| A3 | `A-loop-bar-2p5s-800.gif` | **552 KB** | GIF 800×193 · 2,5 s · 10 fps | Gut (Denkpunkte + Silhouette) | Dark OK | Zeigt „lebt / denkt“ ohne Trailer-Text |
| B1 | `_bar-band-think-og.png` | **88 KB** | PNG 1280×640 | Gut | Dark OK | — |
| B2 | `B-og-macbook-1280x640.png` | **297 KB** | PNG 1280×640 | **Schwach** (Totale) | Dark OK | — |
| B3 | `B-still-real-touchbar-og.png` | **14 KB** | PNG 1280×640 (echte Leiste) | Mittel (60 px hoch, stark gepaddet) | Dark OK | — |

## Beobachtungen

1. **Roh-Leiste 2008×60** allein ist kein Hero: zu dünn, Clawd winzig, wirkt wie Debug-Screenshot.
2. **MacBook-Totale** liefert Kontext, aber Clawd fällt unter README-Breite durch — Produkt nicht klar.
3. **Nahaufnahme / Bar-Band** macht Clawd und Zustand lesbar; Trailer-Captions („Zustände.“ / „Freigabe nötig“) stören und wurden für den Ship-Schnitt herausgehalten.
4. **Animation** lohnt sich, wenn sie Zustand zeigt (Denkpunkte / Idle-Breath), nicht nur Deko. Ab ~2 MB stört GitHub-CDN/Ladezeit.
5. Dark-Assets funktionieren auf GitHub Light und Dark (schwarzer Rahmen).

## Empfehlung

**C — Hybrid:** README = A3 (`Videos/github-hero.gif`, Ziel ~550 KB, Loop **2,5 s**); Social Preview = B1 (`docs/github-og.png`).
