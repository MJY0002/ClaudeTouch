# ClaudeTouch: Was wir gemacht haben und warum

Stand: 16. Dezember 2026. Diese Datei ist für Leute ohne Programmierkenntnisse geschrieben.

## Worum es geht

Claude Code ist ein Programm, das im Terminal läuft und Programmieraufgaben erledigt. Wenn man mehrere davon gleichzeitig laufen lässt, schaut man zwischendurch in andere Programme. Manchmal fragt Claude Code dann nach einer Erlaubnis, zum Beispiel „Darf ich diese Datei ändern?“. Wer gerade woanders hinschaut, bemerkt das nicht, und Claude Code wartet einfach.

Ein MacBook Pro mit Touch Bar hat über der Tastatur einen schmalen Bildschirmstreifen. Bei vielen bleibt er ungenutzt.

ClaudeTouch verbindet beides. Die App zeigt auf diesem Streifen eine kleine orangefarbene Pixelfigur namens Clawd. Sie zeigt auf einen Blick, was Claude Code gerade macht: wartet, denkt, führt etwas aus, ist fertig oder braucht eine Erlaubnis. Zusätzlich gibt es Tasten, mit denen man Befehle wie `/clear` oder `/compact` abschickt, ohne zu tippen.

## Warum du das gemacht hast

Zwei Gründe stehen in deinen Projektunterlagen: Erlaubnisanfragen sollen nicht mehr unbemerkt liegen bleiben, und die Touch Bar soll nützlich statt tot sein. Dazu kam, dass du die App kostenlos für andere anbieten willst, ohne Geld dafür zu verlangen. Wichtig war dir dabei, dass du immer als Urheber genannt und verlinkt wirst.

## Was in dieser Arbeitssitzung passiert ist

**1. Fehler gesucht und behoben.** Das Ziel war „fehlerfrei“. Das lässt sich nicht beweisen, aber ich habe den Code durchgesehen und sieben echte Fehler gefunden und behoben. Beispiele: Emojis wurden beim Tippen zerschnitten, eine kaputte Einstellungsdatei hat alle Einstellungen zurückgesetzt, und die App konnte bei ungültigen Eingaben abstürzen.

**2. Aussehen und Bedienung verbessert.** Das kleine Fenster in der Menüleiste zeigt Sessions jetzt lesbarer: statt langer Dateipfade steht der Dateiname da, und jeder Zustand hat ein eigenes Symbol, nicht nur eine Farbe. Das hilft auch Menschen mit Sehschwäche. Die Einstellungen und das Willkommensfenster wurden vereinheitlicht.

**3. Mehrere Prüfer eingesetzt.** Fünf Hilfsprogramme haben die App unabhängig geprüft: auf Hänger, Bedienbarkeit, Stromverbrauch, Fehler bei macOS-Updates und Gestaltung. Ich habe die Vorschläge bewertet und die sicheren umgesetzt, zum Beispiel einen Ton bei neuen Erlaubnisanfragen, einen sauberen Abschluss der App und einen Schutz gegen Abstürze nach einem macOS-Update. Riskantere Vorschläge, die ich ohne dein MacBook nicht testen konnte, habe ich bewusst weggelassen.

**4. Version für alle vorbereitet.** Es gibt jetzt zwei getrennte Fassungen. Die Entwicklerfassung ist für dich zum Testen. Die öffentliche Fassung läuft auch auf älteren Macs und auf Macs mit Intel-Prozessor, hat keine Testfunktionen und bekommt ein App-Icon, ein DMG mit Hintergrundbild und ein PKG-Installationsprogramm.

**5. Log-Export.** In den Einstellungen gibt es den Knopf „Logs exportieren…“. Er legt eine ZIP-Datei in den Downloads-Ordner, die man mir bei Problemen schicken kann.

**6. Veröffentlicht.** Der Quellcode und die Programme liegen jetzt öffentlich auf GitHub: https://github.com/MJY0002/ClaudeTouch. Dort kann man die Version 0.1.0 als DMG oder PKG herunterladen. Eine Anleitung und ein Abschnitt dazu, warum es die App gibt, stehen im README.

## Regeln für die Nutzung (Lizenz)

Es gilt die **ClaudeTouch Source License** in [`LICENSE`](LICENSE):

- Die App ist kostenlos nutz-, änder-, weitergabe- und verkaufbar.
- **Credit:** „MJY“ und der Link zum Projekt müssen sichtbar bleiben (auch in abgeleiteten Produkten).
- **Rename:** Veränderte Verteilungen brauchen einen **anderen Namen** als ClaudeTouch, den Hinweis „abgeleitet von ClaudeTouch / MJY“ und den Credit-Link.
- Veränderte Kopien unter dem Namen ClaudeTouch oder ohne Credit sind nicht erlaubt.
- **Keine Garantie.** Unabhängig von Anthropic; „Claude“ ist deren Marke.
- Das ist **keine** OSI-anerkannte Open-Source-Lizenz. Bei Unsicherheit juristisch prüfen lassen (keine Rechtsberatung).

## Was noch offen ist

- **Nicht getestet:** Ich konnte nur auf deinem MacBook Pro 13" M2 mit macOS 27.3 testen. Ältere macOS-Versionen und Intel-Macs sind gebaut, aber nicht ausprobiert. Wenn dort etwas schiefgeht, ist das bisher unbekannt.
- **Nicht von Apple bestätigt:** Du hast keinen Apple-Entwicklerzugang (der kostet Geld). Deshalb zeigt macOS beim ersten Start eine Warnung. Man muss mit Rechtsklick auf „Öffnen“ klicken. Das steht in der Anleitung.
- **Kann nach einem macOS-Update kaputtgehen:** ClaudeTouch nutzt Schnittstellen von Apple, die nicht offiziell freigegeben sind. Die App stürzt dann nicht mehr ab, aber die Touch Bar kann ausfallen.
- **Name:** „Claude“ im Namen gehört der Firma Anthropic. Ob das zu Problemen führen kann, ist nicht geprüft. Im Lizenztext steht, dass das Projekt nicht mit Anthropic verbunden ist.
- **Aussehen im Finder:** Das DMG-Fenster mit Hintergrundbild hat noch niemand im Finder angeschaut. Bitte einmal öffnen und prüfen.
- **Stromverbrauch:** Die Figur wird dauernd neu gezeichnet, auch wenn nichts passiert. Das kostet etwas Akku. Eine Verbesserung ist bekannt, aber riskant und noch nicht umgesetzt.

## Wo was liegt

- Öffentliches Projekt: https://github.com/MJY0002/ClaudeTouch
- Arbeitskopie auf deinem Mac: `~/Developer/ClaudeTouch`
- Fertige Pakete: `~/Library/Caches/ClaudeTouch/build/release/`
- Interne Planungsunterlagen (nicht öffentlich): im iCloud-Ordner `Projects/ClaudeTouch` mit `Plan/`, `PRODUCT.md` und `SKILLS.md`
