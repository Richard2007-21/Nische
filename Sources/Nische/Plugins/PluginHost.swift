import AppKit
import JavaScriptCore
import SwiftUI

/// Lädt die Plugins und hält, was sie zeigen.
/// Ein Plugin ist ein Ordner mit `manifest.json` und einem Skript (JavaScript). Orte:
/// `~/Library/Application Support/Nische/Plugins/<Ordner>` und die mitgelieferten Beispiele in der App.
/// Dazu können andere Programme eine Aktivität von außen schicken: `Nische --aktivitaet '<JSON>'`.
@MainActor
final class PluginHost: ObservableObject {
    static let shared = PluginHost()

    struct Eintrag: Identifiable, Equatable {
        var manifest: PluginManifest
        var ordner: URL
        /// Mit der App geliefert (Beispiel): anfangs aus
        var eingebaut: Bool
        var fehler: String?
        var id: String { manifest.id }
    }

    @Published private(set) var plugins: [Eintrag] = []
    /// Ordner, deren Manifest sich nicht lesen lässt (mit dem Grund)
    @Published private(set) var unlesbar: [(ordner: URL, grund: String)] = []
    /// Kurze Meldung eines Plugins (`nische.notify`): Symbol und Text, erscheint als Mitteilung in der Notch
    var beiHinweis: (String, String) -> Void = { _, _ in }
    /// Aktivitäten je Plugin (auch die von außen, Kennung „extern.<id>“)
    @Published private(set) var aktivitaeten: [String: PluginActivity] = [:]
    @Published private(set) var peek: PluginPeek?

    private var laeufer: [String: PluginLaeufer] = [:]
    /// Zuletzt gemeldet zuerst
    private var reihenfolge: [String] = []
    private var peekEnde: DispatchWorkItem?
    private var peekNummer = 0

    nonisolated static let ordner = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Nische/Plugins")
    static let datenOrdner = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Nische/Plugin-Daten")

    // MARK: Einstellungen je Plugin

    static func anSchluessel(_ id: String) -> String { "plugin.an.\(id)" }
    static func vorrangSchluessel(_ id: String) -> String { "plugin.vorrang.\(id)" }
    /// Countdowns und Stoppuhren dieses Plugins nur in Minuten (Richard 14.12.2026, z. B. Abi Coach, Fußball)
    static func nurMinutenSchluessel(_ id: String) -> String { "plugin.nurMinuten.\(id)" }
    static func nurMinuten(_ id: String?) -> Bool { id.map { UserDefaults.standard.bool(forKey: nurMinutenSchluessel($0)) } ?? false }

    func istAn(_ e: Eintrag) -> Bool {
        UserDefaults.standard.object(forKey: Self.anSchluessel(e.id)) != nil
            ? UserDefaults.standard.bool(forKey: Self.anSchluessel(e.id)) : !e.eingebaut
    }
    /// Vor Musik und KI-Status zeigen
    func vorrang(_ id: String) -> Bool { UserDefaults.standard.bool(forKey: Self.vorrangSchluessel(id)) }

    func setze(_ e: Eintrag, an: Bool) {
        // Rechte, Zustimmung und Programme: einmal fragen, gilt für genau diesen Code
        // Die mitgelieferten Beispiele gehören zur App und brauchen keine Nachfrage, außer sie laden Programme
        // aus dem Internet oder haben einen Hinweis zum Zustimmen (Downloader)
        let fragen = !e.eingebaut || !e.manifest.tools.isEmpty || e.manifest.zustimmung != nil
        if an, fragen, !PluginRechte.fragen(e.manifest, e.ordner) { objectWillChange.send(); return }
        UserDefaults.standard.set(an, forKey: Self.anSchluessel(e.id))
        if an { starte(e) } else { stoppe(e.id) }
        // Erweiterung für die Ablage: eingeschaltet steht sie gleich unten in der Ablage, wenn dort Platz ist
        if an, e.manifest.ablage != nil {
            let a = Ablage.shared
            if !a.aktionen.contains(where: { $0.art == .erweiterung && $0.pfad == e.id }), a.aktionen.count < AblageAktion.hoechstens {
                a.setzeAktionen(a.aktionen + [AblageAktion(art: .erweiterung, pfad: e.id)])
            }
        }
        objectWillChange.send()
    }

    // MARK: Einstellungen eines Plugins (Manifest `settings`)

    static func einstellungSchluessel(_ id: String, _ key: String) -> String { "plugin.einst.\(id).\(key)" }
    func wert(_ e: Eintrag, _ s: PluginEinstellung) -> String {
        UserDefaults.standard.string(forKey: Self.einstellungSchluessel(e.id, s.key)) ?? s.vorgabe
    }
    /// Neuer Wert: Das Plugin startet neu und liest ihn aus `nische.settings`
    func setze(_ e: Eintrag, _ s: PluginEinstellung, _ wert: String) {
        UserDefaults.standard.set(wert, forKey: Self.einstellungSchluessel(e.id, s.key))
        if istAn(e) { starte(e) }
        objectWillChange.send()
    }
    private func einstellungen(_ e: Eintrag) -> [String: Any] {
        var d: [String: Any] = [:]
        for s in e.manifest.einstellungen {
            switch s.art {
            case .toggle: d[s.key] = wert(e, s) == "true"
            case .favorites: d[s.key] = favoriten(e, s)
            default: d[s.key] = wert(e, s)
            }
        }
        return d
    }

    // MARK: Favoriten (`favorites`): je Gruppe die Werte mit Sternchen, im Skript als {gruppe: [wert, …]}

    func favoriten(_ e: Eintrag, _ s: PluginEinstellung) -> [String: [String]] {
        guard let d = wert(e, s).data(using: .utf8), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
        var r: [String: [String]] = [:]
        for g in s.gruppen { r[g.id] = (j[g.id] as? [String]) ?? [] }
        return r
    }
    func setzeFavorit(_ e: Eintrag, _ s: PluginEinstellung, gruppe: String, wert w: String, an: Bool) {
        var f = favoriten(e, s)
        var liste = (f[gruppe] ?? []).filter { $0 != w }
        if an { liste.append(w) }
        f[gruppe] = liste
        if let d = try? JSONSerialization.data(withJSONObject: f, options: [.sortedKeys]) { setze(e, s, String(decoding: d, as: UTF8.self)) }
    }
    static func optionenSchluessel(_ id: String, _ key: String, _ gruppe: String) -> String { "plugin.optionen.\(id).\(key).\(gruppe)" }
    /// Einträge einer Gruppe: aus dem Manifest, dazu was das Skript mit `nische.setOptions` geliefert hat
    func optionen(_ e: Eintrag, _ s: PluginEinstellung, _ g: PluginFavoritGruppe) -> [PluginOption] {
        var r = g.optionen
        if let d = UserDefaults.standard.data(forKey: Self.optionenSchluessel(e.id, s.key, g.id)),
           let liste = try? JSONSerialization.jsonObject(with: d) as? [Any] {
            let fest = Set(r.map(\.wert))
            r += liste.compactMap(PluginOption.init).filter { !fest.contains($0.wert) }
        }
        return r
    }
    private func merkeOptionen(_ id: String, key: String, gruppe: String, _ roh: [Any]) {
        guard let e = plugins.first(where: { $0.id == id }), let s = e.manifest.einstellungen.first(where: { $0.key == key && $0.art == .favorites }),
              s.gruppen.contains(where: { $0.id == gruppe }) else { return }
        let liste = roh.prefix(2000).compactMap(PluginOption.init).map(\.json)
        guard let d = try? JSONSerialization.data(withJSONObject: liste) else { return }
        let k = Self.optionenSchluessel(id, key, gruppe)
        guard UserDefaults.standard.data(forKey: k) != d else { return }
        UserDefaults.standard.set(d, forKey: k)
        objectWillChange.send()
    }

    /// Installiertes Plugin löschen (mitgelieferte Beispiele bleiben)
    func entfernen(_ e: Eintrag) {
        guard !e.eingebaut else { return }
        stoppe(e.id)
        try? FileManager.default.removeItem(at: e.ordner)
        PluginRechte.zuruecksetzen(e.id)
        UserDefaults.standard.removeObject(forKey: Self.anSchluessel(e.id))
        neuLaden()
    }

    // MARK: Was die Notch zeigt

    /// Die Aktivität für die Notch: die mit der Zeile darunter, sonst die zuletzt gemeldete (mit Vorrang zuerst)
    var gezeigt: (id: String, aktivitaet: PluginActivity)? {
        // Unter Einstellungen → Funktionen auf „Aus“: auch klein nicht zeigen
        if let p = peek, let a = aktivitaeten[p.plugin], Funktionen.an("plugin:" + p.plugin) { return (p.plugin, a) }
        let ids = reihenfolge.filter { aktivitaeten[$0] != nil && Funktionen.an("plugin:" + $0) }
        guard let id = ids.first(where: vorrang) ?? ids.first, let a = aktivitaeten[id] else { return nil }
        return (id, a)
    }

    // MARK: Laden

    func start() {
        try? FileManager.default.createDirectory(at: Self.ordner, withIntermediateDirectories: true)
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("de.johann.nische.aktivitaet"), object: nil, queue: .main) { [weak self] n in
            let text = n.object as? String
            MainActor.assumeIsolated { self?.vonAussen(text) }
        }
        neuLaden()
    }

    /// Alle Plugins neu einlesen und starten (nach dem Ändern eines Skripts)
    func neuLaden() {
        PluginBilder.shared.dateienVergessen()
        for id in Array(laeufer.keys) { stoppe(id) }
        var liste: [Eintrag] = []
        var kaputt: [(URL, String)] = []
        let fm = FileManager.default
        let orte: [(URL, Bool)] = [(Self.ordner, false)] + (Bundle.main.resourceURL.map { [($0.appendingPathComponent("Plugins"), true)] } ?? [])
        for (ort, eingebaut) in orte {
            for u in ((try? fm.contentsOfDirectory(at: ort, includingPropertiesForKeys: nil)) ?? []).sorted(by: { $0.path < $1.path }) {
                guard (try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true, !u.lastPathComponent.hasPrefix(".") else { continue }
                do {
                    let m = try PluginPaket.manifest(in: u)
                    if !liste.contains(where: { $0.id == m.id }) { liste.append(Eintrag(manifest: m, ordner: u, eingebaut: eingebaut)) }
                } catch { kaputt.append((u, error.localizedDescription)) }
            }
        }
        plugins = liste
        unlesbar = kaputt
        for e in liste where istAn(e) { starte(e) }
    }

    private func starte(_ e: Eintrag) {
        stoppe(e.id)
        merke(fehler: nil, e.id)
        let id = e.id, ordner = e.ordner
        // Geändertes Skript oder Manifest: Die Zusage gilt nicht mehr
        guard e.eingebaut || PluginRechte.erteilt(e.manifest, ordner) else {
            merke(fehler: L("Die Rechte sind noch nicht erlaubt oder das Plugin wurde geändert. Aus- und wieder einschalten."), id)
            return
        }
        // Fehlende Programme erst laden, dann starten
        let fehlend = e.manifest.tools.filter { !PluginTools.vorhanden($0) }
        guard fehlend.isEmpty else {
            merke(fehler: L("Lädt %@ …", fehlend.map(\.name).joined(separator: ", ")), id)
            PluginTools.laden(fehlend) { [weak self] fehler in
                guard let self, let jetzt = self.plugins.first(where: { $0.id == id }), self.istAn(jetzt) else { return }
                if let fehler { self.merke(fehler: L("Programm ließ sich nicht laden. %@", fehler), id); return }
                // Fehlt nach dem Laden immer noch eins, nicht endlos neu laden
                if let fehlt = jetzt.manifest.tools.first(where: { !PluginTools.vorhanden($0) }) {
                    self.merke(fehler: L("Programm %@ fehlt auch nach dem Laden.", fehlt.name), id)
                    return
                }
                self.starte(jetzt)
            }
            return
        }
        let l = PluginLaeufer(manifest: e.manifest, ordner: ordner, daten: Self.datenOrdner.appendingPathComponent("\(id).json"),
                              einstellungen: einstellungen(e))
        // Jeder Rückruf prüft, ob sein Läufer noch der aktuelle ist: Ein gestoppter (ausgeschaltet, neu gestartet)
        // lieferte sonst noch Anzeigen nach, die dann stehen blieben
        let gilt: @MainActor (PluginLaeufer?) -> PluginHost? = { [weak self] l in
            guard let self, let l, self.laeufer[id] === l else { return nil }
            return self
        }
        l.beiHinweis = { [weak l] text in
            DispatchQueue.main.async { MainActor.assumeIsolated { gilt(l)?.beiHinweis(e.manifest.symbol, text) } }
        }
        l.beiAktivitaet = { [weak l] roh in
            DispatchQueue.main.async { MainActor.assumeIsolated { gilt(l)?.setze(id, PluginActivity(roh, ordner: ordner, netz: e.manifest.rechte.contains("network"))) } }
        }
        l.beiPeek = { [weak l] symbol, farbe, text, dauer in
            DispatchQueue.main.async { MainActor.assumeIsolated { gilt(l)?.zeigePeek(id, symbol: symbol, farbe: farbe, text: text, dauer: dauer) } }
        }
        l.beiOptionen = { [weak l] key, gruppe, daten in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                if let roh = try? JSONSerialization.jsonObject(with: daten) as? [Any] { gilt(l)?.merkeOptionen(id, key: key, gruppe: gruppe, roh) }
            } }
        }
        l.beiFehler = { [weak l] text in
            DispatchQueue.main.async { MainActor.assumeIsolated { gilt(l)?.merke(fehler: text, id) } }
        }
        // Ablage: Fortschritt, fertige Dateien, Ende eines Auftrags
        l.beiFortschritt = { anteil, text in
            DispatchQueue.main.async { MainActor.assumeIsolated { Ablage.shared.fortschrittSetzen(id, anteil: anteil, text: text) } }
        }
        l.beiAblageDatei = { pfad in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                let u = URL(fileURLWithPath: (pfad as NSString).expandingTildeInPath)
                guard pfad.hasPrefix("/") || pfad.hasPrefix("~"), FileManager.default.fileExists(atPath: u.path) else { return }
                Ablage.shared.ergebnis(id, u)
            } }
        }
        l.beiAblegenFertig = { [weak l] fehler in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                Ablage.shared.auftragEnde(id)
                Ablage.shared.fortschrittEnde(id)
                guard let host = gilt(l) else { return }
                // Abgebrochen: still zu Ende, kein Fehler
                if fehler == PluginLaeufer.abgebrochen { Diagnose.notiz("ablage", "\(id): abgebrochen"); return }
                // Hat es geklappt, gilt ein alter Fehler nicht mehr (sonst steht er rot in den Einstellungen)
                guard let fehler else { host.merke(fehler: nil, id); return }
                host.merke(fehler: fehler, id)
                host.beiHinweis(e.manifest.symbol, String(fehler.prefix(80)))
            } }
        }
        laeufer[id] = l
        l.starten()
    }

    private func stoppe(_ id: String) {
        laeufer[id]?.stoppen()
        laeufer[id] = nil
        setze(id, nil)
    }

    /// Laufenden Auftrag einer Erweiterung abbrechen (Stopp im Ring der Ablage)
    func abbrechen(_ id: String) {
        Diagnose.notiz("ablage", "\(id): abbrechen")
        laeufer[id]?.abbrechen()
    }

    private func merke(fehler: String?, _ id: String) {
        guard let i = plugins.firstIndex(where: { $0.id == id }), plugins[i].fehler != fehler else { return }
        plugins[i].fehler = fehler
        if let fehler { Probe.log("plugin \(id) fehler: \(fehler)") }
    }

    /// Nur für `--render`
    func fuerRender(_ id: String, _ a: PluginActivity?) { setze(id, a) }
    /// Nur für `--render-ablage`: Plugin bekannt machen, ohne es zu starten
    func fuerRender(eintrag: Eintrag) { plugins.append(eintrag) }
    func peekFuerRender(_ id: String, symbol: String, farbe: String, text: String) {
        zeigePeek(id, symbol: symbol, farbe: farbe, text: text, dauer: 30)
    }

    private func setze(_ id: String, _ a: PluginActivity?) {
        guard aktivitaeten[id] != a else { return }
        let neu = aktivitaeten[id] == nil
        aktivitaeten[id] = a
        if a == nil {
            reihenfolge.removeAll { $0 == id }
            if peek?.plugin == id { peek = nil }
        } else if neu {
            reihenfolge.removeAll { $0 == id }
            reihenfolge.insert(id, at: 0)
        }
    }

    private func zeigePeek(_ id: String, symbol: String?, farbe: String? = nil, text: String, dauer: Double) {
        guard aktivitaeten[id] != nil, !text.isEmpty, Funktionen.an("plugin:" + id) else { return }
        peekNummer += 1
        peek = PluginPeek(plugin: id, symbol: symbol, farbe: farbe.flatMap(Color.init(hex:)), text: text, nummer: peekNummer)
        peekEnde?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.peek = nil }
        peekEnde = w
        DispatchQueue.main.asyncAfter(deadline: .now() + min(8, max(1.5, dauer)), execute: w)
    }

    /// Etwas wurde auf die Aktion eines Plugins in der Ablage gezogen (oder sie wurde angeklickt): an
    /// `nische.onDrop` geben, was zu `match` passt
    func ablegen(_ id: String, _ inhalt: [Abgelegt], platzhalter: Bool = false) {
        guard let e = plugins.first(where: { $0.id == id }), let m = e.manifest.ablage else { return }
        let passend = inhalt.filter(m.passt)
        guard !passend.isEmpty else {
            NSSound.beep()
            beiHinweis(e.manifest.symbol, L("%@: passt nicht", m.titel))
            return
        }
        guard let l = laeufer[id] else {
            beiHinweis(e.manifest.symbol, L("%@ ist aus oder startet noch", e.manifest.name))
            return
        }
        let items = Self.skriptObjekte(passend)
        Diagnose.notiz("ablage", "Erweiterung \(id): \(items.count) Objekte")
        Ablage.shared.fortschrittBeginn(id, inhalt: passend.map { a -> String in
            switch a { case .link(let u): u.absoluteString; case .text(let t): t; case .datei(let u): u.lastPathComponent }
        }, objekte: passend.compactMap { a -> URL? in
            switch a { case .link(let u), .datei(let u): u; case .text: nil }
        })
        Ablage.shared.auftragBeginn(id, links: platzhalter ? passend.compactMap { if case .link(let u) = $0 { u } else { nil } } : [])
        l.ablegen(items)
    }

    /// In die Ablage gelegt: Links, die eine Erweiterung sofort bearbeitet (Downloader, Manifest `automatic`), gehen
    /// gleich an sie und stehen bis zum Ergebnis als Platzhalter da. Zurück kommt, was normal in die Ablage soll.
    /// Abschaltbar über die Einstellung `start` des Plugins („aktion“ = nur über die Aktion).
    func automatisch(_ inhalt: [Abgelegt]) -> [Abgelegt] {
        var rest = inhalt
        for e in plugins where istAn(e) && laeufer[e.id] != nil {
            guard let m = e.manifest.ablage, m.automatisch != nil else { continue }
            if let s = e.manifest.einstellungen.first(where: { $0.key == "start" }), wert(e, s) == "aktion" { continue }
            var links: [URL] = []
            rest = rest.filter { a in
                guard let u = m.automatischerLink(a) else { return true }
                if !links.contains(u) { links.append(u) }
                return false
            }
            guard !links.isEmpty else { continue }
            Diagnose.notiz("ablage", "automatisch an \(e.id): \(links.count) Links")
            ablegen(e.id, links.map { .link($0) }, platzhalter: true)
        }
        return rest
    }

    /// Was `nische.onDrop` bekommt: `{type: "file", path, name, extension}`, `{type: "link", url, host}`, `{type: "text", text}`
    nonisolated static func skriptObjekte(_ inhalt: [Abgelegt]) -> [[String: Any]] {
        inhalt.map { a in
            switch a {
            case .datei(let u): return ["type": "file", "path": u.path, "name": u.lastPathComponent, "extension": u.pathExtension.lowercased()]
            case .link(let u): return ["type": "link", "url": u.absoluteString, "host": u.host(percentEncoded: false) ?? ""]
            case .text(let t): return ["type": "text", "text": String(t.prefix(100_000))]
            }
        }
    }

    /// Knopf in der geöffneten Ansicht
    func knopf(_ plugin: String, _ knopf: PluginButton) {
        if let u = knopf.url { NSWorkspace.shared.open(u); return }
        laeufer[plugin]?.knopf(knopf.id)
    }

    // MARK: Von außen

    /// `{"id": "…", "leading": …, "trailing": …, "expanded": …}` zeigt oder ändert, `{"id": "…", "end": true}` beendet.
    /// Optional `"peek": {"symbol": …, "text": …, "seconds": 3}`.
    private func vonAussen(_ text: String?) {
        guard let d = text?.data(using: .utf8), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let roh = j["id"] as? String, roh.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil else { return }
        let id = "extern.\(roh)"
        if j["end"] as? Bool == true { setze(id, nil); return }
        setze(id, PluginActivity(j, ordner: nil))
        if let p = j["peek"] as? [String: Any], let t = p["text"] as? String {
            zeigePeek(id, symbol: p["symbol"] as? String, farbe: p["color"] as? String, text: t, dauer: (p["seconds"] as? NSNumber)?.doubleValue ?? 3)
        }
    }

    /// Aufruf `Nische --aktivitaet '<JSON>'`: an die laufende App weiterreichen
    nonisolated static func sende(_ json: String) {
        DistributedNotificationCenter.default().postNotificationName(Notification.Name("de.johann.nische.aktivitaet"), object: json,
                                                                     userInfo: nil, deliverImmediately: true)
    }
}

/// Führt das Skript eines Plugins aus, in einer eigenen Warteschlange: Hängt ein Skript, läuft die Notch weiter.
/// Was das Skript darf, steht in `nische.*` (siehe Plugins.md). Dateien liest und schreibt es nicht, Netz und
/// Programme nur mit dem passenden Recht im Manifest.
final class PluginLaeufer: @unchecked Sendable {
    private let manifest: PluginManifest
    private let ordner: URL
    private let daten: URL
    private let queue: DispatchQueue
    private var ctx: JSContext?
    private var timer: [Int: DispatchSourceTimer] = [:]
    private var naechster = 1
    private var beendet = false
    /// Laufende Programme (yt-dlp, curl …) und Abbruch durch den Nutzer; nur unter `prozessSperre`
    private let prozessSperre = NSLock()
    private var prozesse: [Process] = []
    private var abbruch = false
    private var offeneAuftraege = 0
    /// Ergebnis eines abgebrochenen Auftrags: keine Fehlermeldung
    static let abgebrochen = "\u{1}abgebrochen"

    /// Abbrechen (Richard 17.12.2026: beim Download muss es immer gehen): Alle laufenden Programme bekommen erst
    /// ⌃C (yt-dlp räumt dann auf), nach 1,5 s notfalls das harte Ende; neue starten nicht mehr, bis der Auftrag
    /// zu Ende ist.
    func abbrechen() {
        prozessSperre.lock()
        guard offeneAuftraege > 0 else { prozessSperre.unlock(); return }
        abbruch = true
        let laufend = prozesse
        prozessSperre.unlock()
        for p in laufend where p.isRunning {
            p.interrupt()
            DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { if p.isRunning { p.terminate() } }
        }
    }

    var beiAktivitaet: (@Sendable (Any?) -> Void) = { _ in }
    var beiPeek: (@Sendable (String?, String?, String, Double) -> Void) = { _, _, _, _ in }
    /// `nische.setOptions(key, gruppe, liste)`: Einträge für eine Favoriten-Auswahl (als JSON)
    var beiOptionen: (@Sendable (String, String, Data) -> Void) = { _, _, _ in }
    var beiFehler: (@Sendable (String) -> Void) = { _ in }
    /// Ablage: `nische.progress(anteil, text)` (Anteil nil = unbestimmt), `nische.shelf.add(pfad)`, Ende von `onDrop`
    var beiFortschritt: (@Sendable (Double?, String) -> Void) = { _, _ in }
    var beiAblageDatei: (@Sendable (String) -> Void) = { _ in }
    var beiAblegenFertig: (@Sendable (String?) -> Void) = { _ in }

    private let einstellungen: [String: Any]
    var beiHinweis: (@Sendable (String) -> Void) = { _ in }

    init(manifest: PluginManifest, ordner: URL, daten: URL, einstellungen: [String: Any] = [:]) {
        self.manifest = manifest
        self.ordner = ordner
        self.daten = daten
        self.einstellungen = einstellungen
        queue = DispatchQueue(label: "Nische.Plugin.\(manifest.id)", qos: .utility)
    }

    func starten() { queue.async { self.laden() } }

    func stoppen() {
        queue.async {
            self.beendet = true
            self.timer.values.forEach { $0.cancel() }
            self.timer = [:]
            self.ctx = nil
        }
    }

    /// Objekte aus der Ablage an `nische.onDrop` (über `nische.__drop`, das auf das Versprechen wartet)
    func ablegen(_ items: [[String: Any]]) {
        queue.async {
            guard !self.beendet, let f = self.ctx?.objectForKeyedSubscript("nische")?.objectForKeyedSubscript("__drop"), !f.isUndefined else {
                self.beiAblegenFertig(L("Plugin läuft nicht"))
                return
            }
            self.prozessSperre.lock(); self.offeneAuftraege += 1; self.prozessSperre.unlock()
            f.call(withArguments: [items])
        }
    }

    func knopf(_ id: String) {
        queue.async {
            guard let f = self.ctx?.objectForKeyedSubscript("nische")?.objectForKeyedSubscript("onButton"), !f.isUndefined, !f.isNull else { return }
            f.call(withArguments: [id])
        }
    }

    private func laden() {
        guard let vm = JSVirtualMachine(), let c = JSContext(virtualMachine: vm),
              let quelle = try? String(contentsOf: ordner.appendingPathComponent(manifest.skript), encoding: .utf8) else {
            beiFehler(L("Skript „%@“ fehlt", manifest.skript)); return
        }
        ctx = c
        c.exceptionHandler = { [weak self] _, e in
            let zeile = e?.objectForKeyedSubscript("line")?.toString() ?? "?"
            self?.beiFehler("\(e?.toString() ?? "Fehler") (Zeile \(zeile))")
        }
        guard let n = JSValue(newObjectIn: c) else { return }
        func setze(_ name: String, _ block: Any) { n.setObject(block, forKeyedSubscript: name as NSString) }

        let show: @convention(block) (JSValue) -> Void = { [weak self] v in self?.beiAktivitaet(v.isObject ? v.toObject() : nil) }
        let hide: @convention(block) () -> Void = { [weak self] in self?.beiAktivitaet(nil) }
        let peek: @convention(block) (JSValue, JSValue) -> Void = { [weak self] v, sek in
            let d = v.isObject ? v.toDictionary() : nil
            let text = v.isString ? v.toString() ?? "" : d?["text"] as? String ?? ""
            self?.beiPeek(d?["symbol"] as? String, d?["color"] as? String, text, sek.isNumber ? sek.toDouble() : 3)
        }
        let setOptions: @convention(block) (String, String, JSValue) -> Void = { [weak self] key, gruppe, v in
            guard let liste = v.toArray(), JSONSerialization.isValidJSONObject(liste),
                  let d = try? JSONSerialization.data(withJSONObject: liste), d.count <= 1_048_576 else { return }
            self?.beiOptionen(key, gruppe, d)
        }
        let log: @convention(block) (String) -> Void = { [id = manifest.id] s in Probe.logAnywhere("plugin \(id): \(s)") }
        let open: @convention(block) (String) -> Void = { s in
            guard let u = URL(string: s), ["http", "https"].contains(u.scheme ?? "") else { return }
            DispatchQueue.main.async { NSWorkspace.shared.open(u) }
        }
        let get: @convention(block) (String) -> Any? = { [weak self] k in self?.speicher()[k] }
        let set: @convention(block) (String, JSValue) -> Void = { [weak self] k, v in
            guard let self else { return }
            var s = self.speicher()
            s[k] = v.isUndefined || v.isNull ? nil : v.toObject()
            try? FileManager.default.createDirectory(at: self.daten.deletingLastPathComponent(), withIntermediateDirectories: true)
            if JSONSerialization.isValidJSONObject(s), let d = try? JSONSerialization.data(withJSONObject: s) { try? d.write(to: self.daten, options: .atomic) }
        }
        let http: @convention(block) (String, JSValue, JSValue) -> Void = { [weak self] adresse, opt, cb in self?.http(adresse, opt, cb) }
        let run: @convention(block) (String, JSValue, JSValue, Double, JSValue) -> Void = { [weak self] befehl, args, zeile, frist, cb in
            self?.run(befehl, args, zeile, frist, cb)
        }
        let fortschritt: @convention(block) (Double, String) -> Void = { [weak self] anteil, text in
            self?.beiFortschritt(anteil.isFinite && anteil >= 0 ? min(1, anteil) : nil, String(text.prefix(40)))
        }
        let ablageDazu: @convention(block) (String) -> Void = { [weak self] pfad in self?.beiAblageDatei(pfad) }
        let ablegenFertig: @convention(block) (JSValue) -> Void = { [weak self] e in
            guard let self else { return }
            self.prozessSperre.lock()
            let warAbbruch = self.abbruch
            self.offeneAuftraege = max(0, self.offeneAuftraege - 1)
            if self.offeneAuftraege == 0 { self.abbruch = false }
            self.prozessSperre.unlock()
            self.beiAblegenFertig(warAbbruch ? Self.abgebrochen : e.isNull || e.isUndefined ? nil : e.toString())
        }
        let notify: @convention(block) (String) -> Void = { [weak self] s in self?.beiHinweis(String(s.prefix(80))) }
        let clip: @convention(block) (String) -> Void = { [weak self] s in
            guard self?.manifest.rechte.contains("clipboard") == true else { return }
            DispatchQueue.main.async { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string) }
        }
        // Liest eine Textdatei aus dem eigenen Plugin-Ordner (höchstens 1 MB), sonst nichts
        let read: @convention(block) (String) -> Any? = { [weak self] name in
            guard let self, !name.contains(".."), !name.hasPrefix("/"),
                  let d = try? Data(contentsOf: self.ordner.appendingPathComponent(name)), d.count <= 1_048_576 else { return nil }
            return String(decoding: d, as: UTF8.self)
        }
        setze("show", show); setze("hide", hide); setze("peek", peek); setze("log", log); setze("openURL", open)
        setze("notify", notify); setze("setClipboard", clip); setze("readFile", read); setze("setOptions", setOptions)
        c.setObject(http, forKeyedSubscript: "__http" as NSString)
        c.setObject(run, forKeyedSubscript: "__run" as NSString)
        c.setObject(fortschritt, forKeyedSubscript: "__progress" as NSString)
        c.setObject(ablageDazu, forKeyedSubscript: "__shelfAdd" as NSString)
        c.setObject(ablegenFertig, forKeyedSubscript: "__dropDone" as NSString)
        // Ordner für Ergebnisse: Downloads des Benutzers und ein eigener Ordner je Plugin
        let fm = FileManager.default
        let eigener = Ablage.ordner.appendingPathComponent(manifest.id)
        try? fm.createDirectory(at: eigener, withIntermediateDirectories: true)
        // `NISCHE_DOWNLOADS`: anderer Ordner (nur für `--ablage-test`, damit Tests nichts in Downloads ablegen)
        n.setObject(ProcessInfo.processInfo.environment["NISCHE_DOWNLOADS"]
                    ?? fm.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path ?? NSHomeDirectory() + "/Downloads",
                    forKeyedSubscript: "downloadsDir" as NSString)
        n.setObject(eigener.path, forKeyedSubscript: "tempDir" as NSString)
        n.setObject(NSHomeDirectory(), forKeyedSubscript: "homeDir" as NSString)
        n.setObject(einstellungen, forKeyedSubscript: "settings" as NSString)
        n.setObject(Sprache.englisch ? "en" : "de", forKeyedSubscript: "language" as NSString)
        n.setObject(PluginManifest.appVersion, forKeyedSubscript: "appVersion" as NSString)
        if let speicher = JSValue(newObjectIn: c) {
            speicher.setObject(get, forKeyedSubscript: "get" as NSString)
            speicher.setObject(set, forKeyedSubscript: "set" as NSString)
            n.setObject(speicher, forKeyedSubscript: "storage" as NSString)
        }
        n.setObject(["id": manifest.id, "name": manifest.name, "version": manifest.version], forKeyedSubscript: "plugin" as NSString)
        c.setObject(n, forKeyedSubscript: "nische" as NSString)

        let later: @convention(block) (JSValue, Double, Bool) -> Int = { [weak self] f, ms, wiederholt in self?.plane(f, ms, wiederholt) ?? 0 }
        let clear: @convention(block) (Int) -> Void = { [weak self] id in self?.timer[id]?.cancel(); self?.timer[id] = nil }
        c.setObject(later, forKeyedSubscript: "__later" as NSString)
        c.setObject(clear, forKeyedSubscript: "__clear" as NSString)
        c.evaluateScript("""
        var setTimeout = function (f, ms) { return __later(f, ms || 0, false); };
        var setInterval = function (f, ms) { return __later(f, ms || 0, true); };
        var clearTimeout = __clear, clearInterval = __clear;
        var console = { log: function () { nische.log(Array.prototype.map.call(arguments, String).join(" ")); } };
        console.warn = console.error = console.info = console.log;
        // Aufrufe mit await liefern ein Versprechen
        nische.fetch = function (url, options) {
            return new Promise(function (ok, fehler) {
                __http(url, options || {}, function (e, r) { if (e) { fehler(new Error(e)); } else { ok(r); } });
            });
        };
        nische.run = function (befehl, argumente, options) {
            return new Promise(function (ok, fehler) {
                __run(befehl, argumente || [], (options && options.onOutput) || null, Number((options && options.timeout) || 0),
                      function (e, r) { if (e) { fehler(new Error(e)); } else { ok(r); } });
            });
        };
        // Ablage: Fortschritt der Aktion, fertige Datei in die Ablage legen, Aufträge an nische.onDrop
        nische.progress = function (v, t) {
            __progress(typeof v === "number" && isFinite(v) ? v : -1, t == null ? "" : String(t));
        };
        nische.shelf = { add: function (pfad) { __shelfAdd(String(pfad)); } };
        nische.__drop = function (items) {
            var f = nische.onDrop;
            if (typeof f !== "function") { __dropDone("nische.onDrop fehlt"); return; }
            Promise.resolve().then(function () { return f(items); })
                .then(function () { __dropDone(null); }, function (e) { __dropDone(String((e && e.message) || e)); });
        };
        nische.sleep = function (ms) { return new Promise(function (ok) { setTimeout(ok, Math.max(0, ms || 0)); }); };
        var fetch = function (url, options) {
            return nische.fetch(url, options).then(function (r) {
                return { status: r.status, ok: r.status >= 200 && r.status < 300, url: r.url, headers: r.headers,
                         text: function () { return Promise.resolve(r.text); },
                         json: function () { return Promise.resolve(JSON.parse(r.text)); } };
            });
        };
        """)
        c.evaluateScript(quelle, withSourceURL: ordner.appendingPathComponent(manifest.skript))
    }

    private func speicher() -> [String: Any] {
        ((try? Data(contentsOf: daten)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }) ?? [:]
    }

    private func plane(_ f: JSValue, _ ms: Double, _ wiederholt: Bool) -> Int {
        let id = naechster
        naechster += 1
        let t = DispatchSource.makeTimerSource(queue: queue)
        // Nicht öfter als 20-mal je Sekunde: Die Notch soll nicht von einem Plugin in Atem gehalten werden
        // Obergrenze ~30 Jahre: Riesige Werte aus dem Skript (z. B. 1e300) brächen Dispatch beim Umrechnen in ns ab
        let abstand = min(1e9, max(wiederholt ? 0.05 : 0, ms / 1000))
        t.schedule(deadline: .now() + abstand, repeating: wiederholt ? abstand : .infinity)
        t.setEventHandler { [weak self] in
            guard let self, !self.beendet else { return }
            if !wiederholt { self.timer[id]?.cancel(); self.timer[id] = nil }
            f.call(withArguments: [])
        }
        timer[id] = t
        t.resume()
        return id
    }

    private func antworte(_ cb: JSValue, _ fehler: String?, _ wert: [String: Any]?) {
        queue.async {
            guard !self.beendet, !cb.isUndefined, !cb.isNull else { return }
            cb.call(withArguments: [fehler ?? NSNull(), wert ?? NSNull()])
        }
    }

    private func http(_ adresse: String, _ opt: JSValue, _ cb: JSValue) {
        guard manifest.rechte.contains("network") else { antworte(cb, L("Permission “network” is missing in manifest.json"), nil); return }
        guard let u = URL(string: adresse), ["http", "https"].contains(u.scheme ?? "") else { antworte(cb, L("Adresse ungültig"), nil); return }
        var r = URLRequest(url: u, timeoutInterval: 60)
        let o = opt.isObject ? opt.toDictionary() : nil
        r.httpMethod = o?["method"] as? String ?? "GET"
        r.setValue("Nische/\(PluginManifest.appVersion)", forHTTPHeaderField: "User-Agent")
        for (k, v) in (o?["headers"] as? [String: String]) ?? [:] { r.setValue(v, forHTTPHeaderField: k) }
        if let b = o?["body"] as? String { r.httpBody = b.data(using: .utf8) }
        URLSession.shared.dataTask(with: r) { [weak self] d, antwort, e in
            if let e { self?.antworte(cb, e.localizedDescription, nil); return }
            let h = antwort as? HTTPURLResponse
            var kopf: [String: String] = [:]
            for (k, v) in h?.allHeaderFields ?? [:] { kopf["\(k)".lowercased()] = "\(v)" }
            self?.antworte(cb, nil, ["status": h?.statusCode ?? 0, "url": h?.url?.absoluteString ?? adresse, "headers": kopf,
                                     "text": String(decoding: (d ?? Data()).prefix(20_000_000), as: UTF8.self)])
        }.resume()
    }

    /// `befehl`: Kennung aus `tools`, absoluter Pfad oder ein Name aus den üblichen Ordnern. Keine Shell.
    /// `frist`: höchstens so viele Sekunden (0 = 10 Minuten, höchstens 3 Stunden, z. B. für lange Downloads).
    /// `onOutput` bekommt jede Zeile von stdout und stderr sofort, während das Programm läuft (für Fortschritt).
    private func run(_ befehl: String, _ args: JSValue, _ zeile: JSValue, _ frist: Double, _ cb: JSValue) {
        guard manifest.rechte.contains("run") else { antworte(cb, L("Permission “run” is missing in manifest.json"), nil); return }
        let fm = FileManager.default
        let suchorte = ["/usr/bin", "/bin", "/usr/sbin", "/sbin", "/opt/homebrew/bin", "/usr/local/bin"]
        var pfad: String?
        if manifest.tools.contains(where: { $0.id == befehl }) { pfad = PluginTools.pfad(befehl).path }
        else if befehl.hasPrefix("/") { pfad = befehl }
        else { pfad = suchorte.map { "\($0)/\(befehl)" }.first { fm.isExecutableFile(atPath: $0) } }
        guard let pfad, fm.isExecutableFile(atPath: pfad) else { antworte(cb, L("Programm „%@“ nicht gefunden", befehl), nil); return }
        let liste = (args.isArray ? args.toArray() : [])?.map { "\($0)" } ?? []
        let mitZeilen = !zeile.isUndefined && !zeile.isNull
        let sekunden = frist.isFinite && frist > 0 ? min(frist, 3 * 3600) : 600
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: pfad)
            p.arguments = liste
            var umgebung = ProcessInfo.processInfo.environment
            umgebung["PATH"] = (self.manifest.tools.map { PluginTools.pfad($0.id).deletingLastPathComponent().path } + suchorte).joined(separator: ":")
            p.environment = umgebung
            p.standardInput = FileHandle.nullDevice
            let aus = Pipe(), fehler = Pipe()
            p.standardOutput = aus; p.standardError = fehler

            // Gesammelte Ausgabe (höchstens 1 MB je Strom) und angefangene Zeilen; alles nur unter `sperre`
            let sperre = NSLock()
            var gesammelt = [Data(), Data()]
            var rest = [Data(), Data()]
            let gruppe = DispatchGroup()
            /// Fertige Zeilen (getrennt durch \n oder \r, so kommt auch ein Fortschrittsbalken an) an das Skript
            func zeilen(_ teil: Data, _ k: Int, ende: Bool) {
                sperre.lock()
                if gesammelt[k].count < 1_000_000 { gesammelt[k].append(teil.prefix(1_000_000 - gesammelt[k].count)) }
                guard mitZeilen else { sperre.unlock(); return }
                rest[k].append(teil)
                var fertig: [String] = []
                while let i = rest[k].firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
                    let z = rest[k][rest[k].startIndex..<i]
                    if !z.isEmpty { fertig.append(String(decoding: z, as: UTF8.self)) }
                    rest[k] = Data(rest[k][(i + 1)...])
                }
                if ende, !rest[k].isEmpty { fertig.append(String(decoding: rest[k], as: UTF8.self)); rest[k] = Data() }
                // Ohne Zeilenende nicht endlos sammeln
                if rest[k].count > 65_536 { fertig.append(String(decoding: rest[k], as: UTF8.self)); rest[k] = Data() }
                sperre.unlock()
                guard !fertig.isEmpty else { return }
                self.queue.async {
                    guard !self.beendet else { return }
                    for z in fertig { zeile.call(withArguments: [z]) }
                }
            }
            for (k, pipe) in [aus, fehler].enumerated() {
                gruppe.enter()
                pipe.fileHandleForReading.readabilityHandler = { h in
                    let d = h.availableData
                    if d.isEmpty {
                        h.readabilityHandler = nil
                        zeilen(Data(), k, ende: true)
                        gruppe.leave()
                    } else {
                        zeilen(d, k, ende: false)
                    }
                }
            }
            self.prozessSperre.lock()
            let schonAbgebrochen = self.abbruch
            self.prozessSperre.unlock()
            if schonAbgebrochen {
                aus.fileHandleForReading.readabilityHandler = nil
                fehler.fileHandleForReading.readabilityHandler = nil
                self.antworte(cb, L("Abgebrochen"), nil)
                return
            }
            do { try p.run() } catch {
                aus.fileHandleForReading.readabilityHandler = nil
                fehler.fileHandleForReading.readabilityHandler = nil
                self.antworte(cb, error.localizedDescription, nil)
                return
            }
            self.prozessSperre.lock(); self.prozesse.append(p); self.prozessSperre.unlock()
            // Läuft es länger als erlaubt, wird es beendet
            let ende = DispatchWorkItem { if p.isRunning { p.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + sekunden, execute: ende)
            p.waitUntilExit()
            self.prozessSperre.lock(); self.prozesse.removeAll { $0 === p }; self.prozessSperre.unlock()
            // Etwas Zeit für den Rest der Ausgabe (ein Kindprozess kann die Rohre noch offen halten)
            _ = gruppe.wait(timeout: .now() + 5)
            ende.cancel()
            sperre.lock()
            let o = String(decoding: gesammelt[0], as: UTF8.self), e = String(decoding: gesammelt[1], as: UTF8.self)
            sperre.unlock()
            self.queue.async {
                guard !self.beendet else { return }
                if !cb.isUndefined, !cb.isNull { cb.call(withArguments: [NSNull(), ["code": Int(p.terminationStatus), "stdout": o, "stderr": e]]) }
            }
        }
    }
}
