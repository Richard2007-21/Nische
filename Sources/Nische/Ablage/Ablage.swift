import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Ablage in der Notch (Richard 12.12.2026): Dateien, Links und Texte in die Notch ziehen. Oben liegt, was abgelegt
// wurde; unten stehen bis zu fünf Aktionen (AirDrop, Teilen, angeheftete Ordner, Apps, Erweiterungen …). Etwas
// auf eine Aktion ziehen führt sie aus, ein Klick wendet sie auf die ausgewählten Objekte an. Ordner zeigen
// ihren Inhalt nicht an: Sie nehmen nur auf.

/// Ein Objekt in der Ablage: eine Datei (Verweis, nicht kopiert) oder ein Link
struct AblageObjekt: Identifiable, Codable, Equatable, Hashable {
    var id = UUID()
    var url: URL
    var hinzugefuegt = Date()
    /// Gemeinsam abgelegt: Objekte mit derselben Kennung stehen als ein Stapel da (Vorbild: BarDrop „Stapel bilden“)
    var stapel: UUID?
    /// Woher die Datei kam: bei „Kopie“ das Original im Finder (nicht zweimal kopieren), bei „Original“ der Ort,
    /// von dem sie in die Ablage verschoben wurde (dorthin kehrt sie zurück, wenn sie die Ablage ohne Ziel verlässt)
    var original: URL?
    /// „Original“: Die Datei wurde aus dem Finder in die Ablage verschoben (liegt in `Ablage.originale`)
    var verschoben: Bool?

    var istLink: Bool { !url.isFileURL }
    var name: String {
        if istLink { return url.host(percentEncoded: false).map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 } ?? url.absoluteString }
        return FileManager.default.displayName(atPath: url.path)
    }
}

/// Eine Aktion unten in der Ablage
struct AblageAktion: Codable, Identifiable, Hashable {
    enum Art: String, Codable, CaseIterable {
        case airdrop, teilen, mail, nachrichten, zwischenablage, papierkorb, ordner, app
        /// Eine Erweiterung (Plugin mit `actionTitle`), `pfad` ist ihre Kennung
        case erweiterung
    }

    var id = UUID()
    var art: Art
    /// Pfad bei Ordner und App, Kennung bei Erweiterungen
    var pfad: String?

    /// Höchstens so viele Aktionen stehen unten in der Ablage
    static let hoechstens = 5

    static var standard: [AblageAktion] {
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path
        return [AblageAktion(art: .airdrop), AblageAktion(art: .ordner, pfad: downloads), AblageAktion(art: .papierkorb)]
    }

    @MainActor var erweiterung: PluginHost.Eintrag? {
        guard art == .erweiterung, let pfad else { return nil }
        return PluginHost.shared.plugins.first { $0.id == pfad }
    }

    @MainActor var titel: String {
        switch art {
        case .airdrop: return "AirDrop"
        case .teilen: return L("Teilen")
        case .mail: return "Mail"
        case .nachrichten: return L("Nachrichten")
        case .zwischenablage: return L("Kopieren")
        case .papierkorb: return L("Papierkorb")
        case .erweiterung: return erweiterung.map { $0.manifest.ablage?.titel ?? $0.manifest.name } ?? L("Erweiterung")
        case .ordner, .app:
            guard let pfad else { return art == .ordner ? L("Ordner") : "App" }
            let name = FileManager.default.displayName(atPath: pfad)
            return art == .app ? (name as NSString).deletingPathExtension : name
        }
    }

    /// Hinweis, was beim Ablegen passiert
    @MainActor var hilfe: String {
        switch art {
        case .airdrop: return L("Per AirDrop senden")
        case .teilen: return L("Mit einer beliebigen App teilen")
        case .mail: return L("Als E-Mail-Anhang senden")
        case .nachrichten: return L("Per Nachrichten senden")
        case .zwischenablage: return L("In die Zwischenablage kopieren")
        case .papierkorb: return L("In den Papierkorb legen")
        case .ordner: return L("In „%@“ verschieben", titel)
        case .app: return L("Mit %@ öffnen", titel)
        case .erweiterung: return erweiterung?.manifest.beschreibung ?? L("Erweiterung ausführen")
        }
    }

    /// Echte Symbole des Systems: AirDrop, Mail, Nachrichten, Papierkorb, Ordner und Apps. nil: eigene Kachel.
    @MainActor var systemBild: NSImage? {
        switch art {
        case .airdrop: return NSSharingService(named: .sendViaAirDrop)?.image
        case .mail: return Self.appSymbol("com.apple.mail")
        case .nachrichten: return Self.appSymbol("com.apple.MobileSMS")
        case .papierkorb: return NSImage(named: TrashState.shared.isFull ? NSImage.trashFullName : NSImage.trashEmptyName)
        case .ordner, .app:
            guard let pfad, FileManager.default.fileExists(atPath: pfad) else { return nil }
            return NSWorkspace.shared.icon(forFile: pfad)
        case .teilen, .zwischenablage, .erweiterung: return nil
        }
    }

    @MainActor var symbol: String {
        switch art {
        case .airdrop: return "dot.radiowaves.up.forward"
        case .teilen: return "square.and.arrow.up"
        case .mail: return "envelope.fill"
        case .nachrichten: return "message.fill"
        case .zwischenablage: return "doc.on.clipboard.fill"
        case .papierkorb: return "trash.fill"
        case .ordner: return "folder.fill"
        case .app: return "app.fill"
        case .erweiterung: return erweiterung?.manifest.symbol ?? "puzzlepiece.extension.fill"
        }
    }

    private static func appSymbol(_ bundleID: String) -> NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    /// Nimmt die Aktion diese Art von Inhalt? Erweiterungen sagen im Manifest, was sie wollen (`match`).
    @MainActor func nimmt(dateien: Bool, links: Bool, text: Bool) -> Bool {
        switch art {
        case .erweiterung:
            guard let a = erweiterung?.manifest.ablage else { return false }
            return (dateien && a.dateien != nil) || (links && a.links != nil) || (text && (a.text || a.links != nil))
        case .zwischenablage, .teilen, .mail, .nachrichten: return true
        case .airdrop: return dateien || links
        case .ordner, .app, .papierkorb: return dateien
        }
    }
}

/// Was beim Ablegen ankommt
enum Abgelegt {
    case datei(URL)
    case link(URL)
    case text(String)
}

@MainActor
final class Ablage: ObservableObject {
    static let shared = Ablage()

    @Published private(set) var objekte: [AblageObjekt] = []
    @Published private(set) var aktionen: [AblageAktion] = []
    @Published var auswahl = Set<UUID>()
    /// Geöffneter Stapel: Die Ablage zeigt nur seine Objekte (Doppelklick öffnet, ⌘↑ oder esc verlässt ihn)
    @Published var offenerStapel: UUID?
    /// Tastatur: wo die Auswahl mit ⇧ beginnt und wo sie gerade steht (Kennung eines Objekts oder Stapels)
    var auswahlAnker: UUID?
    var auswahlFokus: UUID?
    /// Widerrufen und Wiederholen (⌘Z, ⇧⌘Z): Stände der Objekte
    var rueckgaengigListe: [[AblageObjekt]] = []
    var wiederholenListe: [[AblageObjekt]] = []
    /// Dateien, die Nische woandershin gelegt hat (zurück an ihren Ort, in den Papierkorb): alter Ort → neuer Ort.
    /// Damit holt Widerrufen sie wieder.
    var verlegt: [URL: URL] = [:]
    /// Gerade wird etwas über den Bildschirm gezogen (Datei, Link, Text): Die Ablage-Seite steht bereit
    @Published var ziehen = false {
        didSet { if !ziehen { ziehAnheften = nil; ziehGelesen = -1 } }
    }
    /// Eben abgelegt, die Dateien werden noch gelesen: Die leere Fläche zeigt so lange keinen Hinweis (sonst blitzte
    /// „Dateien hierher ziehen“ kurz auf, bevor das Abgelegte erschien)
    /// Stand der Wahltaste beim Loslassen über einem Ziel (bis das Abgelegte gelesen und verarbeitet ist)
    var wahltasteBeimLoslassen: Bool?
    @Published var ablegenLaeuft = false {
        didSet {
            guard ablegenLaeuft else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.ablegenLaeuft = false }
        }
    }
    /// Ein Objekt wird gerade aus der Ablage herausgezogen: Es steht blass da, bis das Ziehen endet
    @Published var rausGezogen: UUID?
    /// Weitere ausgewählte Objekte, die beim Herausziehen mitkommen
    @Published var rausMit = Set<UUID>()
    /// Setzt der NotchController: beim Herausziehen die Notch unter das Zeigerbild legen (sonst liegt die Datei
    /// unter der Notch, bis sie deren Rand verlässt) und am Ende wieder nach oben
    var beiRausziehen: () -> Void = {}

    /// Wird genau ein Ordner oder eine App gezogen: so ließe er sich unten anheften
    @Published private(set) var ziehAnheften: AblageAktion?
    /// Stand der Zwischenablage fürs Ziehen, zu dem zuletzt gelesen wurde
    private var ziehGelesen = -1
    /// Zuletzt abgelegt: Die kleine Anzeige in der Notch erscheint kurz (Einstellung „Nach dem Ablegen zeigen“)
    @Published private(set) var hinweis = false
    private var hinweisWeg: DispatchWorkItem?

    /// Läuft eine Erweiterung: Anteil (nil = unbestimmt) und Text, je Kennung der Erweiterung
    struct Fortschritt: Equatable {
        var anteil: Double?
        var text: String
        var auftraege: Int
        /// Website des Links, den die Erweiterung bearbeitet (Downloader: YouTube rot, TikTok türkis …)
        var quelle: DownloadQuelle? = nil
        /// Datei ist da: Ring wird weiß, ein Haken zeichnet sich (wie bei den Downloads), erst dann kommt die Datei
        var fertig = false
    }
    @Published private(set) var fortschritt: [String: Fortschritt] = [:]
    /// So lange steht der Haken, bevor die fertige Datei ihren Platz einnimmt (Richard 17.12.2026)
    static let hakenDauer: TimeInterval = 1.3
    /// Bis wann bei einer Erweiterung noch ein Haken steht; Ende des Auftrags wartet so lange
    private var hakenBis: [String: Date] = [:]
    private func nachHaken(_ plugin: String, _ tun: @escaping () -> Void) {
        let rest = hakenBis[plugin].map { $0.timeIntervalSinceNow } ?? 0
        if rest <= 0 { tun(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + rest) { tun() }
    }
    /// Objekte (Link oder Datei), die eine Erweiterung gerade bearbeitet: In ihrer Kachel steht der Ladering,
    /// nicht auf dem Symbol der Aktion (Richard 17.12.2026)
    @Published private(set) var inArbeit: [String: Set<URL>] = [:]

    /// Fortschritt der Erweiterung, die dieses Objekt gerade bearbeitet
    func lauf(fuer url: URL) -> Fortschritt? {
        inArbeit.first { $0.value.contains(url) }.flatMap { fortschritt[$0.key] }
    }

    /// Ein Link, den eine Erweiterung gerade lädt: steht als Kachel mit Ring in der Ablage, bis die Datei da ist
    struct Platzhalter: Identifiable, Equatable {
        let id = UUID()
        let plugin: String
        let url: URL
    }
    @Published private(set) var platzhalter: [Platzhalter] = []
    /// Aufträge je Erweiterung in der Reihenfolge ihres Starts, je Auftrag seine Platzhalter
    private var auftraege: [String: [[UUID]]] = [:]

    /// Für Teilen: Ansicht und Stelle in Bildschirmkoordinaten, an der die Auswahl der Dienste erscheint
    var anker: (() -> (NSView, NSRect)?)?

    private static let objekteSchluessel = "ablageObjekte"
    private static let aktionenSchluessel = "ablageAktionen"

    /// Eigener Ordner für abgelegte Texte und Bilder ohne Datei (aus dem Browser)
    /// `NISCHE_ABLAGE_ORDNER`: anderer Ordner (nur für `--ablage-test`)
    nonisolated static let ordner = ProcessInfo.processInfo.environment["NISCHE_ABLAGE_ORDNER"].map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Nische/Ablage")

    private init() {
        if let d = UserDefaults.standard.data(forKey: Self.objekteSchluessel) {
            if let l = try? JSONDecoder().decode([AblageObjekt].self, from: d) {
                // Was es nicht mehr gibt (gelöscht, verschoben), fällt heraus
                objekte = l.filter { $0.istLink || FileManager.default.fileExists(atPath: $0.url.path) }
            } else {
                // Nicht lesbar: Rohdaten sichern und in dieser Sitzung nichts aufräumen
                ladenFehlgeschlagen = true
                UserDefaults.standard.set(d, forKey: Self.objekteSchluessel + "Sicherung")
                Diagnose.notiz("ablage", "Gespeicherte Objekte nicht lesbar, gesichert")
            }
        }
        if let d = UserDefaults.standard.data(forKey: Self.aktionenSchluessel),
           let l = try? JSONDecoder().decode([AblageAktion].self, from: d) {
            aktionen = l
        } else {
            aktionen = AblageAktion.standard
        }
        // Alte Kopien und Bilder, die keiner mehr braucht, gleich beim Start weg; dann jede Minute nachsehen
        originaleRetten()
        aufraeumen(sofort: true)
        autoEntfernen()
        takt = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            MainActor.assumeIsolated {
                Ablage.shared.autoEntfernen()
                Ablage.shared.verwaisteEntfernen()
                Ablage.shared.aufraeumen(sofort: false)
            }
        }
        DispatchQueue.main.async { Ablage.shared.bildschirmfotosPruefen() }
    }
    private var takt: Timer?
    /// Die gespeicherte Liste ließ sich beim Start nicht lesen (dann räumt Nische nichts auf)
    var ladenFehlgeschlagen = false

    // MARK: Objekte

    var anzahl: Int { objekte.count }

    /// `ausFinder`: von außen hineingezogen (bei „Kopie“ wird kopiert); Ergebnisse von Erweiterungen und
    /// Bildschirmfotos nicht
    /// `hinweis`: kurz klein in der Notch zeigen (Vorschau und Anzahl); nicht bei fertigen Downloads einer Erweiterung
    func hinzufuegen(_ neu: [Abgelegt], statt platz: UUID? = nil, ausFinder: Bool = false, hinweis: Bool = true) {
        defer { ablegenLaeuft = false }
        // Dateien aus dem Finder (Richard 16.12.2026): „Original“ verschiebt sie in die Ablage, im Finder sind sie
        // dann weg; „Kopie“ legt eine Kopie hinein, das Original bleibt
        var urls: [(URL, URL?, Bool)] = []
        let kopie = Pref.string(Pref.ablageFinder) == "kopie"
        // Woher schon etwas in der Ablage liegt (auch aus diesem Ablegen): nicht zweimal kopieren
        var schonKopiert = Set(objekte.filter { $0.verschoben != true }.compactMap(\.original))
        for a in neu {
            switch a {
            // Nur Dateien, die es gibt (ein Programm kann einen falschen Pfad liefern)
            case .datei(let u):
                guard FileManager.default.fileExists(atPath: u.path) else { continue }
                if ausFinder, !Self.imEigenenOrdner(u) {
                    guard schonKopiert.insert(u.standardizedFileURL).inserted else { continue }
                    if kopie {
                        if let k = Self.kopieren(u) { urls.append((k, u.standardizedFileURL, false)) }
                    } else if Self.nurKopieren(u) {
                        // Aus einem temporären Ordner oder dem einer App: kopieren statt verschieben
                        if let k = Self.kopieren(u) { urls.append((k, u.standardizedFileURL, false)) }
                    } else if let v = Self.hineinVerschieben(u) {
                        urls.append((v, u.standardizedFileURL, true))
                    } else {
                        // Geht nicht (anderes Laufwerk, schreibgeschützt): nur merken, wo sie liegt
                        urls.append((u, nil, false))
                    }
                } else if u.standardizedFileURL.path.hasPrefix(Self.originale.standardizedFileURL.path + "/") {
                    // Liegt schon in Originale (⌘C und ⌘V, aus dem Finder zurückgezogen): bleibt ein Original mit Herkunft
                    urls.append((u, Self.gemerkterOrt(u), true))
                } else {
                    urls.append((u, nil, false))
                }
            case .link(let u): urls.append((u, nil, false))
            case .text(let t): if let u = Self.textSichern(t) { urls.append((u, nil, false)) }
            }
        }
        let vorhanden = Set(objekte.map(\.url))
        var dazu = urls.filter { !vorhanden.contains($0.0) }
            .map { AblageObjekt(url: $0.0, original: $0.1, verschoben: $0.2 ? true : nil) }
        // Ab so vielen gemeinsam abgelegten Objekten ein Stapel (Einstellung „Stapel bilden“)
        let ab = Int(Pref.double(Pref.ablageStapel))
        if let st = offenerStapel, objekte.contains(where: { $0.stapel == st }), platz == nil {
            // Im geöffneten Stapel abgelegt: kommt in diesen Stapel (sonst verschwände es aus dem Blick)
            for i in dazu.indices { dazu[i].stapel = st }
        } else if ab >= 2, dazu.count >= ab {
            let st = UUID()
            for i in dazu.indices { dazu[i].stapel = st }
        }
        guard !dazu.isEmpty else {
            if let platz { withAnimation(.easeOut(duration: 0.25)) { platzhalter.removeAll { $0.id == platz } } }
            return
        }
        merken()
        withAnimation(.spring(duration: 0.35, bounce: 0.15)) {
            objekte.append(contentsOf: dazu)
            if let platz { platzhalter.removeAll { $0.id == platz } }
        }
        sichern()
        Diagnose.notiz("ablage", "\(dazu.count) abgelegt, jetzt \(objekte.count)")
        if hinweis { zeigeHinweis() }
    }

    /// Nur für die Bildprüfung: Objekte setzen, ohne sie zu speichern
    // MARK: Einheiten (Objekte und Stapel) in der Reihe

    /// Was nebeneinander steht: einzelne Objekte und Stapel (Objekte mit derselben Stapel-Kennung, bei „Stapel
    /// bilden: Nie“ alles einzeln). In einem geöffneten Stapel nur seine Objekte, einzeln.
    func einheiten() -> [(id: UUID, objekte: [AblageObjekt])] {
        if let st = offenerStapel {
            let l = objekte.filter { $0.stapel == st }
            if l.count >= 2 { return l.map { ($0.id, [$0]) } }
        }
        let stapelAn = Pref.double(Pref.ablageStapel) >= 2
        var gruppen: [UUID: [AblageObjekt]] = [:]
        for o in objekte { if let st = o.stapel { gruppen[st, default: []].append(o) } }
        var r: [(id: UUID, objekte: [AblageObjekt])] = [], gesehen = Set<UUID>()
        for o in objekte {
            if stapelAn, let st = o.stapel, let g = gruppen[st], g.count >= 2 {
                if gesehen.insert(st).inserted { r.append((st, g)) }
            } else {
                r.append((o.id, [o]))
            }
        }
        return r
    }

    func fuerRender(_ urls: [URL], gewaehlt: [Int] = [], stapelAb: Int? = nil) {
        let st = UUID()
        objekte = urls.enumerated().map { i, u in AblageObjekt(url: u, stapel: stapelAb.map { i >= $0 ? st : nil } ?? nil) }
        auswahl = Set(gewaehlt.compactMap { objekte.indices.contains($0) ? objekte[$0].id : nil })
    }

    func entfernen(_ id: UUID) {
        // Ein Stapel geht als Ganzes
        herausnehmen(Set(objekte.filter { $0.id == id || $0.stapel == id }.map(\.id)))
    }

    /// Objekte aus der Ablage nehmen. Verschobene Originale, die noch in der Ablage liegen (nicht herausgezogen,
    /// sondern entfernt, geleert oder nur in eine App kopiert), kehren an ihren alten Ort zurück: Nische löscht nie
    /// eine Datei des Nutzers.
    @discardableResult
    /// `spaeter`: Eine App hat die Datei eben bekommen und liest sie vielleicht noch (Hochladen, Teilen): verschobene
    /// Originale erst nach zwei Minuten zurücklegen. Schlägt das Zurücklegen fehl, bleibt das Objekt in der Ablage.
    func herausnehmen(_ ids: Set<UUID>, spaeter: Bool = false, still: Bool = false) -> [URL] {
        let weg = objekte.filter { ids.contains($0.id) }
        guard !weg.isEmpty else { return [] }
        // Erst die Dateien: Was sich nicht zurücklegen lässt, bleibt an seinem Platz in der Ablage (nie eine Datei
        // verstecken). Wo die Dateien danach liegen, in der Reihenfolge der Ablage.
        var orte: [URL] = [], bleibt = Set<UUID>(), neueOrte: [URL: URL] = [:]
        for o in weg {
            guard o.verschoben == true, FileManager.default.fileExists(atPath: o.url.path) else { orte.append(o.url); continue }
            if spaeter {
                orte.append(o.url)
                spaeterZurueck(o)
            } else if let neu = Self.zurueckLegen(o) {
                neueOrte[o.url] = neu
                orte.append(neu)
            } else {
                bleibt.insert(o.id)
                orte.append(o.url)
            }
        }
        if !bleibt.isEmpty, !still { NSSound.beep() }
        let raus = Set(weg.map(\.id)).subtracting(bleibt)
        guard !raus.isEmpty else { return orte }
        merken()
        verlegt.merge(neueOrte) { _, neu in neu }
        withAnimation(.spring(duration: 0.3, bounce: 0.1)) { objekte.removeAll { raus.contains($0.id) } }
        auswahl.subtract(raus)
        // Ein offener Stapel mit weniger als zwei Objekten ist keiner mehr: zurück zur ganzen Ablage
        if let st = offenerStapel, objekte.filter({ $0.stapel == st }).count < 2 { offenerStapel = nil }
        sichern()
        return orte
    }

    /// Eine App hat die Datei eben bekommen und liest sie vielleicht noch (Hochladen, AirDrop, Teilen): ein
    /// verschobenes Original erst nach zehn Minuten zurücklegen. Jedes Original hat einen eigenen Platz in
    /// `Originale`, also kann inzwischen keine andere Datei dort liegen. Beendet sich Nische vorher, holt
    /// `originaleRetten` es beim nächsten Start heim.
    private func spaeterZurueck(_ o: AblageObjekt) {
        DispatchQueue.main.asyncAfter(deadline: .now() + (Self.test ? 0.3 : 600)) {
            // Inzwischen wieder in der Ablage (Widerrufen, wieder abgelegt)? Dann bleibt sie
            guard !Ablage.shared.objekte.contains(where: { $0.url.standardizedFileURL == o.url.standardizedFileURL }) else { return }
            if let neu = Self.zurueckLegen(o) { Ablage.shared.verlegt[o.url] = neu }
        }
    }

    /// Stand für Widerrufen merken (höchstens 30)
    func merken() {
        rueckgaengigListe.append(objekte)
        if rueckgaengigListe.count > 30 { rueckgaengigListe.removeFirst() }
        wiederholenListe = []
    }

    /// Objekte direkt setzen (Widerrufen, Tastatur); Dateien holt `AblageTasten` vorher an ihren Platz
    func setzeObjekte(_ l: [AblageObjekt]) {
        withAnimation(.spring(duration: 0.3, bounce: 0.1)) { objekte = l }
        auswahl = auswahl.intersection(Set(l.map(\.id)))
        if let st = offenerStapel, l.filter({ $0.stapel == st }).count < 2 { offenerStapel = nil }
        sichern()
    }

    /// Zwischenablage für Kopieren, Ausschneiden, Einsetzen (der Selbsttest nimmt eine eigene, nie die des Nutzers)
    static var zwischenablage = NSPasteboard.general
    /// Selbsttest: keine Fenster (Umbenennen nach „Neuer Ordner“), Aufräumen auch ohne die echte App
    static var test = false
    /// Downloads (Ersatzort beim Zurücklegen); `NISCHE_DOWNLOADS` lenkt im Test um
    nonisolated static var downloads: URL? {
        ProcessInfo.processInfo.environment["NISCHE_DOWNLOADS"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
    }

    /// Was Nische selbst anlegt (Kopien, Texte, Bilder aus dem Web, Duplikate, neue Ordner): nur hier räumt sie auf
    nonisolated static var eigene: URL { ordner.appendingPathComponent("Eigene", isDirectory: true) }

    /// Ordner für verschobene Originale: wird nie aufgeräumt
    nonisolated static var originale: URL { ordner.appendingPathComponent("Originale", isDirectory: true) }

    /// „Original“: Datei aus dem Finder in die Ablage verschieben (nur auf demselben Laufwerk, sonst nil)
    private static func hineinVerschieben(_ u: URL) -> URL? {
        let fm = FileManager.default
        try? fm.createDirectory(at: originale, withIntermediateDirectories: true)
        let a = try? u.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        let b = try? originale.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        guard a != nil, a == b, fm.isDeletableFile(atPath: u.path) else { return nil }
        // Eigener Platz je Original (Originale/<Kennung>/Name): Kein Pfad wird zweimal benutzt, Widerrufen und spätes
        // Zurücklegen können so nie die Datei eines anderen Originals erwischen
        let fach = originale.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? fm.createDirectory(at: fach, withIntermediateDirectories: true)
        let ziel = fach.appendingPathComponent(u.lastPathComponent)
        do {
            try fm.moveItem(at: u, to: ziel)
            merkeOriginal(ziel, u)
            Diagnose.notiz("ablage", "Original in die Ablage verschoben")
            return ziel
        } catch {
            try? fm.removeItem(at: fach)
            Diagnose.notiz("ablage", "Verschieben: \(error.localizedDescription)")
            return nil
        }
    }

    /// Temporäre Ordner und Ordner von Apps (Mail-Anhänge, Vorschaubild eines Bildschirmfotos): von dort nie
    /// verschieben, sonst käme die Datei beim Entfernen an einen Ort zurück, den das System aufräumt
    static func nurKopieren(_ u: URL) -> Bool {
        let p = u.resolvingSymlinksInPath().standardizedFileURL.path
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().path
        if p.hasPrefix("/private/var/folders/") || p.hasPrefix("/var/folders/") || p.hasPrefix(tmp) { return true }
        // /tmp: der Selbsttest arbeitet dort, darum nur in der echten App
        if !test, p.hasPrefix("/private/tmp/") { return true }
        return p.hasPrefix(home + "/Library/") && !p.hasPrefix(home + "/Library/Mobile Documents/")
    }

    /// Ein verschobenes Original zurück an seinen alten Ort (gibt es den Ordner nicht mehr: in die Downloads)
    @discardableResult
    static func zurueckLegen(_ o: AblageObjekt) -> URL? {
        let fm = FileManager.default
        guard o.url.isFileURL, fm.fileExists(atPath: o.url.path),
              o.url.standardizedFileURL.path.hasPrefix(originale.standardizedFileURL.path + "/") else { return nil }
        var ordner = o.original?.deletingLastPathComponent()
        var istOrdner: ObjCBool = false
        if ordner.map({ !fm.fileExists(atPath: $0.path, isDirectory: &istOrdner) || !istOrdner.boolValue }) ?? true {
            ordner = downloads
        }
        guard let ordner else { return nil }
        // Der jetzige Name (vielleicht in der Ablage umbenannt)
        let name = o.url.lastPathComponent
        for ort in [ordner, downloads].compactMap({ $0 }) {
            let ziel = freierName(ort.appendingPathComponent(name))
            do {
                try fm.moveItem(at: o.url, to: ziel)
                vergissOriginal(o.url)
                // Das eigene Fach in Originale ist jetzt leer
                let fach = o.url.deletingLastPathComponent()
                if fach.standardizedFileURL != originale.standardizedFileURL,
                   (try? fm.contentsOfDirectory(atPath: fach.path))?.filter({ $0 != ".DS_Store" }).isEmpty == true {
                    try? fm.removeItem(at: fach)
                }
                Diagnose.notiz("ablage", ort == ordner ? "Original zurückgelegt" : "Original in die Downloads gelegt")
                return ziel
            } catch {
                // Alter Ort nicht beschreibbar: als Nächstes die Downloads
                Diagnose.notiz("ablage", "Zurücklegen: \(error.localizedDescription)")
            }
        }
        return nil
    }

    /// Woher die Dateien in `Originale` stammen (Pfad dort → alter Ort), gespeichert: So findet jede Datei auch nach
    /// einem Absturz oder Beenden mitten im Warten wieder heim (`originaleRetten`)
    private static let orteSchluessel = "ablageOriginalOrte"
    static func merkeOriginal(_ inAblage: URL, _ alt: URL?) {
        var m = UserDefaults.standard.dictionary(forKey: orteSchluessel) as? [String: String] ?? [:]
        m[inAblage.standardizedFileURL.path] = alt?.standardizedFileURL.path
        UserDefaults.standard.set(m, forKey: orteSchluessel)
    }
    static func gemerkterOrt(_ inAblage: URL) -> URL? {
        let m = UserDefaults.standard.dictionary(forKey: orteSchluessel) as? [String: String] ?? [:]
        return m[inAblage.standardizedFileURL.path].map { URL(fileURLWithPath: $0) }
    }
    static func vergissOriginal(_ inAblage: URL) {
        var m = UserDefaults.standard.dictionary(forKey: orteSchluessel) as? [String: String] ?? [:]
        m[inAblage.standardizedFileURL.path] = nil
        UserDefaults.standard.set(m, forKey: orteSchluessel)
    }

    /// Beim Start: Dateien in `Originale`, zu denen kein Objekt mehr gehört, an ihren alten Ort (sonst Downloads)
    func originaleRetten() {
        guard Self.test || (Bundle.main.bundleIdentifier == "de.johann.nische" && ProcessInfo.processInfo.environment["NISCHE_ABLAGE_ORDNER"] == nil) else { return }
        let fm = FileManager.default
        guard let oben = try? fm.contentsOfDirectory(at: Self.originale, includingPropertiesForKeys: nil) else { return }
        let gebraucht = Set(objekte.map { $0.url.standardizedFileURL.path })
        let m = UserDefaults.standard.dictionary(forKey: Self.orteSchluessel) as? [String: String] ?? [:]
        // Je Original ein Fach (Originale/<Kennung>/Name); ältere liegen direkt in Originale
        var inhalt: [URL] = []
        for e in oben where e.lastPathComponent != ".DS_Store" {
            if UUID(uuidString: e.lastPathComponent) != nil {
                let drin = ((try? fm.contentsOfDirectory(at: e, includingPropertiesForKeys: nil)) ?? []).filter { $0.lastPathComponent != ".DS_Store" }
                if drin.isEmpty { try? fm.removeItem(at: e) }
                inhalt += drin
            } else {
                inhalt.append(e)
            }
        }
        for u in inhalt where !gebraucht.contains(u.standardizedFileURL.path) {
            let alt = m[u.standardizedFileURL.path].map { URL(fileURLWithPath: $0) }
            if Self.zurueckLegen(AblageObjekt(url: u, original: alt, verschoben: true)) != nil {
                Diagnose.notiz("ablage", "Verwaistes Original zurückgelegt")
            }
        }
    }

    /// Objekte eines Stapels (oder das eine Objekt)
    func mitglieder(_ id: UUID) -> [AblageObjekt] { objekte.filter { $0.id == id || $0.stapel == id } }

    /// Stapel auflösen: Die Objekte stehen wieder einzeln da
    func aufloesen(_ stapel: UUID) {
        merken()
        if offenerStapel == stapel { offenerStapel = nil }
        withAnimation(.spring(duration: 0.35, bounce: 0.15)) {
            for i in objekte.indices where objekte[i].stapel == stapel { objekte[i].stapel = nil }
        }
        sichern()
    }

    /// Alle Objekte eines Stapels aus- oder abwählen
    func stapelWaehlen(_ stapel: UUID) {
        let ids = Set(mitglieder(stapel).map(\.id))
        if ids.isSubset(of: auswahl) { auswahl.subtract(ids) } else { auswahl.formUnion(ids) }
    }

    /// Herausziehen ist zu Ende (AppKit meldet es, auch nach der Rückkehr-Animation): `ids` die gezogenen Objekte,
    /// `punkt` wo losgelassen (Bildschirm), `ergebnis` was das Ziel getan hat (leer = abgelehnt oder abgebrochen).
    /// Bei „Nach Herausziehen entfernen“ und außerhalb der Notch nimmt die Ablage sie heraus.
    func rausEnde(_ ids: Set<UUID>, punkt: NSPoint, ergebnis: NSDragOperation) {
        rausMit = []
        // Hat der Finder die Datei verschoben, gibt es sie hier nicht mehr: dann ist sie draußen
        defer { verwaisteEntfernen() }
        let draussen = !(istUeberNotch?(punkt) ?? false)
        guard ergebnis != [], draussen, ["rausziehen", "beides"].contains(Pref.string(Pref.ablageNachVerwenden)) else { return }
        let noch = Set(objekte.filter { ids.contains($0.id) }.map(\.id))
        guard !noch.isEmpty else { return }
        Diagnose.notiz("ablage", "Herausgezogen, nach dem Verwenden entfernt")
        // Noch da heißt: Das Ziel hat nur kopiert oder liest (App, Hochladen); Originale erst später zurücklegen
        herausnehmen(noch, spaeter: true)
    }
    /// Setzt der NotchController: Liegt dieser Bildschirmpunkt über der Notch (dort Loslassen zählt nicht als Verwenden)?
    var istUeberNotch: ((NSPoint) -> Bool)?

    /// „Automatisch entfernen“: was länger als eingestellt drinliegt, fällt heraus
    func autoEntfernen() {
        let dauer = Pref.double(Pref.ablageAutoEntfernen)
        guard dauer > 0 else { return }
        let grenze = Date().addingTimeInterval(-dauer)
        let alt = Set(objekte.filter { $0.hinzugefuegt < grenze }.map(\.id))
        guard !alt.isEmpty else { return }
        herausnehmen(alt, still: true)
        Diagnose.notiz("ablage", "\(alt.count) automatisch entfernt")
    }

    /// Liegt die Datei im eigenen Ordner der Ablage (Kopien, Texte, Bilder aus dem Web)?
    nonisolated static func imEigenenOrdner(_ u: URL) -> Bool {
        u.standardizedFileURL.path.hasPrefix(ordner.standardizedFileURL.path + "/")
    }

    /// „Kopie“: Datei oder Ordner in den eigenen Ordner kopieren (auf APFS ein Klon, also sofort und ohne Platz)
    private static func kopieren(_ u: URL) -> URL? {
        try? FileManager.default.createDirectory(at: eigene, withIntermediateDirectories: true)
        let ziel = freierName(eigene.appendingPathComponent(u.lastPathComponent))
        do { try FileManager.default.copyItem(at: u, to: ziel); return ziel } catch {
            Diagnose.notiz("ablage", "Kopie: \(error.localizedDescription)")
            return nil
        }
    }

    /// Dateien im eigenen Ordner, die kein Objekt mehr braucht (Kopien, Texte, Bilder), löschen: beim Start sofort,
    /// sonst erst 30 Minuten nachdem sie verwaist sind (eine App, auf die man sie gezogen hat, liest sie vielleicht
    /// noch). Nur Nisches eigener Ordner, nie Dateien im Finder.
    private var verwaistSeit: [String: Date] = [:]
    func aufraeumen(sofort: Bool) {
        // Nur die echte App räumt auf: Bildprüfung und Tests (eigenes Programm, andere Einstellungen) kennen die
        // Objekte der App nicht und hielten sonst alles für verwaist
        guard Self.test || (Bundle.main.bundleIdentifier == "de.johann.nische" && ProcessInfo.processInfo.environment["NISCHE_ABLAGE_ORDNER"] == nil) else { return }
        // Ließ sich die gespeicherte Liste nicht lesen, weiß Nische nicht, was gebraucht wird: nichts anfassen
        guard !ladenFehlgeschlagen else { return }
        let fm = FileManager.default
        // Nur der Unterordner „Eigene“ (Kopien, Texte, Bilder, Duplikate): Originale, Ordner der Erweiterungen und
        // alles andere im Ordner der Ablage bleibt unberührt
        guard let inhalt = try? fm.contentsOfDirectory(at: Self.eigene, includingPropertiesForKeys: nil) else { return }
        let gebraucht = Set(objekte.filter { $0.url.isFileURL }.map { $0.url.standardizedFileURL.path })
        // Ausgeschnitten oder kopiert und noch nicht eingesetzt: bleibt
        let inZwischenablage = Set((Self.zwischenablage.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [])
            .map { $0.standardizedFileURL.path })
        var noch: [String: Date] = [:]
        for u in inhalt {
            let p = u.standardizedFileURL.path
            guard !gebraucht.contains(p), !inZwischenablage.contains(p),
                  !gebraucht.contains(where: { $0.hasPrefix(p + "/") }), !inZwischenablage.contains(where: { $0.hasPrefix(p + "/") }) else { continue }
            let seit = verwaistSeit[p] ?? Date()
            // In der letzten halben Stunde geändert (in einer App bearbeitet): bleibt noch
            let geaendert = (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            guard Date().timeIntervalSince(geaendert) > 30 * 60 || Self.test else { noch[p] = seit; continue }
            if sofort || Date().timeIntervalSince(seit) > 30 * 60 {
                // In den Papierkorb, nicht endgültig: Was doch noch gebraucht wird, lässt sich zurückholen
                if Self.test { try? fm.removeItem(at: u) } else { try? fm.trashItem(at: u, resultingItemURL: nil) }
            } else {
                noch[p] = seit
            }
        }
        verwaistSeit = noch
    }

    // MARK: Bildschirmfotos

    /// „Neue Bildschirmfotos“: Spotlight meldet neue Bildschirmfotos (kMDItemIsScreenCapture), sie kommen in die Ablage
    private var fotoSuche: NSMetadataQuery?
    private var fotoBeobachter: NSObjectProtocol?
    private var fotoGesehen = Set<String>()

    func bildschirmfotosPruefen() {
        let an = Pref.bool(Pref.ablageBildschirmfotos) && Pref.bool(Pref.ablageAn)
        guard an else {
            fotoSuche?.stop(); fotoSuche = nil
            if let b = fotoBeobachter { NotificationCenter.default.removeObserver(b) }
            fotoBeobachter = nil
            return
        }
        guard fotoSuche == nil else { return }
        let q = NSMetadataQuery()
        q.predicate = NSPredicate(format: "kMDItemIsScreenCapture == 1 AND kMDItemFSCreationDate >= %@", Date() as NSDate)
        q.searchScopes = [NSMetadataQueryLocalComputerScope]
        fotoBeobachter = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidUpdate, object: q, queue: .main) { _ in
            MainActor.assumeIsolated { Ablage.shared.neueBildschirmfotos() }
        }
        fotoSuche = q
        q.start()
        Diagnose.notiz("ablage", "Bildschirmfotos: beobachte")
    }

    private func neueBildschirmfotos() {
        guard let q = fotoSuche else { return }
        q.disableUpdates(); defer { q.enableUpdates() }
        var neu: [Abgelegt] = []
        for i in 0..<q.resultCount {
            guard let item = q.result(at: i) as? NSMetadataItem,
                  let pfad = item.value(forAttribute: NSMetadataItemPathKey) as? String,
                  !fotoGesehen.contains(pfad), FileManager.default.fileExists(atPath: pfad) else { continue }
            fotoGesehen.insert(pfad)
            neu.append(.datei(URL(fileURLWithPath: pfad)))
        }
        guard !neu.isEmpty else { return }
        Diagnose.notiz("ablage", "\(neu.count) neue Bildschirmfotos")
        hinzufuegen(neu)
    }

    func entfernen(urls: [URL]) {
        let weg = Set(urls.map(\.standardizedFileURL))
        herausnehmen(Set(objekte.filter { weg.contains($0.url.standardizedFileURL) }.map(\.id)))
    }

    func leeren() {
        herausnehmen(Set(objekte.map(\.id)))
    }

    func auswaehlen(_ id: UUID) {
        if auswahl.contains(id) { auswahl.remove(id) } else { auswahl.insert(id) }
    }

    private func sichern() {
        if let d = try? JSONEncoder().encode(objekte) { UserDefaults.standard.set(d, forKey: Self.objekteSchluessel) }
    }

    private func zeigeHinweis() {
        guard Pref.bool(Pref.ablageHinweis) else { return }
        hinweisWeg?.cancel()
        hinweis = true
        let w = DispatchWorkItem { [weak self] in self?.hinweis = false }
        hinweisWeg = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6, execute: w)
    }

    /// Abgelegter Text wird eine Textdatei im eigenen Ordner (so lässt er sich wieder herausziehen)
    private static func textSichern(_ text: String) -> URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        try? FileManager.default.createDirectory(at: eigene, withIntermediateDirectories: true)
        let anfang = t.prefix(40).components(separatedBy: .newlines).first ?? "Text"
        let name = dateiname(String(anfang).isEmpty ? "Text" : String(anfang))
        let u = freierName(eigene.appendingPathComponent(name + ".txt"))
        do { try t.write(to: u, atomically: true, encoding: .utf8); return u } catch { return nil }
    }

    static func bildSichern(_ roh: Data, endung rohEndung: String) -> URL? {
        var daten = roh, endung = rohEndung
        // „Bilder aus dem Web als PNG/JPEG“: WebP, AVIF, HEIC, TIFF … umwandeln, mit Transparenz als PNG, sonst JPEG
        if Pref.bool(Pref.ablageWebBilder), !["png", "jpg"].contains(endung), endung != "gif",
           let rep = NSBitmapImageRep(data: roh) {
            if rep.hasAlpha, let d = rep.representation(using: .png, properties: [:]) { daten = d; endung = "png" }
            else if let d = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.92]) { daten = d; endung = "jpg" }
        }
        try? FileManager.default.createDirectory(at: eigene, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd 'um' HH.mm.ss"
        let u = freierName(eigene.appendingPathComponent(L("Bild") + " " + f.string(from: Date()) + "." + endung))
        do { try daten.write(to: u); return u } catch { return nil }
    }

    static func dateiname(_ s: String) -> String {
        let verboten = CharacterSet(charactersIn: "/:\\\0").union(.newlines).union(.controlCharacters)
        let r = s.components(separatedBy: verboten).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return r.isEmpty ? L("Datei") : String(r.prefix(120))
    }

    /// „Name.txt“, sonst „Name 2.txt“, „Name 3.txt“ …
    nonisolated static func freierName(_ u: URL) -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: u.path) else { return u }
        let ordner = u.deletingLastPathComponent(), endung = u.pathExtension
        let stamm = u.deletingPathExtension().lastPathComponent
        for i in 2...9999 {
            let n = ordner.appendingPathComponent(endung.isEmpty ? "\(stamm) \(i)" : "\(stamm) \(i).\(endung)")
            if !fm.fileExists(atPath: n.path) { return n }
        }
        return ordner.appendingPathComponent(UUID().uuidString + (endung.isEmpty ? "" : "." + endung))
    }

    // MARK: Anheften durch Ziehen

    /// Was gerade gezogen wird, aus der Zwischenablage fürs Ziehen lesen (einmal je Ziehen): genau ein Ordner wird
    /// zum Ordner, genau eine App zur App
    func ziehPruefen() {
        let pb = NSPasteboard(name: .drag)
        guard ziehen, pb.changeCount != ziehGelesen else { return }
        ziehGelesen = pb.changeCount
        let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        let vorher = ziehAnheften
        ziehAnheften = nil
        guard urls.count == 1, let u = urls.first else { return }
        var ordner: ObjCBool = false
        guard FileManager.default.fileExists(atPath: u.path, isDirectory: &ordner), ordner.boolValue else { return }
        let app = u.pathExtension.lowercased() == "app"
        guard app || !NSWorkspace.shared.isFilePackage(atPath: u.path) else { return }
        let pfad = u.standardizedFileURL.path
        // Dieselbe Kennung behalten, sonst springt das Feld „Anheften“ neu herein
        ziehAnheften = vorher?.pfad == pfad ? vorher : AblageAktion(art: app ? .app : .ordner, pfad: pfad)
    }

    /// Schon angeheftet?
    func istAngeheftet(_ a: AblageAktion) -> Bool { aktionen.contains { $0.art == a.art && $0.pfad == a.pfad } }

    /// Ordner oder App unten anheften; mit `statt` ersetzt sie diese Aktion (alle fünf Plätze belegt)
    func anheften(_ a: AblageAktion, statt: UUID? = nil) {
        guard !istAngeheftet(a) else { return }
        var l = aktionen
        if let statt, let i = l.firstIndex(where: { $0.id == statt }) { l[i] = a }
        else if l.count < AblageAktion.hoechstens { l.append(a) }
        else { return }
        setzeAktionen(l)
        Haptics.tap()
        Diagnose.notiz("ablage", "Angeheftet: \(a.art.rawValue) \(a.pfad ?? "")\(statt != nil ? " (ersetzt)" : "")")
    }

    // MARK: Aktionen (Einstellungen)

    func setzeAktionen(_ l: [AblageAktion]) {
        aktionen = Array(l.prefix(AblageAktion.hoechstens))
        if let d = try? JSONEncoder().encode(aktionen) { UserDefaults.standard.set(d, forKey: Self.aktionenSchluessel) }
    }

    /// Aktionen, die unten in der Ablage stehen: ohne Ordner und Apps, die es nicht mehr gibt, und ohne
    /// Erweiterungen, die nicht installiert oder aus sind
    var sichtbareAktionen: [AblageAktion] {
        aktionen.filter { a in
            switch a.art {
            case .ordner, .app: return a.pfad.map { FileManager.default.fileExists(atPath: $0) } ?? false
            case .erweiterung: return a.erweiterung.map { PluginHost.shared.istAn($0) && $0.manifest.ablage != nil } ?? false
            default: return true
            }
        }
    }

    // MARK: Laden, was abgelegt wird

    static let typen: [UTType] = [.fileURL, .url, .image, .plainText, .utf8PlainText, .data]

    /// Typen, mit denen eine App eine Datei nur verspricht (z. B. Sprachmemos): Die Datei entsteht erst beim Ablegen
    static let versprechen = Set(NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
        + [NSPasteboard.PasteboardType("com.apple.pasteboard.promised-file-url")])

    /// Gibt es beim Ziehen nur versprochene Dateien (keinen Dateipfad)?
    static func nurVersprochen(_ pb: NSPasteboard) -> Bool {
        let t = Set(pb.types ?? [])
        return !t.isDisjoint(with: versprechen) && !t.contains(.fileURL)
    }

    /// Versprochene Dateien in den eigenen Ordner der Ablage holen (Sprachmemos & Co.). Muss noch während des
    /// Ablegens beginnen; erst in einen neuen Zwischenordner, dann mit freiem Namen hinüber, damit nichts Vorhandenes
    /// überschrieben wird. Falsch, wenn es nichts Versprochenes gab.
    static func versprocheneLaden(_ pb: NSPasteboard, fertig: @escaping @MainActor ([Abgelegt]) -> Void) -> Bool {
        let empfaenger = pb.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? []
        guard !empfaenger.isEmpty else { return false }
        let zwischen = FileManager.default.temporaryDirectory.appendingPathComponent("Ablage-" + UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: zwischen, withIntermediateDirectories: true)
        let warteschlange = OperationQueue()
        // Aus dem Browser gezogene Bilder kommen auch als Versprechen: dann wie Web-Bilder umwandeln (PNG/JPEG)
        let vomWeb = (pb.types ?? []).contains(.URL)
        // Ein Empfänger kann mehrere Dateien liefern (ältere Apps) oder nie antworten.
        // Darum: zählen, wer sich schon gemeldet hat, und spätestens nach 60 s abschließen.
        let s = VersprechenStand()
        let abschliessen: @Sendable () -> Void = {
            guard let (urls, f) = s.abschliessen() else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    for x in f { Diagnose.notiz("ablage", "Versprochene Datei fehlt: \(x)") }
                    let umwandeln = ["webp", "avif", "heic", "heif", "tif", "tiff", "bmp"]
                    let r = urls.compactMap { u -> URL? in
                        let e = u.pathExtension.lowercased()
                        if vomWeb, Pref.bool(Pref.ablageWebBilder), umwandeln.contains(e),
                           let d = try? Data(contentsOf: u), let b = bildSichern(d, endung: e) { return b }
                        return inEigene(u)
                    }.map { Abgelegt.datei($0) }
                    try? FileManager.default.removeItem(at: zwischen)
                    fertig(r)
                }
            }
        }
        for (i, e) in empfaenger.enumerated() {
            Diagnose.notiz("ablage", "Versprochen: \(e.fileTypes.joined(separator: ", ")) \(e.fileNames.joined(separator: ", "))")
            e.receivePromisedFiles(atDestination: zwischen, options: [:], operationQueue: warteschlange) { u, f in
                let alle = s.melde(i, u, f, von: empfaenger.count)
                // Kurz warten, falls derselbe Empfänger noch weitere Dateien nachreicht
                if alle { DispatchQueue.global().asyncAfter(deadline: .now() + 0.4, execute: abschliessen) }
            }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: abschliessen)
        return true
    }

    /// Was beim Abholen versprochener Dateien schon angekommen ist (von mehreren Threads aus, darum mit Sperre)
    private final class VersprechenStand: @unchecked Sendable {
        private let sperre = NSLock()
        private var gesammelt: [URL] = [], fehler: [String] = [], gemeldet = Set<Int>(), fertig = false
        /// Eine Datei (oder ein Fehler) kam an; wahr, wenn sich jetzt alle Empfänger gemeldet haben
        func melde(_ i: Int, _ u: URL, _ f: Error?, von anzahl: Int) -> Bool {
            sperre.lock(); defer { sperre.unlock() }
            if let f { fehler.append(f.localizedDescription) } else { gesammelt.append(u) }
            gemeldet.insert(i)
            return gemeldet.count == anzahl
        }
        /// Nur beim ersten Aufruf das Gesammelte, danach nil
        func abschliessen() -> ([URL], [String])? {
            sperre.lock(); defer { sperre.unlock() }
            if fertig { return nil }
            fertig = true
            return (gesammelt, fehler)
        }
    }

    /// Datei aus einem Zwischenordner in den eigenen Ordner der Ablage verschieben (freier Name)
    nonisolated static func inEigene(_ u: URL, name: String? = nil) -> URL? {
        let fm = FileManager.default
        try? fm.createDirectory(at: eigene, withIntermediateDirectories: true)
        let ziel = freierName(eigene.appendingPathComponent(name ?? u.lastPathComponent))
        do { try fm.moveItem(at: u, to: ziel) } catch {
            do { try fm.copyItem(at: u, to: ziel) } catch { return nil }
        }
        return ziel
    }

    /// Liest Dateien, Links, Bilder und Texte aus dem, was gezogen wurde
    static func laden(_ provider: [NSItemProvider]) async -> [Abgelegt] {
        var r: [Abgelegt] = []
        for p in provider {
            Diagnose.notiz("ablage", "Typen: \(p.registeredTypeIdentifiers.joined(separator: ", ")) url=\(p.canLoadObject(ofClass: NSURL.self))")
            if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier), let u = await url(p) {
                r.append(u.isFileURL ? .datei(u) : .link(u))
            } else if p.hasItemConformingToTypeIdentifier(UTType.image.identifier), let (d, endung) = await bild(p),
                      let u = bildSichern(d, endung: endung) {
                // Ein Bild aus dem Browser bringt seine Adresse mit: das Bild nehmen, nicht den Link
                r.append(.datei(u))
            } else if p.hasItemConformingToTypeIdentifier(UTType.url.identifier), let u = await url(p) {
                r.append(u.isFileURL ? .datei(u) : .link(u))
            } else if let (d, endung) = await bild(p), let u = bildSichern(d, endung: endung) {
                r.append(.datei(u))
            } else if let t = await text(p) {
                // Ein einzelner Link als Text (aus einem Textfeld gezogen): als Link
                let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
                if !s.contains(" "), !s.contains("\n"), let u = URL(string: s), ["http", "https"].contains(u.scheme ?? "") {
                    r.append(.link(u))
                } else {
                    r.append(.text(t))
                }
            } else if let u = await dateiDarstellung(p) {
                // Datei, die eine App nur als Inhalt liefert (z. B. ein Memo aus Sprachmemos)
                r.append(.datei(u))
            }
        }
        return await linksZuBildern(r)
    }

    /// „Bilder aus dem Web als PNG/JPEG“ (Richard 17.12.2026: „Bilder-Links sollen automatisch zu Bildern werden“):
    /// Steckt hinter einem abgelegten Link ein Bild, wird er zum Bild (als PNG bzw. JPEG). Vorher galt das nur,
    /// wenn der Browser die Bilddaten selbst mitschickte; ein Link (public.url) blieb Link.
    static func linksZuBildern(_ l: [Abgelegt]) async -> [Abgelegt] {
        guard Pref.bool(Pref.ablageWebBilder) else { return l }
        var r = l
        let geladen = await withTaskGroup(of: (Int, (Data, String, String)?).self) { g in
            for (i, a) in l.enumerated() { if case .link(let u) = a { g.addTask { (i, await bildLaden(u)) } } }
            var e: [Int: (Data, String, String)] = [:]
            for await (i, b) in g { if let b { e[i] = b } }
            return e
        }
        for (i, b) in geladen {
            guard let datei = bildSichern(b.0, endung: b.1) else { continue }
            Diagnose.notiz("ablage", "Link wurde Bild: \(b.2) → \(datei.pathExtension)")
            r[i] = .datei(datei)
        }
        return r
    }

    /// Herunterladen abseits des Hauptthreads (Bytes einzeln lesen ruckelte sonst die Notch)
    nonisolated static func bildLaden(_ u: URL) async -> (Data, String, String)? {
        guard ["http", "https"].contains(u.scheme?.lowercased() ?? "") else { return nil }
        // Google-, Bing-Bildersuche: der Link führt auf eine Seite, das Bild steht im Parameter
        var ziel = u
        if let k = URLComponents(url: u, resolvingAgainstBaseURL: false),
           let w = k.queryItems?.first(where: { ["imgurl", "mediaurl"].contains($0.name.lowercased()) })?.value,
           let b = URL(string: w), ["http", "https"].contains(b.scheme?.lowercased() ?? "") { ziel = b }
        var req = URLRequest(url: ziel, timeoutInterval: 15)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
                     forHTTPHeaderField: "User-Agent")
        req.setValue("image/avif,image/webp,image/png,image/jpeg,image/*;q=0.8,*/*;q=0.5", forHTTPHeaderField: "Accept")
        // Sieht der Link nicht nach Bild aus, erst nur fragen (HEAD): so wird kein Einmal-Link (Anmelden, Passwort,
        // Abmelden) schon durch das Ablegen verbraucht, und Seiten werden nicht geladen (Fehleranalyse 17.12.2026)
        let bildEndungen = ["png", "jpg", "jpeg", "webp", "avif", "heic", "heif", "gif", "tif", "tiff", "bmp", "svg"]
        if ziel == u, !bildEndungen.contains(ziel.pathExtension.lowercased()) {
            var kopf = req
            kopf.httpMethod = "HEAD"
            kopf.timeoutInterval = 5
            guard let (_, a) = try? await URLSession.shared.data(for: kopf), let h = a as? HTTPURLResponse,
                  (200..<300).contains(h.statusCode), h.mimeType?.lowercased().hasPrefix("image/") == true else {
                Diagnose.notiz("ablage", "Link ist kein Bild: \(ziel.host ?? "")")
                return nil
            }
        }
        // Erst die Antwort ansehen: keine Seite herunterladen, nur Bilder
        guard let (bytes, antwort) = try? await URLSession.shared.bytes(for: req),
              let http = antwort as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let mime = http.mimeType?.lowercased(), mime.hasPrefix("image/") else {
            Diagnose.notiz("ablage", "Link ist kein Bild: \(ziel.host ?? "")")
            return nil
        }
        let endungen = ["image/png": "png", "image/jpeg": "jpg", "image/jpg": "jpg", "image/webp": "webp", "image/avif": "avif",
                        "image/heic": "heic", "image/heif": "heic", "image/gif": "gif", "image/tiff": "tiff", "image/bmp": "bmp",
                        "image/svg+xml": "svg"]
        var d = Data()
        if http.expectedContentLength > 0 { d.reserveCapacity(Int(min(http.expectedContentLength, 60_000_000))) }
        do {
            for try await b in bytes {
                d.append(b)
                if d.count > 60_000_000 { return nil }
            }
        } catch { return nil }
        guard !d.isEmpty else { return nil }
        let endung = endungen[mime] ?? ziel.pathExtension.lowercased()
        guard !endung.isEmpty, endung == "svg" || NSBitmapImageRep(data: d) != nil || NSImage(data: d) != nil else { return nil }
        return (d, endung, "\(ziel.host ?? "") \(mime)")
    }

    /// Den Inhalt als Datei laden und in den eigenen Ordner der Ablage kopieren (die Datei von macOS ist nur geliehen)
    private static func dateiDarstellung(_ p: NSItemProvider) async -> URL? {
        guard let typ = p.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .data) ?? false }) else { return nil }
        let endung = UTType(typ)?.preferredFilenameExtension
        let vorschlag = p.suggestedName.map(dateiname)
        return await withCheckedContinuation { (k: CheckedContinuation<URL?, Never>) in
            _ = p.loadFileRepresentation(forTypeIdentifier: typ) { u, _ in
                guard let u else { k.resume(returning: nil); return }
                var name = vorschlag ?? u.lastPathComponent
                if let endung, (name as NSString).pathExtension.isEmpty { name += "." + endung }
                // Kopieren, solange die geliehene Datei noch da ist
                let zwischen = FileManager.default.temporaryDirectory.appendingPathComponent("Ablage-" + UUID().uuidString, isDirectory: true)
                try? FileManager.default.createDirectory(at: zwischen, withIntermediateDirectories: true)
                let kopie = zwischen.appendingPathComponent(u.lastPathComponent)
                defer { try? FileManager.default.removeItem(at: zwischen) }
                guard (try? FileManager.default.copyItem(at: u, to: kopie)) != nil else { k.resume(returning: nil); return }
                k.resume(returning: inEigene(kopie, name: name))
            }
        }
    }

    private static func url(_ p: NSItemProvider) async -> URL? {
        await withCheckedContinuation { (k: CheckedContinuation<URL?, Never>) in
            _ = p.loadObject(ofClass: NSURL.self) { obj, _ in k.resume(returning: (obj as? NSURL) as URL?) }
        }
    }

    private static func text(_ p: NSItemProvider) async -> String? {
        guard p.canLoadObject(ofClass: NSString.self) else { return nil }
        return await withCheckedContinuation { (k: CheckedContinuation<String?, Never>) in
            _ = p.loadObject(ofClass: NSString.self) { obj, _ in k.resume(returning: (obj as? NSString) as String?) }
        }
    }

    private static func bild(_ p: NSItemProvider) async -> (Data, String)? {
        let typen: [(UTType, String)] = [(.png, "png"), (.jpeg, "jpg"), (.webP, "webp"), (UTType("public.avif") ?? .heic, "avif"),
                                          (.heic, "heic"), (.gif, "gif"), (.tiff, "tiff")]
        for (typ, endung) in typen
        where p.hasItemConformingToTypeIdentifier(typ.identifier) {
            let d: Data? = await withCheckedContinuation { k in
                _ = p.loadDataRepresentation(forTypeIdentifier: typ.identifier) { d, _ in k.resume(returning: d) }
            }
            if let d, !d.isEmpty { return (d, endung) }
        }
        return nil
    }

    // MARK: Ausführen

    /// Aktion auf die ausgewählten Objekte anwenden (Klick auf die Aktion)
    func ausfuehrenAufAuswahl(_ aktion: AblageAktion) {
        let gewaehlt = objekte.filter { auswahl.contains($0.id) }
        guard !gewaehlt.isEmpty else { NSSound.beep(); return }
        ausfuehren(aktion, gewaehlt.map { $0.istLink ? .link($0.url) : .datei($0.url) })
    }

    func ausfuehren(_ aktion: AblageAktion, _ eingang: [Abgelegt]) {
        guard !eingang.isEmpty else { return }
        var inhalt = eingang
        // „Nach dem Verwenden: nach einer Aktion“: erst aus der Ablage nehmen, dann ausführen. So liegen verschobene
        // Originale schon wieder an ihrem Ort, und AirDrop, Mail oder Kopieren bekommen diesen Ort (vorher zeigten
        // sie auf die Ablage, aus der die Datei gleich danach verschwand). Papierkorb, Ordner und Erweiterungen nicht:
        // Die ersten beiden nehmen es selbst heraus, Erweiterungen lesen die Datei erst später.
        let vorher = ["aktion", "beides"].contains(Pref.string(Pref.ablageNachVerwenden))
            && ![.papierkorb, .ordner, .erweiterung, .teilen, .app].contains(aktion.art) && moeglich(aktion, eingang)
        if vorher {
            let urls = inhalt.compactMap { a -> URL? in
                switch a { case .datei(let u), .link(let u): return u; case .text: return nil }
            }
            let orte = entfernenFuerAktion(urls)
            inhalt = inhalt.map { a in
                if case .datei(let u) = a, let neu = orte[u.standardizedFileURL] { return .datei(neu) }
                return a
            }
        }
        let dateien = inhalt.compactMap { if case .datei(let u) = $0 { return u } else { return nil } }
        let links = inhalt.compactMap { if case .link(let u) = $0 { return u } else { return nil } }
        let texte = inhalt.compactMap { if case .text(let t) = $0 { return t } else { return nil } }
        Diagnose.notiz("ablage", "Aktion \(aktion.art.rawValue): \(dateien.count) Dateien, \(links.count) Links, \(texte.count) Texte")
        /// Was im Ordner nicht ankam: bleibt in der Ablage
        var nichtAngekommen: [URL] = []
        let teilbar: [Any] = dateien.map { $0 as NSURL } + links.map { $0 as NSURL } + texte.map { $0 as NSString }
        switch aktion.art {
        case .airdrop: dienst(.sendViaAirDrop, dateien + links)
        case .mail: dienst(.composeEmail, teilbar)
        case .nachrichten: dienst(.composeMessage, teilbar)
        case .teilen:
            let nachher = ["aktion", "beides"].contains(Pref.string(Pref.ablageNachVerwenden))
            teilen(teilbar, nachWahl: nachher ? { [weak self] in
                guard let self else { return }
                let weg = Set(dateien.map(\.standardizedFileURL) + links)
                self.herausnehmen(Set(self.objekte.filter { weg.contains($0.url.standardizedFileURL) }.map(\.id)), spaeter: true)
            } : nil)
        case .zwischenablage:
            let pb = Self.zwischenablage
            pb.clearContents()
            if !dateien.isEmpty || !links.isEmpty { pb.writeObjects((dateien + links).map { $0 as NSURL }) }
            else { pb.setString(texte.joined(separator: "\n"), forType: .string) }
            Haptics.tap()
        case .papierkorb:
            guard !dateien.isEmpty else { NSSound.beep(); return }
            NSWorkspace.shared.recycle(dateien) { [weak self] erledigt, _ in
                DispatchQueue.main.async {
                    for (alt, neu) in erledigt { self?.verlegt[alt.standardizedFileURL] = neu }
                    self?.entfernen(urls: Array(erledigt.keys))
                    TrashState.shared.refresh()
                }
            }
        case .ordner:
            guard let pfad = aktion.pfad, !dateien.isEmpty else { NSSound.beep(); return }
            nichtAngekommen = ablegenIn(URL(fileURLWithPath: pfad, isDirectory: true), dateien)
        case .app:
            guard let pfad = aktion.pfad, !dateien.isEmpty else { NSSound.beep(); return }
            NSWorkspace.shared.open(dateien, withApplicationAt: URL(fileURLWithPath: pfad), configuration: NSWorkspace.OpenConfiguration())
        case .erweiterung:
            guard let e = aktion.erweiterung else { return }
            PluginHost.shared.ablegen(e.id, inhalt)
        }
        // „Nach dem Verwenden“: was aus der Ablage kam, nach der Aktion herausnehmen (Papierkorb und Verschieben
        // nehmen es ohnehin heraus)
        if ["aktion", "beides"].contains(Pref.string(Pref.ablageNachVerwenden)) {
            if aktion.art == .ordner { entfernen(urls: dateien.filter { !nichtAngekommen.contains($0) } + links) }
            // Eine App öffnet die Datei an ihrem Ort in der Ablage: aus der Ablage nehmen, Original erst später zurück
            if aktion.art == .app, moeglich(aktion, eingang) {
                let weg = Set(dateien.map(\.standardizedFileURL))
                herausnehmen(Set(objekte.filter { weg.contains($0.url.standardizedFileURL) }.map(\.id)), spaeter: true)
            }
        }
    }

    /// Objekte zu diesen Orten herausnehmen; gibt zurück, wo ihre Dateien danach liegen (alter Ort → neuer Ort)
    func entfernenFuerAktion(_ urls: [URL]) -> [URL: URL] {
        let weg = Set(urls.map(\.standardizedFileURL))
        let objs = objekte.filter { weg.contains($0.url.standardizedFileURL) }
        guard !objs.isEmpty else { return [:] }
        let orte = herausnehmen(Set(objs.map(\.id)))
        return Dictionary(zip(objs.map { $0.url.standardizedFileURL }, orte), uniquingKeysWith: { a, _ in a })
    }

    /// Objekte, deren Datei es nicht mehr gibt (der Finder hat sie herausgezogen und verschoben, sie wurde
    /// gelöscht), still aus der Ablage nehmen
    func verwaisteEntfernen() {
        let weg = Set(objekte.filter { $0.url.isFileURL && !FileManager.default.fileExists(atPath: $0.url.path) }.map(\.id))
        guard !weg.isEmpty else { return }
        setzeObjekte(objekte.filter { !weg.contains($0.id) })
        Diagnose.notiz("ablage", "\(weg.count) ohne Datei entfernt")
    }

    /// In einen angehefteten Ordner: verschieben wie der Finder (auf einem anderen Laufwerk kopieren,
    /// mit gedrückter Wahltaste immer kopieren). Gleiche Namen bekommen eine Nummer.
    /// Gibt zurück, was nicht ankam (Ziel schreibgeschützt, Platte voll).
    private func ablegenIn(_ ziel: URL, _ dateien: [URL]) -> [URL] {
        let kopieren = wahltasteBeimLoslassen ?? NSEvent.modifierFlags.contains(.option)
        var gescheitert: [URL] = []
        let fm = FileManager.default
        let zielVolume = try? ziel.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        var verschoben: [URL] = []
        for u in dateien where u.deletingLastPathComponent().standardizedFileURL != ziel.standardizedFileURL {
            let neu = Self.freierName(ziel.appendingPathComponent(u.lastPathComponent))
            let quelleVolume = try? u.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
            let gleichesLaufwerk = zielVolume != nil && quelleVolume == zielVolume
            do {
                // Schreibgeschützte Quelle (z. B. ein Image): auch kopieren
                if kopieren || !gleichesLaufwerk || !fm.isDeletableFile(atPath: u.path) {
                    try fm.copyItem(at: u, to: neu)
                } else {
                    try fm.moveItem(at: u, to: neu)
                    verschoben.append(u)
                }
            } catch {
                Diagnose.notiz("ablage", "Ordner: \(error.localizedDescription)")
                NSSound.beep()
                gescheitert.append(u)
            }
        }
        entfernen(urls: verschoben)
        Haptics.tap()
        return gescheitert
    }

    /// Lässt sich die Aktion mit diesem Inhalt ausführen? (Sonst bleibt bei „nach einer Aktion“ alles liegen)
    private func moeglich(_ aktion: AblageAktion, _ inhalt: [Abgelegt]) -> Bool {
        let dateien = inhalt.compactMap { if case .datei(let u) = $0 { return u } else { return nil } }
        let links = inhalt.compactMap { if case .link(let u) = $0 { return u } else { return nil } }
        let texte = inhalt.compactMap { if case .text(let t) = $0 { return t } else { return nil } }
        let teilbar: [Any] = dateien.map { $0 as NSURL } + links.map { $0 as NSURL } + texte.map { $0 as NSString }
        switch aktion.art {
        case .airdrop: return NSSharingService(named: .sendViaAirDrop)?.canPerform(withItems: dateien + links) ?? false
        case .mail: return NSSharingService(named: .composeEmail)?.canPerform(withItems: teilbar) ?? false
        case .nachrichten: return NSSharingService(named: .composeMessage)?.canPerform(withItems: teilbar) ?? false
        case .app: return aktion.pfad.map { FileManager.default.fileExists(atPath: $0) } == true && !dateien.isEmpty
        case .zwischenablage: return true
        case .teilen: return anker?() != nil
        default: return false
        }
    }

    private func dienst(_ name: NSSharingService.Name, _ items: [Any]) {
        guard let s = NSSharingService(named: name), s.canPerform(withItems: items) else { NSSound.beep(); return }
        // Nische ist eine App ohne Fenster: nach vorn holen, sonst bleibt das Fenster des Dienstes dahinter
        NSApp.activate(ignoringOtherApps: true)
        s.perform(withItems: items)
    }

    private func teilen(_ items: [Any], nachWahl: (() -> Void)? = nil) {
        guard let (view, rect) = anker?() else { NSSound.beep(); return }
        NSApp.activate(ignoringOtherApps: true)
        let p = NSSharingServicePicker(items: items)
        // Erst wenn ein Dienst gewählt ist (nicht beim Abbrechen), gilt es als verwendet
        teilenDelegat = TeilenDelegat(nachWahl: nachWahl)
        p.delegate = teilenDelegat
        p.show(relativeTo: rect, of: view, preferredEdge: .minY)
    }
    private var teilenDelegat: TeilenDelegat?

    // MARK: Erweiterungen

    /// Ein Auftrag an eine Erweiterung beginnt; abgelegte Links stehen als Platzhalter in der Ablage
    func auftragBeginn(_ plugin: String, links: [URL]) {
        let neu = links.map { Platzhalter(plugin: plugin, url: $0) }
        auftraege[plugin, default: []].append(neu.map(\.id))
        guard !neu.isEmpty else { return }
        withAnimation(.spring(duration: 0.35, bounce: 0.15)) { platzhalter.append(contentsOf: neu) }
        zeigeHinweis()
    }

    /// Fertige Datei einer Erweiterung: nimmt den Platz des ältesten wartenden Platzhalters ein (in einem Zug, damit
    /// nichts springt)
    func ergebnis(_ plugin: String, _ u: URL) {
        // Erst der Haken im Ring, dann die Datei (wie bei den Downloads in den Download-Ordner)
        if var f = fortschritt[plugin] {
            f.fertig = true
            fortschritt[plugin] = f
            let bis = max(hakenBis[plugin] ?? .distantPast, Date()).addingTimeInterval(Self.hakenDauer)
            hakenBis[plugin] = bis
            DispatchQueue.main.asyncAfter(deadline: .now() + bis.timeIntervalSinceNow) { [weak self] in
                guard let self else { return }
                if var f = self.fortschritt[plugin], f.fertig, (self.hakenBis[plugin] ?? .distantPast) <= Date() {
                    f.fertig = false
                    self.fortschritt[plugin] = f
                }
                self.ergebnisEinsetzen(plugin, u)
            }
            return
        }
        ergebnisEinsetzen(plugin, u)
    }

    private func ergebnisEinsetzen(_ plugin: String, _ u: URL) {
        if var l = auftraege[plugin], let i = l.firstIndex(where: { !$0.isEmpty }) {
            let weg = l[i].removeFirst()
            auftraege[plugin] = l
            // Kein Hinweis mit Vorschau und „1“ danach: Fertig zeigt schon der Haken, und man hat den Link ja selbst
            // hineingelegt (Richard 17.12.2026)
            hinzufuegen([.datei(u)], statt: weg, hinweis: false)
        } else {
            hinzufuegen([.datei(u)], hinweis: false)
        }
    }

    /// Ein Auftrag ist zu Ende (fertig oder Fehler): seine übrigen Platzhalter verschwinden
    func auftragEnde(_ plugin: String) {
        nachHaken(plugin) { [weak self] in self?.auftragEndeJetzt(plugin) }
    }

    private func auftragEndeJetzt(_ plugin: String) {
        guard var l = auftraege[plugin], !l.isEmpty else { return }
        let weg = Set(l.removeFirst())
        auftraege[plugin] = l.isEmpty ? nil : l
        guard !weg.isEmpty else { return }
        withAnimation(.easeOut(duration: 0.25)) { platzhalter.removeAll { weg.contains($0.id) } }
    }

    func fortschrittBeginn(_ plugin: String, inhalt: [String] = [], objekte: [URL] = []) {
        if !objekte.isEmpty { inArbeit[plugin, default: []].formUnion(objekte) }
        var f = fortschritt[plugin] ?? Fortschritt(anteil: nil, text: "", auftraege: 0)
        f.auftraege += 1
        f.anteil = nil
        f.fertig = false
        // Farbe nach der Website des Links (Richard 17.12.2026: auch bei der Downloader-Erweiterung)
        if let q = inhalt.lazy.compactMap(DownloadQuelle.erkennen).first { f.quelle = q }
        fortschritt[plugin] = f
    }

    func fortschrittSetzen(_ plugin: String, anteil: Double?, text: String) {
        guard var f = fortschritt[plugin] else { return }
        // Der Haken bleibt stehen, auch wenn schon der nächste Link startet
        if f.fertig { return }
        f.anteil = anteil.map { min(1, max(0, $0)) }
        f.text = text
        if f != fortschritt[plugin] { fortschritt[plugin] = f }
    }

    func fortschrittEnde(_ plugin: String) {
        nachHaken(plugin) { [weak self] in self?.fortschrittEndeJetzt(plugin) }
    }

    /// Nur für `--render-ablage`: Haken zeigen, ohne eine Datei einzusetzen
    func fuerRenderFertig(_ plugin: String) { fortschritt[plugin]?.fertig = true }

    private func fortschrittEndeJetzt(_ plugin: String) {
        guard var f = fortschritt[plugin] else { return }
        f.auftraege -= 1
        fortschritt[plugin] = f.auftraege > 0 ? f : nil
        if f.auftraege <= 0 { inArbeit[plugin] = nil }
    }

    /// Läuft gerade irgendeine Erweiterung? (für die kleine Anzeige in der Notch)
    var laufend: (id: String, fortschritt: Fortschritt)? {
        fortschritt.sorted { $0.key < $1.key }.first.map { ($0.key, $0.value) }
    }
}

/// Was eine Erweiterung im Manifest über die Ablage sagt: `actionTitle` und `match`
struct PluginAblage: Equatable {
    var titel: String
    /// Hosts, für die Links angenommen werden; leer = alle Links. nil = keine Links.
    var links: [String]?
    /// Dateiendungen (klein, ohne Punkt); leer = alle Dateien. nil = keine Dateien.
    var dateien: [String]?
    /// Reiner Text
    var text: Bool
    /// Manifest `automatic: {links: {hosts: […]}}`: Links dieser Hosts bearbeitet die Erweiterung sofort, wenn sie in
    /// die Ablage gelegt werden (Downloader: Link hineinziehen, er lädt gleich). Leer = alle Links, nil = nie.
    var automatisch: [String]?

    init?(_ d: [String: Any], name: String) {
        guard d["actionTitle"] != nil || d["match"] != nil else { return nil }
        titel = PluginManifest.text(d["actionTitle"]) ?? name
        if let a = d["automatic"] as? [String: Any], let l = a["links"] {
            if let b = l as? Bool { automatisch = b ? [] : nil }
            else if let o = l as? [String: Any] { automatisch = ((o["hosts"] as? [String]) ?? []).map { $0.lowercased() } }
        }
        guard let m = d["match"] as? [String: Any] else {
            links = []; dateien = []; text = false
            return
        }
        func liste(_ roh: Any?, _ schluessel: String) -> [String]? {
            if let b = roh as? Bool { return b ? [] : nil }
            if let o = roh as? [String: Any] { return ((o[schluessel] as? [String]) ?? []).map { $0.lowercased() } }
            return nil
        }
        links = liste(m["links"], "hosts")
        dateien = liste(m["files"], "extensions")
        text = (m["text"] as? Bool) == true
    }

    /// Link, den die Erweiterung beim Ablegen sofort bearbeitet (auch als Text, wenn er nur aus dem Link besteht)
    func automatischerLink(_ a: Abgelegt) -> URL? {
        guard automatisch != nil else { return nil }
        let u: URL
        switch a {
        case .link(let l): u = l
        case .text(let t):
            let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.contains(where: \.isWhitespace), let l = URL(string: s) {
                u = l
            } else {
                // Text mit Link darin (TikTok und Instagram teilen „Schau dir das an! https://…“): der erste
                // passende Link zählt
                guard s.count < 2000, let d = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
                else { return nil }
                let treffer = d.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap(\.url)
                guard let l = treffer.first(where: { automatischerHost($0) }) else { return nil }
                u = l
            }
        case .datei: return nil
        }
        return automatischerHost(u) ? u : nil
    }

    private func automatischerHost(_ u: URL) -> Bool {
        guard let hosts = automatisch, ["http", "https"].contains(u.scheme?.lowercased() ?? "") else { return false }
        guard !hosts.isEmpty else { return true }
        let h = (u.host(percentEncoded: false) ?? "").lowercased()
        return hosts.contains { h == $0 || h.hasSuffix("." + $0) }
    }

    /// Passt dieser Inhalt? Links nach Host (auch Unterdomains), Dateien nach Endung
    func passt(_ a: Abgelegt) -> Bool {
        switch a {
        case .link(let u):
            guard let hosts = links else { return false }
            guard !hosts.isEmpty else { return true }
            let h = (u.host(percentEncoded: false) ?? "").lowercased()
            return hosts.contains { h == $0 || h.hasSuffix("." + $0) }
        case .datei(let u):
            guard let endungen = dateien else { return false }
            return endungen.isEmpty || endungen.contains(u.pathExtension.lowercased())
        case .text: return text || links != nil
        }
    }
}

/// Teilen-Auswahl: meldet, ob ein Dienst gewählt wurde (nil = abgebrochen)
final class TeilenDelegat: NSObject, NSSharingServicePickerDelegate {
    let nachWahl: (() -> Void)?
    init(nachWahl: (() -> Void)?) { self.nachWahl = nachWahl }
    func sharingServicePicker(_ p: NSSharingServicePicker, didChoose service: NSSharingService?) {
        guard service != nil, let nachWahl else { return }
        DispatchQueue.main.async { nachWahl() }
    }
}
