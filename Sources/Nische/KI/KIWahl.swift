import AppKit
import SwiftUI

/// Einstellungen je KI (Richard 20.12.2026): Jede KI ist an (Vorgabe, zeigt sich wie unter „Aussehen“ eingestellt),
/// aus (taucht in Nische gar nicht auf: keine Anzeige, keine Meldung, kein Ton, hält den Mac nicht wach) oder hat
/// eine eigene Anzeige (eigene linke und rechte Seite und eigene Farbe, nur solange diese KI vorn steht).
enum KIModus: String, CaseIterable {
    case an, aus, eigen
    var titel: String {
        switch self { case .an: L("An"); case .aus: L("Aus"); case .eigen: L("Eigene") }
    }
}

extension Anbieter {
    /// Kennung für die Einstellungen je KI. Was keine eigene Zeile hat, zählt als „andere“; eine Chat-App, die am
    /// Namen als bekannte KI erkannt wird, zählt zu dieser (wie beim Zeichen, siehe `AnbieterSymbol.datei`).
    var kennung: String {
        switch self {
        case .claude: return "claude"
        case .codex: return "codex"
        case .chatgpt: return "chatgpt"
        case .gemini: return "gemini"
        case .cursor: return "cursor"
        case .opencode: return "opencode"
        case .copilot: return "copilot"
        case .kiro: return "kiro"
        case .pi: return "pi"
        case .grok: return "grok"
        case .goose: return "goose"
        case .andere(let n):
            let b = Anbieter.zu(appName: n)
            return b == self ? KIWahl.andere : b.kennung
        }
    }

    /// Die KIs mit eigener Zeile in den Einstellungen, in dieser Reihenfolge; darunter steht „Andere KIs“
    static let einstellbar: [Anbieter] = [.claude, .chatgpt, .codex, .gemini, .grok, .copilot, .cursor, .opencode, .kiro, .goose, .pi]
}

/// Liest die Einstellungen je KI. Gespeichert je KI unter „aiKI.<Kennung>.<modus|links|rechts|farbe>“.
enum KIWahl {
    static let andere = "andere"
    static func schluessel(_ kennung: String, _ was: String) -> String { "aiKI.\(kennung).\(was)" }

    static func modus(kennung: String) -> KIModus {
        KIModus(rawValue: Pref.string(schluessel(kennung, "modus"))) ?? .an
    }
    static func modus(_ a: Anbieter?) -> KIModus { a.map { modus(kennung: $0.kennung) } ?? .an }
    /// Ganz ausgeblendet?
    static func aus(_ a: Anbieter) -> Bool { modus(a) == .aus }

    private static func eigen(_ a: Anbieter?, _ was: String) -> String? {
        guard let a, modus(a) == .eigen else { return nil }
        let s = Pref.string(schluessel(a.kennung, was))
        return s.isEmpty ? nil : s
    }

    /// Linke Seite der kleinen Anzeige, wenn diese KI vorn steht: ihre eigene, sonst die allgemeine
    static func links(_ a: Anbieter?) -> KISlotArt {
        eigen(a, "links").flatMap(KISlotArt.init(rawValue:)).flatMap { KISlotArt.linksErlaubt.contains($0) ? $0 : nil } ?? KISlotArt.links
    }
    static func rechts(_ a: Anbieter?) -> KISlotArt {
        let l = links(a)
        let r = eigen(a, "rechts").flatMap(KISlotArt.init(rawValue:)).flatMap { KISlotArt.rechtsErlaubt.contains($0) ? $0 : nil } ?? KISlotArt.rechts
        // Nie dasselbe auf beiden Seiten (kann nur entstehen, wenn eine Seite eigen und die andere allgemein ist)
        if r == l { return KISlotArt.rechtsErlaubt.first { $0 != l } ?? r }
        return r
    }
    /// Als zweite Anzeige neben Timer, Musik usw. (eine Seite, keine Prozente; siehe `KISlotArt.partner`)
    static func partner(_ a: Anbieter?) -> KISlotArt {
        let prozent: [KISlotArt] = [.sitzung, .woche, .beide]
        return [links(a), rechts(a)].first { !prozent.contains($0) && $0 != .nichts } ?? .punkte
    }
    static func farbe(_ a: Anbieter?) -> KISlotFarbe {
        eigen(a, "farbe").flatMap(KISlotFarbe.init(rawValue:)) ?? KISlotFarbe.links
    }
}

extension AgentMonitor {
    /// Was die kleine Anzeige gerade zeigt: nach der KI, die vorn steht (eigene Anzeige oder die allgemeine)
    var links: KISlotArt { KIWahl.links(leadAnbieter) }
    var rechts: KISlotArt { KIWahl.rechts(leadAnbieter) }
    var partnerArt: KISlotArt { KIWahl.partner(leadAnbieter) }
    var farbe: KISlotFarbe { KIWahl.farbe(leadAnbieter) }
}

// MARK: - Einstellungen

/// Abschnitt „Einzelne KIs“ ganz unten unter KI-Status: je KI eine Zeile mit Zeichen und An / Aus / Eigene
struct KIEinzelnAbschnitt: View {
    var body: some View {
        SettingsSection(L("Einzelne KIs"),
                        info: L("Für jede KI einzeln. An: Sie zeigt sich so, wie oben eingestellt. Aus: Sie taucht in Nische gar nicht auf, auch nicht mit Meldungen und Tönen, und hält den Mac nicht wach. Eigene: Sie bekommt eine eigene Anzeige; die gilt, solange diese KI vorn steht.")) {
            ForEach(Anbieter.einstellbar, id: \.kennung) { a in
                KIEinzeln(kennung: a.kennung, name: a.name, anbieter: a)
            }
            KIEinzeln(kennung: KIWahl.andere, name: L("Andere KIs"), anbieter: nil)
        }
    }
}

/// Eine KI: Zeile mit Zeichen, Name und Wahl; bei „Eigene“ darunter linke Seite, rechte Seite und Farbe
private struct KIEinzeln: View {
    let kennung: String
    let name: String
    /// nil: die Sammelzeile „Andere KIs“
    let anbieter: Anbieter?
    @AppStorage private var modus: String
    @AppStorage private var links: String
    @AppStorage private var rechts: String
    @AppStorage private var farbe: String
    // Nur zum Beobachten: Die Vorgabe für „Eigene“ kommt aus der allgemeinen Anzeige
    @AppStorage(Pref.aiLinks) private var alleLinks = "symbol"
    @AppStorage(Pref.aiRechts) private var alleRechts = "punkte"
    @AppStorage(Pref.aiFarbe) private var alleFarbe = "standard"

    init(kennung: String, name: String, anbieter: Anbieter?) {
        self.kennung = kennung; self.name = name; self.anbieter = anbieter
        _modus = AppStorage(wrappedValue: KIModus.an.rawValue, KIWahl.schluessel(kennung, "modus"))
        _links = AppStorage(wrappedValue: "", KIWahl.schluessel(kennung, "links"))
        _rechts = AppStorage(wrappedValue: "", KIWahl.schluessel(kennung, "rechts"))
        _farbe = AppStorage(wrappedValue: "", KIWahl.schluessel(kennung, "farbe"))
    }

    private static let modi: [(String, String)] = KIModus.allCases.map { ($0.rawValue, $0.titel) }
    private static let slotsLinks: [(String, String)] = KISlotArt.linksErlaubt.map { ($0.rawValue, $0.titel) }
    private static let slotsRechts: [(String, String)] = KISlotArt.rechtsErlaubt.map { ($0.rawValue, $0.titel) }
    private static let farben: [(String, String)] = KISlotFarbe.allCases.map { ($0.rawValue, $0.titel) }

    /// Für Vorschau und Lesen: Die Sammelzeile steht für eine KI ohne eigene Zeile
    private var fuer: Anbieter { anbieter ?? .andere(name: name) }
    private var aus: Bool { modus == KIModus.aus.rawValue }

    /// Gezeigt wird immer, was wirklich gilt (auch wenn noch nichts Eigenes gespeichert ist)
    private var linksWahl: Binding<String> {
        Binding(get: { KIWahl.links(fuer).rawValue }, set: { links = $0; geaendert() })
    }
    private var rechtsWahl: Binding<String> {
        Binding(get: { KIWahl.rechts(fuer).rawValue }, set: { rechts = $0; geaendert() })
    }
    private var farbWahl: Binding<String> {
        Binding(get: { KIWahl.farbe(fuer).rawValue }, set: { farbe = $0; geaendert() })
    }
    private var modusWahl: Binding<String> {
        Binding(get: { KIModus(rawValue: modus)?.rawValue ?? KIModus.an.rawValue }, set: { neu in
            // Erstes Mal „Eigene“: mit der allgemeinen Anzeige beginnen und sie festhalten, damit die eigene bleibt,
            // auch wenn man die allgemeine später ändert
            if neu == KIModus.eigen.rawValue {
                if links.isEmpty { links = KISlotArt.links.rawValue }
                if rechts.isEmpty { rechts = KISlotArt.rechts.rawValue }
                if farbe.isEmpty { farbe = KISlotFarbe.links.rawValue }
            }
            modus = neu
            geaendert()
        })
    }

    var body: some View {
        HStack(spacing: 10) {
            zeichen
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.black))
                .opacity(aus ? 0.45 : 1)
            Text(name)
                .font(.system(size: 13.5))
                .foregroundStyle(aus ? .secondary : .primary)
            Spacer(minLength: 8)
            SegmentedValue(selection: modusWahl, options: Self.modi)
        }
        .padding(.horizontal, SettingsTheme.rowPadding)
        .frame(minHeight: SettingsTheme.rowHeight)
        if modus == KIModus.eigen.rawValue {
            // Eingerückt unter die KI, zu der sie gehören
            Group {
                PickerRow(L("Linke Seite"), selection: linksWahl, options: Self.slotsLinks, menu: true,
                          gesperrt: AIPane.belegt(KIWahl.rechts(fuer).rawValue))
                PickerRow(L("Rechte Seite"), selection: rechtsWahl, options: Self.slotsRechts, menu: true,
                          gesperrt: AIPane.belegt(KIWahl.links(fuer).rawValue))
                PickerRow(L("Farbe"), selection: farbWahl, options: Self.farben, menu: true)
            }
            .padding(.leading, 36)
        }
    }

    @ViewBuilder private var zeichen: some View {
        if let anbieter {
            AnbieterSymbol(anbieter: anbieter, size: 15)
        } else {
            Image(systemName: "sparkles")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
        }
    }

    /// Sofort in der Notch: neu lesen (Aus blendet aus) und die Vorschau zeigt diese KI
    private func geaendert() {
        guard let model = AppDelegate.shared?.model else { return }
        model.agents.einstellungGeaendert(zeigen: aus ? nil : fuer)
        model.update()
    }
}
