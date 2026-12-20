import SwiftUI

/// Stoppuhr wie in der Uhr-App von Apple (Richard 17.12.2026): Sie teilt sich die Seite mit Timer und Pomodoro, ein
/// runder Knopf neben „Timer starten“ wechselt zu ihr. Links „Zurück“ (grau, setzt zurück), rechts „Start“ (grün) bzw.
/// „Stopp“ (rot), darüber die Zeit mit Hundertsteln. Läuft sie, steht sie klein in der Notch. In den Einstellungen
/// (Timer → Stoppuhr) lässt sie sich ausblenden. Runden gibt es nur als Option (Richard 17.12.2026: erst „nimm
/// Runde raus“, dann „mach es eine zusätzliche Option“): Dann heißt der linke Knopf beim Laufen „Runde“.
@MainActor
final class Stoppuhr: ObservableObject {
    static let shared = Stoppuhr()

    /// Läuft seit (nil = angehalten)
    @Published private(set) var startZeit: Date?
    /// Gemessene Zeit vor dem letzten Start
    @Published private(set) var vorher: TimeInterval = 0
    /// Abgeschlossene Runden (Dauer je Runde), die neueste zuletzt (nur mit der Option „Runden“)
    @Published private(set) var runden: [TimeInterval] = []
    /// Neu bei jedem Start ab null: so zeigt sich eine neue Messung wieder, auch wenn die vorige weggewischt war
    private(set) var kennung = UUID()
    /// Meldet sich beim Erreichen von 1:00:00, damit die kleine Anzeige breiter wird
    private var stundenWecker: DispatchWorkItem?

    var laeuft: Bool { startZeit != nil }
    /// Läuft oder steht mit einer Zeit da
    var benutzt: Bool { laeuft || vorher > 0 }
    /// In den Einstellungen eingeschaltet (und der Timer auch)
    static var an: Bool { Pref.bool(Pref.timerAn) && Pref.bool(Pref.stoppuhrAn) }

    func zeit(_ jetzt: Date = Date()) -> TimeInterval { vorher + (startZeit.map { max(0, jetzt.timeIntervalSince($0)) } ?? 0) }
    func aktuelleRunde(_ jetzt: Date = Date()) -> TimeInterval { zeit(jetzt) - runden.reduce(0, +) }

    func starten() {
        guard startZeit == nil else { return }
        if !benutzt { kennung = UUID() }
        startZeit = Date()
        stundenWecken()
    }

    private func stundenWecken() {
        stundenWecker?.cancel(); stundenWecker = nil
        let rest = 3600 - zeit()
        guard laeuft, rest > 0 else { return }
        let w = DispatchWorkItem { [weak self] in self?.objectWillChange.send() }
        stundenWecker = w
        DispatchQueue.main.asyncAfter(deadline: .now() + rest + 0.05, execute: w)
    }

    func stoppen() {
        guard let s = startZeit else { return }
        vorher += Date().timeIntervalSince(s)
        startZeit = nil
        stundenWecker?.cancel(); stundenWecker = nil
    }

    func runde() {
        guard laeuft else { return }
        runden.append(aktuelleRunde())
    }

    func zuruecksetzen() {
        startZeit = nil; vorher = 0; runden = []
        stundenWecker?.cancel(); stundenWecker = nil
    }

    /// Für die Bilder (--render-timer): fester Stand
    func fuerRender(zeit: TimeInterval, laeuft l: Bool, runden r: [TimeInterval] = []) {
        runden = r
        if l { vorher = 0; startZeit = Date().addingTimeInterval(-zeit) } else { startZeit = nil; vorher = zeit }
    }

    /// „00:12,34“, ab einer Stunde „1:02:03,45“; klein ohne Hundertstel („12:34“)
    static func text(_ t: TimeInterval, hundertstel: Bool = true) -> String {
        let ganz = Int(t), h = ganz / 3600, m = ganz / 60 % 60, s = ganz % 60
        var r = h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
        if hundertstel {
            let c = min(99, Int((t - Double(ganz)) * 100))
            r += (Locale.current.decimalSeparator ?? ",") + String(format: "%02d", c)
        }
        return r
    }
}

// MARK: - Seite

/// Farben wie in der Uhr-App
enum AppleUhr {
    static let gruen = Color(red: 0.19, green: 0.82, blue: 0.35)
    static let rot = Color(red: 1, green: 0.27, blue: 0.23)
}

struct StoppuhrSeite: View {
    @ObservedObject var uhr = Stoppuhr.shared
    @ObservedObject var model: NotchModel
    let notch: CGSize
    @Environment(\.notchActive) private var aktiv
    @AppStorage(Pref.stoppuhrRunden) private var mitRunden = false

    var body: some View {
        VStack(spacing: 0) {
            // Alles etwas höher (Richard 17.12.2026)
            Color.clear.frame(height: notch.height - (mitRunden ? 8 : 4))
            Bildtakt(intervall: 1.0 / 30, pausiert: !aktiv || !uhr.laeuft) { ctx in
                Text(Stoppuhr.text(uhr.zeit(ctx.date)))
                    .font(.system(size: 50, weight: .thin).monospacedDigit())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(height: mitRunden ? 54 : 60)
            if mitRunden {
                rundenZeile.frame(height: 16)
            } else {
                Color.clear.frame(height: 8)
            }
            HStack(alignment: .center, spacing: 0) {
                // Links grau: Zurücksetzen (mit Runden beim Laufen „Runde“); vor dem ersten Start ausgegraut
                let runde = mitRunden && (uhr.laeuft || !uhr.benutzt)
                UhrKnopf(text: runde ? L("Runde") : L("Zurück"), farbe: .white, grund: Color(white: 0.2), gesperrt: !uhr.benutzt) {
                    withAnimation(.snappy(duration: 0.25)) { runde ? uhr.runde() : uhr.zuruecksetzen() }
                }
                Spacer(minLength: 0)
                TimerModusKnoepfe(model: model, groesse: 30)
                Spacer(minLength: 0)
                // Rechts: Start grün, Stopp rot
                UhrKnopf(text: uhr.laeuft ? L("Stopp") : L("Start"),
                         farbe: uhr.laeuft ? AppleUhr.rot : AppleUhr.gruen,
                         grund: (uhr.laeuft ? AppleUhr.rot : AppleUhr.gruen).opacity(0.22), gesperrt: false) {
                    withAnimation(.snappy(duration: 0.25)) { uhr.laeuft ? uhr.stoppen() : uhr.starten() }
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 4)
        }
    }

    /// Laufende Runde und die davor (wie oben in der Rundenliste der Uhr-App)
    @ViewBuilder private var rundenZeile: some View {
        if !uhr.runden.isEmpty {
            Bildtakt(intervall: 1.0 / 15, pausiert: !aktiv || !uhr.laeuft) { ctx in
                HStack(spacing: 14) {
                    runde(uhr.runden.count + 1, uhr.aktuelleRunde(ctx.date), hell: true)
                    runde(uhr.runden.count, uhr.runden.last ?? 0, hell: false)
                }
            }
            .transition(.opacity)
        } else {
            Color.clear
        }
    }

    private func runde(_ n: Int, _ t: TimeInterval, hell: Bool) -> some View {
        HStack(spacing: 5) {
            Text(L("Runde %@", n))
            Text(Stoppuhr.text(t)).monospacedDigit()
        }
        .font(.system(size: 10.5, weight: .medium))
        .foregroundStyle(hell ? Color(white: 0.85) : Palette.secondary)
    }
}

/// Runder Knopf mit Text wie in der Uhr-App: gefüllter Kreis, innen ein dünner dunkler Ring
struct UhrKnopf: View {
    let text: String
    let farbe: Color
    let grund: Color
    let gesperrt: Bool
    let aktion: () -> Void
    @State private var hover = false

    var body: some View {
        Button { aktion(); Haptics.tap() } label: {
            Text(text)
                .font(.system(size: text.count > 8 ? 7.5 : 12, weight: .medium))
                .foregroundStyle(farbe.opacity(gesperrt ? 0.45 : 1))
                .fixedSize()
                .frame(width: 60, height: 60)
                .background(Circle().fill(grund).brightness(hover && !gesperrt ? 0.06 : 0))
                .overlay(Circle().strokeBorder(Color.black, lineWidth: 1.5).padding(2))
                .contentShape(Circle())
                .contentTransition(.opacity)
        }
        .buttonStyle(.plain)
        .disabled(gesperrt)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
    }
}

/// Die runden Knöpfe neben dem Timer: Pomodoro (wenn an) und Stoppuhr (wenn an). Der Knopf der gerade gezeigten
/// Uhr zeigt den Timer (in derselben Farbe wie sonst): Er führt zurück zum Timer.
struct TimerModusKnoepfe: View {
    @ObservedObject var model: NotchModel
    var groesse: CGFloat = 30
    /// Abstand zwischen allen Knöpfen der Timer-Seiten (Richard 19.12.2026: überall derselbe)
    static let abstand: CGFloat = 8

    var body: some View {
        HStack(spacing: Self.abstand) {
            if model.timerUndPomodoro {
                let an = model.pomodoroModus && !model.stoppuhrModus
                ModusKnopf(symbol: "repeat", an: an, groesse: groesse, hilfe: an ? L("Zurück zum Timer") : L("Zum Pomodoro")) {
                    model.timerModusWechseln()
                }
            }
            if model.stoppuhrMoeglich {
                let an = model.stoppuhrModus
                ModusKnopf(symbol: "stopwatch", an: an, groesse: groesse, hilfe: an ? L("Zurück zum Timer") : L("Zur Stoppuhr")) {
                    model.stoppuhrWechseln()
                }
            }
        }
    }
}

/// Ein runder Knopf, immer grau wie die anderen (Richard 20.12.2026: nicht orange): aus mit eigenem Symbol,
/// an mit dem Timer-Symbol, das zurück zum Timer führt
struct ModusKnopf: View {
    let symbol: String
    let an: Bool
    var groesse: CGFloat = 30
    let hilfe: String
    let aktion: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: aktion) {
            Image(systemName: an ? "timer" : symbol)
                .font(.system(size: groesse * 0.4, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(Color.white.opacity(hover ? 0.95 : 0.75))
                .frame(width: groesse, height: groesse)
                .background(Circle().fill(Color.white.opacity(hover ? 0.2 : 0.13)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
        .animation(.easeOut(duration: 0.2), value: an)
        .help(hilfe)
    }
}

// MARK: - Klein und halbe Seite

/// Kleine Anzeige, solange nur die Stoppuhr läuft: links das Symbol, rechts die Zeit (ohne Hundertstel)
struct StoppuhrKlein: View {
    @ObservedObject var uhr = Stoppuhr.shared
    @Environment(\.notchActive) private var aktiv

    var body: some View {
        Bildtakt(intervall: 0.25, pausiert: !aktiv || !uhr.laeuft) { ctx in
            Text(Stoppuhr.text(uhr.zeit(ctx.date), hundertstel: false))
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
                .fixedSize()
        }
    }
}

/// Halbe Seite (zwei Funktionen nebeneinander), solange nur die Stoppuhr läuft
struct HalbStoppuhr: View {
    @ObservedObject var uhr = Stoppuhr.shared
    @Environment(\.notchActive) private var aktiv
    let aussen: HorizontalAlignment
    let ecke: CGFloat

    var body: some View {
        VStack(alignment: aussen, spacing: 0) {
            Image(systemName: "stopwatch")
                .font(.system(size: ecke * 0.55, weight: .semibold))
                .foregroundStyle(timerOrange)
                .frame(width: ecke, height: ecke, alignment: aussen == .leading ? .leading : .trailing)
            Spacer(minLength: 4)
            Text(L("Stoppuhr"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.secondary)
            Bildtakt(intervall: 1.0 / 15, pausiert: !aktiv || !uhr.laeuft) { ctx in
                Text(Stoppuhr.text(uhr.zeit(ctx.date)))
                    .font(.system(size: 24, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            HStack(spacing: 8) {
                Button { uhr.zuruecksetzen(); Haptics.tap() } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color(white: 0.75))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color(white: 0.17)))
                }
                .buttonStyle(.plain)
                Button { uhr.laeuft ? uhr.stoppen() : uhr.starten(); Haptics.tap() } label: {
                    Image(systemName: uhr.laeuft ? "pause.fill" : "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(uhr.laeuft ? AppleUhr.rot : AppleUhr.gruen)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill((uhr.laeuft ? AppleUhr.rot : AppleUhr.gruen).opacity(0.22)))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 6)
        }
    }
}
