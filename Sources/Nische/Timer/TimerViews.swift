import AppKit
import SwiftUI

/// Orange wie der Timer auf dem iPhone
let timerOrange = Color(red: 1, green: 0.58, blue: 0.16)

extension NischeTimer {
    /// Farbe der laufenden Phase: auch die Pomodoro-Pause bleibt orange (Richard 11.12.2026: grün gefiel ihm nicht),
    /// die Pause erkennt man an „Pause · 2 von 4“
    var farbe: Color { timerOrange }
}

// MARK: - Stellen (geöffnete Notch, kein Timer läuft)

/// Lineal wie beim Timer im Kontrollzentrum des iPhones (Aufnahme von Richard, 07.12.2026): Ziehen stellt die Minuten,
/// jede Minute gibt einen leichten Impuls auf dem Trackpad. Nur festes Drücken bis zum zweiten Druckpunkt (Force Touch)
/// zoomt das Lineal hinein: dann jede Minute beschriftet und 15-Sekunden-Schritte. Loslassen zoomt heraus.
/// Stillhalten zoomt nicht (Richards Wunsch, 08.12.2026: „nicht, wenn man nur lange drauf ist“).
struct TimerStellenView: View {
    @ObservedObject var timer = NischeTimer.shared
    let model: NotchModel
    let notch: CGSize
    /// Pomodoro (Richard 11.12.2026): Lineal für die Arbeitszeit, Pause und Sitzungen neben der Kamera.
    /// Wechselt, während die Ansicht stehen bleibt (Richard 20.12.2026): Lineal, Knöpfe und Zeit rühren sich dabei
    /// nicht, nur Pause und Sitzungen blenden oben ein und das Symbol im Knopf wechselt.
    let pomodoro: Bool

    @State private var wert: Double
    /// Unter welcher Seite das Lineal bei `LinealWisch` gerade angemeldet ist, und als wer
    @State private var angemeldet: Bool?
    @State private var kennung = UUID()
    /// Nur für den Selbsttest: wie oft eine Stellen-Ansicht neu erschienen ist (beim Wechsel Timer ↔ Pomodoro nie)
    @MainActor static var erschienen = 0

    init(model: NotchModel, notch: CGSize, pomodoro: Bool = false) {
        self.model = model; self.notch = notch; self.pomodoro = pomodoro
        _wert = State(initialValue: NischeTimer.shared.gestellt)
    }
    /// Sekundenanteil des eingestellten Werts (beim Ziehen 0: grob rastet auf volle Minuten)
    @State private var versatz: Double = 0
    @State private var zoom: Double = 0
    @State private var ziehen = false
    @State private var start: Double?
    @State private var anker: CGFloat = 0
    @State private var zuletzt: CGFloat = 0
    @State private var halten: DispatchWorkItem?
    @State private var druck: Any?
    @State private var schritt = 0
    /// Leuchtspur hinter dem Zeiger: so viele Striche (mit Richtung), je schneller gezogen wird, desto länger
    @State private var spur: Double = 0
    @State private var letzteZeit = Date()
    @State private var letzterWert: Double = 0
    /// Setzt SwiftUI auch dann zurück, wenn das Ziehen abgebrochen wird (z. B. die Notch schließt dabei)
    @GestureState private var gedrueckt = false

    static let hoechstens: Double = 23 * 3600 + 59 * 60 + 45

    private var raster: Double { zoom > 0.5 ? 15 : 60 }
    private var gerastert: Double { einrasten(wert, raster) }

    /// Auf das Raster legen, ohne die eingestellten Sekunden zu verlieren
    private func einrasten(_ x: Double, _ r: Double) -> Double {
        min(Self.hoechstens, max(0, ((x - versatz) / r).rounded() * r + versatz))
    }

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: notch.height + 6)
            GeometryReader { g in
                LinealBild(wert: wert, zoom: zoom, glanz: ziehen ? 1 : 0, spur: spur, ziel: start != nil ? gerastert : nil)
                    .contentShape(Rectangle())
                    .gesture(ziehGeste(breite: g.size.width))
                    .onAppear { linealAnmelden(g.frame(in: .global), seite: pomodoro) }
                    .onChange(of: g.frame(in: .global)) { _, r in
                        if let a = angemeldet, LinealWisch.besitzer[a] == kennung { LinealWisch.rahmen[a] = r }
                    }
            }
            .frame(height: 56)
            // Alle Knöpfe einer Reihe: gleich hoch, überall derselbe Abstand (Richard 19.12.2026)
            HStack(alignment: .center, spacing: TimerModusKnoepfe.abstand) {
                Button { timer.starten(gerastert, pomodoro: pomodoro); Haptics.tap() } label: {
                    // Nur „Starten“ (Richards Wahl 19.12.2026, vorher „Timer starten“ / „Pomodoro starten“): mehr Luft
                    // für die Zeit, und die runden Knöpfe daneben bleiben beim Wechseln an ihrer Stelle
                    Text(L("Starten"))
                        .foregroundStyle(timerOrange)
                    .font(.system(size: 13, weight: .semibold))
                    .fixedSize()
                    .padding(.horizontal, 12).frame(height: 30)
                    .background(Capsule().fill(timerOrange.opacity(0.22)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .opacity(gerastert >= 15 ? 1 : 0.4)
                .disabled(gerastert < 15)
                TimerModusKnoepfe(model: model, groesse: 30)
                Spacer(minLength: 0)
                Text(NischeTimer.text(gerastert))
                    .font(.system(size: 34, weight: .light).monospacedDigit())
                    .foregroundStyle(timerOrange)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText(value: gerastert))
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
        }
        // Pomodoro: Pause und Sitzungen links und rechts neben der Kamera (Richard 11.12.2026: unten war es zu eng)
        .overlay(alignment: .top) {
            if pomodoro {
                let ohr = max(0, (345 - notch.width) / 2)
                HStack(spacing: 0) {
                    PomodoroWahl.Pause().frame(width: ohr, height: notch.height).offset(x: 3)
                    Spacer(minLength: notch.width)
                    PomodoroWahl.Sitzungen().frame(width: ohr, height: notch.height).offset(x: -3)
                }
                .transition(.opacity)
            }
        }
        .onAppear {
            Self.erschienen += 1
            wert = timer.gestellt; versatz = wert.truncatingRemainder(dividingBy: 60)
        }
        // Timer ↔ Pomodoro: Die Ansicht bleibt, das Lineal meldet sich für die Wischgeste unter der neuen Seite an
        .onChange(of: pomodoro) { _, neu in
            // Läuft gerade ein Ziehen (Taste P mitten im Wischen): erst sauber beenden, sonst fände die Geste ihren
            // Eintrag nicht mehr und das Lineal bliebe „gegriffen“
            if start != nil { beenden(schwung: 0) }
            if let a = angemeldet, let r = LinealWisch.rahmen[a] { linealAnmelden(r, seite: neu) }
        }
        // Abgebrochenes Ziehen sauber beenden, sonst bliebe die Notch festgehalten
        .onChange(of: gedrueckt) { _, an in if !an, start != nil { beenden(schwung: 0) } }
        .onDisappear {
            if start != nil { beenden(schwung: 0) }
            if let a = angemeldet { LinealWisch.abmelden(a, kennung) }
            angemeldet = nil
        }
    }

    /// Wischen mit zwei Fingern auf dem Trackpad (NotchController) verstellt das Lineal wie Ziehen
    /// (Richard 10.12.2026)
    private func linealAnmelden(_ rahmen: CGRect, seite p: Bool) {
        if let a = angemeldet, a != p { LinealWisch.abmelden(a, kennung) }
        angemeldet = p
        LinealWisch.besitzer[p] = kennung
        LinealWisch.rahmen[p] = rahmen
        LinealWisch.bewegen[p] = { dx in bewegen(dx, breite: LinealWisch.rahmen[p]?.width ?? 300) }
        LinealWisch.ende[p] = { if start != nil { beenden(schwung: 0) } }
    }

    /// Punkte je Sekunde: normal etwa 32 Minuten über die Breite, gezoomt etwa 10
    static func pxProSek(_ breite: CGFloat, _ zoom: Double) -> Double {
        let normal = Double(breite) / 32, nah = Double(breite) / 10
        return (normal + (nah - normal) * zoom) / 60
    }

    private func ziehGeste(breite: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($gedrueckt) { _, s, _ in s = true }
            .onChanged { g in
                if start == nil { Probe.log("Lineal per Maus: Ziehen beginnt") }
                bewegen(g.translation.width, breite: breite)
            }
            .onEnded { g in
                // Etwas Schwung wie auf dem iPhone, dann auf den nächsten Schritt einrasten
                let px = Self.pxProSek(breite, zoom > 0.5 ? 1 : 0)
                beenden(schwung: Double(g.predictedEndTranslation.width - g.translation.width) * 0.35 / px)
            }
    }

    /// Lineal um `dx` Punkte seit Beginn des Ziehens (oder Wischens) verschieben; > 0 = nach rechts
    private func bewegen(_ dx: CGFloat, breite: CGFloat) {
        if start == nil {
            start = wert; anker = dx; zuletzt = dx
            versatz = ((wert / 15).rounded() * 15).truncatingRemainder(dividingBy: 60)
            schritt = Int(((wert - versatz) / raster).rounded())
            letzteZeit = Date(); letzterWert = wert; spur = 0
            withAnimation(.easeOut(duration: 0.15)) { ziehen = true }
            model.festhalten = true
            druckBeobachten(true)
            haltenPlanen()
        }
        // Steht der Finger kurz still, läuft die Leuchtspur aus
        if abs(dx - zuletzt) > 2.5 { zuletzt = dx; haltenPlanen() }
        // Grobes Ziehen rastet wieder auf volle Minuten ein: eingestellte Sekunden (z. B. 5:15)
        // verschwinden, sobald man weiter vor oder zurück zieht (Richard 09.12.2026). Nur Antippen
        // behält sie; fein (Force Touch) gibt es wieder 15-Sekunden-Schritte.
        if versatz != 0, zoom < 0.5, abs(dx - anker) > 3 {
            versatz = 0
            schritt = Int((wert / raster).rounded())
        }
        let px = Self.pxProSek(breite, zoom > 0.5 ? 1 : 0)
        wert = min(Self.hoechstens, max(0, (start ?? wert) - Double(dx - anker) / px))
        let s = Int(((wert - versatz) / raster).rounded())
        if s != schritt { schritt = s; Haptics.tick() }
        // Tempo in Strichen je Sekunde → Länge der Leuchtspur (wie beim iPhone: schnell = mehrere Striche)
        let jetzt = Date(), dt = jetzt.timeIntervalSince(letzteZeit)
        if dt > 0.012 {
            let tempo = (wert - letzterWert) / raster / dt
            let neu = max(-2.6, min(2.6, tempo / 9))
            spur = spur * 0.55 + neu * 0.45
            letzteZeit = jetzt; letzterWert = wert
        }
    }

    /// Ziehen vorbei: einrasten, herauszoomen, Notch wieder freigeben
    private func beenden(schwung: Double) {
        halten?.cancel(); halten = nil
        druckBeobachten(false)
        model.festhalten = false
        let ziel = einrasten(wert - schwung, raster)
        versatz = ziel.truncatingRemainder(dividingBy: 60)
        start = nil
        timer.entwurf = ziel
        Probe.log("Lineal: \(Int(ziel)) s")
        withAnimation(.spring(duration: 0.5, bounce: 0)) { wert = ziel }
        withAnimation(.spring(duration: 0.4, bounce: 0.1)) { zoom = 0; ziehen = false; spur = 0 }
    }

    /// Steht der Finger kurz still, läuft nur die Leuchtspur aus. Hineinzoomen geht allein per Force Touch.
    private func haltenPlanen() {
        // Höchstens ein wartender Block: Der Vorgänger wird wirklich abgebrochen (vorher stapelten sie sich beim Ziehen)
        halten?.cancel()
        let still = spur
        let w = DispatchWorkItem {
            if start != nil, spur == still { withAnimation(.easeOut(duration: 0.25)) { spur = 0 } }
        }
        halten = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: w)
    }

    private func hineinzoomen() {
        guard start != nil, zoom < 0.5 else { return }
        // Ab hier misst das Ziehen im feinen Maßstab, vom jetzigen Wert aus
        start = wert; anker = zuletzt
        schritt = Int(((wert - versatz) / 15).rounded())
        Haptics.tap()
        withAnimation(.spring(duration: 0.38, bounce: 0.12)) { zoom = 1 }
    }

    /// Force Touch: erst der zweite Druckpunkt (stage 2) zoomt hinein
    private func druckBeobachten(_ an: Bool) {
        if let druck { NSEvent.removeMonitor(druck); self.druck = nil }
        guard an else { return }
        druck = NSEvent.addLocalMonitorForEvents(matching: .pressure) { e in
            if e.stage >= 2 { hineinzoomen() }
            return e
        }
    }
}

/// Das Lineal selbst. Animierbar über Wert und Zoom, damit Einrasten und Zoomen weich laufen.
struct LinealBild: View, Animatable {
    var wert: Double
    var zoom: Double
    /// Leuchten am Zeiger (0 aus, 1 beim Ziehen)
    var glanz: Double
    /// Leuchtspur in Strichen, Vorzeichen = Richtung, in die gezogen wird
    var spur: Double
    /// Der angezeigte, eingerastete Wert (nur beim Ziehen, damit Lineal und Zahl übereinstimmen)
    var ziel: Double? = nil

    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<Double, Double>> {
        get { AnimatablePair(AnimatablePair(wert, zoom), AnimatablePair(glanz, spur)) }
        set { wert = newValue.first.first; zoom = newValue.first.second; glanz = newValue.second.first; spur = newValue.second.second }
    }

    /// Wie stark ein Strich leuchtet (0…1): voll unter dem Zeiger, dahinter die Spur, die ausläuft
    private func leuchten(_ s: Double, _ gerastert: Double, _ schritt: Double) -> Double {
        guard glanz > 0.01 else { return 0 }
        let o = (gerastert - s) / schritt * (spur >= 0 ? 1 : -1)   // > 0: Striche, über die der Zeiger schon lief
        if abs(o) < 0.5 { return glanz }
        let lang = abs(spur)
        guard o > 0, o <= lang + 0.5 else { return 0 }
        return glanz * max(0, 1 - o / (lang + 1)) * 0.9
    }

    var body: some View {
        Canvas { ctx, size in
            let mitte = size.width / 2
            let px = TimerStellenView.pxProSek(size.width, zoom)
            // Breite 0 (beim Auf- und Zuklappen) gäbe 0/0: Int(NaN) bräche die App ab
            guard px > 0, wert.isFinite else { return }
            let halb = Double(mitte) / px + 60
            let von = max(0, Int(((wert - halb) / 15).rounded(.down)))
            let bis = Int(((wert + halb) / 15).rounded(.up))
            let oben: CGFloat = 19, hoehe: CGFloat = 24
            let schritt: Double = zoom > 0.5 ? 15 : 60
            // Eingerasteter Wert kommt von außen (behält die Sekunden), sonst auf 15 s genau
            let gerastert = ziel ?? (wert / 15).rounded() * 15
            // Leichter warmer Schein hinter dem Zeiger (beim iPhone nur schwach, Richard 07.12.2026)
            if glanz > 0.01 {
                let r = 13 + 5 * min(1, abs(spur) / 2)
                let mitteY = oben + hoehe / 2
                ctx.fill(Path(ellipseIn: CGRect(x: mitte - r * 1.6, y: mitteY - r, width: r * 3.2, height: r * 2)),
                         with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.78, blue: 0.35).opacity(0.14 * glanz), .clear]),
                                               center: CGPoint(x: mitte, y: mitteY), startRadius: 0, endRadius: r * 1.6))
            }
            if von <= bis {
                for k in von...bis {
                    let s = Double(k * 15)
                    let minute = k % 4 == 0
                    let sichtbar = minute ? 1 : zoom
                    guard sichtbar > 0.02 else { continue }
                    let x = mitte + CGFloat((s - wert) * px)
                    let breite: CGFloat = minute ? 2.5 - 0.2 * zoom : 1.2
                    var farbe = s <= gerastert + 0.5 ? timerOrange : timerOrange.opacity(0.32)
                    // Am Zeiger hell gelblich-weiß, die Spur dahinter von Gelb zurück zu Orange
                    let l = (minute || zoom > 0.5) ? leuchten(s, gerastert, schritt) : 0
                    if l > 0.01 { farbe = Color(red: 1, green: 0.58 + 0.39 * l, blue: 0.16 + 0.52 * l) }
                    ctx.opacity = sichtbar
                    ctx.fill(Path(roundedRect: CGRect(x: x - breite / 2, y: oben, width: breite, height: hoehe), cornerRadius: breite / 2),
                             with: .color(farbe))
                    // Beschriftung: jede 5. Minute, gezoomt jede
                    if minute {
                        let m = k / 4
                        let fuenf = m % 5 == 0
                        // Die Zwischenzahlen kommen erst spät dazu, sonst schieben sie sich beim Zoomen ineinander
                        let a = fuenf ? 1 : pow(max(0, (zoom - 0.45) / 0.55), 1.5)
                        if a > 0.02 {
                            ctx.opacity = a
                            let t = Text("\(m)").font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .foregroundColor(s <= gerastert + 0.5 ? timerOrange : timerOrange.opacity(0.45))
                            ctx.draw(t, at: CGPoint(x: x, y: 7))
                        }
                    }
                }
            }
            ctx.opacity = 1
            // Zeiger unter der Mitte
            var p = Path()
            p.move(to: CGPoint(x: mitte, y: oben + hoehe + 4))
            p.addLine(to: CGPoint(x: mitte + 4.5, y: oben + hoehe + 11))
            p.addLine(to: CGPoint(x: mitte - 4.5, y: oben + hoehe + 11))
            p.closeSubpath()
            ctx.fill(p, with: .color(timerOrange))
        }
        // Zu den Rändern hin auslaufen
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.2),
                                     .init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                             startPoint: .leading, endPoint: .trailing))
        .padding(.horizontal, 10)
    }
}

// MARK: - Läuft (geöffnete Notch)

struct TimerLaufView: View {
    @ObservedObject var timer = NischeTimer.shared
    let notch: CGSize
    /// Knöpfe zum Wechseln zu Pomodoro und Stoppuhr (nur auf der gemeinsamen Seite)
    var model: NotchModel? = nil
    @Environment(\.notchActive) private var aktiv

    var body: some View {
        // Stehen die runden Knöpfe für Pomodoro oder Stoppuhr daneben, sind alle vier gleich groß und haben
        // denselben Abstand (Richard 19.12.2026: 46 neben 36 mit 10 und 8 Abstand sah versetzt aus)
        let mitModus = model.map { $0.timerUndPomodoro || $0.stoppuhrMoeglich } ?? false
        let d: CGFloat = mitModus ? 40 : 46
        // Pomodoro wartet auf „weiter“: der Knopf dafür leuchtet voll
        let wartet = timer.pomodoroWartet
        HStack(alignment: .center, spacing: 0) {
            HStack(spacing: mitModus ? TimerModusKnoepfe.abstand : 10) {
                Knopf(symbol: timer.pausiert ? "play.fill" : "pause.fill", grund: wartet ? timer.farbe : timer.farbe.opacity(0.25),
                      farbe: wartet ? .black : timer.farbe, groesse: d) {
                    timer.pausiert ? timer.fortsetzen() : timer.pause(); Haptics.tap()
                }
                Knopf(symbol: "xmark", grund: Color.white.opacity(0.16), farbe: .white, groesse: d) {
                    timer.abbrechen(); Haptics.tap()
                }
                if let model { TimerModusKnoepfe(model: model, groesse: d) }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: -3) {
                Text(titel)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(timer.farbe)
                    .lineLimit(1)
                    .fixedSize()
                    .contentTransition(.opacity)
                Bildtakt(intervall: 0.25, pausiert: !aktiv || timer.pausiert) { ctx in
                    Text(timer.restText(ctx.date))
                        .font(.system(size: 40, weight: .light).monospacedDigit())
                        .foregroundStyle(timer.farbe.opacity(timer.pausiert && !wartet ? 0.6 : 1))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, notch.height + 30)
        .animation(.easeInOut(duration: 0.3), value: timer.pomodoro)
    }

    /// „Timer“, beim Pomodoro „Sitzung 2 von 4“ bzw. „Pause · 2 von 4“
    private var titel: String {
        guard let p = timer.pomodoro else { return L("Timer") }
        return p.pause ? L("Pause · %@ von %@", p.sitzung, p.von) : L("Sitzung %@ von %@", p.sitzung, p.von)
    }

    private struct Knopf: View {
        let symbol: String
        let grund: Color
        let farbe: Color
        var groesse: CGFloat = 46
        let aktion: () -> Void
        @State private var hover = false
        var body: some View {
            Button(action: aktion) {
                Image(systemName: symbol)
                    .font(.system(size: groesse * 0.37, weight: .bold))
                    .foregroundStyle(farbe)
                    .frame(width: groesse, height: groesse)
                    .background(Circle().fill(grund).brightness(hover ? 0.08 : 0))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .onHover { hover = $0 }
        }
    }
}

/// Die gemeinsame Seite von Timer, Pomodoro und Stoppuhr in der geöffneten Notch. Timer und Pomodoro sind hier
/// dieselbe Ansicht mit anderem Schalter: So bleibt beim Wechsel alles stehen (Richards Aufnahme 20.12.2026: Vorher
/// waren es zwei Zweige, die ganze Seite verschwamm und blendete neu ein).
struct UhrSeite: View {
    @ObservedObject var model: NotchModel
    let pomodoro: Bool

    var body: some View {
        ZStack(alignment: .top) {
            if !pomodoro && model.stoppuhrModus && model.stoppuhrMoeglich {
                StoppuhrSeite(model: model, notch: model.notchSize)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else {
                TimerSeite(model: model, notch: model.notchSize, pomodoro: pomodoro)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
    }
}

/// Geöffnete Notch, Seite „Timer“: stellen oder laufenden Timer zeigen
struct TimerSeite: View {
    @ObservedObject var timer = NischeTimer.shared
    let model: NotchModel
    let notch: CGSize
    /// Seite „Pomodoro“ statt „Timer“: Jede Seite zeigt nur ihren eigenen laufenden Timer, sonst das Lineal
    var pomodoro = false

    private var laeuft: Bool { timer.aktiv && (timer.pomodoro != nil) == pomodoro }

    var body: some View {
        // Die Überblendung „Stellen ↔ läuft“ gehört an die beiden Ansichten im ZStack, nicht an die Seite selbst:
        // Sonst ersetzt sie beim Wischen das seitliche Schieben (ExpandedView), und der Timer blendet nur aus,
        // statt wie Musik und Kalender hinauszugleiten (Richards Aufnahme, 09.12.2026).
        ZStack(alignment: .top) {
            if laeuft {
                TimerLaufView(notch: notch, model: model)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else {
                // Ohne eigene Kennung je Modus: Beim Wechsel Timer ↔ Pomodoro bleibt dieselbe Ansicht stehen
                TimerStellenView(model: model, notch: notch, pomodoro: pomodoro)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .animation(.spring(duration: 0.35, bounce: 0.1), value: laeuft)
        .animation(.spring(duration: 0.35, bounce: 0.1), value: pomodoro)
    }
}

// MARK: - Kompakt

/// Läuft ein Timer: links das Symbol, rechts die Restzeit in Orange. Arbeitet zugleich eine KI, stehen rechts ihre
/// Punkte statt der Restzeit; wie weit der Timer ist, zeigt dann allein die Uhr links (Richard 14.12.2026, wie
/// Musik und KI zugleich).
struct TimerCompactView: View {
    @ObservedObject var timer = NischeTimer.shared
    let notch: CGSize
    let wing: CGFloat
    /// KI-Punkte rechts statt der Restzeit (nil = nur der Timer)
    var punkte: PunkteLauf?
    /// Für die eingestellte KI-Anzeige (sonst nur die Punkte)
    var agents: AgentMonitor? = nil
    /// Läuft Musik: rechts ihr Cover statt der Restzeit (Richard 14.12.2026)
    var media: NowPlayingService?
    @Environment(\.notchActive) private var aktiv

    var body: some View {
        if !timer.aktiv, Stoppuhr.shared.laeuft { stoppuhr } else { timerAnzeige }
    }

    /// Nur die Stoppuhr läuft: links ihr Symbol, rechts die Zeit (bzw. KI-Punkte oder Cover)
    private var stoppuhr: some View {
        HStack(spacing: 0) {
            Image(systemName: "stopwatch")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(timerOrange)
                .padding(.leading, 9)
                .frame(width: wing, alignment: .leading)
            Spacer(minLength: 0)
            Group {
                if let punkte {
                    KIPartner(lauf: punkte, agents: agents)
                } else if let media {
                    CoverKlein(media: media)
                } else {
                    StoppuhrKlein()
                }
            }
            .padding(.trailing, 9.3)
            .frame(width: wing, alignment: .trailing)
        }
        .frame(height: notch.height)
    }

    private var timerAnzeige: some View {
        HStack(spacing: 0) {
            // Ring: läuft rückwärts bis 12 Uhr leer, der Zeiger zeigt aufs Ende
            // So oft neu zeichnen, dass der Ring höchstens ein halbes Grad springt (kurze Timer weich, lange sparsam)
            Bildtakt(intervall: min(1, max(1.0 / 30, timer.dauer / 720)), pausiert: !aktiv || timer.pausiert) { ctx in
                TimerRing(anteil: timer.anteil(ctx.date), farbe: timer.farbe)
                    .frame(width: 15, height: 15)
            }
            .padding(.leading, 9)
            .frame(width: wing, alignment: .leading)
            Spacer(minLength: 0)
            Group {
                if let punkte {
                    KIPartner(lauf: punkte, agents: agents)
                        .transition(.unscharfBlenden)
                } else if let media {
                    CoverKlein(media: media)
                        .transition(.unscharfBlenden)
                } else {
                    Bildtakt(intervall: 0.25, pausiert: !aktiv || timer.pausiert) { ctx in
                        Text(timer.restText(ctx.date, klein: true))
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundStyle(timer.farbe)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .transition(.unscharfBlenden)
                }
            }
            .padding(.trailing, 9.3)
            .frame(width: wing, alignment: .trailing)
        }
        .frame(height: notch.height)
    }
}

/// Wechsel rechts neben der Timer-Uhr (Restzeit, Cover, KI-Punkte): unscharf aus- und einblenden, kleiner werdend
private struct Unscharf: ViewModifier {
    let an: Bool
    func body(content: Content) -> some View {
        content.blur(radius: an ? 5 : 0).opacity(an ? 0 : 1).scaleEffect(an ? 0.7 : 1)
    }
}
extension AnyTransition {
    static var unscharfBlenden: AnyTransition { .modifier(active: Unscharf(an: true), identity: Unscharf(an: false)) }
}

/// Cover der laufenden Musik, so groß wie in der kleinen Musik-Anzeige
struct CoverKlein: View {
    @ObservedObject var media: NowPlayingService
    var body: some View { Artwork(image: media.artwork, width: 20, maxHeight: 20, radius: 3) }
}

/// Kleiner Timer-Ring: dunkle Spur, darauf der Rest in Orange ab 12 Uhr im Uhrzeigersinn,
/// in der Mitte ein kurzer Zeiger auf das Ende des Rests
struct TimerRing: View {
    var anteil: Double
    var farbe: Color = timerOrange
    var strich: CGFloat = 2.2

    var body: some View {
        Canvas { ctx, size in
            let r = min(size.width, size.height) / 2 - strich / 2
            let m = CGPoint(x: size.width / 2, y: size.height / 2)
            var spur = Path(); spur.addArc(center: m, radius: r, startAngle: .zero, endAngle: .degrees(360), clockwise: false)
            ctx.stroke(spur, with: .color(farbe.opacity(0.32)), lineWidth: strich)
            let ende = Angle.degrees(-90 + 360 * anteil)
            if anteil > 0.001 {
                var rest = Path()
                rest.addArc(center: m, radius: r, startAngle: .degrees(-90), endAngle: ende, clockwise: false)
                ctx.stroke(rest, with: .color(farbe), style: StrokeStyle(lineWidth: strich, lineCap: .round))
            }
            // Zeiger: beginnt knapp neben der Mitte und reicht bis gut zur Hälfte des Rings
            let c = CGFloat(cos(ende.radians)), s = CGFloat(sin(ende.radians))
            var zeiger = Path()
            zeiger.move(to: CGPoint(x: m.x + c * r * 0.12, y: m.y + s * r * 0.12))
            zeiger.addLine(to: CGPoint(x: m.x + c * r * 0.58, y: m.y + s * r * 0.58))
            ctx.stroke(zeiger, with: .color(farbe), style: StrokeStyle(lineWidth: strich, lineCap: .round))
        }
    }
}

/// Timer abgelaufen: links groß „Timer“, rechts Neustart und X
struct TimerAlarmView: View {
    @ObservedObject var timer = NischeTimer.shared
    let notch: CGSize
    let wing: CGFloat

    /// Wartet ein Pomodoro auf „weiter“, steht links, was als Nächstes kommt, und rechts statt Neustart ▶
    private var titel: String {
        guard timer.pomodoroWartet, let p = timer.pomodoro else { return L("Timer") }
        return p.pause ? L("Pause") : L("Sitzung %@", p.sitzung)
    }

    var body: some View {
        HStack(spacing: 0) {
            Text(titel)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(timerOrange)
                .lineLimit(1)
                .fixedSize()
                .padding(.leading, 11)
                .frame(width: wing, alignment: .leading)
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                knopf(timer.pomodoroWartet ? "play.fill" : "arrow.clockwise", farbe: timerOrange, grund: timerOrange.opacity(0.3)) { NischeTimer.shared.neuStarten() }
                knopf("xmark", farbe: .white, grund: Color.white.opacity(0.2)) { NischeTimer.shared.klingelnBeenden() }
            }
            .padding(.trailing, 7)
            .frame(width: wing, alignment: .trailing)
        }
        .frame(height: notch.height)
    }

    private func knopf(_ symbol: String, farbe: Color, grund: Color, _ tun: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            tun()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(farbe)
                .frame(width: 25, height: 25)
                .background(Circle().fill(grund))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

/// Verbindung zwischen dem Timer-Lineal und den Wischgesten im NotchController: Solange die Stellen-Ansicht da ist,
/// meldet sie hier ihren Bereich (Fensterkoordinaten, oben links = 0) und wie sie verschoben wird.
@MainActor
/// Je Seite ein Eintrag (Schlüssel: Pomodoro ja/nein). Vorher gab es nur einen: Beim Wischen vom Timer zum
/// Pomodoro meldete sich dessen Lineal an, gleich danach meldete die verschwindende Timer-Seite ab, und auf der
/// Pomodoro-Seite ließ sich das Lineal nicht mehr wischen (Richard 17.12.2026).
enum LinealWisch {
    static var rahmen: [Bool: CGRect] = [:]
    /// Weg der Finger seit Beginn der Geste (> 0 = nach rechts)
    static var bewegen: [Bool: (CGFloat) -> Void] = [:]
    static var ende: [Bool: () -> Void] = [:]
    /// Welche Ansicht sich angemeldet hat: Eine verschwindende meldet nur ihren eigenen Eintrag ab
    static var besitzer: [Bool: UUID] = [:]

    static func abmelden(_ pomodoro: Bool, _ wer: UUID) {
        guard besitzer[pomodoro] == wer else { return }
        rahmen[pomodoro] = nil; bewegen[pomodoro] = nil; ende[pomodoro] = nil; besitzer[pomodoro] = nil
    }
}

/// Pomodoro (Richard 11.12.2026): Pause und Sitzungen in den Ohren neben der Kamera, je mit Minus und Plus
enum PomodoroWahl {
    /// Wählbare Pausen in Minuten
    static let pausen: [Double] = [1, 2, 3, 4, 5, 10, 15, 20, 25, 30]

    /// Nächster Wert in `pausen` in Richtung `r` (auch wenn der jetzige nicht in der Liste steht)
    static func naechste(_ m: Double, _ r: Int) -> Double {
        r > 0 ? (pausen.first { $0 > m + 0.01 } ?? pausen.last!) : (pausen.last { $0 < m - 0.01 } ?? pausen.first!)
    }

    struct Pause: View {
        @AppStorage(Pref.pomodoroPause) private var pause = 300.0
        var body: some View {
            Stufe(titel: L("PAUSE"), wert: L("%@ Min", Int(pause / 60)), farbe: timerOrange,
                  weniger: pause > 60 ? { pause = PomodoroWahl.naechste(pause / 60, -1) * 60 } : nil,
                  mehr: pause < 30 * 60 ? { pause = PomodoroWahl.naechste(pause / 60, 1) * 60 } : nil)
        }
    }

    struct Sitzungen: View {
        @AppStorage(Pref.pomodoroSitzungen) private var sitzungen = 4
        var body: some View {
            Stufe(titel: L("SITZUNGEN"), wert: "\(sitzungen)", farbe: timerOrange,
                  weniger: sitzungen > 1 ? { sitzungen -= 1 } : nil,
                  mehr: sitzungen < 12 ? { sitzungen += 1 } : nil)
        }
    }

    /// Kleine Überschrift, darunter Minus, Wert, Plus
    private struct Stufe: View {
        let titel: String
        let wert: String
        let farbe: Color
        let weniger: (() -> Void)?
        let mehr: (() -> Void)?
        @State private var hover = false

        var body: some View {
            VStack(spacing: 0) {
                Text(titel)
                    .font(.system(size: 8, weight: .bold))
                    .tracking(0.4)
                    .foregroundStyle(Palette.secondary)
                HStack(spacing: 1) {
                    knopf("minus", weniger)
                    Text(wert)
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(farbe)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .fixedSize()
                        .frame(minWidth: 34)
                    knopf("plus", mehr)
                }
            }
            .onHover { hover = $0 }
        }

        private func knopf(_ symbol: String, _ tun: (() -> Void)?) -> some View {
            Button {
                Haptics.tick()
                withAnimation(.snappy(duration: 0.2)) { tun?() }
            } label: {
                Image(systemName: symbol)
                    .font(.system(size: 8.5, weight: .heavy))
                    .foregroundStyle(.white.opacity(tun == nil ? 0.15 : hover ? 0.85 : 0.4))
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(tun == nil)
            .animation(.easeOut(duration: 0.15), value: hover)
        }
    }
}
