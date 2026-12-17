# Product

<!-- impeccable:product-schema 1 -->

## Platform

macOS (native: Swift, AppKit, Touch Bar, Menüleiste). Nicht web, ios oder android.

## Users

MJY, Entwickler:in mit Claude Code im Terminal, auf einem MacBook Pro 13" M2 mit Touch Bar. Mehrere Claude-Code-Sessions laufen parallel, der Blick geht dabei oft zu anderen Apps. Aufgabe: auf einen Blick sehen, was jede Session gerade tut, und ohne Tastatur freigeben, ablehnen oder einen Slash-Befehl schicken.
Später möglich: andere Claude-Code-Nutzer mit Touch Bar (Veröffentlichung ist bestätigt als spätere Option, nicht als Ziel jetzt).

## Product Purpose

Zeigt den Zustand laufender Claude-Code-Sessions (Idle, Denkt, Tool läuft, Freigabe nötig, Fertig) als animierte Pixel-Figur Clawd auf der Touch Bar und bietet Tasten zum Steuern. Erfolg: Freigaben gehen nicht mehr unbemerkt verloren, und die Touch Bar ist nützlich statt tot.

## Positioning

Nur für Claude Code im Terminal, mit dem Maskottchen Clawd als Statusanzeige. Die ganze Leiste ist ein selbst gezeichnetes Spielfeld statt einzelner Systemknöpfe. Andere Touch-Bar-Werkzeuge (Pock, MTMR) zeigen allgemeine Widgets, keinen Sessions-Zustand.

## Operating Context

Hook-Skript `claudetouch-hook` schreibt pro Session eine Statusdatei nach `~/Library/Application Support/ClaudeTouch/sessions/`. Die App liest sie, nutzt private macOS-Schnittstellen für die Touch Bar und Bedienungshilfen (Accessibility) für Tastendrücke. Einstellungen in `~/.config/claudetouch/config.json`, Änderungen wirken sofort. Sprache folgt dem System (Deutsch und Englisch).

## Capabilities and Constraints

- Nur Claude Code im Terminal; der Chat der Desktop-App wird ignoriert.
- Hook-Eintrag in `~/.claude/settings.json` nur nach Einwilligung, mit Backup, nur eigene Einträge.
- Private Touch-Bar-Schnittstellen: nicht App-Store-fähig, bei macOS-Updates brüchig.
- Name „ClaudeTouch“: Markenrecht an „Claude“ vor einer Veröffentlichung ungeprüft.
- Offen: Umfang einer späteren Veröffentlichung.

## Brand Commitments

Clawd bleibt orange (Claude-Code-Maskottchen), Zustand zeigt sich über Haltung und Animation. Persönlichkeit: verspielt, aber nützlich. Die Animationen (z. B. Tasten werden aufgefressen, Sessions als Clawd-Familie) dürfen Spaß machen, Tasten und Status bleiben schnell und verlässlich.

## Evidence on Hand

`Plan/ClaudeTouch-Plan.md` (Entscheidungen, mit [FEST]/[VORSCHLAG] markiert), `P0/` (Machbarkeitstests), `settings-snapshot.png` im Support-Ordner. Keine Nutzerzahlen, Tests mit Fremdnutzern oder Rezensionen vorhanden; nichts davon erfinden.

## Product Principles

1. Status zuerst: der Zustand jeder Session ist ohne Nachdenken lesbar.
2. Spaß darf nie die Zuverlässigkeit der Tasten kosten.
3. Alles einstellbar, ohne Neustart.
4. Nur eigene Spuren hinterlassen: fremde Einstellungen nie überschreiben, Änderungen nur nach Einwilligung.

## Accessibility & Inclusion

Bedienungshilfen-Berechtigung nötig für Tasten; fehlt sie, erklärt die App das statt still zu scheitern. Linkshänder-Layout ist vorgesehen (Seite umschaltbar).
