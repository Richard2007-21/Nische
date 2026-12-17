import AppKit
import SwiftUI

/// Funktionen der geöffneten Notch (Richard 09.12.2026): je Funktion „Immer“ (Seite ist immer da),
/// „Wenn aktiv“ (nur, wenn gerade etwas läuft) oder „Aus“, eigene Reihenfolge und eine Taste,
/// die (Zeiger über der Notch) genau diese Funktion öffnet, z. B. T für den Timer.
struct FunktionEintrag: Codable, Equatable, Identifiable {
    enum Modus: String, Codable, CaseIterable { case immer, aktiv, aus }
    /// „media“, „ai“, „kalender“, „timer“ oder „plugin:<id>“
    var id: String
    var modus: Modus
    var taste: String?
}

@MainActor
enum Funktionen {
    static let schluessel = "funktionen"

    /// Gespeicherte Liste, ergänzt um neue Funktionen (z. B. frisch installierte Plugins), ohne entfernte Plugins
    /// Zwischenspeicher: `seiten` fragt die Liste bei jedem Zeichnen ab
    private static var cache: (roh: String?, ids: [String], an: [Bool], liste: [FunktionEintrag])?

    /// „Aus“ heißt komplett aus (Richard 09.12.2026): Bei den eingebauten Funktionen ist das dieselbe Einstellung
    /// wie der Schalter auf ihrer eigenen Seite (Jetzt läuft, KI-Status, Kalender, Timer).
    static let schalter: [(id: String, pref: String)] = [
        ("media", Pref.enableNowPlaying), ("ai", Pref.aiEnabled), ("kalender", Pref.enableCalendar), ("timer", Pref.timerAn),
        ("download", Pref.downloadsAn), ("pomodoro", Pref.pomodoroAn), ("ablage", Pref.ablageAn),
        ("stoppuhr", Pref.stoppuhrAn),
    ]

    static func liste() -> [FunktionEintrag] {
        let roh = UserDefaults.standard.string(forKey: schluessel)
        let ids = verfuegbareIDs()
        let an = schalter.map { Pref.bool($0.pref) }
        if let c = cache, c.roh == roh, c.ids == ids, c.an == an { return c.liste }
        var l = neuLaden(roh)
        for (k, sch) in schalter.enumerated() {
            guard let i = l.firstIndex(where: { $0.id == sch.id }) else { continue }
            if !an[k] { l[i].modus = .aus }
            else if l[i].modus == .aus { l[i].modus = standard(sch.id).modus }
        }
        cache = (roh, ids, an, l)
        return l
    }

    /// Ist die Funktion nicht auf „Aus“? Unbekannte (z. B. Aktivitäten von außen) gelten als an.
    static func an(_ id: String) -> Bool { liste().first { $0.id == id }?.modus != .aus }

    private static func neuLaden(_ roh: String?) -> [FunktionEintrag] {
        var l: [FunktionEintrag] = []
        if let s = roh, let d = s.data(using: .utf8),
           let gespeichert = try? JSONDecoder().decode([FunktionEintrag].self, from: d) {
            l = gespeichert
        }
        let verfuegbar = verfuegbareIDs()
        l.removeAll { !verfuegbar.contains($0.id) }
        for id in verfuegbar where !l.contains(where: { $0.id == id }) {
            l.append(standard(id))
        }
        return l
    }

    // MARK: Reihenfolge: eigene oder zuletzt benutzt (Richard 09.12.2026)

    static let reihenfolgeSchluessel = "funktionenReihenfolge"  // eigene, zuletzt
    static let zuletztSchluessel = "funktionenZuletzt"           // Kennungen, zuletzt benutzte zuerst

    static var zuletztBenutzt: Bool { UserDefaults.standard.string(forKey: reihenfolgeSchluessel) == "zuletzt" }

    /// Liste in der gültigen Reihenfolge. „Zuletzt benutzt“: zuerst die zuletzt geöffneten, der Rest wie eingestellt.
    static func geordnet() -> [FunktionEintrag] {
        let l = liste()
        guard zuletztBenutzt else { return l }
        let zuletzt = UserDefaults.standard.stringArray(forKey: zuletztSchluessel) ?? []
        let bekannt = zuletzt.compactMap { id in l.first { $0.id == id } }
        return bekannt + l.filter { e in !zuletzt.contains(e.id) }
    }

    /// Beim Schließen der Notch: die zuletzt gezeigte Funktion rückt nach vorn (nur bei „Zuletzt benutzt“)
    static func benutzt(_ id: String) {
        guard zuletztBenutzt else { return }
        var z = geordnet().map(\.id)
        guard z.first != id else { return }
        z.removeAll { $0 == id }
        z.insert(id, at: 0)
        UserDefaults.standard.set(z, forKey: zuletztSchluessel)
    }

    /// Aus den Einstellungen: Modus und Tasten immer sichern, die Reihenfolge in die gerade gültige Liste
    static func sichernAusEinstellungen(_ angezeigt: [FunktionEintrag]) {
        if zuletztBenutzt {
            // Eigene Reihenfolge bleibt, nur Modus und Taste übernehmen; die gezeigte Reihenfolge ist die „zuletzt“-Liste
            let eigene = liste().map { e in angezeigt.first { $0.id == e.id } ?? e }
            speichern(eigene)
            UserDefaults.standard.set(angezeigt.map(\.id), forKey: zuletztSchluessel)
        } else {
            speichern(angezeigt)
        }
    }

    static func speichern(_ l: [FunktionEintrag]) {
        for sch in schalter {
            guard let e = l.first(where: { $0.id == sch.id }) else { continue }
            let soll = e.modus != .aus
            if Pref.bool(sch.pref) != soll { UserDefaults.standard.set(soll, forKey: sch.pref) }
        }
        guard let d = try? JSONEncoder().encode(l), let s = String(data: d, encoding: .utf8) else { return }
        UserDefaults.standard.set(s, forKey: schluessel)
    }

    /// Eingebaute Funktionen und eingeschaltete Plugins
    static func verfuegbareIDs() -> [String] {
        let host = PluginHost.shared
        return ["media", "ai", "kalender", "timer", "pomodoro", "stoppuhr", "download", "ablage"] + host.plugins.filter { host.istAn($0) }.map { "plugin:" + $0.id }
    }

    /// Wie Nische sich bisher verhielt: Musik, KI und Plugins nur wenn aktiv, Kalender und Timer immer
    static func standard(_ id: String) -> FunktionEintrag {
        switch id {
        case "kalender": FunktionEintrag(id: id, modus: .immer, taste: "k")
        case "timer": FunktionEintrag(id: id, modus: .immer, taste: "t")
        case "pomodoro": FunktionEintrag(id: id, modus: .immer, taste: "p")
        // Stoppuhr (Richard 17.12.2026): eigene Taste wie der Pomodoro; ihre Seite ist die des Timers
        case "stoppuhr": FunktionEintrag(id: id, modus: .aktiv, taste: "s")
        case "media": FunktionEintrag(id: id, modus: .aktiv, taste: "m")
        // Ablage: da, sobald etwas drin liegt oder gezogen wird
        case "ablage": FunktionEintrag(id: id, modus: .aktiv, taste: "a")
        default: FunktionEintrag(id: id, modus: .aktiv, taste: nil)
        }
    }

    static func quelle(_ id: String) -> NotchModel.OpenSource? {
        switch id {
        case "media": return .media
        case "ai": return .ai
        case "kalender": return .kalender
        case "timer": return .timer
        case "pomodoro": return .pomodoro
        case "stoppuhr": return .timer
        case "download": return .download
        case "ablage": return .ablage
        default:
            guard id.hasPrefix("plugin:") else { return nil }
            return .plugin(String(id.dropFirst(7)))
        }
    }

    static func id(_ q: NotchModel.OpenSource) -> String? {
        switch q {
        case .media: "media"
        case .ai: "ai"
        case .kalender: "kalender"
        case .timer: "timer"
        case .pomodoro: "pomodoro"
        case .download: "download"
        case .ablage: "ablage"
        case .plugin(let p): "plugin:" + p
        case .rest, .paar: nil
        }
    }

    static func name(_ id: String) -> String {
        switch id {
        case "media": return L("Musik")
        case "ai": return "KI"
        case "kalender": return L("Kalender")
        case "timer": return L("Timer")
        case "pomodoro": return "Pomodoro"
        case "stoppuhr": return L("Stoppuhr")
        case "download": return L("Downloads")
        case "ablage": return L("Ablage")
        default:
            let p = String(id.dropFirst(7))
            return PluginHost.shared.plugins.first { $0.id == p }?.manifest.name ?? p
        }
    }

    static func symbol(_ id: String) -> String {
        switch id {
        case "media": return JetztLaeuftIcon.name
        case "ai": return "text.bubble.fill"
        case "kalender": return KalenderIcon.name
        case "timer": return UhrIcon.name
        case "pomodoro": return "repeat"
        case "stoppuhr": return "stopwatch"
        case "download": return SettingsPane.downloads.symbol
        case "ablage": return SettingsPane.ablage.symbol
        default:
            let p = String(id.dropFirst(7))
            return PluginHost.shared.plugins.first { $0.id == p }?.manifest.symbol ?? "puzzlepiece.extension.fill"
        }
    }

    static func farbe(_ id: String) -> Color {
        switch id {
        case "media": return SettingsPane.nowPlaying.tint
        case "ai": return SettingsPane.ai.tint
        case "kalender": return SettingsPane.calendar.tint
        case "timer": return Color(red: 0.98, green: 0.62, blue: 0.2)
        // Orange wie der Timer (Richard 17.12.2026, vorher Rot)
        case "pomodoro", "stoppuhr": return timerOrange
        case "download": return SettingsPane.downloads.tint
        case "ablage": return SettingsPane.ablage.tint
        default:
            let p = String(id.dropFirst(7))
            return PluginHost.shared.plugins.first { $0.id == p }?.manifest.farbe ?? SettingsPane.plugins.tint
        }
    }

    /// Funktion, die beim Öffnen mit gedrückter ⌘ bzw. ⌥ kommt (nur diese eine Taste gedrückt); nil = wie sonst
    static func mitTaste(_ flags: NSEvent.ModifierFlags) -> String? {
        let f = flags.intersection([.command, .option, .control, .shift])
        let id = f == .command ? Pref.string(Pref.oeffnenMitBefehl) : f == .option ? Pref.string(Pref.oeffnenMitWahl) : ""
        return id.isEmpty ? nil : id
    }

    /// Funktion zur Taste (nur Buchstaben und Ziffern, ohne ⌘/⌥/⌃)
    static func zurTaste(_ zeichen: String) -> String? {
        let z = zeichen.lowercased()
        return liste().first { $0.modus != .aus && $0.taste == z }?.id
    }
}

// MARK: - Einstellungen

struct FunktionenPane: View {
    @State private var liste: [FunktionEintrag] = Funktionen.geordnet()
    @AppStorage(Funktionen.reihenfolgeSchluessel) private var reihenfolge = "eigene"
    @AppStorage(Pref.oeffnenMitBefehl) private var mitBefehl = "ablage"
    @AppStorage(Pref.oeffnenMitWahl) private var mitWahl = ""
    @State private var aufnahme: String?
    @State private var gezogen: String?
    @State private var zug: CGFloat = 0
    /// Läuft die Ziehgeste? Wird sie abgebrochen (ohne onEnded), springt das auf false und die Zeile rastet zurück
    @GestureState private var ziehtGerade = false
    @ObservedObject private var plugins = PluginHost.shared
    private static let zeilenHoehe: CGFloat = 38

    private var eigene: Bool { reihenfolge != "zuletzt" }
    private var start: Int? { gezogen.flatMap { id in liste.firstIndex { $0.id == id } } }

    /// Platz, an dem die gezogene Zeile landen würde
    private var ziel: Int? {
        guard let s = start else { return nil }
        return min(max(s + Int((zug / Self.zeilenHoehe).rounded()), 0), liste.count - 1)
    }

    /// Gezogene Zeile folgt der Maus, die anderen machen Platz
    private func versatz(_ i: Int) -> CGFloat {
        guard let s = start, let z = ziel else { return 0 }
        let h = Self.zeilenHoehe
        if i == s { return min(max(zug, -CGFloat(s) * h), CGFloat(liste.count - 1 - s) * h) }
        if s < z, i > s, i <= z { return -h }
        if z < s, i >= z, i < s { return h }
        return 0
    }

    private func ziehen(_ id: String) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named("funktionen"))
            .updating($ziehtGerade) { _, s, _ in s = true }
            .onChanged { w in
                if gezogen == nil {
                    withAnimation(.spring(duration: 0.2)) { gezogen = id }
                    NSCursor.closedHand.set()
                }
                let vorher = ziel
                zug = w.translation.height
                if ziel != vorher { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
            }
            .onEnded { _ in
                NSCursor.openHand.set()
                guard let s = start, let z = ziel else { gezogen = nil; zug = 0; return }
                withAnimation(.spring(duration: 0.3, bounce: 0.15)) {
                    if z != s { liste.move(fromOffsets: IndexSet(integer: s), toOffset: z > s ? z + 1 : z) }
                    gezogen = nil
                    zug = 0
                }
            }
    }

    var body: some View {
        SettingsPage {
            SettingsSection {
                // Gleicher Schieber wie Weiß/Akzentfarbe statt des blauen Systemknopfs (Richard 11.12.2026)
                SettingsRow(L("Reihenfolge"), info: L("Eigene: so wie unten sortiert, Zeilen lassen sich verschieben. Zuletzt benutzt: die zuletzt geöffnete Funktion kommt nach vorn.")) {
                    SegmentedValue(selection: $reihenfolge, options: [("eigene", L("Eigene")), ("zuletzt", L("Zuletzt benutzt"))])
                }
            }
            SettingsSection {
                // Eigenes Verschieben (Richard 09.12.2026): Die ganze Zeile hebt sich an und folgt der Maus,
                // die anderen rutschen weich zur Seite. Nur bei „Eigene“ – bei „Zuletzt benutzt“ ordnet Nische selbst.
                VStack(spacing: 0) {
                    ForEach(Array(liste.enumerated()), id: \.element.id) { i, e in
                        let hebt = gezogen == e.id
                        zeile(e)
                            .frame(height: Self.zeilenHoehe)
                            .overlay(alignment: .bottom) {
                                if i < liste.count - 1, !hebt {
                                    Rectangle().fill(SettingsTheme.separator).frame(height: 1)
                                }
                            }
                            .background {
                                if hebt {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(SettingsTheme.cardSolid)
                                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(SettingsTheme.cardBorder, lineWidth: 1))
                                        .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
                                }
                            }
                            .scaleEffect(hebt ? 1.02 : 1)
                            .offset(y: versatz(i))
                            .zIndex(hebt ? 1 : 0)
                            .transaction { t in if hebt { t.animation = nil } }
                            .animation(.spring(duration: 0.28, bounce: 0.15), value: ziel)
                            .gesture(ziehen(e.id), including: eigene ? .all : .subviews)
                    }
                }
                .coordinateSpace(name: "funktionen")
            }
            // Mit gedrückter Taste in die Notch (Richard 17.12.2026): z. B. ⌘ öffnet gleich die Ablage
            SettingsSection(L("Mit gedrückter Taste öffnen")) {
                PickerRow(L("⌘ Befehlstaste"), info: L("Hältst du ⌘ gedrückt, während du in die Notch fährst oder darauf klickst, öffnet sie gleich diese Funktion. „Nichts“: wie ohne Taste."),
                          selection: $mitBefehl, options: tastenOptionen, menu: true)
                PickerRow(L("⌥ Wahltaste"), info: L("Hältst du ⌥ gedrückt, während du in die Notch fährst oder darauf klickst, öffnet sie gleich diese Funktion. „Nichts“: wie ohne Taste."),
                          selection: $mitWahl, options: tastenOptionen, menu: true)
            }
        }
        .onChange(of: ziehtGerade) { _, an in
            guard !an, gezogen != nil else { return }
            withAnimation(.spring(duration: 0.3, bounce: 0.15)) { gezogen = nil; zug = 0 }
        }
        .onChange(of: liste) { _, l in Funktionen.sichernAusEinstellungen(l) }
        .onChange(of: reihenfolge) { _, _ in withAnimation(.easeOut(duration: 0.2)) { liste = Funktionen.geordnet() } }
        // Erst nach der Änderung lesen ($plugins meldet sich vorher)
        .onReceive(plugins.$plugins.receive(on: RunLoop.main)) { _ in liste = Funktionen.geordnet() }
    }

    /// „Nichts“ (Richard 17.12.2026, vorher „Normal“) und alle Funktionen, die nicht aus sind
    private var tastenOptionen: [(String, String)] {
        [("", L("Nichts"))] + liste.filter { $0.modus != .aus }.map { ($0.id, Funktionen.name($0.id)) }
    }

    private func zeile(_ e: FunktionEintrag) -> some View {
        HStack(spacing: 8) {
            if eigene {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 14)
                    .transition(.opacity.combined(with: .move(edge: .leading)))
            }
            if e.id == "media" {
                JetztLaeuftIcon(size: 22)
            } else if e.id == "kalender" {
                KalenderIcon(size: 22)
            } else if e.id == "timer" {
                UhrIcon(size: 22)
            } else {
                Image(systemName: Funktionen.symbol(e.id))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Funktionen.farbe(e.id)))
            }
            Text(Funktionen.name(e.id)).font(.system(size: 13.5)).lineLimit(1).minimumScaleFactor(0.8).layoutPriority(1)
            Spacer(minLength: 4)
            Picker("", selection: binding(e.id, \.modus)) {
                Text(L("Immer")).tag(FunktionEintrag.Modus.immer)
                Text(L("Aktiv")).tag(FunktionEintrag.Modus.aktiv)
                Text(L("Aus")).tag(FunktionEintrag.Modus.aus)
            }
            .pickerStyle(.segmented)
            .controlSize(.small)
            .help(L("Immer: Seite ist immer da. Aktiv: nur wenn gerade etwas läuft. Aus: nie."))
            .labelsHidden()
            .fixedSize()
            tasteKnopf(e)
        }
        .padding(.horizontal, 12)
        .contentShape(Rectangle())
        .onHover { drin in
            guard eigene, gezogen == nil else { return }
            (drin ? NSCursor.openHand : NSCursor.arrow).set()
        }
    }

    private func tasteKnopf(_ e: FunktionEintrag) -> some View {
        let nimmtAuf = aufnahme == e.id
        return Button {
            aufnahme = nimmtAuf ? nil : e.id
        } label: {
            Text(nimmtAuf ? "…" : (e.taste?.uppercased() ?? "–"))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .frame(width: 26, height: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(nimmtAuf ? Color.accentColor : Color.secondary.opacity(0.4), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help(L("Taste, die diese Funktion öffnet (Zeiger über der Notch). Löschen mit ⌫."))
        .background(TastenAufnahme(aktiv: nimmtAuf) { zeichen in
            aufnahme = nil
            // nil = Esc (nichts ändern), "" = ⌫ (Taste entfernen)
            if let zeichen { setzeTaste(e.id, zeichen.isEmpty ? nil : zeichen) }
        })
    }

    private func setzeTaste(_ id: String, _ zeichen: String?) {
        // Eine Taste gehört nur einer Funktion
        if let z = zeichen { for i in liste.indices where liste[i].taste == z { liste[i].taste = nil } }
        if let i = liste.firstIndex(where: { $0.id == id }) { liste[i].taste = zeichen }
    }

    private func binding<T>(_ id: String, _ pfad: WritableKeyPath<FunktionEintrag, T>) -> Binding<T> {
        Binding {
            (liste.first { $0.id == id } ?? Funktionen.standard(id))[keyPath: pfad]
        } set: { v in
            if let i = liste.firstIndex(where: { $0.id == id }) { liste[i][keyPath: pfad] = v }
        }
    }
}

/// Nimmt den nächsten Tastendruck auf (Buchstabe oder Ziffer). ⌫ löscht, Esc bricht ab.
private struct TastenAufnahme: NSViewRepresentable {
    let aktiv: Bool
    let fertig: (String?) -> Void

    final class Ansicht: NSView {
        var monitor: Any?
        var fertig: ((String?) -> Void)?
        func an(_ on: Bool) {
            if on, monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                    guard let self else { return e }
                    let mods = e.modifierFlags.intersection([.command, .control, .option])
                    if e.keyCode == 53 { self.fertig?(nil); return nil }           // Esc: abbrechen (leert nicht)
                    if e.keyCode == 51 || e.keyCode == 117 { self.fertig?(""); return nil } // ⌫: Taste entfernen
                    guard mods.isEmpty, let z = e.charactersIgnoringModifiers?.lowercased(), z.count == 1,
                          z.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) }) else { return nil }
                    self.fertig?(z)
                    return nil
                }
            } else if !on, let m = monitor {
                NSEvent.removeMonitor(m); monitor = nil
            }
        }
    }

    func makeNSView(context: Context) -> Ansicht { Ansicht() }
    /// Seite verlassen, während eine Taste aufgenommen wird: Abgriff wieder abmelden
    static func dismantleNSView(_ v: Ansicht, coordinator: ()) { v.an(false) }
    func updateNSView(_ v: Ansicht, context: Context) {
        v.fertig = fertig
        v.an(aktiv)
    }
}
