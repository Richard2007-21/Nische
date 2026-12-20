import SwiftUI

/// Was ein Flügel der KI-Anzeige zeigt (Einstellungen → KI-Status → Links / Rechts)
enum KISlotArt: String, CaseIterable {
    case symbol, anbieter, modell, punkte, sitzung, woche, beide, zeit, nichts
    var titel: String {
        switch self {
        case .symbol: L("App-Symbol")
        case .anbieter: L("KI-Symbol")
        case .modell: L("KI-Modell")
        case .punkte: L("Ladeanimation")
        case .sitzung: L("Sitzungslimit")
        case .woche: L("Wochenlimit")
        case .beide: L("Sitzung und Woche")
        case .zeit: L("Arbeitszeit")
        case .nichts: L("Nichts")
        }
    }
    /// Symbole und Modell nur links, Limits und Arbeitszeit nur rechts, die Ladeanimation auf beiden Seiten;
    /// „Nichts“ gibt es nicht mehr (Richard 14.12.2026). Ein alter Wert außerhalb davon gilt als Voreinstellung.
    static let linksErlaubt: [KISlotArt] = [.symbol, .anbieter, .modell, .punkte]
    static let rechtsErlaubt: [KISlotArt] = [.punkte, .sitzung, .woche, .beide, .zeit]
    static var links: KISlotArt { KISlotArt(rawValue: Pref.string(Pref.aiLinks)).flatMap { linksErlaubt.contains($0) ? $0 : nil } ?? .symbol }
    static var rechts: KISlotArt { KISlotArt(rawValue: Pref.string(Pref.aiRechts)).flatMap { rechtsErlaubt.contains($0) ? $0 : nil } ?? .punkte }
    /// Steht die KI nur auf einer Seite neben Timer, Musik, Plugin, Termin oder Download, zeigt sie, was
    /// eingestellt ist, nur keine Prozente (Richard 14.12.2026). Seit links nur Symbole, Modell oder die
    /// Ladeanimation stehen können, ist das immer die linke Seite.
    static var partner: KISlotArt {
        let prozent: [KISlotArt] = [.sitzung, .woche, .beide]
        return [links, rechts].first { !prozent.contains($0) && $0 != .nichts } ?? .punkte
    }
}

/// Die KI als zweite Anzeige (eine Seite) in der kleinen Notch: die eingestellte Anzeige (`KISlotArt.partner`)
struct KIPartner: View {
    let lauf: PunkteLauf
    var agents: AgentMonitor?

    var body: some View {
        if let agents { Inhalt(lauf: lauf, agents: agents) } else { PunkteView(lauf: lauf, hoehe: 13) }
    }

    /// Beobachtet den Monitor selbst: Was dasteht, hängt an der KI, die vorn steht (ihre eigene Anzeige oder die
    /// allgemeine, KIWahl), und die wechselt, ohne dass sich an der Ansicht außen etwas ändert
    private struct Inhalt: View {
        let lauf: PunkteLauf
        @ObservedObject var agents: AgentMonitor
        // Nur zum Beobachten: Umstellen in den Einstellungen zeigt sich sofort
        @AppStorage(Pref.aiLinks) private var links = KISlotArt.symbol.rawValue
        @AppStorage(Pref.aiRechts) private var rechts = KISlotArt.punkte.rawValue
        @AppStorage(Pref.aiFarbe) private var farbe = KISlotFarbe.standard.rawValue

        var body: some View {
            let art = agents.partnerArt
            if art == .punkte {
                PunkteView(lauf: lauf, hoehe: 13)
            } else {
                KISlot(art: art, farbe: agents.farbe, agents: agents)
            }
        }
    }
}

/// Eine Seite der kleinen KI-Anzeige. Beobachtet den Monitor selbst, damit sie wechselt, sobald eine andere KI
/// vorn steht oder man ihre Einstellung ändert (eigene Anzeige je KI, KIWahl).
struct KIFluegel: View {
    let links: Bool
    @ObservedObject var agents: AgentMonitor
    // Nur zum Beobachten: Umstellen der allgemeinen Anzeige zeigt sich sofort
    @AppStorage(Pref.aiLinks) private var alleLinks = KISlotArt.symbol.rawValue
    @AppStorage(Pref.aiRechts) private var alleRechts = KISlotArt.punkte.rawValue
    @AppStorage(Pref.aiFarbe) private var alleFarbe = KISlotFarbe.standard.rawValue

    var body: some View {
        KISlot(art: links ? agents.links : agents.rechts, farbe: agents.farbe, agents: agents)
    }
}

/// Farbe der KI-Anzeige (Richard 11.12.2026):
/// - Dynamisch (gespeichert als „standard“): Schrift weiß, Limits nach Auslastung (Grenzen selbst einstellbar),
///   das KI-Zeichen in seiner eigenen Farbe
/// - Farbe der KI: alles in der Farbe der KI (Claude orange …)
/// - Weiß: alles weiß, auch das KI-Zeichen und die Limits
/// - Akzentfarbe: alles in der Akzentfarbe aus den Systemeinstellungen
enum KISlotFarbe: String, CaseIterable {
    case standard, ki, weiss, akzent
    var titel: String {
        switch self { case .standard: L("Dynamisch"); case .ki: L("Farbe der KI"); case .weiss: L("Weiß"); case .akzent: L("Akzentfarbe") }
    }
    /// Eine Farbe für beide Seiten (Richard 11.12.2026)
    static var links: KISlotFarbe { KISlotFarbe(rawValue: Pref.string(Pref.aiFarbe)) ?? .standard }
    static var rechts: KISlotFarbe { links }
    static var akzentFarbe: Color { Color(nsColor: .controlAccentColor) }

    /// Grundfarbe für Schrift, Punkte und Balken
    func ton(_ a: Anbieter?) -> Color {
        switch self {
        case .ki: a?.farbe ?? .white
        case .akzent: Self.akzentFarbe
        default: .white
        }
    }
    /// Farbe für ein Limit: bei Dynamisch nach Auslastung, sonst die Grundfarbe
    func limit(_ w: Double?, _ a: Anbieter?) -> Color { self == .standard ? LimitZahl.farbe(w) : ton(a) }
    /// Färbt die Grundfarbe die ganze Anzeige (Farbe der KI, Akzentfarbe)?
    var faerbt: Bool { self == .ki || self == .akzent }
    /// Farbe der Schalter oben (Ton, Wach halten), wenn sie an sind
    func schalter(_ a: Anbieter?) -> Color {
        switch self {
        case .ki: a?.farbe ?? .blue
        case .akzent: Self.akzentFarbe
        default: Color(red: 0.04, green: 0.52, blue: 1)
        }
    }
}

extension Anbieter {
    /// Erkennungsfarbe des Anbieters (auf Schwarz gut sichtbar); ohne eigene Farbe weiß
    var farbe: Color {
        switch self {
        case .claude: Color(red: 0.85, green: 0.47, blue: 0.34)      // Claude-Orange #D97757
        case .codex, .chatgpt: .white        // weiß wie das Zeichen von OpenAI (Richard 15.12.2026, vorher ChatGPT-Grün)
        case .gemini: Color(red: 0.31, green: 0.55, blue: 0.97)
        case .copilot: Color(red: 0.54, green: 0.34, blue: 0.9)
        case .kiro: Color(red: 0.6, green: 0.4, blue: 1)
        default: .white
        }
    }
}

struct KISlot: View {
    let art: KISlotArt
    var farbe = KISlotFarbe.standard
    @ObservedObject var agents: AgentMonitor
    // Nur zum Beobachten: Ändern sich die Grenzen in den Einstellungen, wird sofort neu gezeichnet
    @AppStorage(Pref.aiLimitGelb) private var gelb = 75.0
    @AppStorage(Pref.aiLimitRot) private var rot = 90.0

    /// Grundfarbe für Schrift und Punkte
    private var ton: Color { farbe.ton(agents.leadAnbieter) }
    /// Limits: bei Dynamisch nach Auslastung (weiß, gelb, rot), sonst in der gewählten Farbe
    private func limitFarbe(_ w: Double?) -> Color { farbe.limit(w, agents.leadAnbieter) }

    var body: some View {
        switch art {
        case .symbol: AppIcon(bundleID: agents.leadApp, size: 18)
        // 13,5 pt groß, mittig im Feld des App-Symbols
        case .anbieter:
            AnbieterSymbol(anbieter: agents.leadAnbieter, size: 13.5, atmet: agents.stand == .denkt || agents.stand == .werkzeug, farbe: farbe)
                .frame(width: 18, height: 18)
        case .modell:
            Text(agents.modellKurz)
                .font(Self.schrift)
                .foregroundStyle(ton.opacity(farbe.faerbt ? 1 : 0.85))
                .lineLimit(1).fixedSize()
        // Die Punkte sind weiß gezeichnet: Malnehmen mit der Farbe färbt sie ein
        case .punkte: PunkteView(lauf: agents.punkte).colorMultiply(ton)
        case .sitzung: LimitZahl(wert: agents.anzeigeLimits?.sitzung, farbe: limitFarbe(agents.anzeigeLimits?.sitzung))
        case .woche: LimitZahl(wert: agents.anzeigeLimits?.woche, farbe: limitFarbe(agents.anzeigeLimits?.woche))
        case .beide:
            VStack(alignment: .trailing, spacing: -1.5) {
                LimitZahl(wert: agents.anzeigeLimits?.sitzung, klein: true, farbe: limitFarbe(agents.anzeigeLimits?.sitzung))
                LimitZahl(wert: agents.anzeigeLimits?.woche, klein: true, farbe: limitFarbe(agents.anzeigeLimits?.woche))
            }
        case .zeit: Arbeitszeit(seit: agents.arbeitetSeit, farbe: ton.opacity(farbe.faerbt ? 1 : 0.85))
        case .nichts: EmptyView()
        }
    }

    static let schrift = Font.system(size: 10.5, weight: .semibold)

    /// Breite des Inhalts: daraus ergibt sich, wie breit die Flügel sein müssen
    @MainActor static func breite(_ art: KISlotArt, _ agents: AgentMonitor) -> CGFloat {
        func text(_ s: String, _ groesse: CGFloat = 10.5) -> CGFloat {
            ceil((s as NSString).size(withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: groesse, weight: .semibold)]).width)
        }
        switch art {
        case .symbol, .anbieter: return 18
        case .punkte: return ceil(Morph.breite * 15 / Morph.hoehe)
        case .modell: return text(agents.modellKurz)
        case .sitzung, .woche: return text("100 %")
        case .beide: return text("100 %", 8.5)
        case .zeit: return text((agents.arbeitetSeit.map { Date().timeIntervalSince($0) } ?? 0) >= 3600 ? "0:00:00" : "00:00")
        case .nichts: return 0
        }
    }
}

/// Zeichen der KI selbst (Claude, ChatGPT bei Codex, Gemini …) statt der App, in der der Chat läuft. Die Zeichen
/// liegen fest in der App (`Resources/KI-Zeichen`, aus Simple Icons): Vorher wurden sie aus den Apps der Anbieter
/// auf dem Mac ausgeschnitten, und wer etwa Claude nur im Terminal nutzt, sah bloß ein „C“ (Richard 11.12.2026).
/// So sieht es auf jedem Mac gleich aus. Ohne Zeichen steht der Anfangsbuchstabe in der Farbe des Anbieters.
struct AnbieterSymbol: View {
    let anbieter: Anbieter?
    var size: CGFloat = 18
    /// Solange die KI arbeitet, „atmet“ das Zeichen: einmal in 2,4 s größer und heller, dann kleiner und dunkler.
    /// Am 04.12.2026 an einer Aufnahme gemessen, die Richard geschickt hat: gleichmäßige Schwingung,
    /// Größe 84 bis 100 %, Helligkeit 66 bis 100 %, beides im Gleichtakt.
    var atmet = false
    /// Farbwahl der KI-Anzeige (Einstellungen → KI-Status)
    var farbe = KISlotFarbe.standard
    @Environment(\.notchActive) private var active

    var body: some View {
        let zeichen = zeichenAnsicht
        if atmet {
            Bildtakt(intervall: 1.0 / 30, pausiert: !active) { ctx in
                let w = (sin(ctx.date.timeIntervalSinceReferenceDate * 2 * .pi / 2.4) + 1) / 2
                zeichen
                    .scaleEffect(0.85 + 0.15 * w)
                    .opacity(0.7 + 0.3 * w)
            }
        } else {
            zeichen
        }
    }

    @ViewBuilder private var zeichenAnsicht: some View {
        if let a = anbieter, let bild = Self.zeichen(a) {
            let form = Image(nsImage: bild)
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
            // Gemini in seinen Farben, nach dem Bild, das Richard geschickt hat (11.12.2026)
            if a == .gemini, farbe == .standard || farbe == .ki, let bunt = Self.geminiFarbig {
                Image(nsImage: bunt)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size, height: size)
            } else {
                form.foregroundStyle(Self.farbe(a, farbe))
            }
        } else if let a = anbieter {
            Text(String(a.name.prefix(1)))
                .font(.system(size: size * 0.8, weight: .bold, design: .rounded))
                .foregroundStyle(Self.farbe(a, farbe))
                .frame(width: size, height: size)
        } else {
            Circle().fill(Palette.secondary).frame(width: size * 0.4, height: size * 0.4)
        }
    }

    /// Dynamisch und Farbe der KI: das Zeichen in der eigenen Farbe der KI; Weiß: weiß; Akzentfarbe: in der Akzentfarbe
    static func farbe(_ a: Anbieter, _ wahl: KISlotFarbe) -> Color {
        switch wahl {
        case .weiss: .white
        case .akzent: KISlotFarbe.akzentFarbe
        default: a.farbe
        }
    }

    @MainActor private static let geminiFarbig: NSImage? =
        Bundle.main.url(forResource: "gemini-farbig", withExtension: "png", subdirectory: "KI-Zeichen").flatMap(NSImage.init(contentsOf:))

    /// Datei in `Resources/KI-Zeichen` (ohne Endung); nil: kein Zeichen, dann der Anfangsbuchstabe
    static func datei(_ a: Anbieter) -> String? {
        if case .andere(let n) = a, Anbieter.zu(appName: n) != a { return datei(Anbieter.zu(appName: n)) }
        return switch a {
        case .claude: "claude"
        case .codex, .chatgpt: "codex"
        case .gemini: "gemini"
        case .cursor: "cursor"
        case .copilot: "copilot"
        case .opencode: "opencode"
        // Richard 20.12.2026: auch für diese ein Zeichen statt des Anfangsbuchstabens (Quelle: KI-Zeichen/QUELLE.md)
        case .grok: "grok"
        case .kiro: "kiro"
        case .goose: "goose"
        case .pi: "pi"
        default: nil
        }
    }

    @MainActor private static var geladen: [String: NSImage] = [:]

    @MainActor static func zeichen(_ a: Anbieter) -> NSImage? {
        guard let name = datei(a) else { return nil }
        if let b = geladen[name] { return b }
        guard let url = Bundle.main.url(forResource: name, withExtension: "svg", subdirectory: "KI-Zeichen"),
              let bild = NSImage(contentsOf: url) else { return nil }
        bild.isTemplate = true
        geladen[name] = bild
        return bild
    }
}

/// Auslastung in Prozent: weiß, dann gelb, dann rot. Ab wann, stellt man unter KI-Status → Aussehen ein
/// (Voreinstellung 75 % und 90 %).
struct LimitZahl: View {
    let wert: Double?
    var klein = false
    var farbe: Color?

    var body: some View {
        Text(wert.map { "\(Int(($0 * 100).rounded())) %" } ?? "–")
            .font(.system(size: klein ? 8.5 : 10.5, weight: .semibold).monospacedDigit())
            .foregroundStyle(farbe ?? Self.farbe(wert))
            .lineLimit(1).fixedSize()
    }

    static func farbe(_ w: Double?) -> Color {
        guard let w else { return Color(white: 0.5) }
        let gelb = Pref.double(Pref.aiLimitGelb) / 100, rot = Pref.double(Pref.aiLimitRot) / 100
        return w >= rot ? Color(red: 1, green: 0.36, blue: 0.32) : w >= gelb ? Color(red: 1, green: 0.8, blue: 0.3) : .white
    }
}

/// Wie lange der Chat schon arbeitet (Minuten:Sekunden, ab einer Stunde mit Stunden)
struct Arbeitszeit: View {
    let seit: Date?
    var farbe = Color.white.opacity(0.85)
    var groesse: CGFloat = 10.5

    var body: some View {
        if let seit {
            TimelineView(.periodic(from: seit, by: 1)) { ctx in
                Text(Self.text(ctx.date.timeIntervalSince(seit)))
                    .font(.system(size: groesse, weight: .semibold).monospacedDigit())
                    .foregroundStyle(farbe)
                    .lineLimit(1).fixedSize()
            }
        }
    }

    static func text(_ s: TimeInterval) -> String {
        guard s.isFinite, s < 1e9 else { return "–" }
        let t = max(0, Int(s))
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t % 3600 / 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
}

/// Geöffnete Notch: Sitzungs- und Wochenlimit als Balken, mit der Zeit bis zum Zurücksetzen
struct LimitLeiste: View {
    let limits: KILimits
    /// Feste Farbe statt weiß/gelb/rot (nil = nach Auslastung)
    var ton: Color? = nil
    // Nur zum Beobachten: Ändern sich die Grenzen in den Einstellungen, wird sofort neu gezeichnet
    @AppStorage(Pref.aiLimitGelb) private var gelb = 75.0
    @AppStorage(Pref.aiLimitRot) private var rot = 90.0

    var body: some View {
        HStack(spacing: 14) {
            balken(L("Sitzung"), limits.sitzung, limits.sitzungNeu)
            balken(L("Woche"), limits.woche, limits.wocheNeu)
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
    }

    private func balken(_ name: String, _ wert: Double?, _ neu: Date?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(name).foregroundStyle(Palette.secondary)
                Spacer(minLength: 2)
                if let neu { Text(Self.bis(neu)).foregroundStyle(Color(white: 0.4)) }
                Text(wert.map { "\(Int(($0 * 100).rounded())) %" } ?? "–").foregroundStyle(ton ?? LimitZahl.farbe(wert))
            }
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .lineLimit(1)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(white: 0.147))
                    Capsule().fill(ton ?? LimitZahl.farbe(wert)).frame(width: g.size.width * min(1, max(0, wert ?? 0)))
                }
            }
            .frame(height: 4)
        }
        .frame(maxWidth: .infinity)
    }

    /// „in 2 h 10“ oder ab einem Tag der Wochentag
    static func bis(_ d: Date) -> String {
        let s = Int(d.timeIntervalSinceNow)
        guard s > 0 else { return "" }
        if s >= 86_400 {
            let f = DateFormatter(); f.locale = Sprache.locale; f.dateFormat = "EE HH:mm"
            return f.string(from: d)
        }
        return s >= 3600 ? "in \(s / 3600) h \(s % 3600 / 60)" : "in \(max(1, s / 60)) min"
    }
}

/// Meldung wie die HUDs: links App-Symbol und Zustand, rechts das Zeichen. Klick öffnet den Chat.
struct AgentPeekView: View {
    let alert: AgentAlert
    let notch: CGSize
    @ObservedObject var agents: AgentMonitor

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                // KI-Zeichen statt App-Symbol (Richard 11.12.2026)
                AnbieterSymbol(anbieter: agents.chats.first { $0.id == alert.chatID }?.anbieter ?? agents.leadAnbieter,
                               size: 15, farbe: KIWahl.farbe(agents.chats.first { $0.id == alert.chatID }?.anbieter ?? agents.leadAnbieter))
                    .frame(width: 18, height: 18)
                Text(alert.state.short)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .padding(.leading, 9)
            Spacer(minLength: 0)
            PunkteStandView(stand: alert.state == .frage ? .wartet : alert.state == .fertig ? .fertig
                            : alert.state == .limit ? .limit : .fehler, hoehe: 15)
                .padding(.trailing, 13)
        }
        .frame(height: notch.height)
        .contentShape(Rectangle())
        .onTapGesture { agents.open(alert.chatID) }
    }
}

/// Laufende, wartende und ungesehen fertige Chats (geöffnete Notch ohne Musik).
/// Die Farbwahl der KI-Anzeige gilt auch hier (Punkte, Balken, Schalter, Zeichen), damit es einheitlich aussieht
/// (Richard 07.12.2026; Akzentfarbe und Weiß seit 11.12.2026).
struct AgentListView: View {
    let chats: [Chat]
    @ObservedObject var agents: AgentMonitor
    @AppStorage(Pref.aiFarbe) private var farbWahl = "standard"

    var body: some View {
        // Sind Limits bekannt, stehen sie unten; dann passen zwei Chats darüber
        let limits = agents.limits.flatMap { $0.sitzung != nil || $0.woche != nil ? $0 : nil }
        let wahl = agents.farbe
        let ton: Color? = wahl == .standard ? nil : wahl.ton(agents.leadAnbieter)
        VStack(alignment: .leading, spacing: 4) {
            ForEach(chats.prefix(limits == nil ? 3 : 2), id: \.id) { c in
                AgentRow(chat: c, unseen: agents.unseen.contains(AgentMonitor.key(c)),
                         modell: agents.modelle[c.id].map(LimitLeser.lang),
                         ton: wahl.faerbt ? wahl.ton(c.anbieter) : nil, farbe: wahl) { agents.open(c.id) }
            }
            Spacer(minLength: 0)
            if let limits { LimitLeiste(limits: limits, ton: ton).padding(.bottom, 12) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// „Wach halten“ oben rechts neben der Kamera (geöffnete Notch, KI-Ansicht): ein grauer Kreis mit Tasse.
/// Antippen macht ihn blau (bei „Farbe der KI“ in deren Farbe), und kurz steigt Dampf aus der Tasse auf, als würde der
/// Kaffee heiß (Richard 07.12.2026, statt eines Schiebeschalters).
struct WachSchalter: View {
    @ObservedObject var agents: AgentMonitor
    @AppStorage(Pref.aiKeepAwake) private var an = false
    @State private var dampf = 0
    /// Drei Schwaden über der Tasse wie beim Kaffee-Symbol (Richard 07.12.2026): die mittlere höher und größer
    private static let schwaden: [(x: CGFloat, y: CGFloat, hoehe: CGFloat)] = [
        (-3.4, -6.2, 5.2), (-0.6, -7.4, 6.8), (2.2, -6.2, 5.2),
    ]

    var body: some View {
        let farbe = agents.farbe.schalter(agents.leadAnbieter)
        ZStack {
            // Ohne Ring (Richard 07.12.2026): nur die Fläche, grau oder in der Farbe
            Circle()
                .fill(an ? farbe.opacity(0.28) : Color(white: 0.17))
            Image(systemName: "cup.and.saucer.fill")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(an ? farbe : Color(white: 0.55))
                .offset(y: 2.5)
            // Dampf: steigt beim Einschalten aus der Tasse auf, bleibt kurz und verfliegt nach oben
            ForEach(Array(Self.schwaden.enumerated()), id: \.offset) { i, w in
                Dampfwelle()
                    .fill(an ? farbe : .white)
                    .frame(width: 2.4, height: w.hoehe)
                    .phaseAnimator([0, 1, 2, 3], trigger: dampf) { welle, phase in
                        welle
                            .opacity(phase == 1 || phase == 2 ? 1 : 0)
                            .scaleEffect(y: phase == 0 ? 0.4 : 1, anchor: .bottom)
                            .offset(x: w.x, y: w.y + (phase == 0 ? 2.5 : phase == 3 ? -4 : 0))
                    } animation: { phase in
                        switch phase {
                        case 1: .easeOut(duration: 0.35).delay(Double(i == 1 ? 0 : 1) * 0.1)
                        case 2: .linear(duration: 0.9)
                        case 3: .easeIn(duration: 0.6)
                        default: .linear(duration: 0)
                        }
                    }
            }
            .allowsHitTesting(false)
        }
        .frame(width: 24, height: 24)
        .contentShape(Circle())
        .onTapGesture {
            withAnimation(.easeOut(duration: 0.25)) { an.toggle() }
            if an { dampf += 1 }
            Haptics.tap()
            agents.updateAwake()
        }
        .help(an ? L("Mac bleibt wach, solange eine KI arbeitet") : L("Mac wach halten, solange eine KI arbeitet"))
    }
}

/// Töne an oder aus, oben links neben der Kamera (geöffnete Notch, KI-Ansicht), im selben Stil wie „Wach halten“
/// rechts: grauer Kreis mit Lautsprecher, an in Blau (bei „Farbe der KI“ in deren Farbe). Beim Einschalten laufen die
/// Schallwellen einmal aus dem Lautsprecher und der Ton „Fertig“ ist kurz zu hören (Richard 07.12.2026).
struct TonSchalter: View {
    @ObservedObject var agents: AgentMonitor
    @AppStorage(Pref.aiSound) private var an = false
    @State private var wellen = 0

    var body: some View {
        let farbe = agents.farbe.schalter(agents.leadAnbieter)
        ZStack {
            Circle()
                .fill(an ? farbe.opacity(0.28) : Color(white: 0.17))
            Image(systemName: an ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(an ? farbe : Color(white: 0.55))
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.variableColor.iterative.nonReversing, options: .speed(1.6), value: wellen)
                .offset(x: an ? 0.8 : 0)
        }
        .frame(width: 24, height: 24)
        .contentShape(Circle())
        .onTapGesture {
            withAnimation(.easeOut(duration: 0.25)) { an.toggle() }
            if an { wellen += 1; KITon.fertig.spielen() }
            Haptics.tap()
        }
        .help(an ? L("Töne der KI-Anzeige an") : L("Töne der KI-Anzeige aus"))
    }
}

/// Eine Dampfschwade wie beim Kaffee-Symbol: geschwungen, in der Mitte dicker, an beiden Enden spitz
private struct Dampfwelle: Shape {
    func path(in r: CGRect) -> Path {
        let n = 24
        let dicke = min(1.5, r.width * 0.55)
        let ausschlag = (r.width - dicke) / 2
        func punkt(_ t: CGFloat, _ seite: CGFloat) -> CGPoint {
            let x = r.midX + ausschlag * sin(t * .pi * 2.4 + 0.3)
            let d = dicke / 2 * sin(t * .pi) * seite
            return CGPoint(x: x + d, y: r.maxY - t * r.height)
        }
        var p = Path()
        p.move(to: punkt(0, 1))
        for k in 1...n { p.addLine(to: punkt(CGFloat(k) / CGFloat(n), 1)) }
        for k in stride(from: n, through: 0, by: -1) { p.addLine(to: punkt(CGFloat(k) / CGFloat(n), -1)) }
        p.closeSubpath()
        return p
    }
}

private struct AgentRow: View {
    let chat: Chat
    let unseen: Bool
    var modell: String?
    /// Farbe für Punkte, Modell und Arbeitszeit, nil = weiß
    var ton: Color?
    var farbe = KISlotFarbe.standard
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 11) {
            // KI-Zeichen statt App-Symbol (Richard 11.12.2026)
            AnbieterSymbol(anbieter: chat.anbieter, size: 20, atmet: chat.zustand == .arbeitet, farbe: farbe)
                .frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 0) {
                Text(chat.titel)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(unseen || chat.zustand != .fertig ? .white : Palette.secondary)
                // Darunter das Modell, das der Chat benutzt (Richard 07.12.2026), dann was er gerade tut
                HStack(spacing: 0) {
                    if let modell {
                        Text(modell).foregroundStyle(ton ?? Color.white.opacity(0.75))
                        Text(" · ").foregroundStyle(Palette.secondary)
                    }
                    Text(chat.zustand == .arbeitet ? chat.tut : chat.zustand.short)
                        .foregroundStyle(Palette.secondary)
                }
                .font(.system(size: 13))
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            // Wie lange der Chat schon arbeitet, dieselbe Uhr wie „Arbeitszeit“ in den Flügeln (Richard 11.12.2026)
            if chat.zustand == .arbeitet {
                Arbeitszeit(seit: chat.seit, farbe: ton ?? Color.white.opacity(0.75), groesse: 12)
            }
            // Je Chat die drei Punkte in seinem Stand
            // Fertig (auch Fehler, Limit) zeigt immer sein Zeichen, auch schon gesehen: die Punkte laufen zu einem
            // Kreis zusammen (Richard 17.12.2026); gesehen etwas blasser
            PunkteStandView(stand: unseen || chat.zustand != .ruhe ? AgentMonitor.stand(chat) : .ruhe, hoehe: 13)
                .colorMultiply(ton ?? .white)
                .opacity(chat.zustand == .arbeitet || chat.zustand == .frage || unseen ? 1 : 0.7)
        }
        .padding(.horizontal, 8)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.hover.opacity(hover ? 1 : 0)))
        .contentShape(Rectangle())
        .alwaysHover { h in withAnimation(.easeOut(duration: 0.14)) { hover = h } }
        .onTapGesture(perform: action)
    }
}

extension Zustand {
    var short: String {
        switch self {
        case .frage: L("Wartet")
        case .fertig: L("Fertig")
        case .fehler: L("Fehler")
        case .limit: L("Limit")
        case .arbeitet: L("Arbeitet")
        case .ruhe: ""
        }
    }
}
