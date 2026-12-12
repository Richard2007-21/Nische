import AppKit
import CryptoKit

/// Plugin als Datei: `.nische`, ein ZIP-Archiv mit `manifest.json` und dem Skript. Regeln:
/// höchstens 5 MB, Manifest direkt im Archiv oder in genau einem Ordner, Skript höchstens 1 MB, entpackt mit ditto,
/// symbolische Verweise werden gelöscht. Installiert liegt es in `…/Nische/Plugins/<id>/`.
enum PluginPaket {
    static let endung = "nische"
    static let hoechstens = 5_242_880
    static let skriptHoechstens = 1_048_576

    /// Ordner eines Plugins lesen und prüfen
    static func manifest(in ordner: URL) throws -> PluginManifest {
        guard let d = try? Data(contentsOf: ordner.appendingPathComponent("manifest.json")) else { throw PluginFehler(text: "manifest.json fehlt") }
        guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw PluginFehler(text: L("manifest.json ist kein gültiges JSON")) }
        let m = try PluginManifest(j)
        let skript = ordner.appendingPathComponent(m.skript)
        guard let groesse = (try? FileManager.default.attributesOfItem(atPath: skript.path))?[.size] as? Int else {
            throw PluginFehler(text: L("Skript „%@“ fehlt", m.skript))
        }
        guard groesse <= skriptHoechstens else { throw PluginFehler(text: L("Skript ist größer als 1 MB")) }
        return m
    }

    /// Datei entpacken (in einen vorläufigen Ordner) und prüfen. Der Aufrufer löscht den Ordner wieder.
    static func entpacken(_ datei: URL) throws -> (manifest: PluginManifest, ordner: URL, wurzel: URL) {
        let fm = FileManager.default
        guard let groesse = (try? fm.attributesOfItem(atPath: datei.path))?[.size] as? Int else { throw PluginFehler(text: L("Datei nicht lesbar")) }
        guard groesse <= hoechstens else { throw PluginFehler(text: L("Die Datei ist größer als 5 MB")) }
        let wurzel = fm.temporaryDirectory.appendingPathComponent("nische-plugin-\(UUID().uuidString)")
        try fm.createDirectory(at: wurzel, withIntermediateDirectories: true)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", datei.path, wurzel.path]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
        guard p.terminationStatus == 0 else { try? fm.removeItem(at: wurzel); throw PluginFehler(text: L("Die Datei ist kein ZIP-Archiv")) }
        // Symbolische Verweise entfernen
        if let alle = fm.enumerator(at: wurzel, includingPropertiesForKeys: [.isSymbolicLinkKey]) {
            for case let u as URL in alle where (try? u.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true {
                try? fm.removeItem(at: u)
            }
        }
        var ordner = wurzel
        if !fm.fileExists(atPath: wurzel.appendingPathComponent("manifest.json").path) {
            let inhalt = ((try? fm.contentsOfDirectory(at: wurzel, includingPropertiesForKeys: nil)) ?? [])
                .filter { !$0.lastPathComponent.hasPrefix(".") && $0.lastPathComponent != "__MACOSX" }
            guard inhalt.count == 1, fm.fileExists(atPath: inhalt[0].appendingPathComponent("manifest.json").path) else {
                try? fm.removeItem(at: wurzel)
                throw PluginFehler(text: L("manifest.json muss direkt im Archiv liegen oder in genau einem Ordner darin"))
            }
            ordner = inhalt[0]
        }
        do { return (try manifest(in: ordner), ordner, wurzel) } catch { try? fm.removeItem(at: wurzel); throw error }
    }

    /// Entpackten Ordner an seinen Platz legen (ersetzt eine ältere Fassung)
    static func installieren(_ ordner: URL, _ m: PluginManifest) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: PluginHost.ordner, withIntermediateDirectories: true)
        let ziel = PluginHost.ordner.appendingPathComponent(m.id)
        try? fm.removeItem(at: ziel)
        try fm.copyItem(at: ordner, to: ziel)
    }

    /// Prüfsumme über Manifest und Skript: Erteilte Rechte gelten nur für genau diesen Code
    static func pruefsumme(_ ordner: URL, _ m: PluginManifest) -> String {
        var h = SHA256()
        for name in ["manifest.json", m.skript] { h.update(data: (try? Data(contentsOf: ordner.appendingPathComponent(name))) ?? Data()) }
        return h.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// Rechte, Zustimmung und nachgeladene Programme: einmal fragen, bevor ein Plugin eingeschaltet wird.
/// Nische fragt beim Einschalten (nicht erst beim ersten Gebrauch), weil ein Notch-Plugin dauernd läuft.
@MainActor
enum PluginRechte {
    private static func schluessel(_ id: String) -> String { "plugin.rechte.\(id)" }

    /// Braucht das Plugin überhaupt eine Zusage?
    static func noetig(_ m: PluginManifest) -> Bool { !m.rechte.isEmpty || m.zustimmung != nil || !m.tools.isEmpty }

    /// Für diesen Code schon erlaubt?
    static func erteilt(_ m: PluginManifest, _ ordner: URL) -> Bool {
        !noetig(m) || UserDefaults.standard.string(forKey: schluessel(m.id)) == PluginPaket.pruefsumme(ordner, m)
    }

    static func zuruecksetzen(_ id: String) { UserDefaults.standard.removeObject(forKey: schluessel(id)) }

    static func text(_ recht: String) -> String {
        switch recht {
        case "network": L("auf das Internet zugreifen")
        case "run": L("Programme ausführen (voller Zugriff auf den Mac)")
        case "clipboard": L("die Zwischenablage setzen")
        default: recht
        }
    }

    /// Fragt nach allem, was das Plugin braucht. true = erlaubt (und gemerkt).
    static func fragen(_ m: PluginManifest, _ ordner: URL) -> Bool {
        guard !erteilt(m, ordner) else { return true }
        let a = NSAlert()
        a.messageText = L("„%@“ einschalten?", m.name)
        var zeilen: [String] = []
        if let z = m.zustimmung { zeilen.append(z) }
        if !m.rechte.isEmpty { zeilen.append("Das Plugin darf:\n" + m.rechte.sorted().map { "• " + text($0) }.joined(separator: "\n")) }
        if !m.tools.isEmpty {
            var programme: [String] = []
            for t in m.tools {
                let lizenz: String = t.license.map { " (\($0))" } ?? ""
                let herkunft: String = URL(string: t.url)?.host ?? t.url
                programme.append(L("• %@%@ von %@", t.name, lizenz, herkunft))
            }
            zeilen.append(L("Es lädt diese Programme und führt sie aus:\n") + programme.joined(separator: "\n"))
        }
        a.informativeText = zeilen.joined(separator: "\n\n")
        a.alertStyle = m.rechte.contains("run") ? .warning : .informational
        a.addButton(withTitle: L("Erlauben"))
        a.addButton(withTitle: L("Nicht erlauben"))
        NSApp.activate()
        guard a.runModal() == .alertFirstButtonReturn else { return false }
        UserDefaults.standard.set(PluginPaket.pruefsumme(ordner, m), forKey: schluessel(m.id))
        return true
    }
}

/// Programme, die ein Plugin nachlädt: `~/Library/Application Support/Nische/Tools/<id>/<id>`, mit Prüfsumme.
enum PluginTools {
    /// `NISCHE_TOOLS`: anderer Ordner (nur für `--ablage-test`)
    static let ordner = ProcessInfo.processInfo.environment["NISCHE_TOOLS"].map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Nische/Tools")
    static func pfad(_ id: String) -> URL { ordner.appendingPathComponent(id).appendingPathComponent(id) }
    private static var arch: String {
        #if arch(arm64)
        "aarch64"
        #else
        "x86_64"
        #endif
    }

    /// Ist das Programm da (und nicht zu alt)?
    static func vorhanden(_ t: PluginTool) -> Bool {
        let p = pfad(t.id)
        guard FileManager.default.isExecutableFile(atPath: p.path) else { return false }
        if let tage = t.refreshDays, tage > 0, let m = (try? FileManager.default.attributesOfItem(atPath: p.path))?[.modificationDate] as? Date {
            return Date().timeIntervalSince(m) < tage * 86_400
        }
        return true
    }

    /// Fehlende Programme laden. Läuft im Hintergrund; `fertig` meldet den Fehler oder nil.
    static func laden(_ tools: [PluginTool], fertig: @escaping @MainActor (String?) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            var fehler: String?
            for t in tools where !vorhanden(t) {
                do { try lade(t) } catch { fehler = "\(t.name): \(error.localizedDescription)"; break }
            }
            Task { @MainActor in fertig(fehler) }
        }
    }

    private static func hole(_ adresse: String) throws -> Data {
        guard let u = URL(string: adresse.replacingOccurrences(of: "{arch}", with: arch)), u.scheme == "https" else { throw PluginFehler(text: L("Adresse ungültig")) }
        let s = DispatchSemaphore(value: 0)
        var ergebnis: Result<Data, Error> = .failure(PluginFehler(text: L("keine Antwort")))
        URLSession.shared.dataTask(with: URLRequest(url: u, timeoutInterval: 600)) { d, r, e in
            if let e { ergebnis = .failure(e) }
            else if let h = r as? HTTPURLResponse, !(200..<300).contains(h.statusCode) { ergebnis = .failure(PluginFehler(text: L("Server antwortet mit %@", h.statusCode))) }
            else { ergebnis = .success(d ?? Data()) }
            s.signal()
        }.resume()
        s.wait()
        return try ergebnis.get()
    }

    private static func lade(_ t: PluginTool) throws {
        let fm = FileManager.default
        let daten = try hole(t.url)
        let ist = SHA256.hash(data: daten).map { String(format: "%02x", $0) }.joined()
        var soll = t.sha256?.lowercased()
        if soll == nil, let liste = t.checksums {
            // Zeile „<64 Hex-Zeichen> <Dateiname>“ oder „… *<Dateiname>“; Dateiname ist der letzte Teil der Adresse
            let name = (t.url.replacingOccurrences(of: "{arch}", with: arch) as NSString).lastPathComponent
            let text = String(decoding: try hole(liste), as: UTF8.self)
            soll = text.split(separator: "\n").compactMap { zeile -> String? in
                let teile = zeile.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
                guard let h = teile.first, h.count == 64 else { return nil }
                return teile.count == 1 || teile.last?.trimmingCharacters(in: CharacterSet(charactersIn: "*")) == name ? h.lowercased() : nil
            }.first
        }
        guard let soll, soll == ist else { throw PluginFehler(text: L("Prüfsumme stimmt nicht")) }
        let ziel = pfad(t.id)
        try fm.createDirectory(at: ziel.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.removeItem(at: ziel)
        if t.archive == "zip", let x = t.executable {
            let tmp = fm.temporaryDirectory.appendingPathComponent("nische-tool-\(UUID().uuidString)")
            defer { try? fm.removeItem(at: tmp) }
            try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
            let zip = tmp.appendingPathComponent("a.zip")
            try daten.write(to: zip)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            p.arguments = ["-x", "-k", zip.path, tmp.appendingPathComponent("aus").path]
            try p.run(); p.waitUntilExit()
            try fm.copyItem(at: tmp.appendingPathComponent("aus").appendingPathComponent(x), to: ziel)
        } else {
            try daten.write(to: ziel)
        }
        // Datum auf jetzt: Aus einem ZIP käme das alte Datum der Datei mit, und mit refreshDays gälte das Programm
        // sofort wieder als veraltet (Dauer-Download)
        try fm.setAttributes([.posixPermissions: 0o755, .modificationDate: Date()], ofItemAtPath: ziel.path)
        removexattr(ziel.path, "com.apple.quarantine", 0)
        let meta: [String: Any] = ["id": t.id, "name": t.name, "url": t.url, "sha256": ist, "geladen": ISO8601DateFormatter().string(from: Date())]
        try? JSONSerialization.data(withJSONObject: meta).write(to: ziel.deletingLastPathComponent().appendingPathComponent("meta.json"))
    }
}

/// Installieren einer `.nische`-Datei: zeigt Name, Rechte, Programme und das Skript, installiert erst nach „Installieren“.
@MainActor
enum PluginImport {
    static func waehlen() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = false
        p.allowedContentTypes = [.init(filenameExtension: PluginPaket.endung) ?? .data, .zip]
        p.message = L("Plugin für Nische (.nische) wählen")
        NSApp.activate()
        if p.runModal() == .OK, let u = p.url { zeige(u) }
    }

    static func zeige(_ datei: URL) {
        NSApp.activate()
        let paket: (manifest: PluginManifest, ordner: URL, wurzel: URL)
        do { paket = try PluginPaket.entpacken(datei) } catch {
            let a = NSAlert()
            a.messageText = L("Das Plugin lässt sich nicht installieren.")
            a.informativeText = error.localizedDescription
            a.runModal()
            return
        }
        defer { try? FileManager.default.removeItem(at: paket.wurzel) }
        let m = paket.manifest
        let schonDa = PluginHost.shared.plugins.contains { $0.id == m.id && !$0.eingebaut }
        let a = NSAlert()
        a.messageText = "„\(m.name)“ \(schonDa ? "aktualisieren" : "installieren")?"
        var zeilen = [[m.beschreibung, "Version \(m.version)", m.autor].filter { !$0.isEmpty }.joined(separator: " · ")]
        if !m.rechte.isEmpty { zeilen.append("Rechte: " + m.rechte.sorted().map(PluginRechte.text).joined(separator: ", ")) }
        if !m.tools.isEmpty { zeilen.append(L("Lädt Programme: ") + m.tools.map(\.name).joined(separator: ", ")) }
        zeilen.append(L("Das Plugin stammt aus einer Datei und wurde von niemandem geprüft. Unten steht sein Skript."))
        a.informativeText = zeilen.joined(separator: "\n\n")
        // Skript zum Ansehen
        let quelle = (try? String(contentsOf: paket.ordner.appendingPathComponent(m.skript), encoding: .utf8)) ?? ""
        let rollen = NSScrollView(frame: NSRect(x: 0, y: 0, width: 460, height: 180))
        let text = NSTextView(frame: rollen.bounds)
        text.string = quelle
        text.isEditable = false
        text.font = .monospacedSystemFont(ofSize: 10.5, weight: .regular)
        text.autoresizingMask = [.width]
        rollen.documentView = text
        rollen.hasVerticalScroller = true
        rollen.borderType = .bezelBorder
        a.accessoryView = rollen
        a.addButton(withTitle: schonDa ? L("Aktualisieren") : L("Installieren"))
        a.addButton(withTitle: L("Abbrechen"))
        guard a.runModal() == .alertFirstButtonReturn else { return }
        do {
            try PluginPaket.installieren(paket.ordner, m)
            // Nach dem Import ist das Plugin aus, bis man es einschaltet
            if !schonDa { UserDefaults.standard.set(false, forKey: PluginHost.anSchluessel(m.id)) }
            PluginHost.shared.neuLaden()
            SettingsNavigation.shared.pane = .plugins
            AppDelegate.shared?.openSettings()
        } catch {
            let f = NSAlert()
            f.messageText = L("Das Plugin ließ sich nicht installieren.")
            f.informativeText = error.localizedDescription
            f.runModal()
        }
    }
}
