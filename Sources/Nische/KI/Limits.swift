import AppKit

/// Auslastung der Limits des KI-Abos: Sitzung (5 Stunden) und Woche (7 Tage), dazu das Modell des Chats.
struct KILimits: Equatable {
    /// 0…1; nil = unbekannt
    var sitzung: Double?
    var woche: Double?
    /// Wann das Limit zurückgesetzt wird
    var sitzungNeu: Date?
    var wocheNeu: Date?
    var modell: String?
}

/// Liest die Limits aus den Protokollen von T3 Code (`~/.t3/userdata/logs/provider/events.<Chat>.log`): Claude meldet
/// dort bei jeder Antwort ein `rate_limit_event` mit beiden Fenstern. Nur lesend, nichts geht ins Netz.
/// Andere Anbieter (Codex, Gemini …) und Claude Code außerhalb von T3 liefern hier bisher nichts.
enum LimitLeser {
    static let ordner = T3Daten.ordner.appendingPathComponent("logs/provider")
    private static let lock = NSLock()
    private static var cache: [String: (groesse: UInt64, wert: KILimits)] = [:]
    /// So viel vom Ende eines Protokolls wird durchsucht
    private static let ende: UInt64 = 800_000

    /// `thread`: T3-Chat, um den es geht. Hat sein Protokoll keine Limits, zählt das jüngste andere.
    /// `ohneChat`: Es gibt gerade keinen Chat (z. B. Vorschau aus den Einstellungen). Nur dann darf auch das Modell
    /// vom jüngsten Protokoll kommen; neben einem Chat außerhalb von T3 (Codex, Chat-App …) stünde sonst das falsche.
    static func lesen(thread: String?, ohneChat: Bool = false) -> KILimits? {
        lock.lock(); defer { lock.unlock() }
        let fm = FileManager.default
        var dateien: [URL] = []
        if let thread, thread.range(of: #"^[A-Za-z0-9-]+$"#, options: .regularExpression) != nil {
            let u = ordner.appendingPathComponent("events.\(thread).log")
            if fm.fileExists(atPath: u.path) { dateien.append(u) }
        }
        // Steht das eigene Protokoll vorn? Nur von ihm wird alles übernommen, auch das Modell
        let eigen = !dateien.isEmpty || ohneChat
        let alle = ((try? fm.contentsOfDirectory(at: ordner, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("events.") && $0.pathExtension == "log" }
            .map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast) }
            .sorted { $0.1 > $1.1 }
        for (u, _) in alle.prefix(4) where !dateien.contains(u) { dateien.append(u) }

        var ergebnis: KILimits?
        for (i, u) in dateien.enumerated() {
            guard let w = auswerten(u) else { continue }
            if i == 0, eigen { ergebnis = w } else if ergebnis == nil { ergebnis = KILimits() }
            // Modell nur vom Chat selbst, Limits notfalls vom jüngsten anderen Protokoll (gleiches Abo)
            if ergebnis?.sitzung == nil, ergebnis?.woche == nil, w.sitzung != nil || w.woche != nil {
                ergebnis?.sitzung = w.sitzung; ergebnis?.woche = w.woche
                ergebnis?.sitzungNeu = w.sitzungNeu; ergebnis?.wocheNeu = w.wocheNeu
            }
            if ergebnis?.sitzung != nil || ergebnis?.woche != nil { break }
        }
        guard var e = ergebnis else { return nil }
        // Fenster abgelaufen: Das Limit ist zurückgesetzt
        let jetzt = Date()
        if let n = e.sitzungNeu, n < jetzt { e.sitzung = 0; e.sitzungNeu = nil }
        if let n = e.wocheNeu, n < jetzt { e.woche = 0; e.wocheNeu = nil }
        return e
    }

    private static func auswerten(_ u: URL) -> KILimits? {
        guard let groesse = (try? FileManager.default.attributesOfItem(atPath: u.path))?[.size] as? UInt64 else { return nil }
        if let c = cache[u.path], c.groesse == groesse { return c.wert }
        guard let h = try? FileHandle(forReadingFrom: u) else { return nil }
        defer { try? h.close() }
        try? h.seek(toOffset: groesse > ende ? groesse - ende : 0)
        guard let d = try? h.readToEnd() else { return nil }
        let text = String(decoding: d, as: UTF8.self)
        var w = KILimits()
        // Echte Meldungen stehen unmaskiert im Protokoll. Zitate davon (z. B. in Werkzeug-Ausgaben) tragen \" und passen nicht.
        if let r = text.range(of: #""payload":{"type":"rate_limit_event","rate_limit_info":{"#, options: .backwards) {
            let zeile = String(text[r.lowerBound...].prefix(2500))
            func fenster(_ name: String) -> (Double, Date)? {
                guard let m = zeile.range(of: "\"\(name)\":\\{\"utilization\":([0-9.]+),\"resetsAt\":([0-9]+)", options: .regularExpression) else { return nil }
                let zahlen = zeile[m].components(separatedBy: CharacterSet(charactersIn: "0123456789.").inverted).filter { !$0.isEmpty }
                // Nur vernünftige Größen: Riesenzahlen aus einer kaputten Zeile brächen später Int(…) in der Anzeige ab
                guard zahlen.count >= 2, let a = Double(zahlen[zahlen.count - 2]), let t = Double(zahlen[zahlen.count - 1]),
                      a.isFinite, a < 1e6, t < 1e12 else { return nil }
                return (a, Date(timeIntervalSince1970: t))
            }
            if let f = fenster("five_hour") { w.sitzung = f.0; w.sitzungNeu = f.1 }
            if let f = fenster("seven_day") { w.woche = f.0; w.wocheNeu = f.1 }
        }
        if let r = text.range(of: #""type":"assistant","message":{"model":""#, options: .backwards) {
            let rest = text[r.upperBound...].prefix(80)
            if let q = rest.firstIndex(of: "\"") { w.modell = String(rest[..<q]) }
        }
        cache[u.path] = (groesse, w)
        if cache.count > 40 { cache.removeAll() }
        return w
    }

    /// Modell eines T3-Chats aus seinem eigenen Protokoll (nil, wenn es dort nicht steht)
    static func modell(thread: String) -> String? {
        guard thread.range(of: #"^[A-Za-z0-9-]+$"#, options: .regularExpression) != nil else { return nil }
        lock.lock(); defer { lock.unlock() }
        let u = ordner.appendingPathComponent("events.\(thread).log")
        guard FileManager.default.fileExists(atPath: u.path) else { return nil }
        return auswerten(u)?.modell.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Name mit Version fürs Modell: „claude-fable-5-2“ → „Fable 5.2“, „gpt-5.2-codex“ → „GPT-5.2 Codex“
    static func lang(_ modell: String) -> String {
        let teile = modell.split(separator: "-").map(String.init)
        guard let erstes = teile.first else { return modell }
        if erstes == "claude", teile.count > 1 {
            let rest = Array(teile.dropFirst())
            guard let i = rest.firstIndex(where: { Int($0) == nil }) else { return modell }
            // Version: die kurzen Zahlen direkt nach dem Namen (ein Datum wie 20250514 gehört nicht dazu)
            let version = rest[(i + 1)...].prefix { Int($0) != nil && $0.count <= 2 }
            return ([rest[i].capitalized] + (version.isEmpty ? [] : [version.joined(separator: ".")])).joined(separator: " ")
        }
        if erstes.lowercased().hasPrefix("gpt"), teile.count > 1 {
            return (["GPT-" + teile[1]] + teile.dropFirst(2).map(\.capitalized)).joined(separator: " ")
        }
        return modell
    }

    /// Kurzer Name fürs Modell: „claude-fable-5-2“ → „Fable“, „gpt-5.2-codex“ → „GPT-5.2“
    static func kurz(_ modell: String) -> String {
        let teile = modell.split(separator: "-").map(String.init)
        guard let erstes = teile.first else { return modell }
        if erstes == "claude", teile.count > 1 { return teile[1].capitalized }
        if erstes.lowercased().hasPrefix("gpt") { return teile.prefix(2).joined(separator: "-").uppercased() }
        return String(erstes.capitalized.prefix(8))
    }
}

/// Töne für die drei Meldungen, wie in Threepoint (Namen der Systemtöne, leer = aus)
enum KITon: String {
    case wartet, fertig, fehler
    var schluessel: String { switch self { case .wartet: Pref.aiTonWartet; case .fertig: Pref.aiTonFertig; case .fehler: Pref.aiTonFehler } }
    var name: String { Pref.string(schluessel) }
    func spielen() { if !name.isEmpty { NSSound(named: name)?.play() } }
    static let auswahl: [String] = ((try? FileManager.default.contentsOfDirectory(atPath: "/System/Library/Sounds")) ?? [])
        .map { ($0 as NSString).deletingPathExtension }.sorted()
}
