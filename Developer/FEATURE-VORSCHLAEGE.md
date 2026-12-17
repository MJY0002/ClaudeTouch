# Feature-Status

Stand Integration (Agent 5): Dev-Build kompiliert; Features A–O im Code verdrahtet (Config-Defaults, Hook, Playfield/Clawd/Sessions). Manuell auf Touch Bar noch gegenprüfen.

## Freigegeben und in Developer umgesetzt

| # | Feature | Status |
|---|---|---|
| **A** | Freigabe-Schilder ✓/✗ auf der Leiste | umgesetzt – halten für Erlauben, tippen für Ablehnen; Hook wartet bis 90 s |
| **D** | Sessions auf der Leiste wählen | umgesetzt – bei >1 Session Clawd tippen → Chips |
| **E** | Subagent-Funken am Clawd | umgesetzt – gelbe Pixel + „N Agenten“ in der Infozeile |
| **I** | Modus-Schalter | umgesetzt – Tippen auf ⇄ öffnet Mode-Chips (Default/Plan/Edits/Auto); N× Shift+Tab ab Ist-Mode (`permission_mode` Statusline/Hook); Optimistic kurz, dann Sync |
| **G** | Kontext-% + Ein-Tipp-/compact | umgesetzt – Balken/Zahl neben Clawd; ≥75 % orange; Tippen → `/compact`; Daten aus Statusline oder Transkript-Schätzung |
| **K** | Plan-Exit-Chips | umgesetzt – bei `ExitPlanMode` Schilder „Starten“/„Überarbeiten“; Hook sendet `updatedInput` |
| **L** | „Braucht dich“-Priorität | umgesetzt – approval/Plan/Frage = primary; harte Chips; absichtlicher Pin hält 8 s |
| **M** | Immer-erlauben-Chip | umgesetzt – dritter Chip „Immer“ (halten); Hook: allow + `updatedPermissions`/addRules |
| **N** | Modell-Chip-Leiste | umgesetzt – Tippen auf `/model` → Chips Haiku/Sonnet/Opus (Labels, nie rohe IDs); Wischen zyklisiert; **Rollenwechsel-FX** (~1,85 s): Clawd Haiku=Antenne+Hüpfer, Sonnet=Brille, Opus=Krone; Burst um Clawd + Chips/`/model`; CLI „Switch model?“ per Auto-Return (Yes) |
| **O** | Fehler-Wolke | mitgebaut – `Session.error` → `Clawd.hasError` / Wolke über Clawd |

## Abgelehnt

| # | Warum |
|---|---|
| **B** Stopp-Knopf | Esc-Taste am MacBook reicht |
| **C** Streicheln | kein klarer Nutzen |

## Noch offen (nur Vorschlag)

F Füttern per Ziehen · H Fertig-Party · J Mini-Spiel
