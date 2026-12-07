import AppKit
import SwiftUI

/// Mit der KI sprechen (Richard 07.12.2026): Kürzel (Standard ⌃⌥) halten oder tippen, sprechen, und der erkannte Text
/// geht direkt in den aktuellen Chat einer KI-App, ohne dass man dorthin wechseln muss. Ist kein Chat offen, beginnt
/// ein neuer.
/// Keine der Apps hat dafür eine sichere Schnittstelle (das npm-Werkzeug `t3` ist älter als die App und schreibt
/// direkt in ihre Datenbank): Die App kommt kurz nach vorn, der Text wird ins Eingabefeld des offenen Chats eingefügt
/// und mit Enter gesendet, danach ist wieder die vorige App vorne. Zeigt die App gerade keinen Chat, sondern die
/// leere Eingabe, entsteht so ein neuer Chat.
@MainActor
enum KIEingabe {
    enum Ziel: String, CaseIterable, Identifiable {
        case t3, claude, chatgpt
        var id: String { rawValue }
        var name: String {
            switch self { case .t3: "T3 Code"; case .claude: "Claude"; case .chatgpt: "ChatGPT" }
        }
        var bundle: String {
            switch self { case .t3: "com.t3tools.t3code"; case .claude: "com.anthropic.claudefordesktop"; case .chatgpt: "com.openai.chat" }
        }
    }

    static var ziel: Ziel { Ziel(rawValue: Pref.string(Pref.kiSprechenZiel)) ?? .t3 }

    private static func hinweis(_ symbol: String, _ text: String) { Diktat.shared.beiHinweis(symbol, text) }

    static func senden(_ text: String) {
        let z = ziel
        Probe.logAnywhere("ki-sprechen ziel=\(z.rawValue) zeichen=\(text.count)")
        appSenden(text, z)
    }

    // MARK: Senden

    private static func appSenden(_ text: String, _ z: Ziel) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: z.bundle) else {
            hinweis("exclamationmark.triangle.fill", "\(z.name) ist nicht installiert"); return
        }
        let vorher = NSWorkspace.shared.frontmostApplication
        let lief = !NSRunningApplication.runningApplications(withBundleIdentifier: z.bundle).isEmpty
        // Öffnen holt die App nach vorn und macht ein Fenster auf, falls keins offen ist
        let c = NSWorkspace.OpenConfiguration(); c.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: c) { app, _ in
            DispatchQueue.main.async {
                guard let app else { hinweis("exclamationmark.triangle.fill", "\(z.name) startet nicht"); return }
                Task { @MainActor in
                    // Warten, bis sie vorne ist (frisch gestartet länger)
                    for _ in 0..<60 where NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier {
                        try? await Task.sleep(nanoseconds: 50_000_000)
                    }
                    try? await Task.sleep(nanoseconds: lief ? 350_000_000 : 2_500_000_000)
                    eingabeFokussieren(app.processIdentifier)
                    try? await Task.sleep(nanoseconds: 120_000_000)
                    einfuegenUndSenden(text)
                    hinweis("paperplane.fill", "An \(z.name) gesendet")
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    if let vorher, vorher.processIdentifier != app.processIdentifier { vorher.activate() }
                }
            }
        }
    }

    /// Eingabefeld des Chats fokussieren (Bedienungshilfen): Ist schon ein Textfeld fokussiert, bleibt es. Sonst das
    /// unterste Textfeld im Fenster, das ist das Eingabefeld des Chats. Electron-Apps (Claude) zeigen ihren Inhalt
    /// den Bedienungshilfen erst nach „AXManualAccessibility“.
    private static func eingabeFokussieren(_ pid: pid_t) {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        func wert(_ e: AXUIElement, _ n: String) -> CFTypeRef? {
            var v: CFTypeRef?
            return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil
        }
        let textRollen: Set<String> = ["AXTextArea", "AXTextField"]
        if let f = wert(app, kAXFocusedUIElementAttribute), CFGetTypeID(f) == AXUIElementGetTypeID(),
           let r = wert(f as! AXUIElement, kAXRoleAttribute) as? String, textRollen.contains(r) { return }
        guard let w = wert(app, kAXFocusedWindowAttribute), CFGetTypeID(w) == AXUIElementGetTypeID() else { return }
        var bestes: (AXUIElement, CGFloat)?
        var besucht = 0
        func suche(_ e: AXUIElement, _ tiefe: Int) {
            guard tiefe < 40, besucht < 4000 else { return }
            besucht += 1
            if let r = wert(e, kAXRoleAttribute) as? String, textRollen.contains(r) {
                var p = CGPoint.zero
                if let v = wert(e, kAXPositionAttribute), CFGetTypeID(v) == AXValueGetTypeID() { AXValueGetValue(v as! AXValue, .cgPoint, &p) }
                if bestes == nil || p.y > bestes!.1 { bestes = (e, p.y) }
            }
            for k in (wert(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { suche(k, tiefe + 1) }
        }
        suche(w as! AXUIElement, 0)
        if let b = bestes { AXUIElementSetAttributeValue(b.0, kAXFocusedAttribute as CFString, kCFBooleanTrue) }
    }

    /// Über die Zwischenablage einfügen (⌘V), Enter senden, den alten Inhalt der Zwischenablage danach zurücklegen
    private static func einfuegenUndSenden(_ text: String) {
        let pb = NSPasteboard.general
        let vorher: [[NSPasteboard.PasteboardType: Data]] = (pb.pasteboardItems ?? []).map { item in
            var d: [NSPasteboard.PasteboardType: Data] = [:]
            for t in item.types { if let v = item.data(forType: t) { d[t] = v } }
            return d
        }
        pb.clearContents()
        pb.setString(text, forType: .string)
        let marke = pb.changeCount
        let quelle = CGEventSource(stateID: .combinedSessionState)
        func taste(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
            for unten in [true, false] {
                let e = CGEvent(keyboardEventSource: quelle, virtualKey: code, keyDown: unten)
                e?.flags = flags
                e?.post(tap: .cghidEventTap)
            }
        }
        taste(9, .maskCommand)                       // ⌘V
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { taste(36) }   // Enter
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            guard pb.changeCount == marke else { return }
            pb.clearContents()
            let items: [NSPasteboardItem] = vorher.map { d in
                let i = NSPasteboardItem()
                for (t, v) in d { i.setData(v, forType: t) }
                return i
            }
            if !items.isEmpty { pb.writeObjects(items) }
        }
    }
}

// MARK: - Einstellungen (unter KI-Status)

struct KISprechenAbschnitt: View {
    @AppStorage(Pref.kiSprechenAn) var an = true
    @AppStorage(Pref.kiSprechenZiel) var ziel = "t3"
    @AppStorage(Pref.diktatModus) var modus = "beides"
    @ObservedObject var modelle = DiktatModelle.shared

    var body: some View {
        SettingsSection("Mit der KI sprechen",
                        info: "Wie das Diktat, aber der Text landet direkt im aktuellen Chat der gewählten App, auch wenn sie nicht vorne ist. Ist dort kein Chat offen, beginnt ein neuer. Während du sprichst, leuchtet der Rand der Notch farbig.",
                        note: an ? hinweis : nil) {
            ToggleRow("Eingeschaltet", isOn: $an)
            if an {
                PickerRow("Senden an", selection: $ziel, options: KIEingabe.Ziel.allCases.map { ($0.rawValue, $0.name) }, menu: true)
                SettingsRow("Tastenkürzel") { DiktatKuerzelFeld(schluessel: Pref.kiSprechenTaste, standard: "m:786432") }
            }
        }
    }

    private var hinweis: String {
        let ausloesen = switch modus {
        case "halten": "Kürzel halten und sprechen, Loslassen sendet."
        case "umschalten": "Kürzel einmal drücken und sprechen, noch einmal drücken sendet."
        default: "Kürzel halten und sprechen, Loslassen sendet. Oder kurz tippen, sprechen und noch einmal tippen."
        }
        let app = " \(KIEingabe.Ziel(rawValue: ziel)?.name ?? "Die App") kommt dafür kurz nach vorn, danach bist du wieder in deiner App."
        let modell = modelle.gewaehlt == nil ? " Dafür braucht es ein Sprachmodell unter Diktat." : ""
        return ausloesen + " Esc verwirft." + app + modell
    }
}
