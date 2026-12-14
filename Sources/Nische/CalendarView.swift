import AppKit
import SwiftUI
import EventKit

/// Termine: große Ansicht (Tag, nächste Termine oder Monat), Live-Aktivität vor und während
/// eines Termins (was links und rechts steht, ist einstellbar), Ton, stündlicher Gong. Einstellungen → Kalender.
/// Die Schnellvorschau („Quick Peek“) gibt es seit 11.12.2026 nicht mehr (Richard).
@MainActor
final class CalendarService: ObservableObject {
    private(set) static weak var shared: CalendarService?

    struct Item: Identifiable, Equatable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let allDay: Bool
        /// Farbe in der Notch (Kalenderfarbe oder Akzent, je nach Einstellung)
        let color: Color
        let kalender: String
        let ort: String?
        let lat: Double?
        let lon: Double?
        /// Kennung des Termins in der Kalender-App (zum Öffnen per Klick); nil bei Probeterminen
        var kennung: String? = nil
        /// Gehört zu einer Serie: Die Kalender-App braucht dann auch den Tag
        var serie = false

        /// Adresse, die den Termin in der Kalender-App zeigt (`ical://ekevent/…`); ohne Kennung der Tag (`calshow:`)
        var adresse: URL? {
            guard let kennung, let k = kennung.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else {
                return URL(string: "calshow:\(Int(start.timeIntervalSinceReferenceDate))")
            }
            if serie {
                let f = DateFormatter()
                f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
                return URL(string: "ical://ekevent/\(f.string(from: start))/\(k)?method=show&options=more")
            }
            return URL(string: "ical://ekevent/\(k)?method=show&options=more")
        }
    }

    /// Termin in der Kalender-App öffnen (Klick auf den Termin in der großen Ansicht, Richard 11.12.2026)
    static func oeffnen(_ e: Item) {
        guard let u = e.adresse else { return }
        Probe.log("kalender: öffne Termin (\(u.scheme ?? "")\(e.serie ? ", Serie" : ""))")
        // Kalender nach vorn holen; kann er mit der Adresse nichts anfangen, wenigstens den Tag zeigen
        NSWorkspace.shared.open(u, configuration: NSWorkspace.OpenConfiguration()) { _, fehler in
            guard fehler != nil, let tag = URL(string: "calshow:\(Int(e.start.timeIntervalSinceReferenceDate))") else { return }
            DispatchQueue.main.async { NSWorkspace.shared.open(tag) }
        }
    }

    /// Ein Kalender für die Einstellungen
    struct Kalender: Identifiable, Equatable {
        let id: String
        let title: String
        let color: Color
        let abonniert: Bool
        let geburtstage: Bool
    }

    /// Große Ansicht: heute (noch offen) und morgen, nur Kalender mit „Beide“ oder „Große Ansicht“
    @Published private(set) var today: [Item] = []
    @Published private(set) var tomorrow: [Item] = []
    /// Monatsansicht: Tag → Farben der Termine (höchstens drei)
    @Published private(set) var monat: [Int: [Color]] = [:]
    /// Live-Aktivität: Termin bald oder gerade (Kalender mit „Beide“ oder „Live-Aktivität“)
    @Published private(set) var aktiv: Item?
    /// Ändert sich, wenn die kleine Anzeige eine andere Breite braucht (Termin beginnt, die Restzeit bekommt eine
    /// Stelle mehr oder weniger, andere Auswahl für die Seiten): die Notch passt sich dann an
    @Published private(set) var form = ""
    @Published private(set) var kalender: [Kalender] = []
    @Published private(set) var authorized = false

    private let store = EKEventStore()
    private var timer: Timer?
    private var takt: Timer?
    private var live: [Item] = []
    private var alle: [Item] = []
    private var angekuendigt: Set<String> = []
    private var begonnen: Set<String> = []
    private var lastChime: Date?
    private var probe: Item?

    init() { Self.shared = self }

    static func modus(_ kalender: String) -> String {
        (UserDefaults.standard.dictionary(forKey: Pref.calendarModes) as? [String: String])?[kalender] ?? "both"
    }
    static func ausgeschaltet() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: Pref.calendarExcluded) ?? [])
    }
    static func setzeModus(_ m: String, fuer id: String) {
        var d = (UserDefaults.standard.dictionary(forKey: Pref.calendarModes) as? [String: String]) ?? [:]
        d[id] = m
        UserDefaults.standard.set(d, forKey: Pref.calendarModes)
    }
    static func setze(_ an: Bool, fuer id: String) {
        var s = ausgeschaltet()
        if an { s.remove(id) } else { s.insert(id) }
        UserDefaults.standard.set(Array(s).sorted(), forKey: Pref.calendarExcluded)
    }

    func start() {
        guard timer == nil else { return }
        // Einmal: abgewählte Kalender und Anzeige je Kalender aus einer schon vorhandenen Einstellung lesen (nur lesen),
        // damit die Auswahl dieselbe bleibt (Richard 10.12.2026)
        let d = UserDefaults.standard
        if d.object(forKey: Pref.calendarExcluded) == nil, let quelle = UserDefaults(suiteName: "com.henrikruscon.Alcove") {
            d.set(quelle.stringArray(forKey: "excludedCalendars") ?? [], forKey: Pref.calendarExcluded)
            if let m = quelle.dictionary(forKey: "calendarDisplayModes") as? [String: String], !m.isEmpty {
                let umbenannt = m.mapValues { $0.lowercased().contains("live") ? "live" : $0.lowercased().contains("expand") ? "expanded" : "both" }
                d.set(umbenannt, forKey: Pref.calendarModes)
            }
        }
        store.requestFullAccessToEvents { [weak self] ok, _ in
            Task { @MainActor in
                Probe.log("kalender: Zugriff \(ok)")
                self?.authorized = ok
                self?.reload()
            }
        }
        // Beim Abgleich kommen die Meldungen in Schüben: gesammelt einmal neu laden
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadBald() }
        }
        // Einstellungen geändert (Kalender an/aus, Farbe, Monatsansicht …): gleich neu lesen
        // Die Meldung kommt bei jeder Einstellung der ganzen App (Timer, Regler, Schließen der Notch): neu geladen
        // wird nur, wenn sich etwas geändert hat, das die Terminliste betrifft (Fehleranalyse 11.12.2026)
        merkmal = Self.merkmalJetzt()
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let neu = Self.merkmalJetzt()
                if neu != self.merkmal { self.merkmal = neu; self.reloadBald() }
            }
        }
        let t = Timer(timeInterval: 20, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.reload() } }
        t.tolerance = 2
        RunLoop.main.add(t, forMode: .common)
        timer = t
        // Sekundentakt für Beginn, Vorschau und Gong (liest nur die gemerkten Termine)
        let k = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        k.tolerance = 0.1
        RunLoop.main.add(k, forMode: .common)
        takt = k
    }

    private var reloadGeplant = false
    /// Stand der Einstellungen, von denen die Terminliste abhängt
    private var merkmal = ""
    private static func merkmalJetzt() -> String {
        let d = UserDefaults.standard
        return "\(d.bool(forKey: Pref.enableCalendar))|\(d.bool(forKey: Pref.useCalendarColor))|\(d.bool(forKey: Pref.calendarIndicators))|"
            + "\(d.stringArray(forKey: Pref.calendarExcluded) ?? [])|"
            + "\(((d.dictionary(forKey: Pref.calendarModes) as? [String: String]) ?? [:]).sorted { $0.key < $1.key })"
    }
    /// Kalender aus oder ohne Zugriff: nur veröffentlichen, was sich ändert (sonst zeichnete die Notch alle 20 s neu)
    private func leeren() {
        if !today.isEmpty { today = [] }
        if !tomorrow.isEmpty { tomorrow = [] }
        if !monat.isEmpty { monat = [:] }
        live = []; alle = []; tick()
    }
    private func reloadBald() {
        guard !reloadGeplant else { return }
        reloadGeplant = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.reloadGeplant = false
            self?.reload()
        }
    }

    /// Kalenderfarbe für die schwarze Notch: Dunkle Farben (z. B. Dunkelblau) wären darauf kaum lesbar und werden
    /// aufgehellt und etwas entsättigt, helle bleiben, wie sie sind (Richard 11.12.2026, „dass man es besser lesen kann“)
    static func notchFarbe(_ cg: CGColor) -> Color {
        guard let n = NSColor(cgColor: cg)?.usingColorSpace(.sRGB) else { return Color(cgColor: cg) }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        n.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        // Wahrgenommene Helligkeit: Blau wirkt auch bei voller Stärke dunkel
        let r = n.redComponent, g = n.greenComponent, bl = n.blueComponent
        let hell = 0.299 * r + 0.587 * g + 0.114 * bl
        guard hell < 0.45 || b < 0.7 else { return Color(nsColor: n) }
        let ziel = max(b, 0.86)
        let satt = s * (hell < 0.3 ? 0.62 : 0.8)
        return Color(nsColor: NSColor(hue: h, saturation: satt, brightness: ziel, alpha: a))
    }

    func reload() {
        let liste = authorized ? store.calendars(for: .event).map {
            Kalender(id: $0.calendarIdentifier, title: $0.title, color: Color(cgColor: $0.cgColor),
                     abonniert: $0.type == .subscription, geburtstage: $0.type == .birthday)
        } : []
        if liste != kalender { kalender = liste; Probe.log("kalender: \(liste.count) Kalender, Zugriff \(authorized), Status \(EKEventStore.authorizationStatus(for: .event).rawValue)") }
        guard authorized, Pref.bool(Pref.enableCalendar) else {
            leeren()
            return
        }
        let cal = Calendar.current
        let now = Date()
        let startToday = cal.startOfDay(for: now)
        guard let startTomorrow = cal.date(byAdding: .day, value: 1, to: startToday),
              let endTomorrow = cal.date(byAdding: .day, value: 2, to: startToday) else { return }
        let aus = Self.ausgeschaltet()
        let farbe = Pref.bool(Pref.useCalendarColor)
        let erlaubte = store.calendars(for: .event).filter { !aus.contains($0.calendarIdentifier) }
        guard !erlaubte.isEmpty else {
            leeren()
            return
        }
        func item(_ e: EKEvent) -> Item {
            let k = Self.notchFarbe(e.calendar.cgColor)
            let geo = e.structuredLocation?.geoLocation
            return Item(id: (e.eventIdentifier ?? UUID().uuidString) + "\(e.startDate.timeIntervalSince1970)",
                        title: e.title ?? L("Termin"), start: e.startDate, end: e.endDate,
                        allDay: e.isAllDay, color: farbe ? k : .accentColor,
                        kalender: e.calendar.calendarIdentifier, ort: e.location,
                        lat: geo?.coordinate.latitude, lon: geo?.coordinate.longitude,
                        kennung: e.calendarItemIdentifier, serie: e.hasRecurrenceRules)
        }
        // Beginn, Ende und Kalender sind in EventKit implizit entpackt (Date!): Fehlt bei einem kaputten Termin
        // (Abo, Exchange) eins, bräche schon das Lesen die App ab. Solche Termine vorher aussortieren.
        func vollstaendig(_ e: EKEvent) -> Bool { e.startDate != nil && e.endDate != nil && e.calendar != nil }
        let pred = store.predicateForEvents(withStart: startToday, end: endTomorrow, calendars: erlaubte)
        let events = store.events(matching: pred).filter(vollstaendig).sorted { $0.startDate < $1.startDate }.map(item)
        let gross = events.filter { Self.modus($0.kalender) != "live" }
        let t = gross.filter { !$0.allDay && $0.end > now && $0.start < startTomorrow }
        let m = gross.filter { $0.start >= startTomorrow && !$0.allDay }
        if t != today { today = t }
        if m != tomorrow { tomorrow = m }
        live = events.filter { !$0.allDay && Self.modus($0.kalender) != "expanded" }
        alle = events

        // Monat: Markierungen je Tag in den Farben der Kalender
        var tage: [Int: [Color]] = [:]
        if Pref.bool(Pref.calendarIndicators), let iv = cal.dateInterval(of: .month, for: now) {
            let p = store.predicateForEvents(withStart: iv.start, end: iv.end, calendars: erlaubte)
            for e in store.events(matching: p) where vollstaendig(e) && Self.modus(e.calendar.calendarIdentifier) != "live" {
                let c = farbe ? Self.notchFarbe(e.calendar.cgColor) : Color.accentColor
                var d = max(cal.startOfDay(for: e.startDate), iv.start)
                let ende = min(e.endDate, iv.end)
                repeat {
                    let tag = cal.component(.day, from: d)
                    var f = tage[tag] ?? []
                    if f.count < 3, !f.contains(c) { f.append(c) }
                    tage[tag] = f
                    guard let n = cal.date(byAdding: .day, value: 1, to: d) else { break }
                    d = n
                } while d < ende
            }
        }
        if tage != monat { monat = tage }
        KalenderWetter.shared.auffrischen()
        tick()
    }

    /// Jede Sekunde: Live-Aktivität, Vorschau, Ton, Gong, Zeit zu gehen
    private func tick() {
        let now = Date()
        let cal = Calendar.current
        let an = authorized && Pref.bool(Pref.enableCalendar)
        let lead = Pref.double(Pref.timeBeforeEvent) * 60
        let waehrendAus = Pref.bool(Pref.calendarDuringEventsOff)
        let bald = live.filter { $0.start > now && $0.start.timeIntervalSince(now) <= lead }
        let laeuft = waehrendAus ? [] : live.filter { $0.start <= now && $0.end > now }
        let neu = an ? (probe ?? bald.first ?? laeuft.last) : probe
        if neu != aktiv { aktiv = neu }
        let f = neu.map { "\($0.id)|\($0.start > now)|\(TerminSlot.restText($0, now).count)|\(Pref.string(Pref.calendarLinks))|\(Pref.string(Pref.calendarRechts))" } ?? ""
        if f != form { form = f }

        if an {
            for e in bald where !angekuendigt.contains(e.id) {
                angekuendigt.insert(e.id)
                if Pref.bool(Pref.calendarSound) { KalenderTon.termin() }
            }
            for e in live where e.start <= now && now.timeIntervalSince(e.start) < 60 && !begonnen.contains(e.id) {
                begonnen.insert(e.id)
                angekuendigt.insert(e.id)
                if Pref.bool(Pref.calendarSound) { KalenderTon.termin() }
            }
            Losgehen.shared.pruefen(alle)
        }
        // Stündlicher Gong zur vollen Stunde
        // Gemerkt wird der Beginn der Stunde, nicht nur ihre Zahl: sonst fiel der Gong aus, wenn der letzte zur
        // selben Stunde eines anderen Tags war
        let stunde = cal.dateInterval(of: .hour, for: now)?.start
        if Pref.bool(Pref.enableCalendar), Pref.bool(Pref.hourlyChime), cal.component(.minute, from: now) == 0,
           cal.component(.second, from: now) < 5, lastChime != stunde {
            lastChime = stunde
            KalenderTon.gong()
        }
    }

    /// Probelauf: „termin:bald“ (in 10 Minuten), „termin:jetzt“ (läuft seit 5 Minuten), „termin:lang“ (läuft, noch
    /// gut zwei Stunden, langer Name), „termin:aus“
    func probe(_ art: String) {
        let now = Date()
        switch art {
        case "bald", "jetzt", "lang":
            let s = art == "bald" ? now.addingTimeInterval(600) : now.addingTimeInterval(-300)
            let e = Item(id: "probe-\(art)", title: art == "lang" ? L("Mathe Zulassungsklausur Analysis") : L("Teammeeting"),
                         start: s, end: s.addingTimeInterval(art == "lang" ? 8100 : 1800), allDay: false,
                         color: Color(red: 0.35, green: 0.78, blue: 0.98),
                         kalender: "", ort: nil, lat: nil, lon: nil)
            probe = e
        default:
            probe = nil
        }
        tick()
    }
}

// MARK: - Große Ansicht

/// Kalender: links Tag und Zustand (bei leerem Tag auf Wunsch das Wetter), rechts die nächsten Termine
/// oder der Monat.
struct CalendarIdleView: View {
    @ObservedObject var calendar: CalendarService
    @ObservedObject private var wetter = KalenderWetter.shared
    @AppStorage(Pref.calendarMonthAlways) private var monatImmer = false
    @AppStorage(Pref.calendarWeather) private var wetterAn = false
    let notch: CGSize
    /// Nur für die Bildprüfung (--render-kalender): Monat und Wetter ohne Einstellung zeigen
    var probeMonat: [Int: [Color]]? = nil
    var probeWetter: KalenderWetter.Lage? = nil

    private static let weekday: DateFormatter = {
        let f = DateFormatter(); f.locale = Sprache.locale; f.dateFormat = "EEE"; return f
    }()
    private static let time: DateFormatter = {
        let f = DateFormatter(); f.locale = Sprache.locale; f.dateFormat = "H:mm"; return f
    }()

    var body: some View {
        let showToday = !calendar.today.isEmpty
        let list = showToday ? calendar.today : calendar.tomorrow
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Self.weekday.string(from: Date()).replacingOccurrences(of: ".", with: "").uppercased())
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(NotchFarbe.rose)
                Text("\(Calendar.current.component(.day, from: Date()))")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(.white)
                    .padding(.top, -2)
                // Der Block darunter steht mittig zwischen Tag und unterem Rand (mit Wetter rückt er
                // nur halb so weit nach unten, wie die Wetterzeile hoch ist; gemessen 10.12.2026)
                Spacer(minLength: 0)
                // Leerer Tag: das Wetter darüber (weißes Symbol und Zustand)
                if !showToday, wetterAn || probeWetter != nil, let w = probeWetter ?? wetter.lage {
                    HStack(spacing: 6) {
                        Image(systemName: w.symbol).font(.system(size: 14, weight: .semibold))
                        Text(w.text).font(.system(size: 14.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.bottom, 2)
                }
                Text(showToday ? L(calendar.today.count == 1 ? "%@ Termin heute" : "%@ Termine heute", calendar.today.count)
                               : L("Keine weiteren Termine"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.secondary)
                Text(showToday ? L("Als Nächstes: %@", Self.time.string(from: calendar.today[0].start)) : L("Dein Tag ist frei"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.tertiary)
                Spacer(minLength: 0)
            }
            .frame(width: 150, alignment: .leading)
            Spacer(minLength: 0)
            if monatImmer || probeMonat != nil {
                MonatsAnsicht(markierungen: probeMonat ?? calendar.monat)
            } else {
                liste(list, heute: showToday)
            }
        }
        // Wochentag und Monat stehen oben neben der Kamera (Mitte 24 pt unter der Kante)
        .padding(.horizontal, 18)
        .padding(.top, 20)
        .padding(.bottom, 26)
        .onAppear { KalenderWetter.shared.auffrischen() }
    }

    private func liste(_ list: [CalendarService.Item], heute: Bool) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            Text(heute ? L("HEUTE") : L("MORGEN"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.secondary)
                .padding(.bottom, 5.5)
            ForEach(list.prefix(2)) { e in TerminKachel(termin: e) }
            if list.count > 2 {
                HStack(spacing: 4) {
                    HStack(spacing: 1.5) { ForEach(0..<2, id: \.self) { _ in Capsule().fill(list[2].color).frame(width: 2.5, height: 11) } }
                    Text(L("%@ weitere", list.count - 2)).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.secondary)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 4)
            }
            if list.isEmpty {
                Text(L("Keine Termine")).font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.tertiary)
            }
            Spacer(minLength: 0)
        }
        .frame(width: 147)
    }
}

/// Ein Termin in der großen Ansicht: Strich und Schrift in seiner Farbe. Ein Klick öffnet ihn in der Kalender-App.
struct TerminKachel: View {
    let termin: CalendarService.Item
    @State private var zeigerDarauf = false
    private static let time: DateFormatter = {
        let f = DateFormatter(); f.locale = Sprache.locale; f.dateFormat = "H:mm"; return f
    }()

    var body: some View {
        let e = termin
        HStack(spacing: 5) {
            Capsule().fill(e.color).frame(width: 2.5)
            VStack(alignment: .leading, spacing: 0) {
                Text(e.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(e.color).lineLimit(1)
                Text("\(Self.time.string(from: e.start)) – \(Self.time.string(from: e.end))")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(e.color.opacity(0.75))
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
        .padding(.leading, 4)
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(e.color.opacity(zeigerDarauf ? 0.24 : 0.14)))
        .contentShape(Rectangle())
        .alwaysHover { h in withAnimation(.easeOut(duration: 0.12)) { zeigerDarauf = h } }
        .onTapGesture {
            Haptics.tap()
            CalendarService.oeffnen(e)
        }
        .help(L("Im Kalender öffnen"))
    }
}

/// Monat: Monat rot oben rechts, Wochentage, heute im roten Kreis,
/// Wochenende grau, darunter je Tag kleine Striche in den Farben der Termine
struct MonatsAnsicht: View {
    let markierungen: [Int: [Color]]
    private static let monatsname: DateFormatter = {
        let f = DateFormatter(); f.locale = Sprache.locale; f.dateFormat = "MMM"; return f
    }()
    private let spalte: CGFloat = 21
    private let zeile: CGFloat = 20

    var body: some View {
        let cal = Calendar(identifier: .gregorian)
        let jetzt = Date()
        let heute = cal.component(.day, from: jetzt)
        let tage = cal.range(of: .day, in: .month, for: jetzt)?.count ?? 30
        let erster = cal.date(from: cal.dateComponents([.year, .month], from: jetzt)) ?? jetzt
        // Montag zuerst
        let versatz = (cal.component(.weekday, from: erster) + 5) % 7
        let wochen = Int(ceil(Double(versatz + tage) / 7))
        VStack(alignment: .trailing, spacing: 0) {
            Text(Self.monatsname.string(from: jetzt).replacingOccurrences(of: ".", with: "").uppercased())
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(NotchFarbe.rose)
                .frame(height: 13)
            HStack(spacing: 0) {
                ForEach(Array((Sprache.englisch ? ["M", "T", "W", "T", "F", "S", "S"] : ["M", "D", "M", "D", "F", "S", "S"]).enumerated()), id: \.offset) { i, t in
                    Text(t).font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(i >= 5 ? Palette.secondary : .white)
                        .frame(width: spalte)
                }
            }
            .frame(height: 18)
            .padding(.top, 6.5)
            ForEach(0..<wochen, id: \.self) { w in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { d in
                        let tag = w * 7 + d - versatz + 1
                        if tag >= 1 && tag <= tage {
                            zelle(tag, heute: tag == heute, wochenende: d >= 5)
                        } else {
                            Color.clear.frame(width: spalte, height: zeile)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func zelle(_ tag: Int, heute: Bool, wochenende: Bool) -> some View {
        ZStack {
            if heute { Circle().fill(NotchFarbe.rose).frame(width: 18, height: 18) }
            Text("\(tag)")
                .font(.system(size: 12.5, weight: heute ? .bold : .semibold).monospacedDigit())
                .foregroundStyle(heute || !wochenende ? Color.white : Palette.secondary)
            if !heute, let f = markierungen[tag], !f.isEmpty {
                HStack(spacing: 1.5) {
                    ForEach(Array(f.enumerated()), id: \.offset) { _, c in Capsule().fill(c).frame(width: 4, height: 1.5) }
                }
                .offset(y: 8)
            }
        }
        .frame(width: spalte, height: zeile)
    }
}

// MARK: - Live-Aktivität

/// Was ein Flügel der Termin-Anzeige zeigt (Einstellungen → Kalender → „Anzeige in der Notch“, Richard 11.12.2026)
enum KalenderSlot: String, CaseIterable {
    case name, symbol, uhrzeit, rest, beides, fortschritt, nichts
    var titel: String {
        switch self {
        case .name: L("Name mit Farbpunkt")
        case .symbol: L("Kalendersymbol")
        case .uhrzeit: L("Uhrzeit")
        case .rest: L("Restzeit")
        case .beides: L("Uhrzeit und Restzeit")
        case .fortschritt: L("Minuten und Ring")
        case .nichts: L("Nichts")
        }
    }
    static var links: KalenderSlot { KalenderSlot(rawValue: Pref.string(Pref.calendarLinks)) ?? .name }
    static var rechts: KalenderSlot { KalenderSlot(rawValue: Pref.string(Pref.calendarRechts)) ?? .rest }
    /// Steht rechts KI oder Musik (Doppelanzeige), zeigt links die gewählte linke Seite. Ist die nur ein Symbol
    /// oder leer, rückt die rechte nach links, damit die Zeit nicht verloren geht.
    static var mitPartner: KalenderSlot {
        [.symbol, .nichts].contains(links) ? (rechts == .nichts ? .rest : rechts) : links
    }
}

/// Klein: links und rechts je, was in den Einstellungen gewählt ist. Voreinstellung: links ein Punkt in der
/// Farbe des Kalenders und der Name des Termins, rechts die Restzeit (vor Beginn: wie lange noch bis dahin).
struct TerminCompactView: View {
    @ObservedObject var calendar: CalendarService
    let notch: CGSize
    let wing: CGFloat
    /// Doppelanzeige (Richard 14.12.2026): arbeitet zugleich eine KI, rechts ihre Punkte; läuft Musik, das Cover
    var punkte: PunkteLauf?
    /// Für die eingestellte KI-Anzeige (sonst nur die Punkte)
    var agents: AgentMonitor? = nil
    var media: NowPlayingService?
    @AppStorage(Pref.calendarLinks) private var links = "name"
    @AppStorage(Pref.calendarRechts) private var rechts = "rest"

    var body: some View {
        let partner = punkte != nil || media != nil
        HStack(spacing: 0) {
            if let e = calendar.aktiv {
                TerminSlot(art: partner ? KalenderSlot.mitPartner : KalenderSlot(rawValue: links) ?? .name, termin: e)
                    .padding(.leading, TerminSlot.rand)
                    .frame(width: wing, alignment: .leading)
                Spacer(minLength: 0)
                Group {
                    if let punkte {
                        KIPartner(lauf: punkte, agents: agents).transition(.unscharfBlenden)
                    } else if let media {
                        CoverKlein(media: media).transition(.unscharfBlenden)
                    } else {
                        TerminSlot(art: KalenderSlot(rawValue: rechts) ?? .rest, termin: e).transition(.unscharfBlenden)
                    }
                }
                    .padding(.trailing, TerminSlot.rand)
                    .frame(width: wing, alignment: .trailing)
            }
        }
        .frame(height: notch.height)
    }
}

/// Ein Flügel der Termin-Anzeige
struct TerminSlot: View {
    let art: KalenderSlot
    let termin: CalendarService.Item

    /// Abstand zum äußeren Rand
    static let rand: CGFloat = 9.3
    /// Länger wird der Name nicht (danach „…“)
    static let nameMax: CGFloat = 92
    private static let schrift = Font.system(size: 12, weight: .semibold)
    private static let ziffern = Font.system(size: 12, weight: .semibold).monospacedDigit()
    private static let uhr: DateFormatter = {
        let f = DateFormatter(); f.locale = Sprache.locale; f.dateFormat = "H:mm"; return f
    }()

    var body: some View {
        switch art {
        case .name:
            HStack(spacing: 5) {
                Circle().fill(termin.color).frame(width: 6, height: 6)
                Text(termin.title).font(Self.schrift).foregroundStyle(.white).lineLimit(1).truncationMode(.tail)
            }
        case .symbol:
            Image(systemName: "calendar").font(.system(size: 13, weight: .semibold)).foregroundStyle(termin.color)
        case .uhrzeit:
            TimelineView(.periodic(from: .now, by: 1)) { ctx in uhrzeit(ctx.date) }
        case .rest:
            TimelineView(.periodic(from: .now, by: 1)) { ctx in rest(ctx.date) }
        case .beides:
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                HStack(spacing: 6) {
                    rest(ctx.date)
                    uhrzeit(ctx.date).opacity(0.55)
                }
            }
        case .fortschritt:
            TimelineView(.periodic(from: .now, by: 1)) { ctx in fortschritt(ctx.date) }
        case .nichts:
            EmptyView()
        }
    }

    /// Vor Beginn die Uhrzeit des Beginns, danach das Ende. Nur die Zahl, ohne „bis“ (Richard 11.12.2026)
    private func uhrzeit(_ jetzt: Date) -> some View {
        Text(Self.uhr.string(from: termin.start <= jetzt ? termin.end : termin.start))
            .font(Self.ziffern).foregroundStyle(.white).lineLimit(1).fixedSize()
    }

    /// Läuft rückwärts: vor Beginn bis zum Beginn, danach bis zum Ende. Nur die Zahl, ohne „in“
    private func rest(_ jetzt: Date) -> some View {
        Text(Self.restText(termin, jetzt)).font(Self.ziffern).foregroundStyle(.white).lineLimit(1).fixedSize()
    }

    /// Wie bisher: vor Beginn die Minuten in der Farbe des Termins, danach ein Ring, wie weit er ist
    @ViewBuilder private func fortschritt(_ jetzt: Date) -> some View {
        let c = termin.color
        if termin.start > jetzt {
            let m = Int((termin.start.timeIntervalSince(jetzt) / 60).rounded(.up))
            Text("\(m)m").font(.system(size: 12.5, weight: .semibold).monospacedDigit()).foregroundStyle(c)
                .lineLimit(1).fixedSize()
        } else {
            let anteil = min(1, max(0, jetzt.timeIntervalSince(termin.start) / max(60, termin.end.timeIntervalSince(termin.start))))
            ZStack {
                Circle().stroke(c.opacity(0.25), lineWidth: 2.4)
                Circle().trim(from: 0, to: anteil).stroke(c, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 13, height: 13)
        }
    }

    /// 09:41, 1:12:30 – bis zum Beginn, läuft der Termin schon, bis zum Ende
    static func restText(_ e: CalendarService.Item, _ jetzt: Date) -> String {
        let s = max(0, (e.start > jetzt ? e.start : e.end).timeIntervalSince(jetzt))
        return Pref.bool(Pref.kalenderNurMinuten) ? NischeTimer.minutenText(s) : NischeTimer.text(s)
    }

    /// Breite des Inhalts: daraus ergibt sich, wie breit die Flügel sein müssen
    @MainActor static func breite(_ art: KalenderSlot, _ e: CalendarService.Item, _ jetzt: Date = Date()) -> CGFloat {
        func text(_ s: String, ziffern: Bool = false) -> CGFloat {
            let f = ziffern ? NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold) : NSFont.systemFont(ofSize: 12, weight: .semibold)
            return ceil((s as NSString).size(withAttributes: [.font: f]).width)
        }
        let laeuft = e.start <= jetzt
        let uhrzeit = text(uhr.string(from: laeuft ? e.end : e.start), ziffern: true)
        let rest = text(restText(e, jetzt), ziffern: true)
        switch art {
        case .name: return 6 + 5 + min(nameMax, text(e.title) + 1)
        case .symbol: return 16
        case .uhrzeit: return uhrzeit
        case .rest: return rest
        case .beides: return rest + 6 + uhrzeit
        case .fortschritt: return laeuft ? 13 : text("00m", ziffern: true)
        case .nichts: return 0
        }
    }
}

