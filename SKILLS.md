# Skills für ClaudeTouch

Diese Skills sollen bei der Arbeit an ClaudeTouch (native Swift-App, AppKit und SwiftUI, Touch Bar) genutzt werden. Produktkontext steht in `PRODUCT.md`, der Plan in `Plan/ClaudeTouch-Plan.md`.

## Arbeitsweise

1. Pro Skill prüft ein Subagent den Code in `App/Sources` und liefert nur Vorschläge. Er ändert keine Dateien.
2. Der Hauptagent bewertet die Vorschläge, setzt sie nach eigenem Ermessen um und baut mit `App/build.sh`.
3. Nach der Umsetzung gibt es pro Änderung eine Begründung (Abschnitt „Umsetzungsprotokoll“ unten).

## Zu nutzende Skills

| Skill | Wofür |
|---|---|
| `swift-concurrency` | Main-Thread-Zugriffe, Timer und `DispatchQueue` in `BarController`, `Keys`, `Sessions` auf Datenrennen prüfen |
| `swiftui-expert-skill` | Panel (`MenuPanel`), Einstellungen (`Settings`) und Onboarding auf Zustandsfluss und Layout prüfen |
| `macos-patterns` | Aktivierungsrichtlinie, schwebende Fenster, Bedienungshilfen, Tastenereignisse |
| `apple-macos-development` | allgemeine macOS-Vorgaben, AppKit-Brücke, Touch Bar |
| `apple-performance` | Animation in `Playfield` (60 Hz), Neuzeichnen und Last |
| `apple-platform-design` | Animationen, Haptik, Symbole, Textbausteine passend zum verspielten Ton |
| `macos-settings-ui` | Aufbau des Einstellungsfensters |

## Später, nur bei Veröffentlichung

`macos-auto-update` (Sparkle), `macos-release` (DMG, Notarisierung), `macos-build` (Xcode-Projekt).

## Nicht nutzen

Web-Skills (`gsap-*`, `frontend-design`, `design-taste-frontend`, `web-design-guidelines`, `modern-web-guidance`, `stitch-loop`, `kunden-website-redesign`), `hyperframes`, `sleek-design-mobile-apps`, Office-Skills und die Online-Anbindungen (Canva, Shopify, Vercel, Klaviyo, Creatify). ClaudeTouch hat keine Web-Oberfläche und läuft rein lokal.

## Umsetzungsprotokoll

(Wird nach der Umsetzung gefüllt: Skill, Vorschlag, umgesetzt oder verworfen, Begründung.)
