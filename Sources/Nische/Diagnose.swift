import AppKit

/// Diagnoseprotokoll wie bei BarDrop (Richard 09.12.2026). Standardmäßig aus; wer es unter „Über Nische“ einschaltet
/// (nach einem Hinweis), bekommt eine Datei in ~/Library/Logs/Nische. Nische schickt nichts weg: Erst „Protokoll
/// sichern“ macht daraus eine Textdatei, die man selbst weitergeben kann. Titel von Songs, diktierter Text und
/// Chat-Namen kommen nicht hinein (Probe.logAnywhere mit `privat`).
enum Diagnose {
    nonisolated static var an: Bool { UserDefaults.standard.bool(forKey: Pref.diagnoseAn) }

    private static let queue = DispatchQueue(label: "Nische.diagnose", qos: .utility)
    nonisolated(unsafe) private static let zeit: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        f.timeZone = .current
        return f
    }()

    /// ~/Library/Logs/Nische/Diagnose.log (ab 4 MB wird es zu Diagnose-alt.log)
    static let datei: URL = {
        let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/Nische", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("Diagnose.log")
    }()

    nonisolated static func notiz(_ kategorie: String, _ text: String) {
        guard an else { return }
        let zeile = "\(zeit.string(from: Date()))  [\(kategorie)]  \(text)\n"
        queue.async {
            let fm = FileManager.default
            if let groesse = (try? fm.attributesOfItem(atPath: datei.path))?[.size] as? Int, groesse > 4_000_000 {
                let alt = datei.deletingLastPathComponent().appendingPathComponent("Diagnose-alt.log")
                try? fm.removeItem(at: alt)
                try? fm.moveItem(at: datei, to: alt)
            }
            if !fm.fileExists(atPath: datei.path) { fm.createFile(atPath: datei.path, contents: nil) }
            if let h = try? FileHandle(forWritingTo: datei) {
                _ = try? h.seekToEnd(); try? h.write(contentsOf: Data(zeile.utf8)); try? h.close()
            }
        }
    }

    /// Wartet, bis alle Notizen geschrieben sind (vor dem Beenden)
    nonisolated static func warten() { queue.sync {} }

    /// Beim Start: womit Nische läuft
    @MainActor static func start() {
        let u = NischeUpdate.shared
        notiz("app", "Start Version \(u.version) Commit \(u.commit) gebaut \(u.gebaut), macOS \(ProcessInfo.processInfo.operatingSystemVersionString), \(modell)")
    }

    static func leeren() {
        queue.async {
            try? FileManager.default.removeItem(at: datei)
            try? FileManager.default.removeItem(at: datei.deletingLastPathComponent().appendingPathComponent("Diagnose-alt.log"))
        }
    }

    /// Einschalten nur nach dem Hinweis, was erfasst wird
    @MainActor static func bestaetigen() -> Bool {
        let a = NSAlert()
        a.messageText = "Diagnoseprotokoll einschalten?"
        a.informativeText = "Nische hält dann ausführlich fest, was in der App passiert: Seitenwechsel, Meldungen der Musik, Tasten der Notch, Plugins, Diktat, Updates und Fehler, dazu deine Einstellungen sowie Mac-Modell und macOS-Version. Titel von Songs, diktierter Text und Namen von Chats werden nicht erfasst. Das Protokoll bleibt auf diesem Mac und wird nie verschickt. Erst mit „Protokoll sichern“ entsteht eine Textdatei, die du selbst weitergeben kannst, etwa um einen Fehler zu melden."
        a.alertStyle = .warning
        a.addButton(withTitle: "Einschalten")
        a.addButton(withTitle: "Abbrechen")
        a.icon = NSApp.applicationIconImage
        NSApp.activate(ignoringOtherApps: true)
        return a.runModal() == .alertFirstButtonReturn
    }

    /// Textdatei mit Kopf (Version, Mac, Einstellungen) und dem Protokoll sichern, dann im Finder zeigen
    @MainActor static func sichern() {
        let panel = NSSavePanel()
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        panel.nameFieldStringValue = "Nische-Diagnose-\(f.string(from: Date())).txt"
        panel.allowedContentTypes = [.plainText]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let ziel = panel.url else { return }
        do {
            try bericht().write(to: ziel, atomically: true, encoding: .utf8)
            NSWorkspace.shared.activateFileViewerSelecting([ziel])
        } catch {
            NSSound.beep()
        }
    }

    @MainActor private static func bericht() -> String {
        let u = NischeUpdate.shared
        var t = "Nische Diagnoseprotokoll\n"
        t += "Gesichert: \(Date().formatted(date: .numeric, time: .standard))\n"
        t += "Version \(u.version), Commit \(u.commit), gebaut \(u.gebaut)\n"
        t += "macOS \(ProcessInfo.processInfo.operatingSystemVersionString), \(modell)\n\n"
        t += "Einstellungen:\n"
        let alle = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "de.johann.nische") ?? [:]
        // Nur Zahlen, Schalter und Texte: Listen und Rohdaten (Gerätenamen, Ordner, Kalender) gehören nicht hinein
        for k in alle.keys.sorted() where einstellungZeigen(k) && (alle[k] is NSNumber || alle[k] is String) {
            t += "  \(k) = \(alle[k].map { "\($0)" } ?? "")\n"
        }
        t += "\nProtokoll:\n"
        let alt = datei.deletingLastPathComponent().appendingPathComponent("Diagnose-alt.log")
        t += (try? String(contentsOf: alt, encoding: .utf8)) ?? ""
        t += (try? String(contentsOf: datei, encoding: .utf8)) ?? "(leer)\n"
        return t
    }

    /// Nur einfache Einstellungen, keine gespeicherten Daten (Fenster, Listen, Plugins, Zugänge)
    private static func einstellungZeigen(_ k: String) -> Bool {
        // „NS…“ sind Fensterlagen von AppKit (nur als Anfang gemeint: mitten im Namen traf es echte Einstellungen)
        if k.hasPrefix("NS") { return false }
        let weg = ["timerende", "timerrest", "timerdauer", "plugin", "funktionen", "token", "schluessel", "key"]
        return !weg.contains { k.lowercased().contains($0) }
    }

    private static var modell: String {
        var n = 0
        sysctlbyname("hw.model", nil, &n, nil, 0)
        var b = [CChar](repeating: 0, count: max(1, n))
        sysctlbyname("hw.model", &b, &n, nil, 0)
        return String(cString: b)
    }
}
