import AppKit
import AVFoundation
import SwiftUI

/// Diktat: Kürzel drücken, sprechen, der Text landet dort, wo der Cursor steht.
/// Während der Aufnahme zeigt die Notch links ein Mikrofon und rechts den Pegel.
@MainActor
final class Diktat: ObservableObject {
    static let shared = Diktat()

    enum Zustand { case ruhe, aufnahme, erkennt }
    @Published private(set) var zustand = Zustand.ruhe
    /// Letzte Lautstärken (0…1), ältester Wert zuerst: die Striche rechts in der Notch
    @Published private(set) var pegel = [Float](repeating: 0, count: Diktat.striche)
    static let striche = 9

    /// Das Mikrofon ist offen und nimmt auf. Bis dahin (eingebaut etwa 0,2 s, AirPods knapp 1 s) steht die Anzeige
    /// schon, das Mikrofon-Zeichen ist aber noch blass: So sieht man, ab wann man sprechen kann.
    @Published private(set) var bereit = false

    var aktiv: Bool { zustand != .ruhe }
    /// Wohin der Text geht: an den Cursor (Diktat) oder in den Chat einer KI-App (Kürzel „Mit der KI sprechen“)
    enum Ziel { case text, ki }
    @Published private(set) var ziel = Ziel.text
    /// Kurze Meldung in der Notch (kein Modell, kein Mikrofon …)
    var beiHinweis: (String, String) -> Void = { _, _ in }
    /// Text liegt in der Zwischenablage statt eingefügt (Anzeige: Symbol und Haken)
    var beiKopiert: () -> Void = {}
    /// An eine KI-App gesendet (Bundle-ID): links ihr Symbol, rechts ein Papierflieger, ohne Text
    var beiGesendet: (String) -> Void = { _ in }
    /// Nur im Probelauf: Text nicht einfügen, nur ins Protokoll
    var nurProtokoll = false

    /// „Mit der KI sprechen“: die KI, mit der man gerade spricht (Richard 12.12.2026). Ihr Zeichen steht links in
    /// der Notch, die Striche leuchten in ihrer Farbe (Claude orange). Bei Claude und ChatGPT steht sie fest; bei
    /// T3 Code ist es die KI des Chats, der dort gerade offen ist. nil: unbekannt, dann das bunte Funkeln.
    @Published private(set) var kiAnbieter: Anbieter?
    /// Setzt main.swift: Anbieter eines Chats nach seiner Kennung, und der zuletzt benutzte Chat in T3 Code
    var chatAnbieter: (String) -> Anbieter? = { _ in nil }
    var letzterT3Anbieter: () -> Anbieter? = { nil }

    /// Eigene Verbindung zu T3s Datenbank, nur auf dieser Schlange benutzt (nicht die des KI-Status im Hintergrund)
    nonisolated(unsafe) private static let t3Daten = T3Daten()
    private static let t3Schlange = DispatchQueue(label: "Nische.KISprechen", qos: .userInitiated)

    /// Das KI-Kürzel enthält das Diktat-Kürzel (Fn → Fn+⌥): Die eben begonnene Aufnahme wird zum Sprechen mit der
    /// KI, statt verworfen und neu begonnen zu werden (vorher kurz die Diktat-Anzeige und das Mikrofon zweimal)
    func zuKIWechseln() {
        guard zustand == .aufnahme, ziel == .text, Pref.bool(Pref.kiSprechenAn) else { return }
        Probe.log("diktat wird ki-sprechen")
        ziel = .ki
        kiAnbieterBestimmen()
    }

    private func kiAnbieterBestimmen() {
        switch KIEingabe.ziel {
        case .claude: kiAnbieter = .claude
        case .chatgpt: kiAnbieter = .chatgpt
        case .t3:
            // Sofort eine Schätzung (zuletzt benutzter Chat), damit nichts umspringt; dann der Chat, der im Fenster
            // offen ist (über die Bedienungshilfen, abseits des Hauptfadens)
            kiAnbieter = letzterT3Anbieter() ?? kiAnbieter
            guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: KIEingabe.Ziel.t3.bundle).first else { return }
            let pid = app.processIdentifier
            let nummer = lauf
            Self.t3Schlange.async {
                // Die KI des offenen Chats steht in T3s Datenbank, auch wenn der Chat lange ruht
                let chat = KIEingabe.offenerT3Chat(pid)
                let a = chat.flatMap { Self.t3Daten.anbieter(chat: $0) } ?? Self.t3Daten.anbieter(chat: nil)
                Task { @MainActor in
                    guard self.lauf == nummer, self.ziel == .ki, let a = a ?? chat.flatMap(self.chatAnbieter) else { return }
                    self.kiAnbieter = a
                }
            }
        }
    }

    /// Nur für `--render`: Aufnahme mit Pegel zeigen, ohne Mikrofon (nil: wieder Ruhe)
    func fuerRender(_ z: Ziel?) {
        bereit = true
        zustand = z == nil ? .ruhe : .aufnahme
        ziel = z ?? .text
        kiAnbieter = z == .ki ? .claude : nil
        pegel = (0..<Diktat.striche).map { Float(0.25 + 0.6 * abs(sin(Double($0) * 0.9))) }
    }

    private let aufnahme = DiktatAufnahme()
    /// Zählt die Aufnahmen: Eine späte Antwort des Mikrofons gilt nur für die Aufnahme, zu der sie gehört
    private var lauf = 0
    /// Die Aufnahme hat begonnen: Die Notch stellt sofort um, ohne den nächsten Durchlauf abzuwarten
    var beiStart: () -> Void = {}
    private var haelt = false
    private var eingerastet = false
    /// Hat das Diktat den Ton des Macs stumm gestellt? Nur dann stellt es ihn danach wieder an.
    private var stummGestellt = false
    private var seit = Date()
    /// Ab dieser Haltedauer gilt ein Druck als „halten“ (darunter als einmal drücken)
    private static let halteSchwelle: TimeInterval = 0.4

    private init() {
        aufnahme.beiPegel = { [weak self] wert in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.neuerPegel(wert) } }
        }
    }

    private func neuerPegel(_ wert: Float) {
        guard zustand == .aufnahme else { return }
        var p = pegel
        p.removeFirst()
        // Etwas träge abfallen lassen, damit die Striche nicht flackern
        p.append(max(wert, (p.last ?? 0) * 0.55))
        pegel = p
    }

    // MARK: Kürzel

    private var modus: String { Pref.string(Pref.diktatModus) }

    func gedrueckt(ki: Bool = false) {
        Probe.log("diktat taste")
        switch zustand {
        case .ruhe:
            guard Pref.bool(ki ? Pref.kiSprechenAn : Pref.diktatAn) else { return }
            ziel = ki ? .ki : .text
            guard starten() else { return }
            if ki { kiAnbieterBestimmen() }
            haelt = true
            seit = Date()
            eingerastet = modus == "umschalten"
        case .aufnahme:
            if eingerastet { beenden() }
        case .erkennt:
            break
        }
    }

    func losgelassen() {
        guard zustand == .aufnahme, haelt else { return }
        haelt = false
        switch modus {
        case "halten": beenden()
        case "umschalten": break
        default:
            // Beides: lange gehalten → Loslassen beendet. Kurz getippt → läuft weiter bis zum nächsten Druck.
            if Date().timeIntervalSince(seit) >= Self.halteSchwelle { beenden() } else { eingerastet = true }
        }
    }

    // MARK: Ablauf

    @discardableResult
    private func starten() -> Bool {
        guard let modell = DiktatModelle.shared.gewaehlt, let pfad = DiktatModelle.shared.pfad(modell) else {
            beiHinweis("mic.slash.fill", L("Kein Sprachmodell"))
            return false
        }
        switch DiktatAufnahme.erlaubt {
        case .authorized: break
        case .notDetermined:
            // macOS fragt einmal; danach das Kürzel noch einmal drücken
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
            return false
        default:
            beiHinweis("mic.slash.fill", L("Mikrofon gesperrt"))
            return false
        }
        // Zuerst die Anzeige: Die Notch reagiert sofort auf die Taste. Mikrofon und Sprachmodell kommen danach im
        // Hintergrund. Vorher öffnete erst das Mikrofon auf dem Hauptfaden, dann erst begann die Animation, und
        // gleichzeitig lud das Modell (Richard 11.12.2026: „laggt, muss flüssiger und direkter kommen“).
        pegel = [Float](repeating: 0, count: Self.striche)
        bereit = false
        zustand = .aufnahme
        beiStart()
        Probe.log("diktat anzeige an")
        lauf += 1
        let dieser = lauf
        aufnahme.start { [weak self] fehler in
            MainActor.assumeIsolated {
                guard let self, self.lauf == dieser, self.zustand == .aufnahme else { return }
                guard fehler != nil else {
                    // Jetzt hört das Mikrofon wirklich zu: Mikrofon-Zeichen hell und ein Tippen im Trackpad
                    self.bereit = true
                    Haptics.tap()
                    // Ton des Macs für die Aufnahme stumm. Ohne Anzeige: Die
                    // Lautstärke-Anzeige reagiert nur auf die Tasten. War schon stumm, bleibt es danach auch so.
                    // Erst jetzt, mit offenem Mikrofon: AirPods wechseln dafür die Betriebsart und merken sich
                    // „stumm“ je Betriebsart. Vor dem Öffnen stumm gestellt, blieb der Ton danach aus (11.12.2026).
                    if Pref.bool(Pref.diktatStumm), !SystemVolume.muted {
                        SystemVolume.muted = true
                        self.stummGestellt = true
                    }
                    return
                }
                // Kein Mikrofon: Anzeige wieder weg und sagen, warum
                self.aufnahme.verwerfen()
                self.tonWiederAn()
                self.haelt = false; self.eingerastet = false
                self.zustand = .ruhe
                self.beiHinweis("mic.slash.fill", L("Kein Mikrofon"))
            }
        }
        // Das Modell erst laden, wenn die Notch herausgewachsen ist (gebraucht wird es erst nach dem Sprechen)
        let modellPfad = pfad.path
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            // Inzwischen abgebrochen (Esc, kein Mikrofon): Das Modell (bis über 1 GB) nicht umsonst laden
            guard let self, self.zustand != .ruhe else { return }
            DiktatEngine.shared.vorbereiten(modellPfad)
        }
        return true
    }

    /// Aufnahme abschließen und umsetzen
    func beenden() {
        guard zustand == .aufnahme else { return }
        // Das Mikrofon war noch nicht offen: Es gibt nichts umzusetzen, und warten müsste hier der Hauptfaden
        guard bereit else { abbrechen("Mikrofon noch nicht offen"); return }
        let toene = aufnahme.stop()
        tonWiederAn()
        let dauer = Double(toene.count) / 16000
        haelt = false; eingerastet = false
        // Unter 0,3 s war es ein Versehen
        guard dauer >= 0.3, let modell = DiktatModelle.shared.gewaehlt, let pfad = DiktatModelle.shared.pfad(modell) else {
            Probe.log("diktat verworfen: zu kurz (\(String(format: "%.1f", dauer)) s)")
            zustand = .ruhe
            return
        }
        zustand = .erkennt
        DiktatEngine.shared.erkennen(toene, pfad: pfad.path, sprache: Self.sprache(fuer: modell)) { [weak self] text in
            guard let self else { return }
            self.zustand = .ruhe
            guard let text, !text.isEmpty else { return }
            DiktatVerlauf.shared.neu(text: text, dauer: dauer, modell: modell.name)
            if self.nurProtokoll { Probe.log("diktat text=\(text)", privat: true) }
            else if self.ziel == .ki { KIEingabe.senden(text) }
            else { self.ausgeben(text) }
        }
    }

    /// Sprachvorgabe für das Modell: die gewählte Sprache, wenn es sie kann. Bei „Automatisch“ nichts, außer das
    /// Modell erkennt die Sprache nicht selbst: Dann gilt die Sprache des Macs (statt eines Zusatzmodells zur Spracherkennung).
    static func sprache(fuer m: DiktatModell) -> String? {
        let wahl = Pref.string(Pref.diktatSprache)
        if wahl != "auto", !wahl.isEmpty { return m.sprachen.contains(wahl) ? wahl : nil }
        guard !m.sprachErkennung else { return nil }
        let mac = String((Locale.preferredLanguages.first ?? "de").prefix(2))
        return m.sprachen.contains(mac) ? mac : nil
    }

    /// Aufnahme verwerfen (Esc). Der Grund steht im Protokoll: Vorher endete gut ein Viertel der Aufnahmen
    /// still, ohne dass sich sagen ließ, warum (Fehleranalyse 12.12.2026).
    func abbrechen(_ grund: String = "") {
        guard zustand == .aufnahme else { return }
        Probe.log("diktat verworfen\(grund.isEmpty ? "" : ": " + grund)")
        aufnahme.verwerfen()
        tonWiederAn()
        haelt = false; eingerastet = false
        zustand = .ruhe
    }

    private func tonWiederAn() {
        guard stummGestellt else { return }
        stummGestellt = false
        SystemVolume.muted = false
        // Nachsehen: Schaltet das Ausgabegerät gerade um (AirPods nach dem Schließen des Mikrofons), kann das
        // Einschalten verloren gehen. Der Ton darf nach dem Diktat nie aus bleiben.
        let dieser = lauf
        for warten in [0.5, 1.2, 2.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + warten) { [weak self] in
                // Auch während des Umsetzens (dauert bei langen Texten länger als diese Nachprüfungen)
                guard let self, self.lauf == dieser, self.zustand != .aufnahme, SystemVolume.muted else { return }
                SystemVolume.muted = false
                Probe.log("diktat: Ton nach \(warten) s noch einmal eingeschaltet")
            }
        }
    }

    /// Im Probelauf: Tondatei statt Mikrofon
    func probe(datei: URL) {
        guard zustand == .ruhe, let modell = DiktatModelle.shared.gewaehlt, let pfad = DiktatModelle.shared.pfad(modell),
              let toene = DiktatEngine.toene(aus: datei) else { Probe.log("diktat probe: kein Modell oder Datei unlesbar"); return }
        zustand = .erkennt
        DiktatEngine.shared.erkennen(toene, pfad: pfad.path, sprache: Self.sprache(fuer: modell)) { [weak self] text in
            self?.zustand = .ruhe
            Probe.log("diktat text=\(text ?? "–")", privat: true)
            if let text, !text.isEmpty { DiktatVerlauf.shared.neu(text: text, dauer: Double(toene.count) / 16000, modell: modell.name) }
        }
    }

    /// Im Probelauf: Zustand und Pegel von Hand setzen (für Bildschirmfotos der Anzeige)
    func probe(zustand z: Zustand, pegel p: [Float]? = nil) {
        bereit = true
        zustand = z
        if let p { pegel = p }
    }

    // MARK: Text ausgeben

    func ausgeben(_ erkannt: String, mitLeerzeichen: Bool = true) {
        let text = erkannt
        let pb = NSPasteboard.general
        // Nur kopieren, wenn so eingestellt oder wenn es kein Textfeld gibt (im Finder würde ⌘V sonst eine
        // Textdatei anlegen, Richard 07.12.2026). Die Notch zeigt dann kurz „kopiert“.
        let ausgabe = Pref.string(Pref.diktatAusgabe)
        if ausgabe == "kopieren" || !Self.textfeldVorne() {
            ZwischenablageWaechter.stumm(1)
            pb.clearContents()
            pb.setString(text, forType: .string)
            beiKopiert()
            return
        }
        // Über die Zwischenablage einfügen (⌘V) und den alten Inhalt danach zurücklegen
        let vorher: [[NSPasteboard.PasteboardType: Data]] = (pb.pasteboardItems ?? []).map { item in
            var d: [NSPasteboard.PasteboardType: Data] = [:]
            for t in item.types { if let v = item.data(forType: t) { d[t] = v } }
            return d
        }
        // Einfügen und Zurücklegen sind kein Kopieren: keine Anzeige
        ZwischenablageWaechter.stumm(2.5)
        pb.clearContents()
        pb.setString(text, forType: .string)
        let marke = pb.changeCount
        // Kurz warten, damit die App die neue Zwischenablage sieht, dann ⌘V als echten Tastendruck schicken:
        // ⌘ drücken, V drücken und loslassen, ⌘ loslassen. Ein einzelnes V mit ⌘-Markierung übersehen manche Apps
        // (Electron, Browser), und noch gehaltene Sondertasten (fn, ⌃, ⌥) würden sonst mitgeschickt.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { Self.befehlV() }
        // „Einfügen und kopieren“ (Richard 14.12.2026): Der Text bleibt danach in der Zwischenablage
        guard ausgabe != "beides", Pref.bool(Pref.diktatZwischenablage) else { return }
        // Erst nach 1,5 s zurücklegen: Langsame Apps lesen die Zwischenablage spät und setzten sonst den alten Text ein
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            // Nur zurücklegen, wenn inzwischen nichts anderes kopiert wurde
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

    /// ⌘V wie von der Tastatur: eigene Ereignisquelle, damit physisch gehaltene Tasten nicht hineinspielen
    /// Marke an selbst erzeugten Tasten (⌘V, Enter): Der eigene Tasten-Abgriff lässt sie durch, statt eine neue
    /// Aufnahme damit zu beenden oder zu verwerfen
    static let eigeneTaste: Int64 = 0x4E49_5343

    static func befehlV() {
        let quelle = CGEventSource(stateID: .privateState)
        let cmd: CGKeyCode = 55, v: CGKeyCode = 9
        let folge: [(CGKeyCode, Bool, CGEventFlags)] = [(cmd, true, .maskCommand), (v, true, .maskCommand),
                                                        (v, false, .maskCommand), (cmd, false, [])]
        for (i, (taste, unten, flags)) in folge.enumerated() {
            let e = CGEvent(keyboardEventSource: quelle, virtualKey: taste, keyDown: unten)
            e?.flags = flags
            e?.setIntegerValueField(.eventSourceUserData, value: eigeneTaste)
            e?.post(tap: .cghidEventTap)
            if i < folge.count - 1 { usleep(8_000) }
        }
    }

    /// Gibt es vorne ein Feld, in das Text eingefügt werden kann? Im Finder (und auf dem Schreibtisch) nur, wenn
    /// gerade ein Textfeld bearbeitet wird, etwa beim Umbenennen oder in der Suche. In anderen Apps nur dann „nein“,
    /// wenn die Bedienungshilfen sicher etwas anderes als Text melden (Liste, Tabelle, Knopf …); im Zweifel wird
    /// eingefügt wie bisher, denn manche Apps (Electron, Spiele) melden gar nichts.
    static func textfeldVorne() -> Bool {
        let finder = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder"
        let system = AXUIElementCreateSystemWide()
        var wert: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &wert) == .success,
              let w = wert, CFGetTypeID(w) == AXUIElementGetTypeID() else { return !finder }
        let element = w as! AXUIElement
        var rolle: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &rolle)
        let r = rolle as? String ?? ""
        let textRollen: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]
        if textRollen.contains(r) { return true }
        var bereich: CFTypeRef?
        let hatAuswahl = AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &bereich) == .success
        if finder { return hatAuswahl }
        let keinText: Set<String> = ["AXList", "AXOutline", "AXTable", "AXBrowser", "AXImage", "AXButton", "AXCell", "AXRow"]
        return !(keinText.contains(r) && !hatAuswahl)
    }
}

/// Verlauf der diktierten Texte (`~/Library/Application Support/Nische/Diktat/verlauf.json`).
@MainActor
final class DiktatVerlauf: ObservableObject {
    static let shared = DiktatVerlauf()

    struct Eintrag: Codable, Identifiable, Equatable {
        var id = UUID()
        var zeit: Date
        var text: String
        var dauer: Double
        var modell: String
    }

    @Published private(set) var eintraege: [Eintrag] = []
    private static let datei = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Nische/Diktat/verlauf.json")

    private init() {
        if let d = try? Data(contentsOf: Self.datei), let e = try? JSONDecoder().decode([Eintrag].self, from: d) { eintraege = e }
    }

    func neu(text: String, dauer: Double, modell: String) {
        eintraege.insert(Eintrag(zeit: Date(), text: text, dauer: dauer, modell: modell), at: 0)
        let grenze = 50 // immer die letzten 50 (Einstellung entfernt, 14.12.2026)
        if eintraege.count > grenze { eintraege.removeLast(eintraege.count - grenze) }
        sichern()
    }

    func loeschen(_ e: Eintrag) { eintraege.removeAll { $0.id == e.id }; sichern() }
    func leeren() { eintraege = []; sichern() }

    private func sichern() {
        try? FileManager.default.createDirectory(at: Self.datei.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let d = try? JSONEncoder().encode(eintraege) { try? d.write(to: Self.datei, options: .atomic) }
    }
}

/// Tastenkürzel: eine Taste mit Sondertasten oder nur Sondertasten (z. B. Fn allein, ⌃⌥).
struct DiktatKuerzel: Equatable {
    /// Tastencode; nil = nur Sondertasten
    var taste: Int?
    var sonder: CGEventFlags

    static let wichtig: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift, .maskSecondaryFn]
    static let fn = DiktatKuerzel(taste: nil, sonder: .maskSecondaryFn)

    /// Gespeicherte Form: „fn“, „m:<Sondertasten>“ oder „k:<Taste>:<Sondertasten>“
    init(text: String) {
        let p = text.split(separator: ":").map(String.init)
        if p.count == 2, p[0] == "m", let m = UInt64(p[1]) { taste = nil; sonder = CGEventFlags(rawValue: m) }
        // Tastencode als UInt16 lesen: Ein verbogener Eintrag (negativ, zu groß) bräche sonst CGKeyCode(…)/UInt32(…) ab
        else if p.count == 3, p[0] == "k", let k = UInt16(p[1]), let m = UInt64(p[2]) { taste = Int(k); sonder = CGEventFlags(rawValue: m) }
        else { self = .fn }
    }
    init(taste: Int?, sonder: CGEventFlags) { self.taste = taste; self.sonder = sonder.intersection(Self.wichtig) }

    var text: String {
        if self == .fn { return "fn" }
        if let taste { return "k:\(taste):\(sonder.rawValue)" }
        return "m:\(sonder.rawValue)"
    }

    static var aktuell: DiktatKuerzel { DiktatKuerzel(text: Pref.string(Pref.diktatTaste)) }

    var anzeige: String {
        var s = ""
        if sonder.contains(.maskSecondaryFn) { s += "fn " }
        if sonder.contains(.maskControl) { s += "⌃" }
        if sonder.contains(.maskAlternate) { s += "⌥" }
        if sonder.contains(.maskShift) { s += "⇧" }
        if sonder.contains(.maskCommand) { s += "⌘" }
        if let taste { s += Self.name(taste) }
        return s.trimmingCharacters(in: .whitespaces)
    }

    private static func name(_ code: Int) -> String {
        let fest: [Int: String] = [49: L("Leertaste"), 36: "↩", 48: "⇥", 51: "⌫", 53: "esc", 76: "⌤", 117: "⌦",
                                   123: "←", 124: "→", 125: "↓", 126: "↑", 122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5",
                                   97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
                                   105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19"]
        if let n = fest[code] { return n }
        // Zeichen der Taste in der aktuellen Tastaturbelegung
        if let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: true),
           let z = NSEvent(cgEvent: e)?.charactersIgnoringModifiers, !z.isEmpty { return z.uppercased() }
        return "Taste \(code)"
    }
}

/// Fängt das Kürzel systemweit ab (braucht wie die Lautstärke-Anzeige die Freigabe „Bedienungshilfen“).
/// Während der Aufnahme: Esc verwirft, Enter beendet und setzt um.
@MainActor
final class DiktatTaste {
    static let shared = DiktatTaste()
    /// Solange in den Einstellungen ein neues Kürzel aufgenommen wird, ruht die Erkennung
    static var pausiert = false

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var warten: Timer?
    /// Das Kürzel ist gerade gedrückt (Diktat bzw. „Mit der KI sprechen“)
    private var unten = false
    private var kiUnten = false

    func start() {
        if AXIsProcessTrusted() { einrichten(); return }
        warten = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] t in
            Task { @MainActor in
                guard let self, AXIsProcessTrusted() else { return }
                t.invalidate(); self.einrichten()
            }
        }
    }

    private func einrichten() {
        guard tap == nil else { return }
        let maske: CGEventMask = (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: maske, callback: diktatTapCallback, userInfo: nil) else { return }
        tap = t
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
    }

    fileprivate func wiederAn() { if let tap { CGEvent.tapEnable(tap: tap, enable: true) } }

    /// true = Ereignis verschlucken
    fileprivate func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let diktatAn = Pref.bool(Pref.diktatAn), kiAn = Pref.bool(Pref.kiSprechenAn)
        guard diktatAn || kiAn, !Self.pausiert else { return false }
        let diktat = Diktat.shared
        let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
        let sonder = event.flags.intersection(DiktatKuerzel.wichtig)

        // Beide Kürzel gleich prüfen; das zweite heißt „Mit der KI sprechen“ und schickt den Text an eine KI-App
        var kuerzel: [(k: DiktatKuerzel, ki: Bool)] = []
        if diktatAn { kuerzel.append((DiktatKuerzel.aktuell, false)) }
        if kiAn, !Pref.string(Pref.kiSprechenTaste).isEmpty { kuerzel.append((DiktatKuerzel(text: Pref.string(Pref.kiSprechenTaste)), true)) }

        for (k, ki) in kuerzel {
            let istUnten = ki ? kiUnten : unten
            func setze(_ w: Bool) { if ki { kiUnten = w } else { unten = w } }
            if type == .flagsChanged {
                guard k.taste == nil else { continue }
                let passt = sonder == k.sonder
                if passt, !istUnten { setze(true); diktat.gedrueckt(ki: ki) }
                else if !passt, istUnten {
                    setze(false)
                    // Weitere Sondertaste dazu (⌃⌥ → ⌃⌥⌘): Das war ein anderes Kürzel, keine Aufnahme. Ist es das
                    // Kürzel „Mit der KI sprechen“, wird die laufende Aufnahme dazu, statt neu zu beginnen.
                    if !ki, let andere = kuerzel.first(where: { $0.ki }), andere.k.taste == nil, sonder == andere.k.sonder,
                       diktat.zustand == .aufnahme, diktat.ziel == .text {
                        kiUnten = true
                        diktat.zuKIWechseln()
                    } else if sonder.isSuperset(of: k.sonder) { diktat.abbrechen("anderes Kürzel") } else { diktat.losgelassen() }
                }
                continue
            }
            if let taste = k.taste, code == taste {
                // Pfeil- und F-Tasten tragen selbst das Fn-Zeichen: beim Vergleich nur beachten, wenn das Kürzel es verlangt
                let ohneFn: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
                if type == .keyDown, sonder.intersection(ohneFn) == k.sonder.intersection(ohneFn) {
                    if event.getIntegerValueField(.keyboardEventAutorepeat) == 0, !istUnten { setze(true); diktat.gedrueckt(ki: ki) }
                    return true
                }
                if type == .keyUp, istUnten { setze(false); diktat.losgelassen(); return true }
            }
        }
        if type == .flagsChanged { return false }

        guard type == .keyDown, diktat.zustand == .aufnahme else { return false }
        switch code {
        case 53: diktat.abbrechen("Esc"); return true          // Esc
        case 36, 76: diktat.beenden(); return true        // Enter
        default:
            // Eine andere Taste, während nur Sondertasten gehalten sind: Das Kürzel war als Sondertaste gemeint
            // (z. B. Fn + Rückschritt oder ⌃⌥V). Aufnahme verwerfen, wenn sie eben erst begonnen hat.
            if kuerzel.contains(where: { $0.k.taste == nil && ($0.ki ? kiUnten : unten) }) { diktat.abbrechen("Taste \(code) während des Kürzels") }
            return false
        }
    }
}

private func diktatTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    // Läuft auf dem Hauptthread (die Quelle hängt an dessen Schleife)
    let schlucken: Bool = MainActor.assumeIsolated {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { DiktatTaste.shared.wiederAn(); return false }
        // Eigene künstliche Tasten (Einfügen, Senden) sind keine Eingabe des Nutzers
        if event.getIntegerValueField(.eventSourceUserData) == Diktat.eigeneTaste { return false }
        return DiktatTaste.shared.handle(type, event)
    }
    return schlucken ? nil : Unmanaged.passUnretained(event)
}
