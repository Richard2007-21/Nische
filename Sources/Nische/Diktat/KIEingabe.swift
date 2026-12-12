import AppKit
import SwiftUI

/// Mit der KI sprechen (Richard 07.12.2026): Kürzel (Standard ⌃⌥) halten oder tippen, sprechen, und der erkannte Text
/// geht direkt in den aktuellen Chat einer KI-App, ohne dass man dorthin wechseln muss. Ist kein Chat offen, beginnt
/// ein neuer.
/// T3 Code (Richard 07.12.2026: „reibungslos, im Hintergrund“): Welcher Chat offen ist, steht in der Adresse des
/// Fensters (`t3code://app/#/<Umgebung>/<Chat>`, über die Bedienungshilfen lesbar, ohne die App nach vorn zu holen).
/// Der Text geht mit dem Werkzeug, das T3 Code selbst mitbringt (`~/.t3/bin/t3 thread send`), an den laufenden
/// Server, wie eine getippte Nachricht. Kein Fenster kommt nach vorn, nichts wird eingefügt.
/// Nur wenn das nicht geht (kein Chat offen, Werkzeug fehlt, Senden schlägt fehl) und bei Claude und ChatGPT,
/// die keine solche Schnittstelle haben: Die App kommt kurz nach vorn, der Text wird ins Eingabefeld eingefügt und
/// mit Enter gesendet, danach ist wieder die vorige App vorne. Zeigt die App gerade die leere Eingabe, entsteht so
/// ein neuer Chat.
@MainActor
enum KIEingabe {
    enum Ziel: String, CaseIterable, Identifiable {
        case t3, claude, chatgpt
        var id: String { rawValue }
        var name: String {
            switch self { case .t3: "T3 Code"; case .claude: L("Claude"); case .chatgpt: "ChatGPT" }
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
        if z == .t3 { t3Senden(text) } else { appSenden(text, z) }
    }

    // MARK: T3 Code im Hintergrund

    nonisolated private static let t3Werkzeug = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".t3/bin/t3")

    private static func t3Senden(_ text: String) {
        guard FileManager.default.isExecutableFile(atPath: t3Werkzeug.path),
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: Ziel.t3.bundle).first else {
            appSenden(text, .t3); return
        }
        let pid = app.processIdentifier
        DispatchQueue.global(qos: .userInitiated).async {
            guard let chat = offenerT3Chat(pid) else {
                Probe.logAnywhere("ki-sprechen t3: kein Chat im Fenster, über die App")
                Task { @MainActor in appSenden(text, .t3) }
                return
            }
            let (ok, fehler) = werkzeug(["thread", "send", chat, "-"], eingabe: text)
            Probe.logAnywhere("ki-sprechen t3 chat=\(chat) ok=\(ok) \(fehler)", privat: true)
            Task { @MainActor in
                if ok { Diktat.shared.beiGesendet(Ziel.t3.bundle) }
                else { appSenden(text, .t3) }
            }
        }
    }

    /// Chat, der im vordersten Fenster von T3 Code offen ist (letzte Kennung in der Adresse), sonst nil
    nonisolated static func offenerT3Chat(_ pid: pid_t) -> String? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        func wert(_ e: AXUIElement, _ n: String) -> CFTypeRef? {
            var v: CFTypeRef?
            return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil
        }
        // AXWindows ist leer, wenn T3 Code im Vollbild auf einem eigenen Schreibtisch liegt; das Hauptfenster nicht
        var fenster: [AXUIElement] = []
        for n in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            if let w = wert(app, n), CFGetTypeID(w) == AXUIElementGetTypeID() { fenster.append(w as! AXUIElement) }
        }
        fenster += (wert(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []
        for w in fenster {
            var adresse: URL?
            var besucht = 0
            func suche(_ e: AXUIElement, _ tiefe: Int) {
                guard adresse == nil, tiefe < 14, besucht < 2500 else { return }
                besucht += 1
                if (wert(e, kAXRoleAttribute) as? String) == "AXWebArea", let u = wert(e, "AXURL") {
                    adresse = (u as? URL) ?? URL(string: "\(u)")
                    return
                }
                for k in (wert(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { suche(k, tiefe + 1) }
            }
            suche(w, 0)
            guard let a = adresse, let teil = a.fragment ?? URLComponents(url: a, resolvingAgainstBaseURL: false)?.fragment else { continue }
            // „/<Umgebung>/<Chat>“: die zweite Kennung ist der Chat
            let ids = teil.split(separator: "/").map(String.init).filter { UUID(uuidString: $0) != nil }
            if ids.count >= 2 { return ids[1] }
            return nil
        }
        return nil
    }

    /// Werkzeug von T3 Code ausführen; Eingabe über stdin (Text kann beliebig lang sein und Zeichen enthalten)
    nonisolated private static func werkzeug(_ argumente: [String], eingabe: String) -> (Bool, String) {
        let p = Process()
        p.executableURL = t3Werkzeug
        p.arguments = argumente
        let rein = Pipe(), fehler = Pipe()
        p.standardInput = rein
        p.standardOutput = FileHandle.nullDevice
        p.standardError = fehler
        do { try p.run() } catch { return (false, L("startet nicht: %@", error.localizedDescription)) }
        // Hat sich das Werkzeug schon beendet, liefert das einen Fehler statt einer Ausnahme
        try? rein.fileHandleForWriting.write(contentsOf: Data(eingabe.utf8))
        try? rein.fileHandleForWriting.close()
        // Höchstens 20 s warten, dann gilt es als fehlgeschlagen
        let ende = Date().addingTimeInterval(20)
        while p.isRunning, Date() < ende { usleep(20_000) }
        if p.isRunning { p.terminate(); return (false, L("Zeitüberschreitung")) }
        let text = String(data: fehler.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return (p.terminationStatus == 0, text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200).description)
    }

    // MARK: Senden

    private static func appSenden(_ text: String, _ z: Ziel) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: z.bundle) else {
            hinweis("exclamationmark.triangle.fill", L("%@ ist nicht installiert", z.name)); return
        }
        let vorher = NSWorkspace.shared.frontmostApplication
        let lief = !NSRunningApplication.runningApplications(withBundleIdentifier: z.bundle).isEmpty
        // Öffnen holt die App nach vorn und macht ein Fenster auf, falls keins offen ist
        let c = NSWorkspace.OpenConfiguration(); c.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: c) { app, _ in
            DispatchQueue.main.async {
                guard let app else { hinweis("exclamationmark.triangle.fill", L("%@ startet nicht", z.name)); return }
                Task { @MainActor in
                    // Warten, bis sie vorne ist (frisch gestartet länger)
                    for _ in 0..<60 where NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier {
                        try? await Task.sleep(nanoseconds: 50_000_000)
                    }
                    try? await Task.sleep(nanoseconds: lief ? 350_000_000 : 2_500_000_000)
                    eingabeFokussieren(app.processIdentifier)
                    try? await Task.sleep(nanoseconds: 120_000_000)
                    // Ist die KI-App nicht nach vorn gekommen (oder wurde inzwischen gewechselt), landeten Text und
                    // Enter in einer fremden App: dann nur in die Zwischenablage
                    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else {
                        ZwischenablageWaechter.stumm(1)
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                        Diktat.shared.beiKopiert()
                        return
                    }
                    einfuegenUndSenden(text)
                    Diktat.shared.beiGesendet(z.bundle)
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
        ZwischenablageWaechter.stumm(2)
        pb.clearContents()
        pb.setString(text, forType: .string)
        let marke = pb.changeCount
        let quelle = CGEventSource(stateID: .combinedSessionState)
        func taste(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
            for unten in [true, false] {
                let e = CGEvent(keyboardEventSource: quelle, virtualKey: code, keyDown: unten)
                e?.flags = flags
                e?.setIntegerValueField(.eventSourceUserData, value: Diktat.eigeneTaste)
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
    @AppStorage(Pref.kiSprechenStil) var stil = "ki"
    @AppStorage(Pref.diktatModus) var modus = "beides"
    @ObservedObject var modelle = DiktatModelle.shared

    var body: some View {
        SettingsSection(L("Mit der KI sprechen"),
                        info: L("Wie das Diktat, aber der Text landet direkt im aktuellen Chat der gewählten App, auch wenn sie nicht vorne ist. Ist dort kein Chat offen, beginnt ein neuer. Während du sprichst, leuchten die Striche in der Notch farbig.\n\n") + hinweis) {
            ToggleRow(L("Eingeschaltet"), isOn: $an)
            if an {
                PickerRow(L("Senden an"), selection: $ziel, options: KIEingabe.Ziel.allCases.map { ($0.rawValue, $0.name) }, menu: true)
                SettingsRow(L("Tastenkürzel")) { DiktatKuerzelFeld(schluessel: Pref.kiSprechenTaste, standard: "m:786432") }
                PickerRow(L("Aussehen"), info: L("Zeichen der KI: Links steht das Zeichen der KI, mit der du sprichst, und alles leuchtet in ihrer Farbe (Claude orange). Bei T3 Code ist es die KI des offenen Chats. Bunt: Funkeln und Striche in bunten Farben."),
                          selection: $stil, options: [("ki", L("Zeichen der KI")), ("bunt", L("Bunt"))])
            }
        }
    }

    private var hinweis: String {
        let ausloesen = switch modus {
        case "halten": L("Kürzel halten und sprechen, Loslassen sendet.")
        case "umschalten": L("Kürzel einmal drücken und sprechen, noch einmal drücken sendet.")
        default: L("Kürzel halten und sprechen, Loslassen sendet. Oder kurz tippen, sprechen und noch einmal tippen.")
        }
        let app = ziel == "t3"
            ? L(" Der Text geht in den Chat, der in T3 Code gerade offen ist. T3 Code bleibt dabei im Hintergrund.")
            : L(" %@ kommt dafür kurz nach vorn, danach bist du wieder in deiner App.", KIEingabe.Ziel(rawValue: ziel)?.name ?? L("Die App"))
        let modell = modelle.gewaehlt == nil ? L(" Dafür braucht es ein Sprachmodell unter Diktat.") : ""
        return ausloesen + " Esc verwirft." + app + modell
    }
}
