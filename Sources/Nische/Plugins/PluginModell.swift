import AppKit
import SwiftUI

// Plugins für die Notch, gedacht wie die Live-Aktivitäten der Dynamic Island: Ein Plugin beschreibt, WAS zu sehen
// ist (links, rechts, eine Zeile darunter, die geöffnete Ansicht). WIE die Notch sich dabei bewegt, bestimmt allein
// Nische: Form, Größen, Federn und Übergänge sind für Plugins nicht erreichbar. Beschreibung der Schnittstelle: Plugins.md.

/// Baustein für einen Flügel der Notch
indirect enum PluginElement: Equatable {
    case symbol(String, Color?)
    case text(String, Color?)
    /// Bild aus dem Ordner des Plugins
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
    init?(_ any: Any?, ordner: URL?) {
        if let s = any as? String { self = .text(s, nil); return }
        if let n = any as? NSNumber { self = .text(n.stringValue, nil); return }
        if let liste = any as? [Any] {
            let teile = liste.prefix(3).compactMap { PluginElement($0, ordner: ordner) }
            guard !teile.isEmpty else { return nil }
            self = teile.count == 1 ? teile[0] : .row(teile)
            return
        }
        guard let d = any as? [String: Any] else { return nil }
        let farbe = (d["color"] as? String).flatMap(Color.init(hex:))
        func zeit(_ k: String) -> Date? { (d[k] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) } }
        if let s = d["symbol"] as? String { self = .symbol(s, farbe) }
        else if let s = d["text"] as? String { self = .text(s, farbe) }
        else if let n = d["text"] as? NSNumber { self = .text(n.stringValue, farbe) }
        else if let s = d["image"] as? String, let ordner, !s.contains("..") { self = .image(ordner.appendingPathComponent(s)) }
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

    /// Breite des Bausteins: daraus ergibt sich die Breite der Flügel
    var breite: CGFloat {
        func text(_ s: String) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: Self.schrift]).width) }
        switch self {
        case .symbol: return 16
        case .text(let s, _): return min(96, text(s))
        case .image: return 18
        case .ring: return 14
        case .countdown(let d, _): return text(abs(d.timeIntervalSinceNow) >= 3600 ? "0:00:00" : "00:00")
        case .stopwatch(let d, _): return text(abs(d.timeIntervalSinceNow) >= 3600 ? "0:00:00" : "00:00")
        case .dots: return ceil(Morph.breite * 15 / Morph.hoehe)
        case .row(let e): return e.map(\.breite).reduce(0, +) + CGFloat(max(0, e.count - 1)) * 4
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

/// Geöffnete Notch: Kopf mit Symbol, Titel und Unterzeile, bis zu drei Zeilen, bis zu vier Knöpfe
struct PluginExpanded: Equatable {
    var symbol: String?
    var color: Color?
    var title: String
    var subtitle: String?
    var items: [PluginItem] = []
    var buttons: [PluginButton] = []

    init?(_ any: Any?) {
        guard let d = any as? [String: Any] else { return nil }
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

/// Was ein Plugin gerade zeigt
struct PluginActivity: Equatable {
    var leading: PluginElement?
    var trailing: PluginElement?
    var expanded: PluginExpanded?

    init?(_ any: Any?, ordner: URL?) {
        guard let d = any as? [String: Any] else { return nil }
        leading = PluginElement(d["leading"], ordner: ordner)
        trailing = PluginElement(d["trailing"], ordner: ordner)
        expanded = PluginExpanded(d["expanded"])
        if leading == nil, trailing == nil, expanded == nil { return nil }
    }
}

/// Zeile unter der Notch, die für ein paar Sekunden erscheint (wie beim Titelwechsel der Musik)
struct PluginPeek: Equatable {
    var plugin: String
    var symbol: String?
    var text: String
    var nummer: Int
}

/// Angaben aus `manifest.json`
struct PluginManifest: Equatable, Identifiable {
    var id: String
    var name: String
    var beschreibung: String
    var version: String
    var autor: String
    var symbol: String
    var farbe: Color
    var skript: String
    /// „network“ (Abrufe aus dem Netz), „run“ (Programme starten)
    var rechte: Set<String>

    init?(_ d: [String: Any]) {
        /// Text direkt oder je Sprache ({"de": …, "en": …}), wie bei BarDrop-Plugins
        func text(_ k: String) -> String? {
            if let s = d[k] as? String { return s }
            if let m = d[k] as? [String: String] { return m["de"] ?? m["en"] ?? m.values.first }
            return nil
        }
        guard let id = d["id"] as? String, id.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil,
              let name = text("name") else { return nil }
        self.id = id
        self.name = name
        beschreibung = text("description") ?? ""
        version = d["version"] as? String ?? ""
        autor = d["author"] as? String ?? ""
        let icon = d["icon"] as? [String: Any]
        symbol = icon?["symbol"] as? String ?? "puzzlepiece.extension.fill"
        farbe = (icon?["color"] as? String).flatMap(Color.init(hex:)) ?? Color(red: 0.4, green: 0.6, blue: 1)
        skript = d["script"] as? String ?? "main.js"
        rechte = Set((d["permissions"] as? [String]) ?? [])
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
