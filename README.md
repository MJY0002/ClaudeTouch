# ClaudeTouch

**Deutsch** | [English](#english)

ClaudeTouch zeigt auf der Touch Bar deines MacBook Pro, was Claude Code gerade tut: als kleiner orangefarbener Pixel-Funke namens Clawd. Dazu gibt es Tasten, mit denen du Befehle wie `/clear` oder `/compact` ohne Tastatur schickst.

## Warum es das gibt

Wenn mehrere Claude-Code-Sessions im Terminal laufen, schaut man oft in andere Apps. Dann bleibt eine Freigabe-Anfrage unbemerkt liegen, und die Session wartet. Gleichzeitig ist die Touch Bar bei vielen Mac-Nutzern ungenutzt. ClaudeTouch löst beides: Man sieht auf einen Blick, ob eine Session denkt, ein Tool ausführt, fertig ist oder auf eine Freigabe wartet, und die Touch Bar wird wieder nützlich.

## Was es kann

- Zustand jeder Session: Idle, Denkt, Tool läuft, Freigabe nötig, Fertig
- Clawd auf der Leiste, dazu Menüleistenfenster mit Sessionliste und Schnelleinstellungen
- Eigene Shortcut-Tasten für Slash-Befehle
- Optionaler Ton bei einer neuen Freigabe
- Deutsch und Englisch

## Voraussetzungen

- MacBook Pro mit Touch Bar
- Claude Code im Terminal
- macOS 13 oder neuer. Getestet ist nur ein MacBook Pro 13" M2 mit macOS 27.3. Ältere macOS-Versionen und Intel-Macs sind gebaut, aber nicht getestet.
- Die App braucht die Erlaubnis „Bedienungshilfen“, damit die Tasten in die vordere App tippen können.

## Installation

1. Lade das DMG, das PKG oder die ZIP unter „Releases“ herunter.
2. Die App ist nicht von Apple notarisiert, weil sie kostenlos und ohne Developer-ID angeboten wird. Öffne sie beim ersten Mal per Rechtsklick > Öffnen, oder wähle unter Systemeinstellungen > Datenschutz & Sicherheit „Trotzdem öffnen“.
3. Beim ersten Start fragt ClaudeTouch um Erlaubnis, einen Hook in `~/.claude/settings.json` einzutragen. Vorher wird ein Backup angelegt, nur eigene Einträge werden ergänzt, und „Entfernen“ nimmt genau diese wieder heraus.

## Datenschutz

Alles bleibt auf deinem Mac. Der Hook schreibt Statusdateien nach `~/Library/Application Support/ClaudeTouch`. Befehlstexte werden maskiert (Schlüssel, Tokens) und gekürzt. Es gibt keine Netzwerkzugriffe und keine Analyse-Daten. Unter Einstellungen > „Logs exportieren…“ lässt sich ein ZIP für Fehlermeldungen erzeugen. Das Log enthält Projektnamen.

## Aus dem Quellcode bauen

```
cd App
./build.sh            # Dev-Build
./build.sh release    # universal (arm64 + Intel), ZIP
./make-dmg.sh         # DMG
./make-pkg.sh         # PKG
```

Es reichen die Command Line Tools, ein Xcode-Projekt gibt es nicht.

## Hinweis

ClaudeTouch nutzt private macOS-Schnittstellen für die systemweite Touch Bar (wie Pock und MTMR). Nach einem macOS-Update kann es aufhören zu funktionieren. Für den App Store ist es deshalb nicht geeignet. Das Projekt ist unabhängig und nicht mit Anthropic oder Apple verbunden.

## Lizenz und Credits

Die Nutzung ist kostenlos. Der Urheber muss immer sichtbar genannt und verlinkt bleiben, auch wenn die App oder Teile davon in andere Projekte eingebaut werden. Veränderte Versionen sind erlaubt, wenn sie einen anderen Namen tragen, als Abwandlung gekennzeichnet sind und mich verlinken. Der Quellcode ist öffentlich, die Lizenz ist aber keine anerkannte Open-Source-Lizenz. Alle Bedingungen stehen in [LICENSE](LICENSE).

> ClaudeTouch by Maximilian Degen (MJY) - https://github.com/MJY0002/ClaudeTouch

---

## English

ClaudeTouch shows on your MacBook Pro's Touch Bar what Claude Code is doing, as a small orange pixel creature called Clawd. It also adds buttons that send commands like `/clear` or `/compact` without touching the keyboard.

### Why it exists

With several Claude Code sessions in the terminal, you often look at other apps, and a permission request sits unnoticed while the session waits. Many Macs also leave the Touch Bar unused. ClaudeTouch solves both: you see at a glance whether a session is thinking, running a tool, done, or waiting for approval, and the Touch Bar becomes useful again.

### Features

- State of every session: idle, thinking, running a tool, needs approval, done
- Clawd on the bar, plus a menu bar window with the session list and quick settings
- Your own shortcut keys for slash commands
- Optional sound on a new approval request
- German and English

### Requirements

- MacBook Pro with a Touch Bar
- Claude Code in the terminal
- macOS 13 or newer. Only a 13" M2 MacBook Pro on macOS 27.3 has been tested. Older macOS versions and Intel Macs are built but untested.
- The app needs the Accessibility permission so the keys can type into the front app.

### Install

1. Download the DMG, PKG or ZIP from "Releases".
2. The app is not notarized by Apple because it is free and has no Developer ID. Open it the first time with right-click > Open, or choose "Open Anyway" under System Settings > Privacy & Security.
3. On first launch ClaudeTouch asks permission to add a hook to `~/.claude/settings.json`. A backup is made first, only its own entries are added, and "Remove" takes exactly those out again.

### Privacy

Everything stays on your Mac. The hook writes status files to `~/Library/Application Support/ClaudeTouch`. Command text is masked (keys, tokens) and shortened. There is no network access and no analytics. Settings > "Export logs…" creates a ZIP for bug reports. The log contains project names.

### Build from source

```
cd App
./build.sh            # dev build
./build.sh release    # universal (arm64 + Intel), ZIP
./make-dmg.sh         # DMG
./make-pkg.sh         # PKG
```

The Command Line Tools are enough, there is no Xcode project.

### Notice

ClaudeTouch uses private macOS interfaces for the system-wide Touch Bar (like Pock and MTMR). It may stop working after a macOS update and is not suitable for the App Store. The project is independent and not affiliated with Anthropic or Apple.

### License and credits

Use is free. The author must always stay visibly credited and linked, also when the app or parts of it are built into other projects. Modified versions are allowed if they get a different name, are marked as modified, and link back to me. The source code is public, but the license is not an OSI-approved open source license. All terms are in [LICENSE](LICENSE).

> ClaudeTouch by Maximilian Degen (MJY) - https://github.com/MJY0002/ClaudeTouch
