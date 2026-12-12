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
}
