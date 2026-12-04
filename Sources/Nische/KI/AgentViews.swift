import SwiftUI

/// Was ein Flügel der KI-Anzeige zeigt (Einstellungen → KI-Status → Links / Rechts)
enum KISlotArt: String, CaseIterable {
    case symbol, modell, punkte, sitzung, woche, beide, zeit, nichts
    var titel: String {
        switch self {
        case .symbol: "App-Symbol"
        case .modell: "KI-Modell"
        case .punkte: "Ladeanimation"
        case .sitzung: "Sitzungslimit"
        case .woche: "Wochenlimit"
        case .beide: "Sitzung und Woche"
        case .zeit: "Arbeitszeit"
        case .nichts: "Nichts"
        }
    }
    static var links: KISlotArt { KISlotArt(rawValue: Pref.string(Pref.aiLinks)) ?? .symbol }
    static var rechts: KISlotArt { KISlotArt(rawValue: Pref.string(Pref.aiRechts)) ?? .punkte }
}

/// Farbe eines Flügels: Standard (weiß, Limits nach Auslastung), in der Farbe der KI (Claude orange …) oder immer weiß
enum KISlotFarbe: String, CaseIterable {
    case standard, ki, weiss
    var titel: String { switch self { case .standard: "Standard"; case .ki: "Farbe der KI"; case .weiss: "Weiß" } }
    static var links: KISlotFarbe { KISlotFarbe(rawValue: Pref.string(Pref.aiLinksFarbe)) ?? .standard }
    static var rechts: KISlotFarbe { KISlotFarbe(rawValue: Pref.string(Pref.aiRechtsFarbe)) ?? .standard }
}

extension Anbieter {
    /// Erkennungsfarbe des Anbieters (auf Schwarz gut sichtbar); ohne eigene Farbe weiß
    var farbe: Color {
        switch self {
        case .claude: Color(red: 0.85, green: 0.47, blue: 0.34)      // Claude-Orange #D97757
        case .codex: Color(red: 0.06, green: 0.64, blue: 0.5)        // ChatGPT-Grün #10A37F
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

    /// Grundfarbe für Schrift und Punkte
    private var ton: Color { farbe == .ki ? (agents.lead?.anbieter.farbe ?? .white) : .white }
    /// Limits: im Standard nach Auslastung (weiß, gelb, rot), sonst in der gewählten Farbe
    private func limitFarbe(_ w: Double?) -> Color { farbe == .standard ? LimitZahl.farbe(w) : ton }

    var body: some View {
        switch art {
        case .symbol: AppIcon(bundleID: agents.leadApp, size: 18)
        case .modell:
            Text(agents.modellKurz)
                .font(Self.schrift)
                .foregroundStyle(ton.opacity(farbe == .ki ? 1 : 0.85))
                .lineLimit(1).fixedSize()
        // Die Punkte sind weiß gezeichnet: Malnehmen mit der Farbe färbt sie ein
        case .punkte: PunkteView(lauf: agents.punkte).colorMultiply(ton)
        case .sitzung: LimitZahl(wert: agents.limits?.sitzung, farbe: limitFarbe(agents.limits?.sitzung))
        case .woche: LimitZahl(wert: agents.limits?.woche, farbe: limitFarbe(agents.limits?.woche))
        case .beide:
            VStack(alignment: .trailing, spacing: -1.5) {
                LimitZahl(wert: agents.limits?.sitzung, klein: true, farbe: limitFarbe(agents.limits?.sitzung))
                LimitZahl(wert: agents.limits?.woche, klein: true, farbe: limitFarbe(agents.limits?.woche))
            }
        case .zeit: Arbeitszeit(seit: agents.arbeitetSeit, farbe: ton.opacity(farbe == .ki ? 1 : 0.85))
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
        case .symbol: return 18
        case .punkte: return ceil(Morph.breite * 15 / Morph.hoehe)
        case .modell: return text(agents.modellKurz)
        case .sitzung, .woche: return text("100 %")
        case .beide: return text("100 %", 8.5)
        case .zeit: return text((agents.arbeitetSeit.map { Date().timeIntervalSince($0) } ?? 0) >= 3600 ? "0:00:00" : "00:00")
        case .nichts: return 0
        }
    }
}

/// Auslastung in Prozent: weiß, ab 75 % gelb, ab 90 % rot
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
        return w >= 0.9 ? Color(red: 1, green: 0.36, blue: 0.32) : w >= 0.75 ? Color(red: 1, green: 0.8, blue: 0.3) : .white
    }
}

/// Wie lange der Chat schon arbeitet (Minuten:Sekunden, ab einer Stunde mit Stunden)
struct Arbeitszeit: View {
    let seit: Date?
    var farbe = Color.white.opacity(0.85)

    var body: some View {
        if let seit {
            TimelineView(.periodic(from: seit, by: 1)) { ctx in
                Text(Self.text(ctx.date.timeIntervalSince(seit)))
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(farbe)
                    .lineLimit(1).fixedSize()
            }
        }
    }

    static func text(_ s: TimeInterval) -> String {
        let t = max(0, Int(s))
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t % 3600 / 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
}

/// Geöffnete Notch: Sitzungs- und Wochenlimit als Balken, mit der Zeit bis zum Zurücksetzen
struct LimitLeiste: View {
    let limits: KILimits

    var body: some View {
        HStack(spacing: 14) {
            balken("Sitzung", limits.sitzung, limits.sitzungNeu)
            balken("Woche", limits.woche, limits.wocheNeu)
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
                Text(wert.map { "\(Int(($0 * 100).rounded())) %" } ?? "–").foregroundStyle(LimitZahl.farbe(wert))
            }
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .lineLimit(1)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(white: 0.147))
                    Capsule().fill(LimitZahl.farbe(wert)).frame(width: g.size.width * min(1, max(0, wert ?? 0)))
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
            let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "EE HH:mm"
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
                AppIcon(bundleID: alert.app, size: 18)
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
struct AgentListView: View {
    let chats: [Chat]
    @ObservedObject var agents: AgentMonitor

    var body: some View {
        // Sind Limits bekannt, stehen sie unten; dann passen zwei Chats darüber
        let limits = agents.limits.flatMap { $0.sitzung != nil || $0.woche != nil ? $0 : nil }
        VStack(alignment: .leading, spacing: 4) {
            ForEach(chats.prefix(limits == nil ? 3 : 2), id: \.id) { c in
                AgentRow(chat: c, unseen: agents.unseen.contains(AgentMonitor.key(c))) { agents.open(c.id) }
            }
            Spacer(minLength: 0)
            if let limits { LimitLeiste(limits: limits).padding(.bottom, 12) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct AgentRow: View {
    let chat: Chat
    let unseen: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 11) {
            AppIcon(bundleID: AgentMonitor.app(of: chat), size: 26)
            VStack(alignment: .leading, spacing: 0) {
                Text(chat.titel)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(unseen || chat.zustand != .fertig ? .white : Palette.secondary)
                Text(chat.zustand == .arbeitet ? chat.tut : chat.zustand.short)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            // Je Chat die drei Punkte in seinem Stand, wie die Zeilen in Threepoints Menü
            PunkteStandView(stand: unseen || chat.zustand == .arbeitet || chat.zustand == .frage ? AgentMonitor.stand(chat) : .ruhe, hoehe: 13)
                .opacity(chat.zustand == .arbeitet || chat.zustand == .frage || unseen ? 1 : 0.5)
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
        case .frage: "Wartet"
        case .fertig: "Fertig"
        case .fehler: "Fehler"
        case .limit: "Limit"
        case .arbeitet: "Arbeitet"
        case .ruhe: ""
        }
    }
}
