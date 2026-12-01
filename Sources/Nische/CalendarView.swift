import AppKit
import SwiftUI
import EventKit

/// Termine für die Ruhe-Ansicht und den Hinweis kurz vor Beginn.
@MainActor
final class CalendarService: ObservableObject {
    struct Item: Identifiable, Equatable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let allDay: Bool
        let color: Color
    }

    @Published private(set) var today: [Item] = []
    @Published private(set) var tomorrow: [Item] = []
    @Published private(set) var authorized = false
    var onSoon: ((Item) -> Void)?

    private let store = EKEventStore()
    private var timer: Timer?
    private var announced: Set<String> = []
    private var lastChime: Int?

    func start() {
        guard Pref.bool(Pref.enableCalendar) else { return }
        store.requestFullAccessToEvents { [weak self] ok, _ in
            Task { @MainActor in
                self?.authorized = ok
                self?.reload()
            }
        }
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        let t = Timer(timeInterval: 20, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.reload() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func reload() {
        guard authorized, Pref.bool(Pref.enableCalendar) else { today = []; tomorrow = []; return }
        let cal = Calendar.current
        let now = Date()
        let startToday = cal.startOfDay(for: now)
        guard let startTomorrow = cal.date(byAdding: .day, value: 1, to: startToday),
              let endTomorrow = cal.date(byAdding: .day, value: 2, to: startToday) else { return }
        let pred = store.predicateForEvents(withStart: startToday, end: endTomorrow, calendars: nil)
        let events = store.events(matching: pred).sorted { $0.startDate < $1.startDate }
        func item(_ e: EKEvent) -> Item {
            Item(id: e.eventIdentifier ?? UUID().uuidString, title: e.title ?? "Termin", start: e.startDate, end: e.endDate,
                 allDay: e.isAllDay, color: Pref.bool(Pref.useCalendarColor) ? Color(cgColor: e.calendar.cgColor) : .accentColor)
        }
        let t = events.filter { !$0.isAllDay && $0.endDate > now && $0.startDate < startTomorrow }.map(item)
        let m = events.filter { $0.startDate >= startTomorrow && !$0.isAllDay }.map(item)
        if t != today { today = t }
        if m != tomorrow { tomorrow = m }

        // Hinweis kurz vor Beginn
        let lead = Pref.double(Pref.timeBeforeEvent) * 60
        for e in t where Pref.bool(Pref.calendarPeek) && !announced.contains(e.id) {
            let left = e.start.timeIntervalSince(now)
            if left > 0, left <= lead {
                announced.insert(e.id)
                onSoon?(e)
                if Pref.bool(Pref.calendarSound) { NSSound(named: "Glass")?.play() }
            }
        }
        // Stündlicher Gong zur vollen Stunde
        let minute = cal.component(.minute, from: now)
        let hour = cal.component(.hour, from: now)
        if Pref.bool(Pref.hourlyChime), minute == 0, lastChime != hour {
            lastChime = hour
            NSSound(named: "Tink")?.play()
        }
    }
}

/// Ruhe-Ansicht wie Alcoves Kalender: links Tag und Zustand, rechts die nächsten Termine.
struct CalendarIdleView: View {
    @ObservedObject var calendar: CalendarService
    let notch: CGSize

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
                Spacer(minLength: 0)
                Text(showToday ? "\(calendar.today.count) \(calendar.today.count == 1 ? "Termin" : "Termine") heute"
                               : "Keine weiteren Termine")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.secondary)
                Text(showToday ? "Als Nächstes: \(Self.time.string(from: calendar.today[0].start))" : "Dein Tag ist frei")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.tertiary)
            }
            .frame(width: 150, alignment: .leading)
            .padding(.bottom, 22)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 4) {
                Text(showToday ? "HEUTE" : "MORGEN")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.secondary)
                    .padding(.bottom, 2)
                ForEach(list.prefix(2)) { e in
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
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(e.color.opacity(0.14)))
                }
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
        .padding(.horizontal, 18)
        .padding(.top, notch.height + 9)
    }
}
