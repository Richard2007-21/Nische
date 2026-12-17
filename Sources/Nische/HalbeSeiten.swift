import SwiftUI

// Zwei Funktionen auf einer Seite (Richard 13.12.2026, nach einem Bild vom Vorbild: Musik links, Kalender rechts):
// Laufen zwei Funktionen gleichzeitig, teilen sie sich die offene Notch, jede in einer reduzierten Ansicht. Oben in
// der äußeren Ecke neben der Kamera steht das Wichtigste groß (Cover, Datum, Ring, Zeichen der KI), darunter Text und
// höchstens eine Reihe Knöpfe. Ein Klick auf eine Hälfte geht zur großen Seite der Funktion (NotchModel.zeigeVoll);
// Wischen und Tab erreichen die großen Seiten ebenso. Geteilt wird nur, solange beide laufen (NotchModel.paar).
// Die Ablage braucht die ganze Breite und teilt sich nie eine Seite.

/// Linke oder rechte Hälfte: bestimmt, auf welcher Seite die äußere Ecke liegt
enum Haelfte {
    case links, rechts
    var aussen: HorizontalAlignment { self == .links ? .leading : .trailing }
    var ecke: Alignment { self == .links ? .topLeading : .topTrailing }
    var text: TextAlignment { self == .links ? .leading : .trailing }
}

struct GeteilteSeite: View {
    @ObservedObject var model: NotchModel
    let links: NotchModel.OpenSource
    let rechts: NotchModel.OpenSource

    var body: some View {
        // Beide Hälften genau gleich breit, der Strich immer genau in der Mitte (Richard 14.12.2026: ein langer
        // Titel links schob ihn sonst nach rechts)
        GeometryReader { g in
            let breite = max(0, (g.size.width - 1) / 2)
            HStack(spacing: 0) {
                haelfte(links, .links).frame(width: breite)
                // Trennstrich wie beim Vorbild: beginnt unter der Kamera und endet vor dem unteren Rand
                Rectangle()
                    .fill(Color(white: 0.16))
                    .frame(width: 1)
                    .padding(.top, model.notchSize.height + 14)
                    .padding(.bottom, 18)
                haelfte(rechts, .rechts).frame(width: breite)
            }
        }
    }

    private func haelfte(_ q: NotchModel.OpenSource, _ h: Haelfte) -> some View {
        HalbeSeite(model: model, quelle: q, haelfte: h)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: h.ecke)
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture { model.zeigeVoll(q) }
            .help(L("Groß zeigen"))
    }
}

/// Maße einer Hälfte: Abstand außen und zur Mitte, Größe des Elements in der Ecke neben der Kamera
private enum HalbMass {
    static let aussen: CGFloat = 18
    static let innen: CGFloat = 13
    static let oben: CGFloat = 16
    static let unten: CGFloat = 13
    /// Das Element in der Ecke darf nicht unter die Kamera reichen
    @MainActor static func ecke(_ notch: CGSize) -> CGFloat {
        min(52, max(36, (345 - notch.width) / 2 - aussen - 6))
    }
}

struct HalbeSeite: View {
    @ObservedObject var model: NotchModel
    let quelle: NotchModel.OpenSource
    let haelfte: Haelfte

    var body: some View {
        inhalt
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: haelfte.ecke)
            .padding(.top, HalbMass.oben)
            .padding(.bottom, HalbMass.unten)
            .padding(.leading, haelfte == .links ? HalbMass.aussen : HalbMass.innen)
            .padding(.trailing, haelfte == .links ? HalbMass.innen : HalbMass.aussen)
    }

    @ViewBuilder private var inhalt: some View {
        let ecke = HalbMass.ecke(model.notchSize)
        switch quelle {
        case .media: HalbMusik(media: model.media, haelfte: haelfte, ecke: ecke)
        case .kalender: HalbKalender(calendar: model.calendar, haelfte: haelfte)
        case .timer: HalbTimer(haelfte: haelfte, ecke: ecke, pomodoro: false)
        case .pomodoro: HalbTimer(haelfte: haelfte, ecke: ecke, pomodoro: true)
        case .ai: HalbKI(agents: model.agents, haelfte: haelfte, ecke: ecke)
        case .download: HalbDownload(haelfte: haelfte, ecke: ecke)
        case .plugin(let id): HalbPlugin(plugin: id, haelfte: haelfte, ecke: ecke)  // mit Sekunden wie geöffnet
        case .ablage, .rest, .paar: Color.clear
        }
    }
}

// MARK: - Musik

/// Cover in der Ecke, darunter Titel und Interpret, unten Zurück, Pause, Weiter
private struct HalbMusik: View {
    @ObservedObject var media: NowPlayingService
    let haelfte: Haelfte
    let ecke: CGFloat

    var body: some View {
        if let t = media.track {
            VStack(alignment: haelfte.aussen, spacing: 0) {
                Artwork(image: media.artwork, width: ecke, maxHeight: ecke, radius: 5, radiusShare: 0.2)
                    .opacity(t.playing ? 1 : 0.6)
                    .frame(width: ecke, height: ecke)
                    .onTapGesture { media.openSourceApp() }
                Spacer(minLength: 6)
                VStack(alignment: haelfte.aussen, spacing: -3) {
                    Marquee(text: t.title, font: .system(size: 13.5, weight: .semibold), color: .white)
                    Marquee(text: t.artist.isEmpty ? t.album : t.artist, font: .system(size: 13), color: Color(white: 0.505))
                }
                HStack(spacing: 4) {
                    ControlButton(symbol: t.hasTrackSkip ? "backward.fill" : "gobackward.15", size: 15,
                                  sprung: t.hasTrackSkip ? -1 : nil, zug: media.zurueckZug) { media.previous() }
                    ControlButton(symbol: t.playing ? "pause.fill" : "play.fill", size: 22) { media.togglePlayPause() }
                    ControlButton(symbol: t.hasTrackSkip ? "forward.fill" : "goforward.15", size: 15,
                                  sprung: t.hasTrackSkip ? 1 : nil, zug: media.vorZug) { media.next() }
                }
                .frame(height: 36)
                .frame(maxWidth: .infinity)
                .padding(.top, 2)
            }
        }
    }
}

// MARK: - Kalender

/// Wochentag und Tag in der Ecke, darunter die nächsten Termine
private struct HalbKalender: View {
    @ObservedObject var calendar: CalendarService
    let haelfte: Haelfte

    private static let wochentag: DateFormatter = {
        let f = DateFormatter(); f.locale = Sprache.locale; f.dateFormat = "EEE"; return f
    }()

    var body: some View {
        let heute = !calendar.today.isEmpty
        let liste = heute ? calendar.today : calendar.tomorrow
        VStack(alignment: haelfte.aussen, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if haelfte == .rechts, !heute, !liste.isEmpty { morgen }
                VStack(alignment: haelfte.aussen, spacing: 0) {
                    Text(Self.wochentag.string(from: Date()).replacingOccurrences(of: ".", with: "").uppercased())
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(NotchFarbe.rose)
                    Text("\(Calendar.current.component(.day, from: Date()))")
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(.white)
                        .padding(.top, -3)
                }
                if haelfte == .links, !heute, !liste.isEmpty { morgen }
            }
            VStack(spacing: 4) {
                ForEach(liste.prefix(2)) { e in TerminKachel(termin: e) }
                if liste.count > 2 {
                    Text(L("%@ weitere", liste.count - 2))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Palette.secondary)
                        .frame(maxWidth: .infinity, alignment: haelfte == .links ? .leading : .trailing)
                }
            }
            .padding(.top, 10)
            Spacer(minLength: 0)
        }
    }

    private var morgen: some View {
        Text(L("MORGEN"))
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(Palette.secondary)
    }
}

// MARK: - Timer

/// Ring in der Ecke, darunter die Restzeit groß und Pause/Abbrechen
private struct HalbTimer: View {
    @ObservedObject var timer = NischeTimer.shared
    @Environment(\.notchActive) private var aktiv
    let haelfte: Haelfte
    let ecke: CGFloat
    let pomodoro: Bool

    var body: some View {
        if !timer.aktiv, Stoppuhr.shared.benutzt { HalbStoppuhr(aussen: haelfte.aussen, ecke: ecke) } else { timerHaelfte }
    }

    private var timerHaelfte: some View {
        VStack(alignment: haelfte.aussen, spacing: 0) {
            Bildtakt(intervall: min(1, max(1.0 / 30, timer.dauer / 720)), pausiert: !aktiv || timer.pausiert) { ctx in
                TimerRing(anteil: timer.anteil(ctx.date), farbe: timer.farbe, strich: 3.2)
                    .frame(width: ecke * 0.8, height: ecke * 0.8)
            }
            .frame(width: ecke, height: ecke, alignment: haelfte == .links ? .leading : .trailing)
            Spacer(minLength: 4)
            Text(pomodoro ? L("Pomodoro") : L("Timer"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.secondary)
            Bildtakt(intervall: 0.25, pausiert: !aktiv || timer.pausiert) { ctx in
                Text(timer.restText(ctx.date))
                    .font(.system(size: 26, weight: .semibold).monospacedDigit())
                    .foregroundStyle(timer.farbe)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            HStack(spacing: 8) {
                rund(timer.pausiert ? "play.fill" : "pause.fill") { timer.pausiert ? timer.fortsetzen() : timer.pause() }
                rund("xmark") { timer.abbrechen() }
            }
            .padding(.top, 6)
        }
    }

    private func rund(_ symbol: String, _ aktion: @escaping () -> Void) -> some View {
        Button { aktion(); Haptics.tap() } label: {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(symbol == "xmark" ? Color(white: 0.75) : timer.farbe)
                .frame(width: 28, height: 28)
                .background(Circle().fill(symbol == "xmark" ? Color(white: 0.17) : timer.farbe.opacity(0.22)))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - KI

/// Zeichen der KI in der Ecke, darunter die (höchstens zwei) wichtigsten Chats
private struct HalbKI: View {
    @ObservedObject var agents: AgentMonitor
    let haelfte: Haelfte
    let ecke: CGFloat

    var body: some View {
        // Sind Limits bekannt, stehen Sitzung und Woche unten (Richard 14.12.2026); dann passt ein Chat darüber
        let limits = agents.limits.flatMap { $0.sitzung != nil || $0.woche != nil ? $0 : nil }
        let chats = Array(agents.relevant.prefix(limits == nil ? 2 : 1))
        VStack(alignment: haelfte.aussen, spacing: 0) {
            AnbieterSymbol(anbieter: chats.first?.anbieter ?? agents.leadAnbieter, size: ecke * 0.62,
                           atmet: chats.first?.zustand == .arbeitet)
                .frame(width: ecke, height: ecke, alignment: haelfte == .links ? .leading : .trailing)
            VStack(alignment: haelfte.aussen, spacing: 7) {
                ForEach(chats, id: \.id) { c in
                    Button { agents.open(c.id) } label: {
                        VStack(alignment: haelfte.aussen, spacing: 0) {
                            Text(c.titel)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.white)
                            Text(c.zustand == .arbeitet ? c.tut : c.zustand.short)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(c.zustand == .frage ? Color.orange : Palette.secondary)
                        }
                        .lineLimit(1)
                        .multilineTextAlignment(haelfte.text)
                        .frame(maxWidth: .infinity, alignment: haelfte == .links ? .leading : .trailing)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 12)
            Spacer(minLength: 0)
            if let limits {
                let wahl = KISlotFarbe.links
                HalbLimits(limits: limits, ton: wahl == .standard ? nil : wahl.ton(agents.leadAnbieter))
            }
        }
    }
}

/// Sitzungs- und Wochenlimit übereinander: Name, Prozent, darunter ein dünner Balken (wie `LimitLeiste`, schmaler)
private struct HalbLimits: View {
    let limits: KILimits
    var ton: Color?
    // Nur zum Beobachten: Ändern sich die Grenzen in den Einstellungen, wird sofort neu gezeichnet
    @AppStorage(Pref.aiLimitGelb) private var gelb = 75.0
    @AppStorage(Pref.aiLimitRot) private var rot = 90.0

    var body: some View {
        VStack(spacing: 6) {
            zeile(L("Sitzung"), limits.sitzung)
            zeile(L("Woche"), limits.woche)
        }
    }

    private func zeile(_ name: String, _ wert: Double?) -> some View {
        let farbe = ton ?? LimitZahl.farbe(wert)
        return VStack(spacing: 3) {
            HStack(spacing: 4) {
                Text(name).foregroundStyle(Palette.secondary)
                Spacer(minLength: 2)
                Text(wert.map { "\(Int(($0 * 100).rounded())) %" } ?? "–").foregroundStyle(farbe)
            }
            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
            .lineLimit(1)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(white: 0.147))
                    Capsule().fill(farbe).frame(width: g.size.width * min(1, max(0, wert ?? 0)))
                }
            }
            .frame(height: 3)
        }
    }
}

// MARK: - Downloads

/// Ring in der Ecke, darunter Name und Stand des (ersten) laufenden Downloads
private struct HalbDownload: View {
    @ObservedObject var dl = DownloadWaechter.shared
    let haelfte: Haelfte
    let ecke: CGFloat

    var body: some View {
        let laufend = dl.eintraege.filter { !$0.fertig }
        let e = laufend.first ?? dl.eintraege.first
        VStack(alignment: haelfte.aussen, spacing: 0) {
            DownloadRing(anteil: dl.gesamtAnteil, fertig: dl.allesFertig, unbestimmt: dl.unbestimmt, strich: 3.2, quelle: dl.gesamtQuelle)
                .frame(width: ecke * 0.8, height: ecke * 0.8)
                .frame(width: ecke, height: ecke, alignment: haelfte == .links ? .leading : .trailing)
                .padding(.bottom, 12)
            if let e {
                Text(laufend.count > 1 ? L("%@ Downloads", laufend.count) : e.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(DownloadWaechter.zeile(e))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(Palette.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Erweiterungen

/// Spielstand: Wappen, Zahlen und Stand; sonst Symbol, Titel und die ersten Zeilen
private struct HalbPlugin: View {
    @ObservedObject var host = PluginHost.shared
    let plugin: String
    let haelfte: Haelfte
    let ecke: CGFloat

    var body: some View {
        let a = host.aktivitaeten[plugin]
        if let h = a?.half {
            eigene(h)
        } else if let sb = a?.expanded?.scoreboard {
            spielstand(sb)
        } else if let e = a?.expanded {
            VStack(alignment: haelfte.aussen, spacing: 0) {
                Image(systemName: e.symbol ?? Funktionen.symbol("plugin:" + plugin))
                    .font(.system(size: ecke * 0.38, weight: .semibold))
                    .foregroundStyle(e.color ?? .white)
                    .frame(width: ecke * 0.8, height: ecke * 0.8)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(white: 0.11)))
                Spacer(minLength: 4)
                Text(e.title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                if let u = e.subtitle, !u.isEmpty {
                    Text(u).font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.secondary).lineLimit(1)
                }
                ForEach(Array(e.items.prefix(2).enumerated()), id: \.offset) { _, i in
                    HStack(spacing: 4) {
                        Text(i.label ?? "").foregroundStyle(Palette.secondary)
                        Spacer(minLength: 2)
                        if let w = i.value { Text(w).foregroundStyle(i.color ?? .white) }
                    }
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .lineLimit(1)
                    .padding(.top, 2)
                }
            }
        } else {
            VStack(alignment: haelfte.aussen, spacing: 6) {
                if let l = a?.leading { PluginElementView(element: l).scaleEffect(1.5, anchor: haelfte == .links ? .topLeading : .topTrailing) }
                Spacer(minLength: 4)
                if let t = a?.trailing { PluginElementView(element: t) }
            }
        }
    }

    /// Vom Plugin selbst beschrieben (`half`): Baustein in der Ecke, Titel, Zeilen, runde Knöpfe
    private func eigene(_ h: PluginHalf) -> some View {
        VStack(alignment: haelfte.aussen, spacing: 0) {
            if let c = h.corner {
                eckBaustein(c)
                    .frame(width: ecke, height: ecke, alignment: haelfte == .links ? .leading : .trailing)
            }
            VStack(alignment: haelfte.aussen, spacing: 0) {
                if !h.title.isEmpty {
                    Text(h.title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                }
                if let u = h.subtitle, !u.isEmpty {
                    Text(u).font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.secondary).lineLimit(1)
                }
                ForEach(Array(h.items.enumerated()), id: \.offset) { _, i in
                    VStack(spacing: 3) {
                        HStack(spacing: 4) {
                            Text(i.label ?? "").foregroundStyle(Palette.secondary)
                            Spacer(minLength: 2)
                            if let w = i.value { Text(w).foregroundStyle(i.color ?? .white) }
                        }
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .lineLimit(1)
                        if let b = i.bar {
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color(white: 0.147))
                                    Capsule().fill(i.color ?? .white).frame(width: g.size.width * b)
                                }
                            }
                            .frame(height: 3)
                        }
                    }
                    .padding(.top, 3)
                }
            }
            .padding(.top, h.corner == nil ? 0 : 8)
            Spacer(minLength: 0)
            if !h.buttons.isEmpty {
                HStack(spacing: 8) {
                    ForEach(h.buttons) { b in
                        Button { PluginHost.shared.knopf(plugin, b); Haptics.tap() } label: {
                            Image(systemName: b.symbol ?? "circle")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(Color(white: 0.17)))
                        }
                        .buttonStyle(.plain)
                        .help(b.title ?? "")
                    }
                }
            }
        }
    }

    /// Der Baustein in der Ecke, groß: Symbol, Bild, Ring oder Text
    @ViewBuilder private func eckBaustein(_ e: PluginElement) -> some View {
        switch e {
        case .symbol(let s, let f):
            Image(systemName: s).font(.system(size: ecke * 0.55, weight: .semibold)).foregroundStyle(f ?? .white)
        case .image(let u):
            PluginBild(url: u, groesse: ecke * 0.85, ecke: 8)
        case .ring(let v, let f):
            ZStack {
                Circle().stroke((f ?? .white).opacity(0.25), lineWidth: 3.2)
                Circle().trim(from: 0, to: v).stroke(f ?? .white, style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .padding(1.6)
            .frame(width: ecke * 0.8, height: ecke * 0.8)
        case .text(let t, let f), .bigText(let t, let f):
            Text(t).font(.system(size: 28, weight: .semibold).monospacedDigit()).foregroundStyle(f ?? .white)
                .lineLimit(1).minimumScaleFactor(0.5)
        default:
            PluginElementView(element: e).scaleEffect(1.6, anchor: haelfte == .links ? .leading : .trailing)
        }
    }

    /// Wappen links und rechts, dazwischen der Stand; darunter Minute oder Text
    private func spielstand(_ sb: PluginScoreboard) -> some View {
        VStack(spacing: 0) {
            // In der Ecke das Ligabild, falls es eins gibt
            Group {
                if let u = sb.mitteBild { PluginBild(url: u, groesse: 22, ecke: 5) } else { Color.clear.frame(width: 22, height: 22) }
            }
            .frame(maxWidth: .infinity, alignment: haelfte == .links ? .leading : .trailing)
            Spacer(minLength: 2)
            HStack(spacing: 6) {
                wappen(sb.links)
                Text("\(sb.links.wert) – \(sb.rechts.wert)")
                    .font(.system(size: 22, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity)
                wappen(sb.rechts)
            }
            if let t = sb.mitteText, !t.isEmpty {
                HStack(spacing: 4) {
                    if let p = sb.punkt { Circle().fill(p).frame(width: 5, height: 5) }
                    Text(t).font(.system(size: 11.5, weight: .medium).monospacedDigit()).foregroundStyle(.white).lineLimit(1)
                }
                .padding(.top, 4)
            }
            HStack {
                Text(sb.links.name)
                Spacer(minLength: 4)
                Text(sb.rechts.name)
            }
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(Palette.secondary)
            .lineLimit(1)
            .padding(.top, 3)
            Spacer(minLength: 0)
        }
    }

    private func wappen(_ s: PluginScoreboard.Seite) -> some View {
        Group {
            if let u = s.bild { PluginBild(url: u, groesse: 28, ecke: 5) } else { Color.clear.frame(width: 28, height: 28) }
        }
    }
}
