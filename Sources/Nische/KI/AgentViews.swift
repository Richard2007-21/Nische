import SwiftUI

/// Was ein Flügel der KI-Anzeige zeigt (Einstellungen → KI-Status → Links / Rechts)
enum KISlotArt: String, CaseIterable {
    case symbol, anbieter, modell, punkte, sitzung, woche, beide, zeit, nichts
    var titel: String {
        switch self {
        case .symbol: "App-Symbol"
        case .anbieter: "KI-Symbol"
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
    /// Eine Farbe für beide Seiten (Richard 11.12.2026)
    static var links: KISlotFarbe { KISlotFarbe(rawValue: Pref.string(Pref.aiFarbe)) ?? .standard }
    static var rechts: KISlotFarbe { links }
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

    /// Farbe eines einfarbigen Zeichens in der Voreinstellung: wie die Marke auf dunklem Grund (Claude orange,
    /// ChatGPT weiß). Mit „Farbe der KI“ gilt `farbe`.
    var zeichenFarbe: Color { self == .claude ? farbe : .white }
}

struct KISlot: View {
    let art: KISlotArt
    var farbe = KISlotFarbe.standard
    @ObservedObject var agents: AgentMonitor

    /// Grundfarbe für Schrift und Punkte
    private var ton: Color { farbe == .ki ? (agents.leadAnbieter?.farbe ?? .white) : .white }
    /// Limits: im Standard nach Auslastung (weiß, gelb, rot), sonst in der gewählten Farbe
    private func limitFarbe(_ w: Double?) -> Color { farbe == .standard ? LimitZahl.farbe(w) : ton }

    var body: some View {
        switch art {
        case .symbol: AppIcon(bundleID: agents.leadApp, size: 18)
        // 13,5 pt groß wie im Vorbild, mittig im Feld des App-Symbols
        case .anbieter:
            AnbieterSymbol(anbieter: agents.leadAnbieter, size: 13.5, atmet: agents.stand == .denkt || agents.stand == .werkzeug, farbe: farbe)
                .frame(width: 18, height: 18)
        case .modell:
            Text(agents.modellKurz)
                .font(Self.schrift)
                .foregroundStyle(ton.opacity(farbe == .ki ? 1 : 0.85))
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

/// Zeichen der KI selbst (Claude, ChatGPT bei Codex, Gemini …) statt der App, in der der Chat läuft, und ohne
/// Kachel: Aus dem Symbol der App des Anbieters wird der Hintergrund herausgerechnet, übrig bleibt das Zeichen in
/// seinen Farben. Ist die App nicht auf dem Mac, steht der Anfangsbuchstabe in der Farbe des Anbieters.
struct AnbieterSymbol: View {
    let anbieter: Anbieter?
    var size: CGFloat = 18
    /// Solange die KI arbeitet, „atmet“ das Zeichen: einmal in 2,4 s größer und heller, dann kleiner und dunkler.
    /// Am 04.12.2026 an einer Aufnahme gemessen, die Richard als Vorbild geschickt hat: gleichmäßige Schwingung,
    /// Größe 84 bis 100 %, Helligkeit 66 bis 100 %, beides im Gleichtakt.
    var atmet = false
    /// Farbwahl der KI-Anzeige (Einstellungen → KI-Status)
    var farbe = KISlotFarbe.standard
    @Environment(\.notchActive) private var active

    var body: some View {
        // Einmal je Auswertung bilden, nicht in jedem Bild des Takts: Die Suche nach der App fragt jedes Mal LaunchServices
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

    /// Apps des Anbieters, die erste vorhandene zählt
    static func apps(_ a: Anbieter) -> [String] {
        switch a {
        case .claude: ["com.anthropic.claudefordesktop"]
        case .codex: ["com.openai.codex", "com.openai.chat"]
        case .gemini: ["com.google.GeminiMacOS"]
        case .cursor: ["com.todesktop.230313mzl4w4u92"]
        case .copilot: ["com.microsoft.copilot-mac"]
        case .grok: ["ai.x.GrokApp"]
        case .kiro: ["dev.kiro.desktop"]
        default: []
        }
    }

    @ViewBuilder private var zeichenAnsicht: some View {
        if let a = anbieter,
           let url = Self.apps(a).lazy.compactMap({ NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }).first,
           let z = Self.zeichen(url) {
            // Einfarbige Zeichen (Claude, ChatGPT) neu einfärben: So stand ChatGPT dunkelgrau auf der schwarzen
            // Notch und war kaum zu sehen, Claude weiß statt orange (Richard 11.12.2026). Mehrfarbige (Gemini)
            // behalten ihre Farben, außer bei „Weiß“.
            if z.einfarbig || farbe == .weiss {
                Image(nsImage: z.bild)
                    .renderingMode(.template)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .foregroundStyle(farbe == .weiss ? .white : farbe == .ki ? a.farbe : a.zeichenFarbe)
                    .frame(width: size, height: size)
            } else {
                Image(nsImage: z.bild)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size, height: size)
            }
        } else if let a = anbieter {
            Text(String(a.name.prefix(1)))
                .font(.system(size: size * 0.8, weight: .bold, design: .rounded))
                .foregroundStyle(a.farbe)
                .frame(width: size, height: size)
        } else {
            Circle().fill(Palette.secondary).frame(width: size * 0.4, height: size * 0.4)
        }
    }

    struct Zeichen {
        let bild: NSImage
        /// Nur eine Farbe (weiß, grau, schwarz): wird in der Farbe des Anbieters gezeichnet
        let einfarbig: Bool
    }

    @MainActor private static var fertig: [String: Zeichen] = [:]

    /// Zeichen ohne Kachel: Alles, was der Farbe der Kachel gleicht, wird durchsichtig. Danach auf das Zeichen zugeschnitten.
    @MainActor static func zeichen(_ app: URL) -> Zeichen? {
        if let b = fertig[app.path] { return b }
        let n = 160
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: n * 4, bitsPerPixel: 32),
              let ctx = NSGraphicsContext(bitmapImageRep: rep), let px = rep.bitmapData else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        NSWorkspace.shared.icon(forFile: app.path).draw(in: NSRect(x: 0, y: 0, width: n, height: n))
        NSGraphicsContext.restoreGraphicsState()
        func farbe(_ x: Int, _ y: Int) -> (Double, Double, Double, Double) {
            let i = (y * n + x) * 4, a = Double(px[i + 3]) / 255
            guard a > 0 else { return (0, 0, 0, 0) }
            return (Double(px[i]) / 255 / a, Double(px[i + 1]) / 255 / a, Double(px[i + 2]) / 255 / a, a)
        }
        // Wo die Kachel liegt (deckende Pixel): Das Symbol füllt nicht die ganze Fläche, drumherum ist Schatten
        var kx0 = n, ky0 = n, kx1 = 0, ky1 = 0
        for y in 0..<n { for x in 0..<n where px[(y * n + x) * 4 + 3] > 200 {
            kx0 = min(kx0, x); kx1 = max(kx1, x); ky0 = min(ky0, y); ky1 = max(ky1, y)
        } }
        guard kx1 > kx0, ky1 > ky0 else { return nil }
        let kb = Double(kx1 - kx0), kh = Double(ky1 - ky0)
        // Nur das Innere der Kachel zählt, als abgerundetes Rechteck knapp innerhalb ihres Rands (Glanzkante und
        // Schatten haben andere Farben als die Fläche). Vorher ein fester Ausschnitt von 16 bis 84 %: Der schnitt
        // die Strahlen von Claude ab.
        let rand = 0.05 * min(kb, kh)
        let ix0 = Double(kx0) + rand, ix1 = Double(kx1) - rand, iy0 = Double(ky0) + rand, iy1 = Double(ky1) - rand
        let radius = max(0, 0.225 * min(kb, kh) - rand)
        func innen(_ x: Int, _ y: Int) -> Bool {
            let mx = Double(x) + 0.5, my = Double(y) + 0.5
            guard mx > ix0, mx < ix1, my > iy0, my < iy1 else { return false }
            let dx = max(ix0 + radius - mx, 0, mx - (ix1 - radius)), dy = max(iy0 + radius - my, 0, my - (iy1 - radius))
            return dx * dx + dy * dy <= radius * radius
        }
        // Farbe der Kachel: knapp unter ihrer Oberkante, in der Mitte (dort liegt bei keinem dieser Symbole das Zeichen)
        let grund = farbe((kx0 + kx1) / 2, ky0 + Int(kh * 0.07))
        var x0 = n, y0 = n, x1 = 0, y1 = 0
        var buntSumme = 0.0, gewicht = 0.0
        for y in 0..<n {
            for x in 0..<n {
                let f = farbe(x, y)
                let abstand = max(abs(f.0 - grund.0), abs(f.1 - grund.1), abs(f.2 - grund.2))
                let a = innen(x, y) ? f.3 * min(1, max(0, (abstand - 0.1) / 0.22)) : 0
                let i = (y * n + x) * 4
                px[i] = UInt8(f.0 * a * 255); px[i + 1] = UInt8(f.1 * a * 255); px[i + 2] = UInt8(f.2 * a * 255); px[i + 3] = UInt8(a * 255)
                if a > 0.2 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) }
                if a > 0.5 { buntSumme += (max(f.0, f.1, f.2) - min(f.0, f.1, f.2)) * a; gewicht += a }
            }
        }
        guard x1 > x0, y1 > y0, let ganz = rep.cgImage,
              let teil = ganz.cropping(to: CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1)) else { return nil }
        let z = Zeichen(bild: NSImage(cgImage: teil, size: NSSize(width: teil.width, height: teil.height)),
                        einfarbig: gewicht > 0 && buntSumme / gewicht < 0.12)
        fertig[app.path] = z
        return z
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
        guard s.isFinite, s < 1e9 else { return "–" }
        let t = max(0, Int(s))
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t % 3600 / 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
}

/// Geöffnete Notch: Sitzungs- und Wochenlimit als Balken, mit der Zeit bis zum Zurücksetzen
struct LimitLeiste: View {
    let limits: KILimits
    /// Farbe der KI statt weiß/gelb/rot (nil = nach Auslastung)
    var ton: Color? = nil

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
/// Ist die KI-Anzeige auf „Farbe der KI“ gestellt, ist auch diese Ansicht in der Farbe der KI
/// (Punkte, Balken, Schalter), damit es einheitlich aussieht (Richard 07.12.2026).
struct AgentListView: View {
    let chats: [Chat]
    @ObservedObject var agents: AgentMonitor
    // Beide Seiten haben dieselbe Farbe, eine Abfrage genügt
    static var inKIFarbe: Bool { KISlotFarbe.links == .ki }

    var body: some View {
        // Sind Limits bekannt, stehen sie unten; dann passen zwei Chats darüber
        let limits = agents.limits.flatMap { $0.sitzung != nil || $0.woche != nil ? $0 : nil }
        let ton: Color? = Self.inKIFarbe ? (agents.leadAnbieter?.farbe ?? .white) : nil
        VStack(alignment: .leading, spacing: 4) {
            ForEach(chats.prefix(limits == nil ? 3 : 2), id: \.id) { c in
                AgentRow(chat: c, unseen: agents.unseen.contains(AgentMonitor.key(c)),
                         modell: agents.modelle[c.id].map(LimitLeser.lang),
                         ton: Self.inKIFarbe ? c.anbieter.farbe : nil) { agents.open(c.id) }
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
        let farbe = AgentListView.inKIFarbe ? (agents.leadAnbieter?.farbe ?? .blue) : Color(red: 0.04, green: 0.52, blue: 1)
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
        .help(an ? "Mac bleibt wach, solange eine KI arbeitet" : "Mac wach halten, solange eine KI arbeitet")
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
        let farbe = AgentListView.inKIFarbe ? (agents.leadAnbieter?.farbe ?? .blue) : Color(red: 0.04, green: 0.52, blue: 1)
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
        .help(an ? "Töne der KI-Anzeige an" : "Töne der KI-Anzeige aus")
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
    /// Farbe der KI für die Punkte, nil = weiß
    var ton: Color?
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 11) {
            AppIcon(bundleID: AgentMonitor.app(of: chat), size: 26)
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
            // Je Chat die drei Punkte in seinem Stand, wie die Zeilen in Threepoints Menü
            PunkteStandView(stand: unseen || chat.zustand == .arbeitet || chat.zustand == .frage ? AgentMonitor.stand(chat) : .ruhe, hoehe: 13)
                .colorMultiply(ton ?? .white)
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
