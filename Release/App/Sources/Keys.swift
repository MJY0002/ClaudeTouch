// Tastatur nachahmen: Shortcuts in die vordere App tippen (Claude-App, Terminal, iTerm …)
// und das Siri-Tastenkürzel drücken. Braucht die Erlaubnis „Bedienungshilfen“.

import AppKit
import ApplicationServices

enum Keys {
    /// Erlaubnis vorhanden? Mit prompt zeigt macOS beim ersten Mal den Dialog zum Erlauben.
    static func trusted(prompt: Bool = false) -> Bool {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(opts)
    }

    static func openAccessibilitySettings() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(u)
        }
    }

    private static let src = CGEventSource(stateID: .hidSystemState)

    /// Verhindert überlappende Absenden (zweites Tippen verwirft das erste Return)
    private static var submitGen = 0

    /// Text in die vordere App tippen, danach Return
    static func type(_ text: String, enter: Bool = true) {
        guard trusted() else {
            log("Tippen abgebrochen: Bedienungshilfen fehlen")
            return
        }
        let units = Array(text.utf16)
        var i = 0
        while i < units.count {
            var end = min(i + 16, units.count)
            if end < units.count, UTF16.isLeadSurrogate(units[end - 1]) { end -= 1 }   // Emoji nicht zerschneiden
            let chunk = Array(units[i..<end])
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: down)
                e?.flags = []   // keine physisch gehaltenen Umschalttasten übernehmen
                e?.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                e?.post(tap: .cghidEventTap)
            }
            i = end
        }
        // Kurz warten, damit z. B. das Slash-Menü der Claude-App den Befehl erkannt hat
        if enter { DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { key(36) } }
    }

    /// Befehl tippen und wirklich absenden. In der Claude-App schluckt das Slash-Menü
    /// das erste Return (es übernimmt nur den Vorschlag). Darum wird danach ins
    /// Eingabefeld geschaut: Steht der Befehl noch drin, kommt noch ein Return.
    static func submit(_ text: String, app: String?, done: ((Int) -> Void)? = nil) {
        guard trusted(prompt: true) else {
            log("Absenden abgebrochen: Bedienungshilfen fehlen")
            done?(0)
            return
        }
        submitGen += 1
        let gen = submitGen
        let targetApp = app
        let checks = app == claudeApp
        if checks { AX.enableElectron(claudeApp) }
        let before = checks ? AX.focusedField(app) : nil     // so sieht das Feld leer aus
        type(text, enter: false)
        let q = DispatchQueue.main
        q.asyncAfter(deadline: .now() + 0.22) {
            guard gen == submitGen else { done?(0); return }
            // Return nur, wenn die Ziel-App noch vorne ist (sonst landet Return woanders)
            if let want = targetApp {
                let now = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
                if now != want {
                    log("Absenden abgebrochen: App gewechselt (\(now ?? "?") statt \(want))")
                    done?(0)
                    return
                }
            }
            key(36)
            guard checks else { done?(1); return }
            // n = Returns bisher, tries = Blicke ins Feld. Abgeschickt ist erst, wenn das Feld leer ist:
            // Nach dem ersten Return steht der Befehl oft noch als Kästchen (Chip) drin, das zählt nicht als Text.
            func check(_ n: Int, _ tries: Int) {
                q.asyncAfter(deadline: .now() + 0.3) {
                    guard gen == submitGen else { done?(0); return }
                    if let want = targetApp,
                       NSWorkspace.shared.frontmostApplication?.bundleIdentifier != want {
                        log("Absenden abgebrochen: App gewechselt während Feldprüfung")
                        done?(n)
                        return
                    }
                    guard let f = AX.focusedField(app) else {
                        log("Absenden: kein Eingabefeld lesbar (Blick \(tries))")
                        if tries < 3 { check(n, tries + 1) } else { done?(n) }
                        return
                    }
                    let rest = f.text.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) && $0 != "\u{200B}" && $0 != "\u{FEFF}" }.count
                    // Noch nicht weg, wenn Text drinsteht oder das Feld anders aussieht als vor dem Tippen (Chip)
                    let changed = before.map { $0.text != f.text || $0.kids != f.kids } ?? false
                    log("Absenden: Feld \(f.role) editierbar=\(f.editable) Länge=\(f.text.count) Rest=\(rest) Kinder=\(f.kids)/\(before?.kids ?? -1) anders=\(changed) nach \(n)× Return")
                    if f.editable && (rest > 0 || changed) && n < 3 { key(36); check(n + 1, tries + 1) } else { done?(n) }
                }
            }
            check(1, 1)
        }
    }

    static let claudeApp = "com.anthropic.claudefordesktop"

    /// Beim Beenden: gehaltene Modifikatoren loslassen (sonst bleibt Cmd systemweit „gedrückt“)
    static func releaseModifiers() {
        modifier(0x37, .maskCommand, down: false)       // linke Cmd
        modifier(0x36, .maskCommand, down: false)       // rechte Cmd
        modifier(63, .maskSecondaryFn, down: false)     // Globe/Fn
        let up = CGEvent(keyboardEventSource: src, virtualKey: 49, keyDown: false)
        up?.flags = []
        up?.post(tap: .cghidEventTap)                   // Space, falls holdCmdSpace mittendrin
    }

    static func key(_ code: CGKeyCode, flags: CGEventFlags = []) {
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)
            e?.flags = flags
            e?.post(tap: .cghidEventTap)
        }
    }

    private static func modifier(_ code: CGKeyCode, _ flag: CGEventFlags, down: Bool) {
        let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)
        e?.type = .flagsChanged
        e?.flags = down ? flag : []
        e?.post(tap: .cghidEventTap)
    }

    /// Siri-Tastenkürzel wie in Systemeinstellungen › Apple Intelligence & Siri › Tastaturkurzbefehl
    static func siriShortcut(_ kind: String) {
        guard trusted(prompt: true) else {
            log("Siri-Kürzel abgebrochen: Bedienungshilfen fehlen")
            return
        }
        switch kind {
        case "holdCmdSpace":
            modifier(0x37, .maskCommand, down: true)
            let sp = CGEvent(keyboardEventSource: src, virtualKey: 49, keyDown: true); sp?.flags = .maskCommand; sp?.post(tap: .cghidEventTap)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                let up = CGEvent(keyboardEventSource: src, virtualKey: 49, keyDown: false); up?.flags = .maskCommand; up?.post(tap: .cghidEventTap)
                modifier(0x37, .maskCommand, down: false)
            }
        case "globeTwice":
            tapTwice(63, .maskSecondaryFn)
        case "rightCmdTwice":
            tapTwice(0x36, .maskCommand)
        default:   // "cmdTwice": linke Command-Taste zweimal
            tapTwice(0x37, .maskCommand)
        }
    }

    /// Zweimal tippen mit Haltezeiten wie ein Finger (je 60 ms gedrückt, 110 ms Pause)
    private static func tapTwice(_ code: CGKeyCode, _ flag: CGEventFlags) {
        let q = DispatchQueue.main
        modifier(code, flag, down: true)
        q.asyncAfter(deadline: .now() + 0.06) { modifier(code, flag, down: false) }
        q.asyncAfter(deadline: .now() + 0.17) { modifier(code, flag, down: true) }
        q.asyncAfter(deadline: .now() + 0.23) { modifier(code, flag, down: false) }
    }
}

/// Bedienelemente anderer Apps lesen und drücken (über Bedienungshilfen)
enum AX {
    static func app(_ bundle: String) -> AXUIElement? {
        guard let p = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?.processIdentifier else { return nil }
        let a = AXUIElementCreateApplication(p)
        AXUIElementSetMessagingTimeout(a, 0.3)
        return a
    }
    static func systemWide() -> AXUIElement {
        let s = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(s, 0.3)
        return s
    }
    static func attr(_ e: AXUIElement, _ name: String) -> AnyObject? {
        var v: AnyObject?; AXUIElementCopyAttributeValue(e, name as CFString, &v); return v
    }
    /// Electron-Apps (Claude) geben ihren Baum erst nach dieser Bitte heraus — nur direkt vor dem Absenden setzen
    static func enableElectron(_ bundle: String) {
        guard let a = app(bundle) else { return }
        AXUIElementSetAttributeValue(a, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }
    /// Fokussiertes Element einer App (sonst systemweit): Art, Text, editierbar?
    static func focusedField(_ bundle: String?) -> (role: String, text: String, editable: Bool, kids: Int)? {
        var el: AXUIElement?
        if let b = bundle, let a = app(b), let f = attr(a, kAXFocusedUIElementAttribute) { el = (f as! AXUIElement) }
        if el == nil, let f = attr(systemWide(), kAXFocusedUIElementAttribute) { el = (f as! AXUIElement) }
        guard let e = el else { return nil }
        let role = attr(e, kAXRoleAttribute) as? String ?? "?"
        let editable = role == "AXTextArea" || role == "AXTextField" || role == "AXComboBox" || attr(e, "AXEditableAncestor") != nil
        return (role, attr(e, kAXValueAttribute) as? String ?? "", editable, children(e).count)
    }
    /// Text des Feldes, das gerade den Fokus hat (nil, wenn keins lesbar ist)
    static func focusedText() -> String? {
        let sys = systemWide()
        guard let f = attr(sys, kAXFocusedUIElementAttribute) else { return nil }
        let e = f as! AXUIElement
        if let v = attr(e, kAXValueAttribute) as? String { return v }
        return nil
    }
    static func children(_ e: AXUIElement) -> [AXUIElement] { (attr(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] }
    static func describe(_ e: AXUIElement) -> String {
        let parts = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXIdentifierAttribute, kAXHelpAttribute]
            .compactMap { k -> String? in (attr(e, k) as? String).flatMap { $0.isEmpty ? nil : "\(k.replacingOccurrences(of: "AX", with: ""))=\($0)" } }
        return parts.joined(separator: " ")
    }
    /// Baum als Textzeilen (für die Fehlersuche)
    static func dump(_ e: AXUIElement, depth: Int = 0, maxDepth: Int = 14, into out: inout [String]) {
        out.append(String(repeating: "  ", count: depth) + describe(e))
        guard depth < maxDepth, out.count < 600 else { return }
        for c in children(e) { dump(c, depth: depth + 1, maxDepth: maxDepth, into: &out) }
    }
    /// Erstes Element, auf das test zutrifft
    static func find(_ e: AXUIElement, depth: Int = 0, _ test: (AXUIElement) -> Bool) -> AXUIElement? {
        if test(e) { return e }
        guard depth < 16 else { return nil }
        for c in children(e) { if let f = find(c, depth: depth + 1, test) { return f } }
        return nil
    }
}
