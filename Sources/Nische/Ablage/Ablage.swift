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
    /// Gerade wird etwas über den Bildschirm gezogen (Datei, Link, Text): Die Ablage-Seite steht bereit
    @Published var ziehen = false {
        didSet { if !ziehen { ziehAnheften = nil; ziehGelesen = -1 } }
    }
    /// Eben abgelegt, die Dateien werden noch gelesen: Die leere Fläche zeigt so lange keinen Hinweis (sonst blitzte
    /// „Dateien hierher ziehen“ kurz auf, bevor das Abgelegte erschien)
    @Published var ablegenLaeuft = false {
        didSet {
            guard ablegenLaeuft else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.ablegenLaeuft = false }
        }
    }
    /// Ein Objekt wird gerade aus der Ablage herausgezogen: Es steht blass da, bis das Ziehen endet
    @Published var rausGezogen: UUID?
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
    }
    @Published private(set) var fortschritt: [String: Fortschritt] = [:]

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
        if let d = UserDefaults.standard.data(forKey: Self.objekteSchluessel),
           let l = try? JSONDecoder().decode([AblageObjekt].self, from: d) {
            // Was es nicht mehr gibt (gelöscht, verschoben), fällt heraus
            objekte = l.filter { $0.istLink || FileManager.default.fileExists(atPath: $0.url.path) }
        }
        if let d = UserDefaults.standard.data(forKey: Self.aktionenSchluessel),
           let l = try? JSONDecoder().decode([AblageAktion].self, from: d) {
            aktionen = l
        } else {
            aktionen = AblageAktion.standard
        }
    }

    // MARK: Objekte

    var anzahl: Int { objekte.count }

    func hinzufuegen(_ neu: [Abgelegt], statt platz: UUID? = nil) {
        defer { ablegenLaeuft = false }
        var urls: [URL] = []
        for a in neu {
            switch a {
            // Nur Dateien, die es gibt (ein Programm kann einen falschen Pfad liefern)
            case .datei(let u): if FileManager.default.fileExists(atPath: u.path) { urls.append(u) }
            case .link(let u): urls.append(u)
            case .text(let t): if let u = Self.textSichern(t) { urls.append(u) }
            }
        }
        let vorhanden = Set(objekte.map(\.url))
        let dazu = urls.filter { !vorhanden.contains($0) }.map { AblageObjekt(url: $0) }
        guard !dazu.isEmpty else {
            if let platz { withAnimation(.easeOut(duration: 0.25)) { platzhalter.removeAll { $0.id == platz } } }
            return
        }
        withAnimation(.spring(duration: 0.35, bounce: 0.15)) {
            objekte.append(contentsOf: dazu)
            if let platz { platzhalter.removeAll { $0.id == platz } }
        }
        sichern()
        Diagnose.notiz("ablage", "\(dazu.count) abgelegt, jetzt \(objekte.count)")
        zeigeHinweis()
    }

    /// Nur für die Bildprüfung: Objekte setzen, ohne sie zu speichern
    func fuerRender(_ urls: [URL], gewaehlt: [Int] = []) {
        objekte = urls.map { AblageObjekt(url: $0) }
        auswahl = Set(gewaehlt.compactMap { objekte.indices.contains($0) ? objekte[$0].id : nil })
    }

    func entfernen(_ id: UUID) {
        withAnimation(.spring(duration: 0.3, bounce: 0.1)) { objekte.removeAll { $0.id == id } }
        auswahl.remove(id)
        sichern()
    }

    func entfernen(urls: [URL]) {
        let weg = Set(urls.map(\.standardizedFileURL))
        let ids = objekte.filter { weg.contains($0.url.standardizedFileURL) }.map(\.id)
        guard !ids.isEmpty else { return }
        withAnimation(.spring(duration: 0.3, bounce: 0.1)) { objekte.removeAll { ids.contains($0.id) } }
        auswahl.subtract(ids)
        sichern()
    }

    func leeren() {
        withAnimation(.spring(duration: 0.3, bounce: 0.1)) { objekte = [] }
        auswahl = []
        sichern()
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
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        let anfang = t.prefix(40).components(separatedBy: .newlines).first ?? "Text"
        let name = dateiname(String(anfang).isEmpty ? "Text" : String(anfang))
        let u = freierName(ordner.appendingPathComponent(name + ".txt"))
        do { try t.write(to: u, atomically: true, encoding: .utf8); return u } catch { return nil }
    }

    private static func bildSichern(_ daten: Data, endung: String) -> URL? {
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd 'um' HH.mm.ss"
        let u = freierName(ordner.appendingPathComponent(L("Bild") + " " + f.string(from: Date()) + "." + endung))
        do { try daten.write(to: u); return u } catch { return nil }
    }

    static func dateiname(_ s: String) -> String {
        let verboten = CharacterSet(charactersIn: "/:\\\0").union(.newlines).union(.controlCharacters)
        let r = s.components(separatedBy: verboten).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return r.isEmpty ? L("Datei") : String(r.prefix(120))
    }

    /// „Name.txt“, sonst „Name 2.txt“, „Name 3.txt“ …
    static func freierName(_ u: URL) -> URL {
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

    static let typen: [UTType] = [.fileURL, .url, .image, .plainText, .utf8PlainText]

    /// Liest Dateien, Links, Bilder und Texte aus dem, was gezogen wurde
    static func laden(_ provider: [NSItemProvider]) async -> [Abgelegt] {
        var r: [Abgelegt] = []
        for p in provider {
            Diagnose.notiz("ablage", "Typen: \(p.registeredTypeIdentifiers.joined(separator: ", ")) url=\(p.canLoadObject(ofClass: NSURL.self))")
            if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier), let u = await url(p) {
                r.append(u.isFileURL ? .datei(u) : .link(u))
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
            }
        }
        return r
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
        for (typ, endung) in [(UTType.png, "png"), (UTType.jpeg, "jpg"), (UTType.heic, "heic"), (UTType.tiff, "tiff"), (UTType.gif, "gif")]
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

    func ausfuehren(_ aktion: AblageAktion, _ inhalt: [Abgelegt]) {
        guard !inhalt.isEmpty else { return }
        let dateien = inhalt.compactMap { if case .datei(let u) = $0 { return u } else { return nil } }
        let links = inhalt.compactMap { if case .link(let u) = $0 { return u } else { return nil } }
        let texte = inhalt.compactMap { if case .text(let t) = $0 { return t } else { return nil } }
        Diagnose.notiz("ablage", "Aktion \(aktion.art.rawValue): \(dateien.count) Dateien, \(links.count) Links, \(texte.count) Texte")
        let teilbar: [Any] = dateien.map { $0 as NSURL } + links.map { $0 as NSURL } + texte.map { $0 as NSString }
        switch aktion.art {
        case .airdrop: dienst(.sendViaAirDrop, dateien + links)
        case .mail: dienst(.composeEmail, teilbar)
        case .nachrichten: dienst(.composeMessage, teilbar)
        case .teilen: teilen(teilbar)
        case .zwischenablage:
            let pb = NSPasteboard.general
            pb.clearContents()
            if !dateien.isEmpty || !links.isEmpty { pb.writeObjects((dateien + links).map { $0 as NSURL }) }
            else { pb.setString(texte.joined(separator: "\n"), forType: .string) }
            Haptics.tap()
        case .papierkorb:
            guard !dateien.isEmpty else { NSSound.beep(); return }
            NSWorkspace.shared.recycle(dateien) { [weak self] erledigt, _ in
                DispatchQueue.main.async {
                    self?.entfernen(urls: Array(erledigt.keys))
                    TrashState.shared.refresh()
                }
            }
        case .ordner:
            guard let pfad = aktion.pfad, !dateien.isEmpty else { NSSound.beep(); return }
            ablegenIn(URL(fileURLWithPath: pfad, isDirectory: true), dateien)
        case .app:
            guard let pfad = aktion.pfad, !dateien.isEmpty else { NSSound.beep(); return }
            NSWorkspace.shared.open(dateien, withApplicationAt: URL(fileURLWithPath: pfad), configuration: NSWorkspace.OpenConfiguration())
        case .erweiterung:
            guard let e = aktion.erweiterung else { return }
            PluginHost.shared.ablegen(e.id, inhalt)
        }
    }

    /// In einen angehefteten Ordner: verschieben wie der Finder (auf einem anderen Laufwerk kopieren,
    /// mit gedrückter Wahltaste immer kopieren). Gleiche Namen bekommen eine Nummer.
    private func ablegenIn(_ ziel: URL, _ dateien: [URL]) {
        let kopieren = NSEvent.modifierFlags.contains(.option)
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
            }
        }
        entfernen(urls: verschoben)
        Haptics.tap()
    }

    private func dienst(_ name: NSSharingService.Name, _ items: [Any]) {
        guard let s = NSSharingService(named: name), s.canPerform(withItems: items) else { NSSound.beep(); return }
        // Nische ist eine App ohne Fenster: nach vorn holen, sonst bleibt das Fenster des Dienstes dahinter
        NSApp.activate(ignoringOtherApps: true)
        s.perform(withItems: items)
    }

    private func teilen(_ items: [Any]) {
        guard let (view, rect) = anker?() else { return }
        NSApp.activate(ignoringOtherApps: true)
        NSSharingServicePicker(items: items).show(relativeTo: rect, of: view, preferredEdge: .minY)
    }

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
        if var l = auftraege[plugin], let i = l.firstIndex(where: { !$0.isEmpty }) {
            let weg = l[i].removeFirst()
            auftraege[plugin] = l
            hinzufuegen([.datei(u)], statt: weg)
        } else {
            hinzufuegen([.datei(u)])
        }
    }

    /// Ein Auftrag ist zu Ende (fertig oder Fehler): seine übrigen Platzhalter verschwinden
    func auftragEnde(_ plugin: String) {
        guard var l = auftraege[plugin], !l.isEmpty else { return }
        let weg = Set(l.removeFirst())
        auftraege[plugin] = l.isEmpty ? nil : l
        guard !weg.isEmpty else { return }
        withAnimation(.easeOut(duration: 0.25)) { platzhalter.removeAll { weg.contains($0.id) } }
    }

    func fortschrittBeginn(_ plugin: String) {
        var f = fortschritt[plugin] ?? Fortschritt(anteil: nil, text: "", auftraege: 0)
        f.auftraege += 1
        f.anteil = nil
        fortschritt[plugin] = f
    }

    func fortschrittSetzen(_ plugin: String, anteil: Double?, text: String) {
        guard var f = fortschritt[plugin] else { return }
        f.anteil = anteil.map { min(1, max(0, $0)) }
        f.text = text
        if f != fortschritt[plugin] { fortschritt[plugin] = f }
    }

    func fortschrittEnde(_ plugin: String) {
        guard var f = fortschritt[plugin] else { return }
        f.auftraege -= 1
        fortschritt[plugin] = f.auftraege > 0 ? f : nil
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
        guard let hosts = automatisch else { return nil }
        let u: URL
        switch a {
        case .link(let l): u = l
        case .text(let t):
            let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.contains(where: \.isWhitespace), let l = URL(string: s) else { return nil }
            u = l
        case .datei: return nil
        }
        guard ["http", "https"].contains(u.scheme?.lowercased() ?? "") else { return nil }
        guard !hosts.isEmpty else { return u }
        let h = (u.host(percentEncoded: false) ?? "").lowercased()
        return hosts.contains { h == $0 || h.hasSuffix("." + $0) } ? u : nil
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
