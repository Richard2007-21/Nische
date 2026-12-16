import AppKit
import SwiftUI

// Plugins für die Notch, gedacht als Live-Aktivitäten: Ein Plugin beschreibt, WAS zu sehen
// ist (links, rechts, eine Zeile darunter, die geöffnete Ansicht). WIE die Notch sich dabei bewegt, bestimmt allein
// Nische: Form, Größen, Federn und Übergänge sind für Plugins nicht erreichbar. Beschreibung der Schnittstelle: Plugins.md.

/// Baustein für einen Flügel der Notch
indirect enum PluginElement: Equatable {
    case symbol(String, Color?)
    case text(String, Color?)
    /// Größere Zahl oder kurzer Text (`size: "large"`), z. B. ein Spielstand
    case bigText(String, Color?)
    /// Bild aus dem Ordner des Plugins, oder eine https-Adresse (nur mit Recht „network“)
    case image(URL)
    /// Ring, 0…1
    case ring(Double, Color?)
    /// Läuft rückwärts bis zu einem Zeitpunkt, ohne dass das Plugin jede Sekunde melden muss
    case countdown(Date, Color?)
    /// Zählt seit einem Zeitpunkt hoch
    case stopwatch(Date, Color?)
    /// Die drei Punkte aus dem KI-Status (ruhe, denkt, werkzeug, fertig, wartet, fehler, limit)
    case dots(Stand, Color?)
    /// Bis zu drei Bausteine nebeneinander
    case row([PluginElement])

    /// Aus dem, was das Skript übergibt: Text, Zahl, Objekt mit einem der Schlüssel oder eine Liste davon

    /// Zeitpunkt in Millisekunden seit 1970 aus dem Skript. Nur endliche, plausible Werte: NaN, unendlich oder
    /// riesige Zahlen (z. B. aus einem unlesbaren Datum) ließen die Anzeige beim Umrechnen hart abbrechen.
    static func zeitpunkt(_ any: Any?) -> Date? {
        guard let v = (any as? NSNumber)?.doubleValue, v.isFinite, abs(v) < 1e14 else { return nil }
        return Date(timeIntervalSince1970: v / 1000)
    }
    init?(_ any: Any?, ordner: URL?, netz: Bool = false) {
        if let s = any as? String { self = .text(s, nil); return }
        if let n = any as? NSNumber { self = .text(n.stringValue, nil); return }
        if let liste = any as? [Any] {
            // Keine Liste in der Liste (Plugins.md: nur Bausteine): Sonst liefe die Rekursion bei tief
            // verschachtelten Listen aus einem Skript bis zum Stapelüberlauf
            let teile = liste.prefix(3).filter { !($0 is [Any]) }.compactMap { PluginElement($0, ordner: ordner, netz: netz) }
            guard !teile.isEmpty else { return nil }
            self = teile.count == 1 ? teile[0] : .row(teile)
            return
        }
        guard let d = any as? [String: Any] else { return nil }
        let farbe = (d["color"] as? String).flatMap(Color.init(hex:))
        func zeit(_ k: String) -> Date? { Self.zeitpunkt(d[k]) }
        let gross = d["size"] as? String == "large"
        if let s = d["symbol"] as? String { self = .symbol(s, farbe) }
        else if let t = (d["text"] as? String) ?? (d["text"] as? NSNumber)?.stringValue { self = gross ? .bigText(t, farbe) : .text(t, farbe) }
        else if d["image"] != nil { guard let u = Self.bild(d["image"], ordner: ordner, netz: netz) else { return nil }; self = .image(u) }
        else if let n = d["ring"] as? NSNumber { self = .ring(min(1, max(0, n.doubleValue)), farbe) }
        else if let t = zeit("countdown") { self = .countdown(t, farbe) }
        else if let t = zeit("stopwatch") { self = .stopwatch(t, farbe) }
        else if let s = d["dots"] as? String {
            let staende: [String: Stand] = ["ruhe": .ruhe, "denkt": .denkt, "werkzeug": .werkzeug, "fertig": .fertig,
                                            "wartet": .wartet, "fehler": .fehler, "limit": .limit]
            self = .dots(staende[s] ?? .denkt, farbe)
        } else { return nil }
    }

    static let schrift = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)
    static let grosseSchrift = NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .semibold)

    /// Bild: Datei im Plugin-Ordner oder https-Adresse (nur mit Recht „network“)
    static func bild(_ roh: Any?, ordner: URL?, netz: Bool) -> URL? {
        guard let s = roh as? String, !s.isEmpty else { return nil }
        if s.hasPrefix("https://") { return netz ? URL(string: s) : nil }
        guard let ordner, !s.contains("..") else { return nil }
        return ordner.appendingPathComponent(s)
    }

    /// Breite des Bausteins: daraus ergibt sich die Breite der Flügel
    var breite: CGFloat { breite() }
    func breite(nurMinuten: Bool = false) -> CGFloat {
        func text(_ s: String, _ f: NSFont = Self.schrift) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: f]).width) }
        switch self {
        case .symbol: return 16
        case .text(let s, _): return min(96, text(s))
        case .bigText(let s, _): return min(96, text(s, Self.grosseSchrift))
        case .image: return 18
        case .ring: return 14
        case .countdown(let d, _), .stopwatch(let d, _):
            // Die Anzeige rundet auf (nur Minuten: ab 59:01 schon „1h 00m“), darum etwas vor der vollen Stunde breiter
            let lang = abs(d.timeIntervalSinceNow) > (nurMinuten ? 3540 : 3599)
            return text(nurMinuten ? (lang ? "0h 00m" : "00m") : lang ? "0:00:00" : "00:00")
        case .dots: return ceil(Morph.breite * 15 / Morph.hoehe)
        case .row(let e): return e.map { $0.breite(nurMinuten: nurMinuten) }.reduce(0, +) + CGFloat(max(0, e.count - 1)) * 4
        }
    }
}

/// Zeile der geöffneten Ansicht: Text, oder Beschriftung mit Wert und optional einem Balken
struct PluginItem: Equatable {
    var label: String?
    var value: String?
    var bar: Double?
    var color: Color?
}

struct PluginButton: Equatable, Identifiable {
    var id: String
    var title: String?
    var symbol: String?
    /// Statt das Plugin zu rufen, eine Adresse öffnen (für Aktivitäten von außen, die kein Skript haben)
    var url: URL?
}

/// Spielstand-Ansicht der geöffneten Notch (Richard 07.12.2026, nach der Live-Aktivität für Fußball auf dem iPhone):
/// links und rechts Wappen mit Namen, dazwischen die Zahlen, in der Mitte ein Bild (Liga) und darunter ein Text mit
/// farbigem Punkt (Spielminute). Kleine rote Marken über einer Zahl, z. B. rote Karten.
struct PluginScoreboard: Equatable {
    struct Seite: Equatable {
        var bild: URL?
        var name: String
        var wert: String
        var marken: Int
    }
    var links: Seite
    var rechts: Seite
    var mitteBild: URL?
    var mitteSymbol: String?
    var mitteText: String?
    /// Countdown unter dem Spielstand (statt des Texts), z. B. bis zum Anpfiff
    var mitteCountdown: Date?
    var punkt: Color?

    init?(_ any: Any?, ordner: URL?, netz: Bool) {
        guard let d = any as? [String: Any] else { return nil }
        func seite(_ k: String) -> Seite? {
            guard let o = d[k] as? [String: Any] else { return nil }
            return Seite(bild: PluginElement.bild(o["image"], ordner: ordner, netz: netz),
                         name: String((o["name"] as? String ?? "").prefix(24)),
                         wert: String(((o["score"] as? String) ?? (o["score"] as? NSNumber)?.stringValue ?? "").prefix(4)),
                         marken: min(3, max(0, (o["marks"] as? NSNumber)?.intValue ?? 0)))
        }
        guard let l = seite("home"), let r = seite("away") else { return nil }
        links = l; rechts = r
        let m = d["center"] as? [String: Any] ?? [:]
        mitteBild = PluginElement.bild(m["image"], ordner: ordner, netz: netz)
        mitteSymbol = m["symbol"] as? String
        mitteText = (m["text"] as? String).map { String($0.prefix(16)) }
        mitteCountdown = PluginElement.zeitpunkt(m["countdown"])
        punkt = (m["dot"] as? String).flatMap(Color.init(hex:))
    }
}

/// Geöffnete Notch: Kopf mit Symbol, Titel und Unterzeile, bis zu drei Zeilen, bis zu vier Knöpfe.
/// Mit `scoreboard` statt Kopf und Zeilen die Spielstand-Ansicht.
struct PluginExpanded: Equatable {
    var scoreboard: PluginScoreboard?
    var symbol: String?
    var color: Color?
    var title: String
    var subtitle: String?
    var items: [PluginItem] = []
    var buttons: [PluginButton] = []

    init?(_ any: Any?, ordner: URL? = nil, netz: Bool = false) {
        guard let d = any as? [String: Any] else { return nil }
        scoreboard = PluginScoreboard(d["scoreboard"], ordner: ordner, netz: netz)
        symbol = d["symbol"] as? String
        color = (d["color"] as? String).flatMap(Color.init(hex:))
        title = d["title"] as? String ?? ""
        subtitle = d["subtitle"] as? String
        items = ((d["items"] as? [Any]) ?? []).prefix(3).compactMap { roh in
            if let s = roh as? String { return PluginItem(label: s) }
            guard let i = roh as? [String: Any] else { return nil }
            return PluginItem(label: i["label"] as? String ?? i["text"] as? String,
                              value: i["value"] as? String ?? (i["value"] as? NSNumber)?.stringValue,
                              bar: (i["bar"] as? NSNumber).map { min(1, max(0, $0.doubleValue)) },
                              color: (i["color"] as? String).flatMap(Color.init(hex:)))
        }
        buttons = ((d["buttons"] as? [Any]) ?? []).prefix(4).compactMap { roh in
            guard let b = roh as? [String: Any], let id = b["id"] as? String else { return nil }
            return PluginButton(id: id, title: b["title"] as? String, symbol: b["symbol"] as? String,
                                url: (b["url"] as? String).flatMap(URL.init(string:)))
        }
    }
}

/// Kleine Ansicht für eine geteilte Seite der offenen Notch (zwei Funktionen nebeneinander, Richard 13.12.2026):
/// oben in der äußeren Ecke ein Baustein groß, darunter Titel, Untertitel, höchstens zwei Zeilen und zwei runde Knöpfe
struct PluginHalf: Equatable {
    var corner: PluginElement?
    var title: String
    var subtitle: String?
    var items: [PluginItem] = []
    var buttons: [PluginButton] = []

    init?(_ any: Any?, ordner: URL?, netz: Bool) {
        guard let d = any as? [String: Any] else { return nil }
        corner = PluginElement(d["corner"], ordner: ordner, netz: netz)
        title = d["title"] as? String ?? ""
        subtitle = d["subtitle"] as? String
        items = ((d["items"] as? [Any]) ?? []).prefix(2).compactMap { roh in
            if let s = roh as? String { return PluginItem(label: s) }
            guard let i = roh as? [String: Any] else { return nil }
            return PluginItem(label: i["label"] as? String ?? i["text"] as? String,
                              value: i["value"] as? String ?? (i["value"] as? NSNumber)?.stringValue,
                              bar: (i["bar"] as? NSNumber).map { min(1, max(0, $0.doubleValue)) },
                              color: (i["color"] as? String).flatMap(Color.init(hex:)))
        }
        buttons = ((d["buttons"] as? [Any]) ?? []).prefix(2).compactMap { roh in
            guard let b = roh as? [String: Any], let id = b["id"] as? String else { return nil }
            return PluginButton(id: id, title: b["title"] as? String, symbol: b["symbol"] as? String,
                                url: (b["url"] as? String).flatMap(URL.init(string:)))
        }
        if corner == nil, title.isEmpty, items.isEmpty { return nil }
    }
}

/// Was ein Plugin gerade zeigt
struct PluginActivity: Equatable {
    var leading: PluginElement?
    var trailing: PluginElement?
    var expanded: PluginExpanded?
    /// Kleine Ansicht für die geteilte Seite; fehlt sie, baut Nische eine aus `expanded`
    var half: PluginHalf?

    init?(_ any: Any?, ordner: URL?, netz: Bool = false) {
        guard let d = any as? [String: Any] else { return nil }
        leading = PluginElement(d["leading"], ordner: ordner, netz: netz)
        trailing = PluginElement(d["trailing"], ordner: ordner, netz: netz)
        expanded = PluginExpanded(d["expanded"], ordner: ordner, netz: netz)
        half = PluginHalf(d["half"], ordner: ordner, netz: netz)
        if leading == nil, trailing == nil, expanded == nil { return nil }
    }
}

/// Zeile unter der Notch, die für ein paar Sekunden erscheint (wie beim Titelwechsel der Musik)
struct PluginPeek: Equatable {
    var plugin: String
    var symbol: String?
    /// Farbe des Symbols („#RRGGBB“), sonst grau
    var farbe: Color?
    var text: String
    var nummer: Int
}

/// Eintrag einer Favoriten-Auswahl (`favorites`): fest im Manifest oder vom Skript mit `nische.setOptions` geliefert
struct PluginOption: Equatable, Identifiable {
    var wert: String
    var titel: String
    var untertitel: String?
    /// https-Adresse (nur mit Recht „network“) oder Datei im Plugin-Ordner
    var bild: String?
    var symbol: String?
    /// Weitere Wörter, die die Suche findet (z. B. „München“ zu „Bayern Munich“)
    var stichworte: String?
    var id: String { wert }

    init(wert: String, titel: String, untertitel: String? = nil, bild: String? = nil, symbol: String? = nil) {
        self.wert = wert; self.titel = titel; self.untertitel = untertitel; self.bild = bild; self.symbol = symbol
    }
    init?(_ roh: Any?) {
        guard let o = roh as? [String: Any] else { return nil }
        let w = (o["value"] as? String) ?? (o["value"] as? NSNumber)?.stringValue
        guard let w, !w.isEmpty, w.count <= 120 else { return nil }
        wert = w
        titel = String((PluginManifest.text(o["title"]) ?? w).prefix(80))
        untertitel = (PluginManifest.text(o["subtitle"])).map { String($0.prefix(80)) }
        bild = o["image"] as? String
        symbol = o["symbol"] as? String
        stichworte = (o["keywords"] as? String).map { String($0.prefix(200)) }
    }
    var json: [String: Any] {
        var d: [String: Any] = ["value": wert, "title": titel]
        if let untertitel { d["subtitle"] = untertitel }
        if let bild { d["image"] = bild }
        if let symbol { d["symbol"] = symbol }
        if let stichworte { d["keywords"] = stichworte }
        return d
    }
}

/// Gruppe einer Favoriten-Auswahl, z. B. „Ligen“ und „Vereine“
struct PluginFavoritGruppe: Equatable, Identifiable {
    var id: String
    var titel: String
    var optionen: [PluginOption]
}

/// Einstellung eines Plugins (Manifest `settings`): Schalter, Auswahl oder Textfeld
struct PluginEinstellung: Equatable, Identifiable {
    enum Art: String { case toggle, choice, text, favorites }
    var key: String
    var art: Art
    var titel: String
    var info: String?
    /// Vorgabe: bei `toggle` "true"/"false", sonst der Text
    var vorgabe: String
    var optionen: [(wert: String, titel: String)] = []
    /// Nur bei `favorites`: Gruppen zum Anklicken mit Sternchen (Richard 07.12.2026)
    var gruppen: [PluginFavoritGruppe] = []
    var id: String { key }

    static func == (a: PluginEinstellung, b: PluginEinstellung) -> Bool {
        a.key == b.key && a.art == b.art && a.titel == b.titel && a.vorgabe == b.vorgabe && a.optionen.map(\.wert) == b.optionen.map(\.wert) && a.gruppen == b.gruppen
    }
}

/// Programm, das Nische für ein Plugin nachlädt (Manifest `tools`)
struct PluginTool: Equatable {
    var id: String
    var name: String
    var url: String
    var sha256: String?
    var checksums: String?
    var license: String?
    var archive: String?
    var executable: String?
    var refreshDays: Double?
}

struct PluginFehler: LocalizedError {
    let text: String
    var errorDescription: String? { text }
}

/// Angaben aus `manifest.json`: Schlüssel, Typen und Regeln (Beschreibung: Plugins.md),
/// ohne `match`, `triggers` und `actionTitle`: Ein Notch-Plugin läuft dauernd und hängt an keinem Objekt.
struct PluginManifest: Equatable, Identifiable {
    var id: String
    var name: String
    var beschreibung: String
    var version: String
    var autor: String
    var homepage: String?
    var symbol: String
    var farbe: Color
    var skript: String
    /// „network“ (Internet), „run“ (Programme starten), „clipboard“ (Zwischenablage setzen)
    var rechte: Set<String>
    var einstellungen: [PluginEinstellung] = []
    var tools: [PluginTool] = []
    /// Hinweis, dem man einmal zustimmen muss, bevor das Plugin eingeschaltet wird
    var zustimmung: String?
    /// Aktion für die Ablage (`actionTitle`, `match`): Das Plugin nimmt Dateien, Links oder Texte an (`nische.onDrop`)
    var ablage: PluginAblage?

    static let bekannteRechte: Set<String> = ["network", "run", "clipboard"]
    static var appVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1" }

    /// Text direkt oder je Sprache ({"de": …, "en": …}): Deutsch, sonst Englisch, sonst der alphabetisch erste
    static func text(_ roh: Any?) -> String? {
        if let s = roh as? String { return s }
        if let m = roh as? [String: String] { return (Sprache.englisch ? m["en"] ?? m["de"] : m["de"] ?? m["en"]) ?? m.sorted { $0.key < $1.key }.first?.value }
        return nil
    }

    private static func passt(_ s: String, _ muster: String) -> Bool { s.range(of: muster, options: .regularExpression) != nil }
    static func neuer(_ a: String, als b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    init(_ d: [String: Any]) throws {
        if let schema = d["schema"] as? NSNumber, schema.intValue != 1 { throw PluginFehler(text: "schema muss 1 sein") }
        guard let id = d["id"] as? String, id.count <= 120,
              Self.passt(id, #"^[A-Za-z0-9][A-Za-z0-9-]*(\.[A-Za-z0-9][A-Za-z0-9-]*)+$"#) else {
            throw PluginFehler(text: L("id fehlt oder ist ungültig (Muster wie io.github.name.mein-plugin)"))
        }
        guard let name = Self.text(d["name"]), !name.isEmpty else { throw PluginFehler(text: "name fehlt") }
        guard let version = d["version"] as? String, Self.passt(version, #"^\d+(\.\d+){0,2}$"#) else {
            throw PluginFehler(text: L("version fehlt oder ist ungültig (1, 1.2 oder 1.2.3, als Text)"))
        }
        let skript = d["script"] as? String ?? "main.js"
        guard skript.hasSuffix(".js"), !skript.contains("/"), !skript.hasPrefix(".") else {
            throw PluginFehler(text: L("script muss auf .js enden, ohne / und ohne Punkt am Anfang"))
        }
        let rechte = Set((d["permissions"] as? [String]) ?? [])
        if let fremd = rechte.subtracting(Self.bekannteRechte).sorted().first { throw PluginFehler(text: L("Unbekanntes Recht „%@“", fremd)) }
        if let min = d["minAppVersion"] as? String, Self.neuer(min, als: Self.appVersion) {
            throw PluginFehler(text: L("Braucht Nische %@ oder neuer", min))
        }
        self.id = id
        self.name = name
        self.version = version
        self.skript = skript
        self.rechte = rechte
        beschreibung = Self.text(d["description"]) ?? ""
        autor = d["author"] as? String ?? ""
        homepage = d["homepage"] as? String
        let icon = d["icon"] as? [String: Any]
        symbol = icon?["symbol"] as? String ?? "puzzlepiece.extension.fill"
        farbe = (icon?["color"] as? String).flatMap(Color.init(hex:)) ?? Color(white: 0.5)
        zustimmung = Self.text(d["consent"])
        ablage = PluginAblage(d, name: name)
        for roh in (d["settings"] as? [[String: Any]]) ?? [] {
            guard let key = roh["key"] as? String, let art = (roh["type"] as? String).flatMap(PluginEinstellung.Art.init(rawValue:)),
                  let titel = Self.text(roh["title"]) else { throw PluginFehler(text: L("settings: key, type oder title fehlt")) }
            var e = PluginEinstellung(key: key, art: art, titel: titel, info: Self.text(roh["info"]), vorgabe: "")
            e.optionen = ((roh["options"] as? [[String: Any]]) ?? []).compactMap { o in
                guard let w = o["value"] as? String else { return nil }
                return (w, Self.text(o["title"]) ?? w)
            }
            switch art {
            case .toggle: e.vorgabe = (roh["default"] as? Bool) == true ? "true" : "false"
            case .choice:
                guard !e.optionen.isEmpty else { throw PluginFehler(text: L("settings „%@“: options fehlt", key)) }
                e.vorgabe = roh["default"] as? String ?? e.optionen[0].wert
            case .text: e.vorgabe = roh["default"] as? String ?? ""
            case .favorites:
                e.gruppen = ((roh["groups"] as? [[String: Any]]) ?? []).compactMap { g in
                    guard let gid = g["id"] as? String, Self.passt(gid, #"^[A-Za-z0-9._-]+$"#) else { return nil }
                    return PluginFavoritGruppe(id: gid, titel: Self.text(g["title"]) ?? gid,
                                               optionen: ((g["options"] as? [Any]) ?? []).compactMap(PluginOption.init))
                }
                guard !e.gruppen.isEmpty else { throw PluginFehler(text: L("settings „%@“: groups fehlt (je id und title)", key)) }
                e.vorgabe = "{}"
            }
            einstellungen.append(e)
        }
        for roh in (d["tools"] as? [[String: Any]]) ?? [] {
            guard let tid = roh["id"] as? String, Self.passt(tid, #"^[A-Za-z0-9._-]+$"#), let tname = roh["name"] as? String,
                  let url = roh["url"] as? String, url.hasPrefix("https://") else { throw PluginFehler(text: L("tools: id, name oder url (https) fehlt")) }
            let t = PluginTool(id: tid, name: tname, url: url, sha256: roh["sha256"] as? String, checksums: roh["checksums"] as? String,
                               license: roh["license"] as? String, archive: roh["archive"] as? String, executable: roh["executable"] as? String,
                               refreshDays: (roh["refreshDays"] as? NSNumber)?.doubleValue)
            guard t.sha256 != nil || t.checksums != nil else { throw PluginFehler(text: L("tools „%@“: sha256 oder checksums fehlt", tid)) }
            if let a = t.archive { guard a == "zip", let x = t.executable, !x.hasPrefix("/"), !x.contains("..") else { throw PluginFehler(text: L("tools „%@“: archive muss zip sein, mit executable", tid)) } }
            tools.append(t)
        }
        if !tools.isEmpty, !rechte.contains("run") { throw PluginFehler(text: L("tools braucht das Recht „run“")) }
    }
}

extension Color {
    /// „#RRGGBB“ oder „RRGGBB“
    init?(hex: String) {
        let s = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}
