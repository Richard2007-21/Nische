import AppKit
import SwiftUI

// Maße und Abstände (gemessen).

enum Palette {
    static let secondary = Color(white: 0.56)
    static let tertiary = Color(white: 0.36)
    static let fill = Color(white: 0.54)
    static let hover = Color(white: 0.11)
}

struct NotchRootView: View {
    static let noShadow = ProcessInfo.processInfo.environment["NISCHE_NOSHADOW"] != nil
    static let noBlur = ProcessInfo.processInfo.environment["NISCHE_NOBLUR"] != nil
    /// Von der Bildprüfung gesetzt: dort gibt es kein Fenster, hinter dem etwas weichgezeichnet werden könnte
    static var offline = false
    @ObservedObject var model: NotchModel
    /// Nur zum Weiterreichen: Die Kinder beobachten den Dienst selbst, und das Modell meldet jede Medienänderung
    /// ohnehin weiter. Hier beobachtet, würde die Wurzel bei jeder Änderung zweimal neu aufgebaut.
    let media: NowPlayingService

    var body: some View {
        // Ohren und Ecken sind eigene animierte Werte (Rounding), getrennt von Breite und Höhe der Form:
        // Beim Öffnen federt die Fläche, die Rundungen laufen mit eigenem Verlauf hinterher.
        Rounding(ear: model.ear, corner: model.corner, open: model.openness) { ear, corner, open in
            shaped(ear: ear, corner: corner, open: open)
        }
        .opacity(model.unsichtbar ? 0 : 1)
        .environment(\.colorScheme, .dark)
        .transaction { Motion.tempo(&$0) }
    }

    private func shaped(ear: CGFloat, corner: CGFloat, open: CGFloat) -> some View {
        let size = model.shapeSize
        // Form als Maske, deren Größe in jedem Bild neu berechnet wird. Der Inhalt darunter wird
        // im selben Takt mitskaliert (FollowShape), so wächst und schrumpft er mit der Form.
        let sil = NotchSilhouette(width: model.bodySize.width, height: size.height, ear: ear, corner: corner, open: open, idle: model.openIdle, peek: model.peekCurve, rest: model.restHeight, shift: model.shift)
        let win = NotchController.windowSize
        return ZStack(alignment: .top) {
            Color.black
            content
                .frame(width: size.width, height: size.height, alignment: .top)
                .offset(x: model.shift)
                .frame(maxWidth: .infinity, alignment: .top)
        }
        .frame(width: win.width, height: win.height, alignment: .top)
        .compositingGroup()
        .clipShape(sil)
        .overlay {
            // Heller Rand („Kontrastrand“): automatisch nur vor dunklem Hintergrund, aus oder immer an
            let mode = Pref.string(Pref.outlineMode)
            if mode != "off", !Self.offline {
                Outline(width: model.bodySize.width, height: size.height, rest: model.restHeight, ear: ear, corner: corner,
                        openness: open, idle: model.openIdle, peek: model.peekCurve, shift: model.shift, auto: mode != "on")
                    .allowsHitTesting(false)
            }
        }
        .background {
            if Self.offline {
                // Bildprüfung ohne Fenster: einfacher Schatten statt des Hofs
                sil.fill(Color.black).shadow(color: .black.opacity(model.expanded && !Self.noShadow ? 0.32 : 0), radius: 22, y: 10)
            } else {
                Halo(width: model.bodySize.width, height: size.height, rest: model.restHeight, ear: ear, corner: corner,
                     openness: open, idle: model.openIdle, peek: model.peekCurve,
                     open: model.expanded && !Self.noShadow, shadowOnly: model.shown.isPeek && !Self.noShadow)
            }
        }
        .contentShape(sil)
        .onTapGesture { if !model.expanded { model.oeffnen(mit: NSEvent.modifierFlags) } }
        .contextMenu { NotchMenu(model: model) }
    }

    /// Alle Anzeigen liegen übereinander und bleiben bestehen; sichtbar ist nur die aktuelle.
    /// Beim Wechsel blendet die alte mit Unschärfe aus und die neue ein, beide folgen dabei der Form.
    /// (Mit SwiftUI-Übergängen ginge das nicht: entfernte Ansichten bekommen die laufende Breite nicht mehr.)
    private var content: some View {
        let width = model.contentWidth
        let notch = model.notchSize
        return ZStack(alignment: .top) {
            ExpandedView(model: model, media: media, agents: model.agents)
                .frame(width: 345, height: notch.height + 143, alignment: .top)
                .modifier(BlurFade(active: !model.expanded, fade: model.expanded ? Motion.fadeInOpen : Motion.fadeOutOpen))
                .modifier(FollowShape(width: width, full: 345, anchor: .top))
                .allowsHitTesting(model.expanded)
                .environment(\.notchActive, model.expanded && !verborgen)
            layer(.hud) {
                if let hud = model.hudContent {
                    HUDCompactView(state: hud, notch: notch, stretch: model.stretch)
                }
            }
            layer(.notice) {
                if let n = model.noticeContent { NoticeView(notice: n, notch: notch) }
            }
            layer(.peek) {
                if let alert = model.alertContent {
                    AgentPeekView(alert: alert, notch: notch, agents: model.agents)
                }
            }
            layer(model.compactKind) {
                CompactView(model: model, media: media, notch: notch)
            }
            layer(.dictation) {
                DiktatCompactView(notch: notch, wing: model.mediaWing)
            }
            layer(.plugin) {
                PluginCompactView(notch: notch, wing: model.pluginWing, punkte: model.kleinPartner == .ki ? model.agents.punkte : nil, agents: model.agents,
                                  media: model.kleinPartner == .musik ? model.media : nil)
            }
            layer(.timer) {
                TimerCompactView(notch: notch, wing: model.timerWing, punkte: model.kleinPartner == .ki ? model.agents.punkte : nil, agents: model.agents,
                                 media: model.kleinPartner == .musik ? model.media : nil)
            }
            layer(.timerAlarm) {
                TimerAlarmView(notch: notch, wing: NotchModel.timerAlarmWing)
            }
            layer(.download) {
                DownloadCompactView(notch: notch, wing: model.downloadWing, punkte: model.kleinPartner == .ki ? model.agents.punkte : nil, agents: model.agents,
                                    media: model.kleinPartner == .musik ? model.media : nil)
            }
            layer(.termin) {
                TerminCompactView(calendar: model.calendar, notch: notch, wing: model.terminWing,
                                  punkte: model.kleinPartner == .ki ? model.agents.punkte : nil, agents: model.agents,
                                  media: model.kleinPartner == .musik ? model.media : nil)
            }
            layer(.ablage) {
                AblageCompactView(notch: notch, wing: model.ablageWing)
            }
            // Zeile eines Plugins unter seiner Anzeige, in der Form des Titelwechsels
            PluginPeekView(width: model.restSize(.pluginPeek).width)
                .frame(width: model.restSize(.pluginPeek).width, height: model.restSize(.pluginPeek).height, alignment: .top)
                .modifier(BlurFade(active: model.shown != .pluginPeek, fade: model.shown == .pluginPeek ? Motion.fadeIn : Motion.fadeOut))
                .modifier(FollowShape(width: width, full: model.restSize(.pluginPeek).width, anchor: .top))
                .allowsHitTesting(false)
            // Einstellungen → KI-Status: unter der Vorschau steht, dass es eine Demo ist
            DemoPeekView(width: model.restSize(.aiDemo).width)
                .frame(width: model.restSize(.aiDemo).width, height: model.restSize(.aiDemo).height, alignment: .top)
                .modifier(BlurFade(active: model.shown != .aiDemo, fade: model.shown == .aiDemo ? Motion.fadeIn : Motion.fadeOut))
                .modifier(FollowShape(width: width, full: model.restSize(.aiDemo).width, anchor: .top))
                .allowsHitTesting(false)
            // Titelwechsel: Zeile mit dem neuen Titel unter der Musik-Anzeige, die dabei stehen bleibt
            TrackPeekView(media: media, width: model.restSize(.track).width, shown: model.shown == .track)
                .frame(width: model.restSize(.track).width, height: model.restSize(.track).height, alignment: .top)
                .modifier(BlurFade(active: model.shown != .track, fade: model.shown == .track ? Motion.fadeIn : Motion.fadeOut))
                .modifier(FollowShape(width: width, full: model.restSize(.track).width, anchor: .top))
                .allowsHitTesting(false)
        }
    }

    /// Ausgeblendet (Vollbild, Mission Control): Bewegungen ruhen, statt unsichtbar weiterzulaufen.
    /// Das Diktat bleibt auch im Vollbild sichtbar und bewegt sich darum weiter.
    private var verborgen: Bool { model.unsichtbar }

    private func layer<V: View>(_ activity: Activity, @ViewBuilder _ view: () -> V) -> some View {
        let track = model.shown.isPeek
        let on = model.shown == activity || (activity == .media && model.shown == .track)
            || (activity == .plugin && model.shown == .pluginPeek)
            || (activity == .ai && model.shown == .aiDemo)
        let full = model.restSize(activity).width
        // Klappt die Notch auf, verschwimmt die kleine Anzeige sofort und wächst kurz mit der Form mit;
        // nach dem Zuklappen kommt sie erst gegen Ende der Bewegung.
        let einblenden = activity == .hud ? Motion.fadeInHUD
            : (Date().timeIntervalSince(model.zugeklapptUm) < 0.15 ? Motion.fadeInAfterClose : Motion.fadeIn)
        let ausblenden = model.expanded ? Motion.fadeOutForOpen : Motion.fadeOut
        return view()
            .frame(width: full, height: model.notchSize.height)
            .modifier(BlurFade(active: !on, fade: on ? einblenden : ausblenden))
            .modifier(FollowShape(width: model.contentWidth, full: full, anchor: .center))
            // Schwillt die Form unter dem Zeiger an, bleibt der Inhalt in ihrer Mitte
            .offset(y: track ? 0 : (model.bodySize.height - model.notchSize.height) / 2)
            .allowsHitTesting(on)
            .environment(\.notchActive, on && !verborgen)
    }
}

private struct NotchActiveKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    /// Geöffnete Ansicht sichtbar? Sonst ruhen Lauftext, Wellenform und Zeitleiste.
    var notchActive: Bool {
        get { self[NotchActiveKey.self] }
        set { self[NotchActiveKey.self] = newValue }
    }
}

/// Reicht Ohr, Ecke und Öffnungsgrad Bild für Bild an den Inhalt weiter. So haben die Rundungen ihre eigene
/// Animation. Stünden sie mit Breite und Höhe in einem animierten Wert, würde eine zweite Animation
/// (Rundungen laufen nach) die Feder der Fläche verdrängen, und das Überschwingen ginge verloren.
struct Rounding<Content: View>: View, Animatable {
    var ear: CGFloat
    var corner: CGFloat
    var open: CGFloat
    @ViewBuilder let content: (CGFloat, CGFloat, CGFloat) -> Content

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { AnimatablePair(AnimatablePair(ear, corner), open) }
        set { ear = newValue.first.first; corner = newValue.first.second; open = newValue.second }
    }

    var body: some View { content(ear, corner, open) }
}

/// Notch-Form mittig oben im Fenster; Breite (des Körpers, ohne Ohren) und Höhe werden animiert.
/// Ohr, Ecke und Öffnungsgrad kommen fertig animiert von außen (Rounding).
struct NotchSilhouette: Shape {
    var width: CGFloat
    var height: CGFloat
    var ear: CGFloat
    var corner: CGFloat
    /// Kurven der geöffneten Form (0…1), siehe NotchShape
    var open: CGFloat = 0
    var idle = false
    var peek = false
    /// Höhe, auf der die Form zur Ruhe kommt. Schwingt sie darüber hinaus, wachsen Ohren und Ecken im selben
    /// Verhältnis mit (gemessen: bei 185 statt 175 pt Höhe sind sie 6 % größer).
    var rest: CGFloat = 0
    /// Versatz der Mitte (Dehnen am Anschlag nach einer Seite)
    var shift: CGFloat = 0

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { AnimatablePair(AnimatablePair(width, height), shift) }
        set { width = newValue.first.first; height = newValue.first.second; shift = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        let k = NotchShape.overshoot(height: height, rest: rest)
        let t = max(0, min(ear * k, height / 2))
        return NotchShape(ear: t, corner: corner * k, open: open, idle: idle, peek: peek)
            .path(in: CGRect(x: r.midX - width / 2 - t + shift, y: r.minY, width: width + 2 * t, height: height))
    }
}

/// Skaliert den Inhalt gleichmäßig auf (aktuelle Breite der Form / Breite, für die er gebaut ist).
/// Die Breite wird mit derselben Feder animiert wie die Form, der Inhalt wächst also Bild für Bild mit
/// (gemessen: beim Öffnen stehen z. B. die Knöpfe erst klein am unteren Rand der halb offenen Form).
struct FollowShape: ViewModifier, Animatable {
    var width: CGFloat
    let full: CGFloat
    let anchor: UnitPoint

    var animatableData: CGFloat {
        get { width }
        set { width = newValue }
    }

    func body(content: Content) -> some View {
        content.scaleEffect(max(0.01, width / max(full, 1)), anchor: anchor)
    }
}

// MARK: - Übergang mit Unschärfe

struct BlurFade: ViewModifier {
    let active: Bool
    /// Unschärfe nie ganz 0: Springt sie von 0 auf einen Wert, legt SwiftUI im selben Moment eine neue Zeichenfläche
    /// an und wartet auf dem Hauptfaden darauf. Beim Öffnen und Schließen kostete das Bilder (gemessen am 10.12.2026
    /// mit `sample`: Wartezeit halbiert). Die Deckkraft bleibt bei 0: Ein Rest hielt alle verborgenen Anzeigen am
    /// Zeichnen und machte es deutlich schlechter.
    static let rest: CGFloat = 0.01
    /// Unschärfe und Deckkraft mit eigener Animation (beim Schließen ist der Inhalt schon unscharf, aber noch
    /// sichtbar; beim Öffnen deckt er, bevor er scharf ist)
    let fade: Fade
    func body(content: Content) -> some View {
        let f = fade.imTempo
        content
            .animation(f.blur) { $0.blur(radius: NotchRootView.noBlur ? 0 : (active ? f.radius : Self.rest)) }
            .animation(f.opacity) { $0.opacity(active ? 0 : 1) }
    }
}

// MARK: - Kompakt: links Cover (oder KI), rechts Wellenform (oder KI-Zustand)

struct CompactView: View {
    /// Beobachtet, damit die Wellenform beim Umstellen sofort die neue Farbe zeigt
    @AppStorage(Pref.waveformColor) private var wellenFarbe = "artwork"
    @ObservedObject var model: NotchModel
    @ObservedObject var media: NowPlayingService
    let notch: CGSize

    var body: some View {
        let kind = model.compactKind
        // Jede Seite bleibt in ihrem sichtbaren Flügel, nichts rutscht unter die Kamera-Aussparung
        let wing = kind == .ai ? model.aiWing : model.musikWing
        // Titelwechsel: Die Zeile wächst mit der Form (× 1,07); das Cover wird dabei 28 pt groß und rückt
        // tiefer, die Wellenform etwas größer. Die Werte unten gleichen das auf seine Maße aus.
        let peek = model.shown == .track
        HStack(spacing: 0) {
            Group {
                if kind == .media {
                    Artwork(image: media.artwork, width: 20, maxHeight: 20, radius: 3)
                        .scaleEffect(peek ? 1.305 : 1, anchor: .leading)
                        .offset(x: peek ? 1.85 : 0, y: peek ? 4.3 : 0)
                } else {
                    // KI-Anzeige: Was links und rechts steht, ist einstellbar
                    KIFluegel(links: true, agents: model.agents)
                }
            }
            // Cover 7 pt vom linken Rand, Wellenform endet 9,3 pt vor dem rechten
            .padding(.leading, 7)
            .frame(width: wing, alignment: .leading)
            Spacer(minLength: 0)
            Group {
                if kind == .ai {
                    KIFluegel(links: false, agents: model.agents)
                } else if model.kiDaneben {
                    // Musik und KI zugleich: rechts die eingestellte KI-Anzeige statt der Wellenform
                    KIPartner(lauf: model.agents.punkte, agents: model.agents)
                } else {
                    Waveform(playing: media.track?.playing ?? false, color: waveColor, height: 10, bar: 1.67, gap: 1.1, verlauf: waveVerlauf(media, art: wellenFarbe))
                        .scaleEffect(peek ? 1.11 : 1, anchor: .trailing)
                        .offset(x: peek ? -0.48 : 0, y: peek ? 2.1 : 0)
                }
            }
            .padding(.trailing, 9.3)
            .frame(width: wing, alignment: .trailing)
        }
        .frame(height: notch.height)
    }

    private var waveColor: Color { waveTint(media, art: wellenFarbe) }
}

/// Zeile der Titelwechsel-Anzeige: Note, Titel, Punkt, Künstler in Grau. Gemessen: 13,4 pt mittelstark,
/// Mitte der Zeile 53 pt unter der Oberkante. Passt sie, steht sie mittig. Sonst beginnt sie 22 pt vom Rand,
/// läuft rechts aus und wandert nach gut 1 s mit 29 pt/s nach links (links erscheint dann auch ein Auslauf).
struct TrackPeekView: View {
    @ObservedObject var media: NowPlayingService
    let width: CGFloat
    /// Ist die Anzeige gerade zu sehen? Ab da zählt die Zeit bis zum Durchlaufen.
    let shown: Bool
    @State private var lineWidth: CGFloat = 0
    @State private var since = Date.distantPast

    private static let inset: CGFloat = 22.25
    private static let trailing: CGFloat = 17
    private static let wait = 1.1
    private static let speed = 29.0

    var body: some View {
        let box = width - Self.inset - Self.trailing
        let overflow = lineWidth > box + 0.5
        Group {
            if overflow {
                Bildtakt(intervall: 1 / 60, pausiert: !shown) { ctx in
                    let t = ctx.date.timeIntervalSince(since)
                    let x = min(max(0, t - Self.wait) * Self.speed, Double(lineWidth - box))
                    line
                        .offset(x: -x)
                        .frame(width: box, alignment: .leading)
                        .clipped()
                        .mask(HStack(spacing: 0) {
                            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                                .frame(width: min(10, x))
                            Color.black
                            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: 7)
                        })
                }
                .padding(.leading, Self.inset)
                .frame(width: width, alignment: .leading)
            } else {
                line.frame(width: width)
            }
        }
        .padding(.top, 45.25)
        .background(line.hidden().background(GeometryReader { g in
            Color.clear.onAppear { lineWidth = g.size.width }
                .onChange(of: g.size.width) { _, w in lineWidth = w }
        }), alignment: .topLeading)
        .onChange(of: shown) { _, on in if on { since = Date() } }
        .onChange(of: media.trackChange) { _, _ in since = Date() }
    }

    private var line: some View {
        HStack(spacing: 3.5) {
            Image(systemName: "music.note")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(white: 0.4))
            HStack(spacing: 7) {
                Text(media.track?.title ?? "")
                if let artist = media.track?.artist, !artist.isEmpty {
                    Circle().fill(Color(white: 0.3)).frame(width: 2.5, height: 2.5)
                    Text(artist)
                }
            }
        }
        .font(.system(size: 13.4, weight: .medium))
        .foregroundStyle(Color(white: 0.68))
        .lineLimit(1)
        .fixedSize()
    }
}

/// Zeile unter der KI-Anzeige, kurz nachdem sie als Vorschau erscheint (Einstellungen → KI-Status): in der Form
/// der Titelwechsel-Zeile, damit klar ist, dass gerade keine echte KI arbeitet
struct DemoPeekView: View {
    let width: CGFloat

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "eye.fill").font(.system(size: 11, weight: .medium)).foregroundStyle(Color(white: 0.4))
            Text(L("Demo")).font(.system(size: 13.4, weight: .medium)).foregroundStyle(Color(white: 0.68))
        }
        .lineLimit(1)
        .frame(width: width)
        .padding(.top, 45.25)
    }
}

// MARK: - HUD: Symbol und Name links, Balken rechts

/// Maße gemessen (03.12.2026, Form seit 12.12.2026 je Seite 1 pt schmaler): Balken 68 × 5 pt, 11 pt vom rechten
/// Rand; Schrift beginnt 33 pt vom linken Rand; das Symbol steht mittig bei 18 pt.
struct HUDCompactView: View {
    let state: HUDState
    let notch: CGSize
    /// Dehnen am Anschlag (pt): > 0 schiebt die rechte Kante heraus (Maximum), < 0 die linke (Minimum)
    let stretch: CGFloat

    var body: some View {
        // Der Inhalt sitzt mittig in der Form, deren Mitte beim Dehnen um die Hälfte mitrückt.
        // Am Maximum bleiben Symbol und Name stehen, der Balken rückt mit der Kante heraus und wird etwas
        // länger (+0,5 pt). Am Minimum rücken Symbol und Name mit der linken Kante hinaus, der Balken bleibt stehen.
        let s = abs(stretch)
        // Einmal je Aufbau bestimmen: Mit dem Symbol des Ausgabegeräts kostet jede Abfrage mehrere CoreAudio-Aufrufe
        let symbol = self.symbol
        let glyph = Self.glyph(symbol)
        HStack(spacing: 0) {
            HStack(spacing: 4) { // Name 1 pt näher am Symbol (12.12.2026 nachgemessen)
                Group {
                    if state.kind == .brightness {
                        // Helligkeit: Kern bleibt, die Strahlen werden mit dem Wert stufenlos länger
                        SonnenSymbol(level: shownLevel)
                            .fill(.white)
                            .frame(width: 14, height: 14)
                            .offset(x: -1.25, y: -0.5)
                            .animation(.spring(response: 0.26, dampingFraction: 1), value: shownLevel)
                    } else if state.kind == .tastatur {
                        // Tastaturlicht: dieselbe Bewegung wie die Sonne, die Strahlen wachsen stufenlos mit dem Wert
                        TastaturLichtSymbol(level: shownLevel)
                            .fill(.white)
                            .frame(width: 14, height: 14)
                            .offset(x: -1.25, y: -2)
                            .animation(.spring(response: 0.26, dampingFraction: 1), value: shownLevel)
                    } else if symbol.hasPrefix("speaker") {
                        LautsprecherSymbol(wellen: symbol.contains("wave.2") ? 2 : symbol.contains("wave.1") ? 1 : 0,
                                           stumm: symbol.hasPrefix("speaker.slash"))
                            .offset(y: -0.5)
                    } else {
                        // Ausgabegerät (Kopfhörer, Lautsprecher-Box …)
                        Image(systemName: symbol)
                            // Zweifarbig wie beim Vorbild: weiß, die Lautsprechergitter grau (Richard 14.12.2026, Grau gemessen 115/255)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(state.muted ? Color(white: 0.62) : .white, Color(white: 0.45))
                            .contentTransition(.symbolEffect(.replace))
                            .font(.system(size: glyph.size, weight: .semibold))
                            .offset(x: glyph.dx, y: glyph.dy)
                            .animation(.easeInOut(duration: 0.25), value: symbol)
                    }
                }
                .frame(width: 22.5)
                if !Pref.bool(Pref.hudHideLabel) {
                    Text(state.kind == .volume ? L("Ton") : state.kind == .tastatur ? L("Tastatur") : L("Display"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            .padding(.leading, 7)
            .offset(x: -s / 2)
            Spacer(minLength: 0)
            HStack(spacing: 7) {
                // Mit Prozentzahl wird der Balken kürzer: Zahl und Balken passen so neben die Kamera (Flügel 92 pt)
                let prozent = Pref.bool(Pref.hudShowPercentage)
                if prozent {
                    Text("\(Int((shownLevel * 100).rounded()))")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Palette.secondary)
                        .frame(width: 24, alignment: .trailing)
                }
                LevelBar(level: shownLevel, style: Pref.string(state.kind == .volume ? Pref.volumeStyle
                                                                 : state.kind == .tastatur ? Pref.tastaturStil : Pref.brightnessStyle))
                    .frame(width: (prozent ? 44 : 68) + (stretch > 0 ? s * 0.1 : 0), height: 5)
            }
            .padding(.trailing, 11)
            .offset(x: s / 2)
        }
        .frame(height: notch.height)
    }

    private var shownLevel: Double { state.muted ? 0 : state.level }

    /// Größe und Feinlage des Symbols. Der Lautsprecher ist 12 pt hoch, das durchgestrichene Symbol
    /// und die Sonne sind dagegen kaum größer; mit einer einzigen Schriftgröße passt das nicht.
    private static func glyph(_ symbol: String) -> (size: CGFloat, dx: CGFloat, dy: CGFloat) {
        if symbol.hasPrefix("speaker.slash") { return (13.5, -1, -0.25) }
        if symbol.hasPrefix("speaker") { return (13.7, 0, -0.5) }
        if symbol.hasPrefix("sun") { return (12.5, -1.25, -0.25) }
        return (12, 0, 0)
    }

    /// Das Symbol wechselt mit dem Wert (in Einzelschritten durchgemessen):
    /// Lautsprecher ohne Welle bis 25 %, eine Welle bis 69 %, darüber zwei; Sonne mit Punkten unter 50 %.
    private var symbol: String {
        switch state.kind {
        case .brightness: return state.level < 0.47 ? "sun.min.fill" : "sun.max.fill"
        // Wie auf den Tasten älterer MacBooks
        case .tastatur: return state.level < 0.47 ? "light.min" : "light.max"
        case .volume:
            if state.muted || state.level <= 0 { return "speaker.slash.fill" }
            if Pref.string(Pref.soundIcon) == "device" {
                let d = AudioOutput.currentSymbol
                if d != "laptopcomputer" { return d }
            }
            if state.level < 0.28 { return "speaker.fill" }
            return state.level < 0.72 ? "speaker.wave.1.fill" : "speaker.wave.2.fill"
        }
    }
}

/// Lautsprecher der Lautstärkeanzeige, aus Teilen zusammengesetzt (12.12.2026 Bild für Bild am Vorbild gemessen).
/// Mit den Systemsymbolen schrumpfte beim Wechsel das ganze Symbol und ploppte neu auf; hier bleibt der Körper
/// stehen und gleitet nur um 1,5 pt je Welle zur Seite (so bleibt das Ganze mittig), die Welle blendet ein oder aus.
/// Stumm: Ein grauer Strich zeichnet sich in ~0,2 s von links oben nach rechts unten über den Lautsprecher.
/// Alle Teile stammen aus „speaker.wave.2.fill“ (20 pt breit): Körper bis 11,4 pt, innere Welle bis 14,9 pt, dann
/// die äußere. Versatz je Wellenzahl so, dass jede Stufe dort steht, wo das passende Systemsymbol mittig stünde.
struct LautsprecherSymbol: View {
    let wellen: Int
    let stumm: Bool

    var body: some View {
        let sichtbar = stumm ? 0 : wellen
        let bild = Image(systemName: "speaker.wave.2.fill")
            .font(.system(size: 13.7, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 20, height: 15)
        ZStack {
            bild.mask(alignment: .leading) { Rectangle().frame(width: 11.4) }
            bild.mask(alignment: .leading) { Rectangle().frame(width: 3.5).padding(.leading, 11.4) }
                .opacity(sichtbar >= 1 ? 1 : 0)
            bild.mask(alignment: .leading) { Rectangle().padding(.leading, 14.9) }
                .opacity(sichtbar >= 2 ? 1 : 0)
            // Strich: erst ein schwarzer, breiterer (die Lücke im Körper), darauf der graue
            StummStrich().trim(from: 0, to: stumm ? 1 : 0)
                .stroke(Color.black, style: StrokeStyle(lineWidth: 3.6, lineCap: .round))
                .opacity(stumm ? 1 : 0)
            StummStrich().trim(from: 0, to: stumm ? 1 : 0)
                .stroke(Color(white: 0.64), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                .opacity(stumm ? 1 : 0)
        }
        .frame(width: 20, height: 15)
        .offset(x: [2.88, 1.5, 0][max(0, min(2, sichtbar))])
        .animation(.easeOut(duration: 0.2), value: sichtbar)
        .animation(.easeInOut(duration: 0.18), value: stumm)
    }
}

/// Linie des Stumm-Strichs im 20 × 15 pt großen Feld von „speaker.wave.2.fill“
private struct StummStrich: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        // Gemessen: reicht 3 pt links vor den Körper und 0,5 pt über ihn, 45° (Enden rund, 0,8 pt eingerückt)
        p.move(to: CGPoint(x: r.minX - 1.0 + 0.8, y: r.minY + 0.5 + 0.8))
        p.addLine(to: CGPoint(x: r.minX + 11.5 - 0.8, y: r.minY + 13.0 - 0.8))
        return p
    }
}

/// Sonne der Helligkeitsanzeige (gemessen am 12.12.2026, 2 px pro pt): Kern mit 3,1 pt Halbmesser, 8 runde
/// Strahlen 1,5 pt dick ab 4,25 pt vom Mittelpunkt. Bei 0 % sind die Strahlen Punkte (bis 5,75 pt), bei 100 %
/// reichen sie bis 7 pt. Dazwischen wachsen sie stufenlos mit dem Wert.
struct SonnenSymbol: Shape {
    var level: Double

    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY)
        let k = min(r.width, r.height) / 14
        let dicke = 1.5 * k
        let innen = 4.25 * k + dicke / 2
        let aussen = innen + 1.25 * k * max(0, min(1, level))
        var strahlen = Path()
        for i in 0..<8 {
            let a = Double(i) * .pi / 4
            let d = CGPoint(x: cos(a), y: sin(a))
            strahlen.move(to: CGPoint(x: c.x + d.x * innen, y: c.y + d.y * innen))
            strahlen.addLine(to: CGPoint(x: c.x + d.x * aussen + d.x * 0.001, y: c.y + d.y * aussen + d.y * 0.001))
        }
        var p = strahlen.strokedPath(StrokeStyle(lineWidth: dicke, lineCap: .round))
        let kern = 3.1 * k
        p.addEllipse(in: CGRect(x: c.x - kern, y: c.y - kern, width: kern * 2, height: kern * 2))
        return p
    }
}

/// Tastaturlicht wie auf den Tasten älterer MacBooks: unten ein Strich, darüber fünf Strahlen im Halbkreis. Die
/// Strahlen wachsen wie bei der Sonne stufenlos mit dem Wert (gleiche Maße und Bewegung).
struct TastaturLichtSymbol: Shape {
    var level: Double

    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    func path(in r: CGRect) -> Path {
        let k = min(r.width, r.height) / 14
        let c = CGPoint(x: r.midX, y: r.midY + 3 * k)
        let dicke = 1.5 * k
        let innen = 4.25 * k + dicke / 2
        let aussen = innen + 1.25 * k * max(0, min(1, level))
        var linien = Path()
        for i in 0...4 {
            let a = Double.pi + Double(i) * .pi / 4
            let d = CGPoint(x: cos(a), y: sin(a))
            linien.move(to: CGPoint(x: c.x + d.x * innen, y: c.y + d.y * innen))
            linien.addLine(to: CGPoint(x: c.x + d.x * aussen + d.x * 0.001, y: c.y + d.y * aussen + d.y * 0.001))
        }
        // Der Strich der Taste
        linien.move(to: CGPoint(x: c.x - 2.6 * k, y: c.y))
        linien.addLine(to: CGPoint(x: c.x + 2.6 * k, y: c.y))
        return linien.strokedPath(StrokeStyle(lineWidth: dicke, lineCap: .round))
    }
}

struct LevelBar: View {
    let level: Double
    var style = "white"

    var body: some View {
        if style == "decibel" {
            DezibelBalken(level: level)
        } else {
            ZStack(alignment: .leading) {
                Capsule().fill(Color(white: 0.243))
                LevelFill(level: level)
                    .fill(fill)
                    .clipShape(Capsule())
                    // „Leuchten“: ein enger heller Schein und ein weiter weicher (klarer als vorher, Richard 11.12.2026)
                    .shadow(color: glow, radius: 2.5)
                    .shadow(color: glow.opacity(0.55), radius: 7)
            }
            .animation(.spring(response: 0.26, dampingFraction: 1), value: level)
        }
    }

    private var fill: AnyShapeStyle {
        switch style {
        case "accent": return AnyShapeStyle(Color.accentColor)
        // „Leuchten“: der Balken wird zum Ende hin heller
        case "stylized": return AnyShapeStyle(LinearGradient(colors: [Color(white: 0.55), .white], startPoint: .leading,
                                                             endPoint: UnitPoint(x: max(0.1, min(1, level)), y: 0.5)))
        default: return AnyShapeStyle(Color.white)
        }
    }

    private var glow: Color { style == "stylized" ? .white.opacity(0.9) : .clear }
}

/// „Dezibel“ beim Ton (wieder da, Richard 14.12.2026, nach seinen Videos vom Vorbild gemessen): Der Balken
/// ist bis 11 von 16 Stufen grün, bei 12 bis 14 orange, ab 15 rot. Die Farbe blendet in 0,3 s über, der Schein
/// und die Spur dahinter haben dieselbe Farbe (Spur etwa 22 %).
struct DezibelBalken: View {
    let level: Double

    /// 0 grün, 1 orange, 2 rot
    static func stufe(_ level: Double) -> Int { level < 0.72 ? 0 : level < 0.9 ? 1 : 2 }

    static let farben = [Color(red: 28 / 255, green: 197 / 255, blue: 117 / 255),
                         Color(red: 230 / 255, green: 118 / 255, blue: 86 / 255),
                         Color(red: 224 / 255, green: 32 / 255, blue: 83 / 255)]

    var body: some View {
        let s = Self.stufe(level)
        let farbe = Self.farben[s]
        ZStack(alignment: .leading) {
            Capsule().fill(farbe.opacity(0.22))
            LevelFill(level: level)
                .fill(farbe)
                .clipShape(Capsule())
                .shadow(color: farbe.opacity(0.65), radius: 2.5)
                .shadow(color: farbe.opacity(0.45), radius: 7)
        }
        .animation(.spring(response: 0.26, dampingFraction: 1), value: level)
        .animation(.easeInOut(duration: 0.3), value: s)
    }
}

/// Füllung des Balkens, läuft mit dem Wert mit. Sie endet rund und ist nie schmaler als hoch (bei der kleinsten
/// Stufe ein Punkt). Geht der Wert auf null (stumm), schiebt sich der Punkt nach links aus dem Balken hinaus,
/// statt zu verblassen.
struct LevelFill: Shape {
    var level: Double

    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    func path(in r: CGRect) -> Path {
        let l = max(0, min(1, level))
        let h = r.height
        let w = max(h, r.width * l)
        let out = h * (1 - min(1, l * 16))
        return Path(roundedRect: CGRect(x: r.minX - out, y: r.minY, width: w, height: h), cornerRadius: h / 2)
    }
}

// MARK: - Geöffnet

struct ExpandedView: View {
    @ObservedObject var model: NotchModel
    @ObservedObject var media: NowPlayingService
    @ObservedObject var agents: AgentMonitor
    @ObservedObject var plugins = PluginHost.shared

    var body: some View {
        // Geöffnet wird, was kompakt zu sehen war (KI-Anzeige → Chats mit Limits, Musik → Player). Mit zwei Fingern
        // zur Seite wischen oder Tab wechselt zur nächsten Funktion (Richard 07.12.2026).
        let seite = model.aktuelleSeite
        let von: Edge = model.seitenRichtung > 0 ? .trailing : .leading
        let vertikal = Pref.string(Pref.seitenWechsel) != "horizontal"
        ZStack(alignment: .top) {
            inhalt(seite)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                // Timer und Pomodoro auf einer Seite: dieselbe Kennung, der Wechsel ist kein Seitenwechsel. Sind es
                // ausnahmsweise zwei Seiten (eine für diese Sitzung ausgeblendet), blättert man wie sonst auch.
                .id(seite == .pomodoro && model.timerUndPomodoro ? NotchModel.OpenSource.timer : seite)
                .transition(vertikal ? Self.unschaerfe(model.seitenRichtung) : .push(from: von))
        }
        .scaleEffect(x: 1, y: model.seitenFaktor, anchor: .top)
        // Nach oben wischen: flacher wird er über `seitenFaktor` mit der Form, dazu unscharf und blass wie beim Vorbild
        // Gemessen an Richards Alcove-Aufnahme (17.12.2026): ganz verschwommen, Spitzenhelligkeit gut ein Drittel
        .blur(radius: NotchModel.schliessUnschaerfe * model.schliessZug)
        .opacity(1 - NotchModel.schliessBlass * Double(model.schliessZug))
        .clipped()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// Die alte Seite verschwimmt und blendet aus, die neue blendet scharf ein; dazu ein
    /// kleiner Versatz in Wischrichtung.
    static func unschaerfe(_ richtung: Int) -> AnyTransition {
        let d = CGFloat(richtung > 0 ? 1 : -1) * 6
        return .asymmetric(
            insertion: .modifier(active: Verschwommen(blur: 10, opacity: 0, y: d), identity: Verschwommen(blur: 0, opacity: 1, y: 0)),
            removal: .modifier(active: Verschwommen(blur: 10, opacity: 0, y: -d), identity: Verschwommen(blur: 0, opacity: 1, y: 0)))
    }

    @ViewBuilder
    private func inhalt(_ seite: NotchModel.OpenSource) -> some View {
        switch seite {
        case .plugin(let id):
            if let e = plugins.aktivitaeten[id]?.expanded {
                PluginExpandedView(plugin: id, inhalt: e, notch: model.notchSize)
            } else {
                LeereSeite(symbol: Funktionen.symbol("plugin:" + id), text: Funktionen.name("plugin:" + id), notch: model.notchSize)
            }
        case .media:
            if let track = media.track {
                ExpandedMediaView(media: media, track: track, notch: model.notchSize, idle: model.openIdle, halten: { model.festhalten = $0 })
            } else {
                LeererPlayer(media: media, notch: model.notchSize)
            }
        case .ai where agents.relevant.isEmpty:
            LeereSeite(symbol: "text.bubble", text: L("Keine KI aktiv"), notch: model.notchSize)
        case .ai:
            AgentListView(chats: agents.relevant, agents: agents)
                .padding(.top, model.notchSize.height + 4)
                .padding(.horizontal, 18)
                // Neben der Kamera ist Platz: dort der Schalter „Wach halten“ (Richard 07.12.2026)
                .overlay(alignment: .topTrailing) {
                    // Mittig im rechten Ohr: zwischen Kamera-Aussparung und Rand der geöffneten Notch
                    let ohr = max(0, (345 - model.notchSize.width) / 2)
                    WachSchalter(agents: agents)
                        .frame(width: ohr, height: model.notchSize.height)
                        .offset(x: 4)
                }
                // Gegenüber im linken Ohr: Töne an oder aus (Richard 07.12.2026)
                .overlay(alignment: .topLeading) {
                    let ohr = max(0, (345 - model.notchSize.width) / 2)
                    TonSchalter(agents: agents)
                        .frame(width: ohr, height: model.notchSize.height)
                        .offset(x: -4)
                }
        case .timer, .pomodoro:
            // Ein Zweig für beide: Beim Wechsel Timer ↔ Pomodoro bleibt die Ansicht stehen (siehe UhrSeite)
            UhrSeite(model: model, pomodoro: seite == .pomodoro)
        case .download:
            DownloadSeite(notch: model.notchSize)
        case .ablage:
            AblageSeite(notch: model.notchSize)
        case .kalender:
            CalendarIdleView(calendar: model.calendar, notch: model.notchSize)
        case .paar:
            // Zwei laufende Funktionen nebeneinander (Hälften in HalbeSeiten.swift)
            if let p = model.paar {
                GeteilteSeite(model: model, links: p.links, rechts: p.rechts)
            } else {
                Color.clear
            }
        case .rest:
            VStack(spacing: 5) {
                Text(L("Nichts läuft"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .padding(.top, model.notchSize.height)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Seite einer Funktion, die auf „Immer“ steht, aber gerade nichts zeigt
struct LeereSeite: View {
    let symbol: String
    let text: String
    let notch: CGSize

    var body: some View {
        VStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Palette.secondary)
            Text(text)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.secondary)
        }
        .padding(.top, notch.height)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Nichts läuft: der gewohnte Player, nur leer (Richard 09.12.2026). Graues Feld mit Note statt Cover,
/// „Nichts läuft“ in Grau, Punkte statt Wellenform, leere Zeitleiste mit Strichen, Knöpfe wie sonst
struct LeererPlayer: View {
    @ObservedObject var media: NowPlayingService
    let notch: CGSize
    @State private var device = AudioOutput.currentSymbol

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: notch.height + 1)
            HStack(alignment: .top, spacing: 0) {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color(white: 0.11))
                    .overlay(Image(systemName: "music.note").font(.system(size: 20, weight: .medium)).foregroundStyle(Color(white: 0.36)))
                    .frame(width: 55.5, height: 55.5)
                    .offset(y: -14.5)
                    .frame(width: 55.5, height: 44, alignment: .top)
                Text(L("Nichts läuft"))
                    .font(.system(size: 13.8, weight: .medium))
                    .foregroundStyle(Color(white: 0.36))
                    .padding(.leading, 17)
                    .padding(.top, 3)
                Spacer(minLength: 10)
                Waveform(playing: false, color: Color(white: 0.36), height: 15, bar: 2.5, gap: 1.5)
                    .padding(.top, 5.5)
                    .padding(.trailing, 25)
            }
            .frame(height: 44)
            .padding(.leading, 18)

            HStack(spacing: 8.5) {
                Text("-:--")
                Capsule().fill(Color(white: 0.147)).frame(height: 6).frame(maxWidth: .infinity)
                Text("--:--")
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .foregroundStyle(Color(white: 0.47))
            .frame(height: 12)
            .padding(.horizontal, 21.5)
            .padding(.top, 10.5)

            ZStack {
                HStack(spacing: 18) {
                    ControlButton(symbol: "backward.fill", size: 18) { media.previous() }
                    ControlButton(symbol: "play.fill", size: 28) { media.togglePlayPause() }
                    ControlButton(symbol: "forward.fill", size: 18) { media.next() }
                }
                Image(systemName: device == "laptopcomputer" ? "macbook" : device)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color(white: 0.47))
                    .frame(width: 47, height: 46)
                    .offset(x: 130.5)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 11.25)
            .onAppear { device = AudioOutput.currentSymbol }
            Spacer(minLength: 0)
        }
    }
}

struct ExpandedMediaView: View {
    @ObservedObject var media: NowPlayingService
    /// Beobachtet, damit die Wellenform beim Umstellen sofort die neue Farbe zeigt
    @AppStorage(Pref.waveformColor) private var wellenFarbe = "artwork"
    let track: Track
    let notch: CGSize
    /// Ruhezustand (siehe NotchModel.openIdle): Cover klein, aber nicht abgedunkelt
    var idle = false
    /// Ziehen auf der Zeitleiste: Die Notch bleibt so lange offen (NotchModel.festhalten)
    var halten: (Bool) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: notch.height + 1)
            // Cover, Titel, Wellenform
            HStack(alignment: .top, spacing: 0) {
                // Das Cover sitzt mittig in einem Feld von 55,5 × 55,5 pt (ab x 18,5 / y 18,5): ein quadratisches
                // Cover füllt es, ein Video die Breite (16:9 → 31 hoch). Die Ecken sind ein Fünftel der kurzen Seite.
                // Pausiert schrumpft es auf 47,5 pt und wird dunkler und blasser; im Ruhezustand nur kleiner.
                Artwork(image: media.artwork, width: 55.5, maxHeight: 55.5, radius: 5, radiusShare: 0.2)
                    .saturation(track.playing || idle ? 1 : 0.93)
                    .opacity(track.playing || idle ? 1 : 0.575)
                    .scaleEffect(track.playing ? 1 : 0.856)
                    .animation(.spring(duration: 0.3, bounce: 0.15), value: track.playing)
                    .onTapGesture { media.openSourceApp() }
                    .frame(width: 55.5, height: 55.5)
                    .offset(y: -14.5)
                    .frame(width: 55.5, height: 44, alignment: .top)
                // Schrift gemessen: Titel 13,8 pt mittelstark, darunter 13,4 pt in Grau (0,5)
                VStack(alignment: .leading, spacing: -3.25) {
                    TitelZeile(text: track.title, explicit: track.explicit)
                    Marquee(text: track.artist.isEmpty ? track.album : track.artist,
                            font: .system(size: 13.4), color: Color(white: 0.505))
                }
                .padding(.leading, 17)
                .padding(.top, 8)
                Spacer(minLength: 10)
                Waveform(playing: track.playing, color: waveColor, height: 15, bar: 2.5, gap: 1.5, verlauf: waveVerlauf(media, art: wellenFarbe))
                    .padding(.top, 5.5)
                    .padding(.trailing, 25)
            }
            .frame(height: 44)
            .padding(.leading, 18)

            ProgressRow(media: media, track: track, halten: halten)
                .padding(.horizontal, 21.5)
                .padding(.top, 10.5)

            ControlsRow(media: media, track: track)
                .padding(.top, 11.25)
            Spacer(minLength: 0)
        }
    }

    private var waveColor: Color { waveTint(media, art: wellenFarbe) }
}

/// Farbe der Wellenform: grau oder Coverfarbe
@MainActor func waveTint(_ media: NowPlayingService, art: String) -> Color {
    switch art {
    case "artwork", "gradient": return media.artworkColor
    default: return Palette.secondary
    }
}

/// „Verlauf“: die Wellenform läuft von einer Farbe des Covers in eine zweite
@MainActor func waveVerlauf(_ media: NowPlayingService, art: String) -> [Color]? {
    art == "gradient" ? media.artworkVerlauf : nil
}

/// Der Fortschrittsbalken hat seine eigene Wahl (Richard 11.12.2026: Wellenform und Balken frei kombinierbar)
@MainActor func balkenVerlauf(_ media: NowPlayingService) -> [Color]? {
    Pref.string(Pref.nowPlayingColor) == "gradient" ? media.artworkVerlauf : nil
}

struct ControlsRow: View {
    @ObservedObject var media: NowPlayingService
    let track: Track
    @State private var device = AudioOutput.currentSymbol

    var body: some View {
        ZStack {
            HStack(spacing: 18) {
                // Größen gemessen: Pfeile 25 × 15 pt, Pause 18 × 24,5 pt
                ControlButton(symbol: track.hasTrackSkip ? "backward.fill" : skipSymbol("gobackward", track.backInterval), size: 18,
                              sprung: track.hasTrackSkip ? -1 : nil, zug: media.zurueckZug) { media.previous() }
                    .opacity(grau(ziel: -1)).offset(x: ziel == -1 ? -4 * abs(media.wischZug) : 0)
                ControlButton(symbol: track.playing ? "pause.fill" : "play.fill", size: 28) { media.togglePlayPause() }
                    .opacity(grau(ziel: 0))
                ControlButton(symbol: track.hasTrackSkip ? "forward.fill" : skipSymbol("goforward", track.skipInterval), size: 18,
                              sprung: track.hasTrackSkip ? 1 : nil, zug: media.vorZug) { media.next() }
                    .opacity(grau(ziel: 1)).offset(x: ziel == 1 ? 4 * abs(media.wischZug) : 0)
            }
            if media.podcast {
                // Apple Podcasts: links das Tempo (1×, 1,25× …), wie in der Podcasts-App
                ControlButton(symbol: "", size: 15, text: rateText(media.podcastRate)) { media.cyclePodcastRate() }
                    .offset(x: -130.5)
            } else if track.bundleID == MediaApp.music.bundleID {
                // Läuft Apple Music, steht links immer der Stern (Favorit)
                ControlButton(symbol: media.favorite == true ? "star.fill" : "star", size: 17, dim: media.favorite != true) { media.toggleFavorite() }
                    .offset(x: -130.5)
            }
            // Der eingebaute Lautsprecher trägt das MacBook mit Aussparung.
            // Nur Anzeige: Ein Menü zur Wahl der Ausgabe erschien verschwommen hinter dem Hof der Notch
            // und ist darum entfernt (Richard, 04.12.2026).
            Image(systemName: device == "laptopcomputer" ? "macbook" : device)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color(white: 0.47))
                .frame(width: 47, height: 46)
                .offset(x: 130.5)
        }
        .frame(maxWidth: .infinity)
        .onAppear { device = AudioOutput.currentSymbol }
        // Die genaue Bauart (AirPods 3, 4, Pro …) kommt kurz nach dem Verbinden nach
        .onReceive(NotificationCenter.default.publisher(for: GeraeteKatalog.geaendert)) { _ in device = AudioOutput.currentSymbol }
    }

    /// Zur Seite wischen (wie beim Vorbild, gemessen am Video vom 14.12.2026): Der Knopf in Wischrichtung
    /// rückt bis 4 pt mit, die anderen beiden werden grau (Weiß auf 48 %). Stern und Ausgabe bleiben.
    private var ziel: Int { media.wischZug > 0 ? 1 : media.wischZug < 0 ? -1 : 0 }
    private func grau(ziel z: Int) -> Double { ziel != 0 && ziel != z ? 1 - 0.52 * Double(abs(media.wischZug)) : 1 }

    /// SF-Symbole für Sprünge gibt es nur für bestimmte Sekunden (z. B. 15 und 30)
    private func skipSymbol(_ base: String, _ seconds: Double) -> String {
        // Sprungweite kommt von der Quelle: NaN oder riesige Werte brächen Int(…) ab
        let s = Int(exactly: seconds.rounded()) ?? 15
        return [5, 10, 15, 30, 45, 60, 75, 90].contains(s) ? "\(base).\(s)" : "\(base).15"
    }

    private func rateText(_ r: Double) -> String {
        let f = NumberFormatter()
        f.locale = Sprache.locale; f.minimumFractionDigits = 0; f.maximumFractionDigits = 2
        return (f.string(from: NSNumber(value: r)) ?? "1") + "×"
    }
}

struct ProgressRow: View {
    @Environment(\.notchActive) private var active
    @ObservedObject var media: NowPlayingService
    let track: Track
    /// Solange gezogen wird, bleibt die Notch offen, auch wenn der Zeiger seitlich hinausgeht (wie beim Timer-Lineal)
    var halten: (Bool) -> Void = { _ in }
    @State private var dragValue: Double?
    @State private var hovering = false
    /// Beobachtet statt im Takt gelesen: So springt die Anzeige beim Klick sofort um
    @AppStorage(Pref.showRemainingTime) private var restzeit = true

    var body: some View {
        // Bei Pause steht die Zeit fest, da ruht der Takt. Ziehen, Springen und Klick bauen die Zeile selbst neu.
        Bildtakt(intervall: 0.5, pausiert: !active || !track.playing) { ctx in
            let elapsed = dragValue ?? track.elapsed(at: ctx.date)
            HStack(spacing: 8.5) {
                Text(format(elapsed))
                GeometryReader { g in
                    let p = track.duration > 0 ? min(max(elapsed / track.duration, 0), 1) : 0
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(white: 0.147))
                        // Füllung grau, in der Coverfarbe oder als „Verlauf“: von der einen Farbe am Anfang zur anderen
                        // am Ende des gefüllten Teils
                        if let verlauf = balkenVerlauf(media), dragValue == nil, !hovering {
                            Capsule().fill(LinearGradient(colors: verlauf, startPoint: .leading, endPoint: .trailing))
                                .frame(width: g.size.width * p)
                        } else {
                            Capsule().fill(dragValue != nil || hovering ? Color.white
                                           : Pref.string(Pref.nowPlayingColor) == "mono" ? Palette.fill : media.artworkColor)
                                .frame(width: g.size.width * p)
                        }
                    }
                    .frame(height: hovering || dragValue != nil ? 8 : 6)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            guard track.duration > 0 else { return }
                            if dragValue == nil { halten(true) }
                            dragValue = min(max(v.location.x / g.size.width, 0), 1) * track.duration
                        }
                        .onEnded { _ in
                            if let d = dragValue { media.seek(to: d) }
                            dragValue = nil
                            halten(false)
                        })
                }
                .frame(height: 12)
                .alwaysHover { h in withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { hovering = h } }
                Text(restzeit ? "-" + format(max(0, track.duration - elapsed)) : format(track.duration))
                    .onTapGesture { restzeit.toggle() }
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .foregroundStyle(Color(white: 0.47))
        }
    }

    private func format(_ s: Double) -> String {
        // Auch riesige Dauern (Livestreams melden mitunter Unsinn) brächen Int(…) ab, nicht nur NaN/∞
        guard let t = Int(exactly: s.rounded(.down)) else { return "0:00" }
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t % 3600 / 60, t % 60)
                         : String(format: "%d:%02d", t / 60, t % 60)
    }
}

/// Knopf: beim Darüberfahren eine dunkelgraue, abgerundete Fläche, beim Drücken kleiner.
struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    var dim = false
    /// Statt eines Symbols ein kurzer Text (Podcast-Tempo „1×“)
    var text: String? = nil
    /// Titelsprung: rollende Pfeile statt des Symbols (1 = vor, −1 = zurück); `zug` zählt die Sprünge
    var sprung: Int? = nil
    var zug = 0
    let action: () -> Void
    @State private var hover = false
    @State private var pressed = false
    @State private var rollen: Double = 0

    var body: some View {
        Group {
            if let text { Text(text).monospacedDigit() }
            // Die Pfeile sind für 18 pt gezeichnet; kleinere Knöpfe (geteilte Seite) maßstäblich verkleinert
            else if let sprung { SprungPfeile(zug: rollen).scaleEffect(x: (sprung < 0 ? -1 : 1) * size / 18, y: size / 18) }
            else { Image(systemName: symbol) }
        }
        .onChange(of: zug) { _, _ in withAnimation(.linear(duration: 0.34)) { rollen = rollen.rounded(.down) + 1 } }
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(dim && !hover ? Color(white: 0.47) : .white)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 47, height: 46)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.hover.opacity(hover ? 1 : 0)))
            .scaleEffect(pressed ? 0.88 : 1)
            .contentShape(Rectangle())
            .alwaysHover { h in withAnimation(.easeOut(duration: 0.14)) { hover = h } }
            .simultaneousGesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in if !pressed { withAnimation(.spring(response: 0.2, dampingFraction: 0.7)) { pressed = true } } }
                .onEnded { _ in
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { pressed = false }
                    if hover { action() }
                })
    }
}

/// Die Pfeile von „weiter“ rollen beim Sprung einmal durch, wie beim Vorbild (gemessen am Video vom 14.12.2026,
/// 30 Bilder/s): Das vordere Dreieck schrumpft zur Spitze hin und verblasst, das hintere rückt gleichmäßig an
/// seinen Platz, hinten wächst ein neues klein und grau heran und wird erst zum Schluss weiß (fertig nach 0,34 s).
/// „Zurück“ ist dasselbe gespiegelt.
/// Die Dreiecke sind nachgezeichnet und Pixel für Pixel an „forward.fill“ (18 pt, halbfett) angeglichen;
/// das Symbol selbst lässt sich nicht sauber in seine zwei Dreiecke zerschneiden.
struct SprungPfeile: View, Animatable {
    /// Zählt hoch; der Nachkommateil ist der Fortschritt der laufenden Rolle
    var zug: Double
    var animatableData: Double { get { zug } set { zug = newValue } }

    // Lage im Rahmen des Symbols (28,125 × 17,625 pt), Abstand der Dreiecke 12,75 pt
    private let x0: CGFloat = 2.1875, y0: CGFloat = 0.5625, abstand: CGFloat = 12.75

    var body: some View {
        let t = zug - zug.rounded(.down)
        // Zeiten als Anteil der 0,34 s, je Bild abgelesen: vorderes 0,03–0,19 s, hinteres 0,05–0,27 s
        // (gleichmäßig), neues ab 0,09 s klein und grau, erst in den letzten 0,07 s weiß
        let aus = min(1, max(0, (t - 0.1) / 0.45))
        let ruecken = min(1, max(0, (t - 0.15) / 0.65))
        let neu = min(1, max(0, (t - 0.27) / 0.7))
        ZStack(alignment: .topLeading) {
            dreieck
                .scaleEffect(0.3 + 0.7 * pow(neu, 1.3), anchor: .leading)
                .opacity(t < 0.27 ? 0 : min(1, neu * 8) * (0.35 + 0.65 * pow(neu, 2.5)))
                .offset(x: x0, y: y0)
            dreieck
                .scaleEffect(max(0.001, 1 - aus), anchor: .trailing)
                .opacity(1 - aus)
                .offset(x: x0 + abstand + aus, y: y0)
            dreieck.offset(x: x0 + abstand * ruecken, y: y0)
        }
        .frame(width: 28.125, height: 17.625, alignment: .topLeading)
    }

    private var dreieck: some View { SprungDreieck().frame(width: 14.125, height: 16.25) }
}

/// Dreieck mit runden Ecken, Spitze rechts
struct SprungDreieck: Shape {
    func path(in b: CGRect) -> Path {
        var p = Path()
        let r: CGFloat = 1.375
        let oben = CGPoint(x: b.minX, y: b.minY), spitze = CGPoint(x: b.maxX, y: b.midY), unten = CGPoint(x: b.minX, y: b.maxY)
        p.move(to: CGPoint(x: b.minX, y: b.midY))
        p.addArc(tangent1End: oben, tangent2End: spitze, radius: r)
        p.addArc(tangent1End: spitze, tangent2End: unten, radius: r)
        p.addArc(tangent1End: unten, tangent2End: oben, radius: r)
        p.closeSubpath()
        return p
    }
}

// MARK: - Bausteine

/// Lauftext mit weichen Rändern, nur wenn der Text nicht passt.
/// Titel in der geöffneten Notch, bei Bedarf mit dem „E“ (Explicit) direkt dahinter (Richard 11.12.2026).
/// Ist der Titel zu lang, läuft er und das „E“ bleibt rechts stehen.
struct TitelZeile: View {
    let text: String
    let explicit: Bool
    @State private var breite: CGFloat = 0
    private let schrift = Font.system(size: 13.8, weight: .medium)

    var body: some View {
        HStack(spacing: 5) {
            Marquee(text: text, font: schrift, color: .white)
                .frame(maxWidth: explicit && breite > 0 ? breite + 1 : .infinity, alignment: .leading)
            if explicit { ExplicitZeichen().layoutPriority(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Text(text).font(schrift).lineLimit(1).fixedSize().hidden()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { breite = $0 })
    }
}

/// Graues Kästchen mit „E“ wie in Apple Music
struct ExplicitZeichen: View {
    var body: some View {
        Text("E")
            .font(.system(size: 9.5, weight: .heavy))
            .foregroundStyle(.black)
            .frame(width: 13, height: 13)
            .background(RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(Color(white: 0.56)))
            .padding(.top, 1)
            .accessibilityLabel(L("Explicit"))
    }
}

struct Marquee: View {
    @Environment(\.notchActive) private var active
    let text: String
    let font: Font
    let color: Color
    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    /// Ab hier zählt der Lauf. Aus der Systemuhr gerechnet, stünde ein neuer Titel mitten im Lauf statt am Anfang.
    @State private var since = Date()

    var body: some View {
        let overflow = textWidth > boxWidth + 1 && boxWidth > 0
        GeometryReader { g in
            Bildtakt(intervall: 1 / 60, pausiert: !overflow || !active) { ctx in
                let gap: CGFloat = 36
                let cycle = Double(textWidth + gap) / 30 + 2.5 // 30 pt/s, 2,5 s Pause
                let t = max(0, ctx.date.timeIntervalSince(since)).truncatingRemainder(dividingBy: cycle)
                let x = overflow ? -CGFloat(max(0, t - 2.5) * 30) : 0
                HStack(spacing: gap) {
                    label
                    if overflow { label }
                }
                .offset(x: x)
            }
            .frame(width: g.size.width, alignment: .leading)
            .clipped()
            .mask(
                HStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                        .frame(width: overflow ? 10 : 0)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: overflow ? 14 : 0)
                }
            )
            .onAppear { boxWidth = g.size.width }
            .onChange(of: g.size.width) { _, w in boxWidth = w }
        }
        .frame(height: 19)
        .background(label.fixedSize().hidden().background(GeometryReader { tg in
            Color.clear.onAppear { textWidth = tg.size.width }
                .onChange(of: tg.size.width) { _, w in textWidth = w }
        }))
        // Neuer Text oder wieder sichtbar: links beginnen und nach der Pause loslaufen
        .onChange(of: text) { _, _ in since = Date() }
        .onChange(of: active) { _, an in if an { since = Date() } }
    }

    private var label: some View {
        Text(text).font(font).foregroundStyle(color).lineLimit(1).fixedSize()
    }
}

struct Artwork: View {
    let image: NSImage?
    let width: CGFloat
    let maxHeight: CGFloat
    let radius: CGFloat
    /// Eckenradius als Anteil der kurzen Seite (statt des festen Werts)
    var radiusShare: CGFloat?
    /// Die Karte hat reihum drei Seiten. `position` zählt die Wendungen, die gezeigte Seite ist `position % 3`.
    /// Das alte Bild bleibt beim Titelwechsel stehen, bis das neue Cover da ist; dann wendet die Karte.
    @State private var faces: [NSImage?] = [nil, nil, nil]
    @State private var position = 0
    @State private var started = false
    @State private var turn = 0

    var body: some View {
        ArtworkCard(progress: Double(position), faces: started ? faces : [image, image, image],
                    width: width, maxHeight: maxHeight, radius: radius, radiusShare: radiusShare)
            .onAppear { faces[0] = image; started = true }
            .onChange(of: image) { _, new in change(to: new) }
    }

    private var current: NSImage? { faces[position % 3] }

    private func change(to new: NSImage?) {
        turn += 1
        let mine = turn
        guard let new else {
            // Zwischen zwei Titeln fehlt das Cover kurz. Erst wenn es wirklich ausbleibt, den Platzhalter zeigen.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { if turn == mine, current != nil { flip(to: nil) } }
            return
        }
        flip(to: new)
    }

    /// Neues Cover: eine einzige Feder dreht die Karte über die Kante. Das Bild wechselt genau dort, wo die
    /// Karte hochkant steht (siehe `ArtworkCard`), nicht nach einer Uhr; so sieht man den Tausch nie.
    private func flip(to new: NSImage?) {
        guard current !== new else { return }
        faces[(position + 1) % 3] = new
        withAnimation(.spring(duration: 0.55, bounce: 0.22)) { position += 1 }
    }
}

/// Die Cover-Karte. `progress` läuft bei jeder Wendung um 1 weiter: bis zur Hälfte dreht die alte Seite
/// bis zur Kante (90°), danach kommt die neue von der anderen Seite (−90° → 0°) und federt leicht nach.
private struct ArtworkCard: View, Animatable {
    var progress: Double
    let faces: [NSImage?]
    let width: CGFloat
    let maxHeight: CGFloat
    let radius: CGFloat
    var radiusShare: CGFloat?

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let side = Int(progress.rounded())
        let image = faces[((side % 3) + 3) % 3]
        let angle = (progress - Double(side)) * 180
        // Form folgt dem Bild: Videos breit (16:9), Cover quadratisch, nie beschnitten
        let aspect = image.map { $0.size.height / max($0.size.width, 1) } ?? 1
        let w = min(width, maxHeight / max(aspect, 0.01))
        let h = w * aspect
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color(white: 0.14)
                    Image(systemName: "music.note")
                        .font(.system(size: width * 0.4, weight: .semibold))
                        .foregroundStyle(Palette.secondary)
                }
            }
        }
        .frame(width: w, height: h)
        .clipShape(RoundedRectangle(cornerRadius: radiusShare.map { $0 * min(w, h) } ?? radius, style: .continuous))
        .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
    }
}

/// Sechs dünne Striche; pausiert werden sie zu Punkten.
struct Waveform: View {
    @Environment(\.notchActive) private var active
    let playing: Bool
    let color: Color
    let height: CGFloat
    var bar: CGFloat = 2
    var gap: CGFloat = 2
    /// Farbverlauf über alle Striche statt einer Farbe (Einstellung „Verlauf“)
    var verlauf: [Color]? = nil
    private let speeds: [Double] = [4.7, 6.9, 5.6, 7.8, 5.1, 6.3]
    private let phases: [Double] = [0, 1.3, 2.9, 4.1, 0.7, 3.6]
    /// Jeder Balken hat seinen eigenen Bereich (Anteil der Höhe, an 95 Bildern gemessen):
    /// die mittleren schlagen hoch aus, der letzte bleibt niedrig.
    private let ranges: [(lo: Double, hi: Double)] = [(0.13, 0.73), (0.4, 0.87), (0.33, 0.73), (0.67, 1), (0.27, 0.87), (0.13, 0.33)]

    var body: some View {
        Bildtakt(intervall: 1 / 60, pausiert: !playing || !active) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            if let verlauf {
                // Der Verlauf liegt über allen Strichen zusammen, die Striche schneiden ihn aus
                LinearGradient(colors: verlauf, startPoint: .leading, endPoint: .trailing)
                    .frame(width: bar * 6 + gap * 5, height: height)
                    .mask { striche(t, farbe: .white) }
            } else {
                striche(t, farbe: color)
            }
        }
        .frame(height: height)
        // Den Audio-Tap nur, solange eine Wellenform läuft
        .onChange(of: playing && active, initial: true) { _, an in liveAnmelden(an) }
        .onDisappear { liveAnmelden(false) }
    }

    private func striche(_ t: Double, farbe: Color) -> some View {
        HStack(alignment: .center, spacing: gap) {
            let live = Pref.bool(Pref.liveWaveform) && LiveAudio.shared.liefert ? LiveAudio.shared.pegel : nil
            ForEach(0..<6, id: \.self) { i in
                // Live: echter Pegel des Bands; sonst die nachgebildete Bewegung
                let n = live?[i] ?? abs(sin(t * speeds[i] * 0.5 + phases[i]) * cos(t * speeds[(i + 2) % 6] * 0.21 + phases[i]))
                let v = playing ? ranges[i].lo + (ranges[i].hi - ranges[i].lo) * n : 0
                // Pausiert bleibt je Balken ein Punkt, etwas schmaler als der Balken (1,5 × 2 pt bei 2,5 pt)
                Capsule()
                    .fill(farbe)
                    .frame(width: playing ? bar : bar * 0.6, height: max(bar * 0.8, height * v))
                    .frame(width: bar)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: playing)
    }

    @State private var angemeldet = false
    private func liveAnmelden(_ an: Bool) {
        guard an != angemeldet else { return }
        angemeldet = an
        if an { LiveAudio.shared.anmelden() } else { LiveAudio.shared.abmelden() }
    }
}

struct NotchMenu: View {
    @ObservedObject var model: NotchModel

    var body: some View {
        Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
        // Gerade gezeigte Funktion ausblenden; offen auf ihrer Seite wieder einblenden (Richard 09.12.2026)
        if let id = model.menuFunktion {
            let aus = model.ausgeblendet.contains(id)
            Button(aus ? L("%@ einblenden", Funktionen.name(id)) : L("%@ ausblenden", Funktionen.name(id))) { model.ausblendenUmschalten(id) }
        }
        Button(L("Einstellungen …")) { AppDelegate.shared?.openSettings() }
            .keyboardShortcut(",", modifiers: .command)
        Divider()
        Button(L("Nische beenden")) { NSApp.terminate(nil) }
            .keyboardShortcut("q", modifiers: .command)
    }
}

/// Symbol der App, aus der ein Chat stammt (T3 Code, Terminal …)
struct AppIcon: View {
    let bundleID: String?
    var size: CGFloat = 18

    var body: some View {
        if let id = bundleID, let bild = Self.symbol(id) {
            Image(nsImage: bild)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        } else {
            Circle().fill(Palette.secondary).frame(width: size * 0.4, height: size * 0.4)
        }
    }

    /// Je App nur einmal suchen und holen: Die KI-Anzeige wertet diese Ansicht bei jeder Änderung neu aus.
    /// Fehlt die App, wird nichts gemerkt, damit eine später installierte gefunden wird.
    @MainActor private static var symbole: [String: NSImage] = [:]
    @MainActor private static func symbol(_ id: String) -> NSImage? {
        if let da = symbole[id] { return da }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        let bild = NSWorkspace.shared.icon(forFile: url.path)
        symbole[id] = bild
        return bild
    }
}

/// Unschärfe, Deckkraft und Versatz für den Seitenwechsel (ExpandedView.unschaerfe)
private struct Verschwommen: ViewModifier {
    let blur: CGFloat
    let opacity: Double
    let y: CGFloat
    func body(content: Content) -> some View {
        content.blur(radius: blur).opacity(opacity).offset(y: y)
    }
}
