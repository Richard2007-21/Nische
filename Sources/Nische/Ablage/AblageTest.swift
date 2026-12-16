import AppKit

/// `Nische --ablage-test <Plugin-Ordner> <Link|Pfad|Text> …`: führt die Ablage-Aktion eines Plugins ohne Fenster
/// aus und schreibt Fortschritt, Hinweise und Ergebnis nach stdout. Die laufende App bleibt unberührt.
/// Einstellungen des Plugins: Vorgaben aus dem Manifest, ändern mit `NISCHE_TEST_EINSTELLUNGEN="key=wert,key=wert"`.
/// Ordner umlenken: `NISCHE_DOWNLOADS`, `NISCHE_ABLAGE_ORDNER`, `NISCHE_TOOLS`.
@MainActor
enum AblageTest {
    private static var laeufer: PluginLaeufer?

    static func ausgabe(_ s: String) {
        FileHandle.standardOutput.write(Data((s + "\n").utf8))
    }

    static func starten(ordner: String, eingaben: [String]) {
        let u = URL(fileURLWithPath: ordner)
        let m: PluginManifest
        do { m = try PluginPaket.manifest(in: u) } catch { ausgabe("MANIFEST FEHLER \(error.localizedDescription)"); exit(1) }
        guard let a = m.ablage else { ausgabe("KEINE ABLAGE-AKTION (actionTitle/match fehlt)"); exit(1) }
        ausgabe("PLUGIN \(m.id) \(m.version) Aktion „\(a.titel)“ links=\(a.links.map { $0.isEmpty ? "alle" : $0.joined(separator: ",") } ?? "nein") dateien=\(a.dateien.map { $0.isEmpty ? "alle" : $0.joined(separator: ",") } ?? "nein") text=\(a.text)")
        let fehlend = m.tools.filter { !PluginTools.vorhanden($0) }
        guard fehlend.isEmpty else {
            ausgabe("LÄDT PROGRAMME \(fehlend.map(\.name).joined(separator: ", ")) nach \(PluginTools.ordner.path)")
            PluginTools.laden(fehlend) { f in
                if let f { ausgabe("PROGRAMM FEHLER \(f)"); exit(1) }
                ausgabe("PROGRAMME DA")
                los(m, u, a, eingaben)
            }
            return
        }
        los(m, u, a, eingaben)
    }

    private static func los(_ m: PluginManifest, _ u: URL, _ a: PluginAblage, _ eingaben: [String]) {
        var werte: [String: Any] = [:]
        for s in m.einstellungen { werte[s.key] = s.art == .toggle ? (s.vorgabe == "true") as Any : s.vorgabe as Any }
        for paar in (ProcessInfo.processInfo.environment["NISCHE_TEST_EINSTELLUNGEN"] ?? "").split(separator: ",") {
            let kv = paar.split(separator: "=", maxSplits: 1).map(String.init)
            guard kv.count == 2, let s = m.einstellungen.first(where: { $0.key == kv[0] }) else { continue }
            werte[kv[0]] = s.art == .toggle ? (kv[1] == "true") as Any : kv[1] as Any
        }
        let inhalt: [Abgelegt] = eingaben.map { e in
            if let l = URL(string: e), ["http", "https"].contains(l.scheme ?? "") { return .link(l) }
            if e.hasPrefix("/"), FileManager.default.fileExists(atPath: e) { return .datei(URL(fileURLWithPath: e)) }
            return .text(e)
        }
        let passend = inhalt.filter(a.passt)
        ausgabe("EINGABEN \(inhalt.count), passend \(passend.count)")
        guard !passend.isEmpty else { exit(3) }
        let daten = FileManager.default.temporaryDirectory.appendingPathComponent("nische-ablage-test-\(m.id).json")
        let l = PluginLaeufer(manifest: m, ordner: u, daten: daten, einstellungen: werte)
        var letzter = ""
        l.beiFortschritt = { anteil, text in
            let z = "FORTSCHRITT \(anteil.map { String(format: "%.0f %%", $0 * 100) } ?? "…") \(text)"
            DispatchQueue.main.async { if z != letzter { letzter = z; ausgabe(z) } }
        }
        l.beiAblageDatei = { p in DispatchQueue.main.async { ausgabe("IN DIE ABLAGE \(p)") } }
        l.beiHinweis = { t in DispatchQueue.main.async { ausgabe("HINWEIS \(t)") } }
        l.beiFehler = { t in DispatchQueue.main.async { ausgabe("SKRIPTFEHLER \(t)") } }
        l.beiAktivitaet = { _ in }
        l.beiAblegenFertig = { f in
            DispatchQueue.main.async { ausgabe("FERTIG \(f ?? "ohne Fehler")"); exit(f == nil ? 0 : 2) }
        }
        laeufer = l
        l.starten()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { l.ablegen(PluginHost.skriptObjekte(passend)) }
    }

    /// `NISCHE_ABLAGE_ORDNER=<leer> Nische --ablage-dateitest <Testordner>`: prüft „Original“ (verschieben, beim
    /// Entfernen zurücklegen, Widerrufen) und „Kopie“ mit Testdateien. Fasst nur die beiden Ordner an.
    static func dateitest(_ ordner: String) {
        let fm = FileManager.default
        let d = URL(fileURLWithPath: ordner)
        let a = Ablage.shared
        a.setzeObjekte([])
        var fehler = 0
        func pruefe(_ ok: Bool, _ was: String) { ausgabe((ok ? "OK    " : "FEHLER ") + was); if !ok { fehler += 1 } }
        let f1 = d.appendingPathComponent("eins.txt"), f2 = d.appendingPathComponent("zwei.txt")
        try? "1".write(to: f1, atomically: true, encoding: .utf8)
        try? "2".write(to: f2, atomically: true, encoding: .utf8)

        UserDefaults.standard.set("original", forKey: Pref.ablageFinder)
        a.hinzufuegen([.datei(f1)], ausFinder: true)
        let o = a.objekte.last
        pruefe(!fm.fileExists(atPath: f1.path), "Original: im Finder weg")
        pruefe(o.map { fm.fileExists(atPath: $0.url.path) && $0.url.path.contains("/Originale/") } == true, "Original: liegt in der Ablage")
        if let o { a.entfernen(o.id) }
        pruefe(fm.fileExists(atPath: f1.path) && a.objekte.isEmpty, "Entfernen: wieder am alten Ort")
        a.widerrufen()
        pruefe(!fm.fileExists(atPath: f1.path) && a.objekte.count == 1 && fm.fileExists(atPath: a.objekte[0].url.path), "Widerrufen: wieder in der Ablage")
        a.wiederholen()
        pruefe(fm.fileExists(atPath: f1.path) && a.objekte.isEmpty, "Wiederholen: wieder am alten Ort")

        UserDefaults.standard.set("kopie", forKey: Pref.ablageFinder)
        a.hinzufuegen([.datei(f2)], ausFinder: true)
        pruefe(fm.fileExists(atPath: f2.path), "Kopie: Original bleibt")
        pruefe(a.objekte.last.map { $0.url != f2 && fm.fileExists(atPath: $0.url.path) } == true, "Kopie: Kopie in der Ablage")
        a.hinzufuegen([.datei(f2)], ausFinder: true)
        pruefe(a.objekte.count == 1, "Kopie: dieselbe Datei nicht zweimal")

        UserDefaults.standard.set("original", forKey: Pref.ablageFinder)
        let f3 = d.appendingPathComponent("drei.txt"), f4 = d.appendingPathComponent("vier.txt")
        try? "3".write(to: f3, atomically: true, encoding: .utf8)
        try? "4".write(to: f4, atomically: true, encoding: .utf8)
        UserDefaults.standard.set(2.0, forKey: Pref.ablageStapel)
        a.hinzufuegen([.datei(f3), .datei(f4)], ausFinder: true)
        pruefe(a.einheiten().count == 2 && a.einheiten().last?.objekte.count == 2, "Stapel aus zwei Dateien")
        a.leeren()
        pruefe(fm.fileExists(atPath: f3.path) && fm.fileExists(atPath: f4.path) && a.objekte.isEmpty, "Leeren: Originale zurück")
        UserDefaults.standard.removeObject(forKey: Pref.ablageFinder)
        UserDefaults.standard.removeObject(forKey: Pref.ablageStapel)
        ausgabe(fehler == 0 ? "ALLES OK" : "\(fehler) FEHLER")
        exit(fehler == 0 ? 0 : 1)
    }
}
