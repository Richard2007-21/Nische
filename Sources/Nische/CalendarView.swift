import AppKit
import SwiftUI
import EventKit

/// Termine wie Alcoves Kalender: große Ansicht (Tag, nächste Termine oder Monat), Live-Aktivität vor und während
/// eines Termins (was links und rechts steht, ist einstellbar), Ton, stündlicher Gong. Einstellungen → Kalender.
/// Die Schnellvorschau („Quick Peek“) ist seit 11.12.2026 abgeschaltet (Richard); `peek` setzt nur noch der Probelauf.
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
        /// Immer die Farbe des Kalenders (Vorschau mit farbiger Markierung)
        let kalenderFarbe: Color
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
    /// Kurze Vorschau unter der Live-Aktivität
    @Published private(set) var peek: (item: Item, text: String)?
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
    private var lastChime: Int?
    private var peekWeg: DispatchWorkItem?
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
        shared?.reload()
    }
    static func setze(_ an: Bool, fuer id: String) {
        var s = ausgeschaltet()
        if an { s.remove(id) } else { s.insert(id) }
        UserDefaults.standard.set(Array(s).sorted(), forKey: Pref.calendarExcluded)
        shared?.reload()
    }

    func start() {
        guard timer == nil else { return }
        // Einmal: abgewählte Kalender und Anzeige je Kalender aus Alcove übernehmen (nur lesen), damit die Auswahl
        // dieselbe ist (Richard 10.12.2026: „1 zu 1 von Alcove“)
        let d = UserDefaults.standard
        if d.object(forKey: Pref.calendarExcluded) == nil, let alcove = UserDefaults(suiteName: "com.henrikruscon.Alcove") {
            d.set(alcove.stringArray(forKey: "excludedCalendars") ?? [], forKey: Pref.calendarExcluded)
            if let m = alcove.dictionary(forKey: "calendarDisplayModes") as? [String: String], !m.isEmpty {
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
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        // Einstellungen geändert (Kalender an/aus, Farbe, Monatsansicht …): gleich neu lesen
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadBald() }
        }
        let t = Timer(timeInterval: 20, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.reload() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        // Sekundentakt für Beginn, Vorschau und Gong (liest nur die gemerkten Termine)
        let k = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(k, forMode: .common)
        takt = k
    }

    private var reloadGeplant = false
    private func reloadBald() {
        guard !reloadGeplant else { return }
        reloadGeplant = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.reloadGeplant = false
            self?.reload()
        }
    }

    func reload() {
        let liste = authorized ? store.calendars(for: .event).map {
            Kalender(id: $0.calendarIdentifier, title: $0.title, color: Color(cgColor: $0.cgColor),
                     abonniert: $0.type == .subscription, geburtstage: $0.type == .birthday)
        } : []
        if liste != kalender { kalender = liste; Probe.log("kalender: \(liste.count) Kalender, Zugriff \(authorized), Status \(EKEventStore.authorizationStatus(for: .event).rawValue)") }
        guard authorized, Pref.bool(Pref.enableCalendar) else {
            today = []; tomorrow = []; monat = [:]; live = []; alle = []; tick()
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
            today = []; tomorrow = []; monat = [:]; live = []; alle = []; tick()
            return
        }
        func item(_ e: EKEvent) -> Item {
            let k = Color(cgColor: e.calendar.cgColor)
            let geo = e.structuredLocation?.geoLocation
            return Item(id: (e.eventIdentifier ?? UUID().uuidString) + "\(e.startDate.timeIntervalSince1970)",
                        title: e.title ?? "Termin", start: e.startDate, end: e.endDate,
                        allDay: e.isAllDay, color: farbe ? k : .accentColor, kalenderFarbe: k,
                        kalender: e.calendar.calendarIdentifier, ort: e.location,
                        lat: geo?.coordinate.latitude, lon: geo?.coordinate.longitude,
                        kennung: e.calendarItemIdentifier, serie: e.hasRecurrenceRules)
        }
        let pred = store.predicateForEvents(withStart: startToday, end: endTomorrow, calendars: erlaubte)
        let events = store.events(matching: pred).sorted { $0.startDate < $1.startDate }.map(item)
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
            for e in store.events(matching: p) where Self.modus(e.calendar.calendarIdentifier) != "live" {
                let c = farbe ? Color(cgColor: e.calendar.cgColor) : Color.accentColor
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
        let hour = cal.component(.hour, from: now)
        if Pref.bool(Pref.enableCalendar), Pref.bool(Pref.hourlyChime), cal.component(.minute, from: now) == 0,
           cal.component(.second, from: now) < 5, lastChime != hour {
            lastChime = hour
            KalenderTon.gong()
        }
    }

    static func inText(_ e: Item, _ now: Date) -> String {
        let m = Int((e.start.timeIntervalSince(now) / 60).rounded(.up))
        return m <= 0 ? "Jetzt" : "In \(m) Min"
    }

    private func zeigePeek(_ e: Item, _ text: String) {
        peek = (e, text)
        peekWeg?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.peek = nil }
        peekWeg = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: w)
    }

    /// Probelauf: „termin:bald“ (in 10 Minuten), „termin:jetzt“ (läuft seit 5 Minuten), „termin:lang“ (läuft, noch
    /// gut zwei Stunden, langer Name), „termin:aus“; mit „:peek“ dahinter dazu die frühere Schnellvorschau
    func probe(_ art: String, peek mitPeek: Bool = false) {
        let now = Date()
        switch art {
        case "bald", "jetzt", "lang":
            let s = art == "bald" ? now.addingTimeInterval(600) : now.addingTimeInterval(-300)
            let e = Item(id: "probe-\(art)", title: art == "lang" ? "Mathe Zulassungsklausur Analysis" : "Teammeeting",
                         start: s, end: s.addingTimeInterval(art == "lang" ? 8100 : 1800), allDay: false,
                         color: Color(red: 0.35, green: 0.78, blue: 0.98), kalenderFarbe: Color(red: 0.35, green: 0.78, blue: 0.98),
                         kalender: "", ort: nil, lat: nil, lon: nil)
            probe = e
            if mitPeek { zeigePeek(e, art == "bald" ? Self.inText(e, now) : "Jetzt") }
        default:
            probe = nil
            peek = nil
        }
        tick()
    }
}

// MARK: - Große Ansicht

/// Wie Alcoves Kalender: links Tag und Zustand (bei leerem Tag auf Wunsch das Wetter), rechts die nächsten Termine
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
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "EEE"; return f
    }()
    private static let time: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "H:mm"; return f
    }()

    var body: some View {
        let showToday = !calendar.today.isEmpty
        let list = showToday ? calendar.today : calendar.tomorrow
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Self.weekday.string(from: Date()).replacingOccurrences(of: ".", with: "").uppercased())
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AlcoveColor.rose)
                Text("\(Calendar.current.component(.day, from: Date()))")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(.white)
                    .padding(.top, -2)
                // Wie Alcove: der Block darunter steht mittig zwischen Tag und unterem Rand (mit Wetter rückt er
                // nur halb so weit nach unten, wie die Wetterzeile hoch ist; gemessen 10.12.2026)
                Spacer(minLength: 0)
                // Leerer Tag: das Wetter darüber (Alcove: weißes Symbol und Zustand)
                if !showToday, wetterAn || probeWetter != nil, let w = probeWetter ?? wetter.lage {
                    HStack(spacing: 6) {
                        Image(systemName: w.symbol).font(.system(size: 14, weight: .semibold))
                        Text(w.text).font(.system(size: 14.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.bottom, 2)
                }
                Text(showToday ? "\(calendar.today.count) \(calendar.today.count == 1 ? "Termin" : "Termine") heute"
                               : "Keine weiteren Termine")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.secondary)
                Text(showToday ? "Als Nächstes: \(Self.time.string(from: calendar.today[0].start))" : "Dein Tag ist frei")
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
        // Alcove: Wochentag und Monat stehen oben neben der Kamera (Mitte 24 pt unter der Kante)
        .padding(.horizontal, 18)
        .padding(.top, 20)
        .padding(.bottom, 26)
        .onAppear { KalenderWetter.shared.auffrischen() }
    }

    private func liste(_ list: [CalendarService.Item], heute: Bool) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            Text(heute ? "HEUTE" : "MORGEN")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.secondary)
                .padding(.bottom, 5.5)
            ForEach(list.prefix(2)) { e in TerminKachel(termin: e) }
            if list.count > 2 {
                HStack(spacing: 4) {
                    HStack(spacing: 1.5) { ForEach(0..<2, id: \.self) { _ in Capsule().fill(list[2].color).frame(width: 2.5, height: 11) } }
                    Text("\(list.count - 2) weitere").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.secondary)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 4)
            }
            if list.isEmpty {
                Text("Keine Termine").font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.tertiary)
            }
            Spacer(minLength: 0)
        }
        .frame(width: 147)
    }
}

/// Ein Termin in der großen Ansicht: Strich und Schrift in seiner Farbe. Ein Klick öffnet ihn in der Kalender-App.
private struct TerminKachel: View {
    let termin: CalendarService.Item
    @State private var zeigerDarauf = false
    private static let time: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "H:mm"; return f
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
        .help("Im Kalender öffnen")
    }
}

/// Monat wie bei Alcove („Always show month view“): Monat rot oben rechts, Wochentage, heute im roten Kreis,
/// Wochenende grau, darunter je Tag kleine Striche in den Farben der Termine („Use event indicators“)
struct MonatsAnsicht: View {
    let markierungen: [Int: [Color]]
    private static let monatsname: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "MMM"; return f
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
                .foregroundStyle(AlcoveColor.rose)
                .frame(height: 13)
            HStack(spacing: 0) {
                ForEach(Array(["M", "D", "M", "D", "F", "S", "S"].enumerated()), id: \.offset) { i, t in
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
            if heute { Circle().fill(AlcoveColor.rose).frame(width: 18, height: 18) }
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
        case .name: "Name mit Farbpunkt"
        case .symbol: "Kalendersymbol"
        case .uhrzeit: "Uhrzeit"
        case .rest: "Restzeit"
        case .beides: "Uhrzeit und Restzeit"
        case .fortschritt: "Minuten und Ring"
        case .nichts: "Nichts"
        }
    }
    static var links: KalenderSlot { KalenderSlot(rawValue: Pref.string(Pref.calendarLinks)) ?? .name }
    static var rechts: KalenderSlot { KalenderSlot(rawValue: Pref.string(Pref.calendarRechts)) ?? .rest }
}

/// Klein: links und rechts je, was in den Einstellungen gewählt ist. Voreinstellung: links ein Punkt in der
/// Farbe des Kalenders und der Name des Termins, rechts die Restzeit (vor Beginn: wie lange noch bis dahin).
struct TerminCompactView: View {
    @ObservedObject var calendar: CalendarService
    let notch: CGSize
    let wing: CGFloat
    @AppStorage(Pref.calendarLinks) private var links = "name"
    @AppStorage(Pref.calendarRechts) private var rechts = "rest"

    var body: some View {
        HStack(spacing: 0) {
            if let e = calendar.aktiv {
                TerminSlot(art: KalenderSlot(rawValue: links) ?? .name, termin: e)
                    .padding(.leading, TerminSlot.rand)
                    .frame(width: wing, alignment: .leading)
                Spacer(minLength: 0)
                TerminSlot(art: KalenderSlot(rawValue: rechts) ?? .rest, termin: e)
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
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "H:mm"; return f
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
        NischeTimer.text(max(0, (e.start > jetzt ? e.start : e.end).timeIntervalSince(jetzt)))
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

/// Vorschau unter der Live-Aktivität (Alcove „Quick Peek“): Titel des Termins und wann; auf Wunsch mit einer
/// farbigen Markierung des Kalenders davor
struct TerminPeekView: View {
    @ObservedObject var calendar: CalendarService
    let width: CGFloat
    @State private var letzte: (item: CalendarService.Item, text: String)?

    var body: some View {
        let p = calendar.peek ?? letzte
        HStack(spacing: 6) {
            if let p {
                Capsule().fill(p.item.kalenderFarbe).frame(width: 3, height: 13)
                Text(p.item.title).font(.system(size: 13.4, weight: .medium)).foregroundStyle(Color(white: 0.85)).lineLimit(1)
                Text(p.text).font(.system(size: 13.4, weight: .medium).monospacedDigit()).foregroundStyle(Color(white: 0.5))
                    .lineLimit(1).fixedSize()
            }
        }
        .padding(.horizontal, 20)
        .frame(width: width)
        .padding(.top, 45.25)
        .onChange(of: calendar.peek?.item.id) { _, _ in if let n = calendar.peek { letzte = n } }
    }
}
