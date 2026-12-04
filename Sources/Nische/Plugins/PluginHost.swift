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
    /// Aktivitäten je Plugin (auch die von außen, Kennung „extern.<id>“)
    @Published private(set) var aktivitaeten: [String: PluginActivity] = [:]
    @Published private(set) var peek: PluginPeek?

    private var laeufer: [String: PluginLaeufer] = [:]
    /// Zuletzt gemeldet zuerst
    private var reihenfolge: [String] = []
    private var peekEnde: DispatchWorkItem?
    private var peekNummer = 0

    static let ordner = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Nische/Plugins")
    static let datenOrdner = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Nische/Plugin-Daten")

    // MARK: Einstellungen je Plugin

    static func anSchluessel(_ id: String) -> String { "plugin.an.\(id)" }
    static func vorrangSchluessel(_ id: String) -> String { "plugin.vorrang.\(id)" }

    func istAn(_ e: Eintrag) -> Bool {
        UserDefaults.standard.object(forKey: Self.anSchluessel(e.id)) != nil
            ? UserDefaults.standard.bool(forKey: Self.anSchluessel(e.id)) : !e.eingebaut
    }
    /// Vor Musik und KI-Status zeigen
    func vorrang(_ id: String) -> Bool { UserDefaults.standard.bool(forKey: Self.vorrangSchluessel(id)) }

    func setze(_ e: Eintrag, an: Bool) {
        UserDefaults.standard.set(an, forKey: Self.anSchluessel(e.id))
        if an { starte(e) } else { stoppe(e.id) }
        objectWillChange.send()
    }

    // MARK: Was die Notch zeigt

    /// Die Aktivität für die Notch: die mit der Zeile darunter, sonst die zuletzt gemeldete (mit Vorrang zuerst)
    var gezeigt: (id: String, aktivitaet: PluginActivity)? {
        if let p = peek, let a = aktivitaeten[p.plugin] { return (p.plugin, a) }
        let ids = reihenfolge.filter { aktivitaeten[$0] != nil }
        guard let id = ids.first(where: vorrang) ?? ids.first, let a = aktivitaeten[id] else { return nil }
        return (id, a)
    }

    func name(_ id: String) -> String { plugins.first { $0.id == id }?.manifest.name ?? id }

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
        for id in Array(laeufer.keys) { stoppe(id) }
        var liste: [Eintrag] = []
        let fm = FileManager.default
        let orte: [(URL, Bool)] = [(Self.ordner, false)] + (Bundle.main.resourceURL.map { [($0.appendingPathComponent("Plugins"), true)] } ?? [])
        for (ort, eingebaut) in orte {
            for u in ((try? fm.contentsOfDirectory(at: ort, includingPropertiesForKeys: nil)) ?? []).sorted(by: { $0.path < $1.path }) {
                guard let d = try? Data(contentsOf: u.appendingPathComponent("manifest.json")),
                      let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                      let m = PluginManifest(j), !liste.contains(where: { $0.id == m.id }) else { continue }
                liste.append(Eintrag(manifest: m, ordner: u, eingebaut: eingebaut))
            }
        }
        plugins = liste
        for e in liste where istAn(e) { starte(e) }
    }

    private func starte(_ e: Eintrag) {
        stoppe(e.id)
        merke(fehler: nil, e.id)
        let id = e.id, ordner = e.ordner
        let l = PluginLaeufer(manifest: e.manifest, ordner: ordner, daten: Self.datenOrdner.appendingPathComponent("\(id).json"))
        l.beiAktivitaet = { [weak self] roh in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.setze(id, PluginActivity(roh, ordner: ordner)) } }
        }
        l.beiPeek = { [weak self] symbol, text, dauer in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.zeigePeek(id, symbol: symbol, text: text, dauer: dauer) } }
        }
        l.beiFehler = { [weak self] text in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.merke(fehler: text, id) } }
        }
        laeufer[id] = l
        l.starten()
    }

    private func stoppe(_ id: String) {
        laeufer[id]?.stoppen()
        laeufer[id] = nil
        setze(id, nil)
    }

    private func merke(fehler: String?, _ id: String) {
        guard let i = plugins.firstIndex(where: { $0.id == id }), plugins[i].fehler != fehler else { return }
        plugins[i].fehler = fehler
        if let fehler { Probe.log("plugin \(id) fehler: \(fehler)") }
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

    private func zeigePeek(_ id: String, symbol: String?, text: String, dauer: Double) {
        guard aktivitaeten[id] != nil, !text.isEmpty else { return }
        peekNummer += 1
        peek = PluginPeek(plugin: id, symbol: symbol, text: text, nummer: peekNummer)
        peekEnde?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.peek = nil }
        peekEnde = w
        DispatchQueue.main.asyncAfter(deadline: .now() + min(8, max(1.5, dauer)), execute: w)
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
            zeigePeek(id, symbol: p["symbol"] as? String, text: t, dauer: (p["seconds"] as? NSNumber)?.doubleValue ?? 3)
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

    var beiAktivitaet: (@Sendable (Any?) -> Void) = { _ in }
    var beiPeek: (@Sendable (String?, String, Double) -> Void) = { _, _, _ in }
    var beiFehler: (@Sendable (String) -> Void) = { _ in }

    init(manifest: PluginManifest, ordner: URL, daten: URL) {
        self.manifest = manifest
        self.ordner = ordner
        self.daten = daten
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

    func knopf(_ id: String) {
        queue.async {
            guard let f = self.ctx?.objectForKeyedSubscript("nische")?.objectForKeyedSubscript("onButton"), !f.isUndefined, !f.isNull else { return }
            f.call(withArguments: [id])
        }
    }

    private func laden() {
        guard let vm = JSVirtualMachine(), let c = JSContext(virtualMachine: vm),
              let quelle = try? String(contentsOf: ordner.appendingPathComponent(manifest.skript), encoding: .utf8) else {
            beiFehler("Skript „\(manifest.skript)“ fehlt"); return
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
            self?.beiPeek(d?["symbol"] as? String, text, sek.isNumber ? sek.toDouble() : 3)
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
        let run: @convention(block) (String, JSValue, JSValue) -> Void = { [weak self] pfad, args, cb in self?.run(pfad, args, cb) }
        setze("show", show); setze("hide", hide); setze("peek", peek); setze("log", log); setze("openURL", open)
        setze("http", http); setze("run", run)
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
        var fetch = function (url, options) {
            return new Promise(function (ok, fehler) {
                nische.http(url, options || {}, function (e, r) {
                    if (e) { fehler(new Error(e)); return; }
                    ok({ status: r.status, ok: r.status >= 200 && r.status < 300,
                         text: function () { return Promise.resolve(r.text); },
                         json: function () { return Promise.resolve(JSON.parse(r.text)); } });
                });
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
        let abstand = max(wiederholt ? 0.05 : 0, ms / 1000)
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
        guard manifest.rechte.contains("network") else { antworte(cb, "Recht „network“ fehlt im Manifest", nil); return }
        guard let u = URL(string: adresse), ["http", "https"].contains(u.scheme ?? "") else { antworte(cb, "Adresse ungültig", nil); return }
        var r = URLRequest(url: u, timeoutInterval: 20)
        let o = opt.isObject ? opt.toDictionary() : nil
        r.httpMethod = o?["method"] as? String ?? "GET"
        for (k, v) in (o?["headers"] as? [String: String]) ?? [:] { r.setValue(v, forHTTPHeaderField: k) }
        if let b = o?["body"] as? String { r.httpBody = b.data(using: .utf8) }
        URLSession.shared.dataTask(with: r) { [weak self] d, antwort, e in
            if let e { self?.antworte(cb, e.localizedDescription, nil); return }
            self?.antworte(cb, nil, ["status": (antwort as? HTTPURLResponse)?.statusCode ?? 0,
                                     "text": String(decoding: (d ?? Data()).prefix(2_000_000), as: UTF8.self)])
        }.resume()
    }

    private func run(_ pfad: String, _ args: JSValue, _ cb: JSValue) {
        guard manifest.rechte.contains("run") else { antworte(cb, "Recht „run“ fehlt im Manifest", nil); return }
        let liste = (args.isArray ? args.toArray() : [])?.map { "\($0)" } ?? []
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: pfad)
            p.arguments = liste
            let aus = Pipe(), fehler = Pipe()
            p.standardOutput = aus; p.standardError = fehler
            do { try p.run() } catch { self?.antworte(cb, error.localizedDescription, nil); return }
            // Höchstens 15 s
            let ende = DispatchWorkItem { if p.isRunning { p.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + 15, execute: ende)
            let a = aus.fileHandleForReading.readDataToEndOfFile(), f = fehler.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            ende.cancel()
            self?.antworte(cb, nil, ["code": Int(p.terminationStatus),
                                     "stdout": String(decoding: a.prefix(1_000_000), as: UTF8.self),
                                     "stderr": String(decoding: f.prefix(100_000), as: UTF8.self)])
        }
    }
}
