import SwiftUI
import AppKit
import ServiceManagement
import UniformTypeIdentifiers

// MARK: Fenster

/// Einstellungen: Seitenleiste mit Gruppen, Karten,
/// Kacheln mit Vorschau statt Segmentschaltern.
enum SettingsWindowFactory {
    static let size = NSSize(width: 620, height: 690)

    static func make() -> NSWindow {
        let window = SettingsNSWindow(contentRect: NSRect(origin: .zero, size: size),
                                      styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                                      backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        window.title = L("Nische")
        // Leere Symbolleiste (ohne Glas-Leiste): höhere Titelleiste, die Ampel sitzt auf Höhe der Überschrift
        window.toolbar = NSToolbar(identifier: "NischeSettings")
        // Ab macOS 26 kompakt: Ampel aus Liquid Glass
        if #available(macOS 26.0, *) { window.toolbarStyle = .unifiedCompact } else { window.toolbarStyle = .unified }
        // Alle drei Knöpfe; Vergrößern ist ausgegraut (feste Größe)
        window.standardWindowButton(.zoomButton)?.isEnabled = false
        window.isMovableByWindowBackground = false
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = NSHostingView(rootView: SettingsRoot())
        window.setContentSize(size)
        window.center()
        return window
    }
}

final class SettingsNSWindow: NSWindow {
    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch (event.keyCode, modifiers.isEmpty) {
        case (53, true): close()
        case (126, true): SettingsNavigation.shared.move(by: -1, halten: event.isARepeat)
        case (125, true): SettingsNavigation.shared.move(by: 1, halten: event.isARepeat)
        default: super.keyDown(with: event)
        }
    }

    /// ⌘W schließt das Fenster, ⌘Q beendet Nische (Richard 11.12.2026). Nische hat keine Menüleiste, also auch
    /// keine Menüpunkte mit diesen Kürzeln; ohne das hier taten beide Tasten nichts. Nach dem Zeichen gefragt,
    /// nicht nach der Taste: So passt es auch bei anderer Tastaturbelegung.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if modifiers == .command, !event.isARepeat {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "w": performClose(nil); return true
            case "q": NSApp.terminate(nil); return true
            default: break
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

final class SettingsNavigation: ObservableObject {
    static let shared = SettingsNavigation()
    @Published var pane: SettingsPane = .general {
        didSet { if markiert != pane.leiste { markiert = pane.leiste } }
    }
    /// In der Seitenleiste markiert. Mit den Pfeiltasten wandert die Markierung sofort; beim Gedrückthalten
    /// folgt die Seite erst, wenn man anhält (jede Seite neu aufzubauen ruckelte, Richard 09.12.2026).
    @Published private(set) var markiert: SettingsPane = .general
    /// Seite eines Plugins unter „Plugins“ (nil: die Liste)
    @Published var plugin: String?
    private var nachziehen: DispatchWorkItem?

    /// Pfeiltasten: in der Reihenfolge der Seitenleiste (ohne die Seiten, die unter „Erweitert“ liegen)
    func move(by step: Int, halten: Bool = false) {
        let l = SettingsPane.seitenleiste + [.ueber]
        guard let i = l.firstIndex(of: markiert), l.indices.contains(i + step) else { return }
        markiert = l[i + step]
        nachziehen?.cancel()
        let zeigen = { [weak self] in
            guard let self else { return }
            self.nachziehen = nil
            if self.pane.leiste != self.markiert || self.plugin != nil { self.plugin = nil; self.pane = self.markiert }
        }
        if !halten { zeigen(); return }
        let w = DispatchWorkItem(block: zeigen)
        nachziehen = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: w)
    }

    func zeigePlugin(_ id: String) {
        pane = .plugins
        plugin = id
    }
}

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, funktionen, battery, connectivity, focus, display, sound, nowPlaying, calendar, timer, downloads, ai, lockScreen, dictation, ablage, plugins, erweitert, ueber
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: L("Allgemein")
        case .funktionen: L("Funktionen")
        case .battery: L("Akku")
        case .connectivity: L("Kopfhörer")
        case .focus: L("Fokus")
        case .calendar: L("Kalender")
        case .timer: L("Timer")
        case .downloads: L("Downloads")
        case .display: L("Display")
        case .sound: L("Ton")
        case .nowPlaying: L("Jetzt läuft")
        case .ai: L("KI-Status")
        case .lockScreen: L("Sperrbildschirm")
        case .dictation: L("Diktat")
        case .ablage: L("Ablage")
        case .plugins: L("Plugins")
        case .erweitert: L("Erweitert")
        case .ueber: L("Über Nische")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gear"
        case .funktionen: "square.grid.2x2.fill"
        case .battery: "bolt.fill"
        case .connectivity: "headphones"
        case .focus: "moon.fill"
        case .calendar: KalenderIcon.name
        case .timer: UhrIcon.name
        case .downloads: "arrow.down.circle.fill"
        case .display: "sun.max.fill"
        case .sound: "speaker.wave.3.fill"
        case .nowPlaying: JetztLaeuftIcon.name
        case .ai: "text.bubble.fill"
        case .lockScreen: "lock.fill"
        case .dictation: "mic.fill"
        case .ablage: "tray.full.fill"
        case .plugins: "puzzlepiece.extension.fill"
        case .erweitert: "slider.horizontal.3"
        case .ueber: "info"
        }
    }

    var tint: Color {
        switch self {
        case .general: Color(white: 0.5)
        case .funktionen: Color(red: 0.25, green: 0.5, blue: 0.95)
        case .battery: Color(red: 0.98, green: 0.52, blue: 0.24)
        case .connectivity: Color(red: 0.2, green: 0.78, blue: 0.5)
        case .focus: Color(red: 0.37, green: 0.36, blue: 0.92)
        case .calendar: Color(red: 0.95, green: 0.3, blue: 0.3)
        case .timer: Color(red: 0.98, green: 0.62, blue: 0.2)
        case .downloads: Color(red: 0.1, green: 0.55, blue: 1)
        case .display: Color(red: 0.04, green: 0.52, blue: 1)
        case .sound: Color(red: 0.98, green: 0.2, blue: 0.36)
        case .nowPlaying: Color(red: 0.96, green: 0.3, blue: 0.36)
        case .ai: Color(red: 0.86, green: 0.5, blue: 0.27)
        case .lockScreen: Color(white: 0.1)
        case .dictation: Color(red: 0.22, green: 0.56, blue: 0.98)
        case .ablage: Color(red: 0.0, green: 0.62, blue: 0.9)
        case .plugins: Color(red: 0.36, green: 0.72, blue: 0.42)
        case .erweitert: Color(white: 0.45)
        case .ueber: Color(white: 0.5)
        }
    }

    /// Seiten in der Seitenleiste, von oben nach unten. Fokus, Downloads und Sperrbildschirm stehen nicht
    /// einzeln darin: Sie liegen zusammen auf der Seite „Erweitert“ (Richard 11.12.2026).
    /// Plugins ganz unten, nur „Über Nische“ steht noch darunter (Richard 14.12.2026)
    static let seitenleiste: [SettingsPane] = [
        .general, .funktionen, .battery, .connectivity, .display, .sound,
        .nowPlaying, .calendar, .timer, .ai, .dictation, .ablage, .erweitert, .plugins,
    ]
    /// Was auf der Seite „Erweitert“ liegt
    static let erweiterteSeiten: [SettingsPane] = [.focus, .downloads, .lockScreen]

    /// Eintrag in der Seitenleiste: Fokus, Downloads und Sperrbildschirm gehören zu „Erweitert“
    var leiste: SettingsPane { Self.erweiterteSeiten.contains(self) ? .erweitert : self }

    /// Farbe des kleinen Zeichens im Hauptschalter
    /// Regel (Richard 09.12.2026): Wo man etwas an- und ausschaltet, ist das Zeichen ein schlichtes Symbol
    /// in der Akzentfarbe des Systems (Standard blau), nie die bunte Kachel
    var glyphTint: Color { Color(nsColor: .controlAccentColor) }
    /// Schlichtes Symbol für den Hauptschalter (die eigenen Kacheln haben dort ein SF-Symbol)
    var glyph: String {
        switch self {
        case .calendar: "calendar.badge.clock"
        case .timer: "timer"
        case .downloads: "arrow.down.circle"
        default: symbol
        }
    }
}

struct SymbolTile: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 22

    var body: some View {
        if symbol == JetztLaeuftIcon.name {
            JetztLaeuftIcon(size: size)
        } else if symbol == KalenderIcon.name {
            KalenderIcon(size: size)
        } else if symbol == UhrIcon.name {
            UhrIcon(size: size)
        } else {
            kachel
        }
    }

    private var kachel: some View {
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(SettingsTheme.iconGradient(tint))
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: size * 0.52, weight: .semibold))
                    .foregroundStyle(.white)
                    .iconGlyphShadow(size: size)
            )
            .frame(width: size, height: size)
            .iconTileShadow(size: size)
    }
}

/// Eigenes Zeichen für „Jetzt läuft“: weiße Kachel mit kleiner werdenden Balken und einem Punkt
struct JetztLaeuftIcon: View {
    static let name = "nische.jetztlaeuft"
    var size: CGFloat = 22

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(LinearGradient(colors: [.white, Color(white: 0.93)], startPoint: .top, endPoint: .bottom))
            .overlay(JetztLaeuftBalken().fill(Self.verlauf).padding(size * 0.02))
            .frame(width: size, height: size)
            .iconTileShadow(size: size)
    }

    /// Orange oben, Pink und Lila unten
    static let verlauf = LinearGradient(
        colors: [Color(red: 1, green: 0.58, blue: 0.2), Color(red: 0.98, green: 0.24, blue: 0.4), Color(red: 0.78, green: 0.2, blue: 0.72)],
        startPoint: .init(x: 0.5, y: 0.2), endPoint: .init(x: 0.5, y: 0.8))
}

/// Kalenderblatt wie in macOS: weiße Kachel, roter Streifen oben, darunter der heutige Tag
struct KalenderIcon: View {
    static let name = "nische.kalender"
    var size: CGFloat = 22

    var body: some View {
        TimelineView(.everyMinute) { kontext in
            let tag = Calendar.current.component(.day, from: kontext.date)
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(LinearGradient(colors: [.white, Color(white: 0.94)], startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(LinearGradient(colors: [Color(red: 1, green: 0.36, blue: 0.42), Color(red: 0.98, green: 0.22, blue: 0.32)], startPoint: .top, endPoint: .bottom))
                        .frame(height: size * 0.27)
                }
                .overlay {
                    Text("\(tag)")
                        .font(.system(size: size * 0.5, weight: .medium))
                        .foregroundStyle(Color(white: 0.22))
                        .minimumScaleFactor(0.5)
                        .offset(y: size * 0.12)
                }
                .clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
                .frame(width: size, height: size)
                .iconTileShadow(size: size)
        }
    }
}

/// Uhr: hellgraue Kachel, schwarze Zeiger und ein orangefarbener Sekundenzeiger, zeigt die echte Uhrzeit
struct UhrIcon: View {
    static let name = "nische.uhr"
    var size: CGFloat = 22

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { kontext in
            let z = Calendar.current.dateComponents([.hour, .minute, .second], from: kontext.date)
            let sek = Double(z.second ?? 0)
            let min = Double(z.minute ?? 0) + sek / 60
            let std = Double((z.hour ?? 0) % 12) + min / 60
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.96), Color(white: 0.84)], startPoint: .top, endPoint: .bottom))
                .overlay {
                    ZStack {
                        Self.zeiger(winkel: std / 12, laenge: 0.24, breite: 0.085, farbe: .black, size: size)
                        Self.zeiger(winkel: min / 60, laenge: 0.34, breite: 0.065, farbe: .black, size: size)
                        Self.zeiger(winkel: sek / 60, laenge: 0.36, breite: 0.035, farbe: Color(red: 1, green: 0.55, blue: 0.1), size: size)
                        Circle().fill(Color(red: 1, green: 0.55, blue: 0.1)).frame(width: size * 0.09, height: size * 0.09)
                    }
                }
                .frame(width: size, height: size)
                .iconTileShadow(size: size)
        }
    }

    /// Zeiger, der von der Mitte aus nach oben zeigt und um `winkel` (Anteil einer Umdrehung) gedreht ist
    private static func zeiger(winkel: Double, laenge: CGFloat, breite: CGFloat, farbe: Color, size: CGFloat) -> some View {
        Capsule()
            .fill(farbe)
            .frame(width: size * breite, height: size * laenge)
            .offset(y: -size * laenge / 2)
            .rotationEffect(.degrees(winkel * 360))
    }
}

/// Vier Balken, jeder kürzer als der vorige, dann ein Punkt
struct JetztLaeuftBalken: Shape {
    func path(in r: CGRect) -> Path {
        let s = min(r.width, r.height)
        let breite = s * 0.075
        let mitte = r.midY
        var p = Path()
        for (x, h) in zip([0.25, 0.395, 0.54, 0.685], [0.6, 0.46, 0.32, 0.19]) {
            let rect = CGRect(x: r.minX + s * x - breite / 2, y: mitte - s * h / 2, width: breite, height: s * h)
            p.addRoundedRect(in: rect, cornerSize: CGSize(width: breite / 2, height: breite / 2))
        }
        let punkt = s * 0.08
        p.addEllipse(in: CGRect(x: r.minX + s * 0.82 - punkt / 2, y: mitte - punkt / 2, width: punkt, height: punkt))
        return p
    }
}

struct SettingsRoot: View {
    @ObservedObject private var navigation = SettingsNavigation.shared
    @ObservedObject private var plugins = PluginHost.shared

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 225)
                .frame(maxHeight: .infinity)
                .background(SettingsTheme.sidebarBackdrop)
            Rectangle().fill(SettingsTheme.divider).frame(width: 1)
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(SettingsTheme.contentBackdrop)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SettingsBackdrop().ignoresSafeArea())
        .ignoresSafeArea()
    }

    private var sidebar: some View {
        // Eine Liste ohne Gruppen und ohne Scrollen (Richard 09.12.2026), alle Zeilen gleich groß. Der letzte Eintrag
        // „Erweitert“ fasst Fokus, Downloads und Sperrbildschirm auf einer Seite zusammen (Richard 11.12.2026).
        // Plugins stehen nicht einzeln in der Leiste: Ihre Seiten öffnet man aus der Liste unter „Plugins“.
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SettingsPane.seitenleiste) { row($0) }
            Spacer(minLength: 0)
            // Ganz unten (Richard 09.12.2026)
            row(.ueber)
        }
        .padding(.horizontal, 12)
        .padding(.top, 46)
        .padding(.bottom, 14)
    }

    private func row(_ item: SettingsPane) -> some View {
        SidebarRow(symbol: item.symbol, tint: item.tint, title: item.title, beta: item == .ablage || item == .plugins, selected: navigation.markiert == item) {
            navigation.plugin = nil
            navigation.pane = item
        }
    }

    @ViewBuilder private var detail: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.frame(height: 52)
            pane
        }
    }

    private var header: some View {
        let p = navigation.pane == .plugins ? navigation.plugin.flatMap { id in plugins.plugins.first { $0.id == id } } : nil
        return HStack(spacing: 10) {
            // Seite eines Plugins: zurück zur Liste
            if p != nil {
                Button { navigation.plugin = nil } label: {
                    Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold))
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .help(L("Zurück zu Plugins"))
                .padding(.leading, -6)
            }
            SymbolTile(symbol: p?.manifest.symbol ?? navigation.pane.leiste.symbol, tint: p?.manifest.farbe ?? navigation.pane.leiste.tint, size: 24)
            Text(p?.manifest.name ?? navigation.pane.leiste.title).font(.system(size: 17, weight: .semibold)).lineLimit(1)
        }
        .padding(.leading, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var pane: some View {
        Group {
            switch navigation.pane {
            case .general: GeneralPane()
            case .funktionen: FunktionenPane()
            case .battery: BatteryPane()
            case .connectivity: ConnectivityPane()
            case .focus, .downloads, .lockScreen, .erweitert: ErweitertPane()
            case .calendar: CalendarPane()
            case .timer: TimerPane()
            case .display: DisplayPane()
            case .sound: SoundPane()
            case .nowPlaying: NowPlayingPane()
            case .ai: AIPane()
            case .dictation: DiktatPane()
            case .ablage: AblagePane()
            case .plugins: PluginPane()
            case .ueber: UeberPane()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .id(navigation.pane.leiste)
    }
}

private struct SidebarRow: View {
    let symbol: String
    let tint: Color
    let title: String
    /// Noch in Arbeit: kleines „Beta“-Zeichen am Namen (Ablage, Richard 14.12.2026)
    var beta = false
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                SymbolTile(symbol: symbol, tint: tint, size: 22)
                Text(title).font(.system(size: 14)).foregroundStyle(.primary).lineLimit(1)
                if beta { BetaZeichen() }
                Spacer(minLength: 0)
            }
            .padding(.leading, 8)
            .padding(.trailing, 8)
            .frame(height: 38)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(selected ? SettingsTheme.sidebarSelection : Color.primary.opacity(hovering ? 0.04 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

// MARK: Bausteine

/// Kleines Zeichen „BETA“: graue Kapsel mit feinem Rand, Schrift in Großbuchstaben (nach Richards Bild, 14.12.2026:
/// etwa 36 × 14,5 pt, Schrift 10 pt fett, leicht gesperrt)
struct BetaZeichen: View {
    var body: some View {
        Text(L("Beta").uppercased())
            .font(.system(size: 10, weight: .bold))
            .tracking(0.6)
            .foregroundStyle(Color.primary.opacity(0.55))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(Color.primary.opacity(0.08)))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
            .fixedSize()
    }
}

/// Hauptschalter einer Seite: kleines blaues Zeichen, Name, Schalter.
struct MasterToggle: View {
    let pane: SettingsPane
    @Binding var isOn: Bool
    var info: String?
    /// Für Schalter ohne eigene Seite (Zwischenablage): eigener Titel und eigenes Symbol
    var titel: String? = nil
    var symbol: String? = nil

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                if symbol == nil, pane.symbol == JetztLaeuftIcon.name {
                    JetztLaeuftBalken().fill(pane.glyphTint).frame(width: 22, height: 22).frame(width: 16, height: 16)
                } else {
                    Image(systemName: symbol ?? pane.glyph)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(pane.glyphTint)
                        .frame(width: 16)
                }
                Text(titel ?? pane.title).font(.system(size: 13.5))
                if let info { InfoButton(info) }
            }
            Spacer(minLength: 8)
            KlackSwitch(isOn: $isOn)
        }
        .padding(.horizontal, SettingsTheme.rowPadding)
        .frame(minHeight: SettingsTheme.rowHeight)
    }
}

/// Auswahl als Kacheln mit kleiner Vorschau, darunter der Name (gewählt: blauer Rahmen, fett).
struct TilePicker<Value: Hashable, Preview: View>: View {
    @Binding var selection: Value
    let options: [(Value, String)]
    var dark = true
    @ViewBuilder let preview: (Value, Bool) -> Preview

    var body: some View {
        HStack(spacing: 8) {
            ForEach(options, id: \.0) { value, title in
                let on = value == selection
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { selection = value }
                } label: {
                    VStack(spacing: 6) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(dark ? Color.black : Color.primary.opacity(on ? 0.16 : 0.08))
                            preview(value, on)
                        }
                        .frame(height: 40)
                        .padding(3)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(on ? Color(nsColor: .controlAccentColor) : .clear, lineWidth: 2.5)
                        )
                        Text(title)
                            .font(.system(size: 12, weight: on ? .semibold : .regular))
                            .foregroundStyle(on ? .primary : .secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, SettingsTheme.rowPadding - 3)
        .padding(.vertical, 10)
    }
}

/// Vorschau eines Balkens für die Kacheln
private struct BarPreview: View {
    let style: String
    /// Beispielfarben eines Covers für „Farbig“ und „Verlauf“ (Jetzt läuft)
    static let cover = [Color(red: 0.2, green: 0.8, blue: 0.72), Color(red: 0.96, green: 0.62, blue: 0.45)]
    var body: some View {
        if style == "decibel" {
            DezibelPreview()
        } else {
            normal
        }
    }

    private var normal: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Color(white: 0.25))
            Capsule().fill(style == "accent" ? AnyShapeStyle(Color(nsColor: .controlAccentColor))
                           : style == "stylized" ? AnyShapeStyle(LinearGradient(colors: [Color(white: 0.55), .white], startPoint: .leading, endPoint: .trailing))
                           : style == "mono" ? AnyShapeStyle(Color(white: 0.56))
                           : style == "artwork" ? AnyShapeStyle(Self.cover[0])
                           : style == "gradient" ? AnyShapeStyle(LinearGradient(colors: Self.cover, startPoint: .leading, endPoint: .trailing))
                           : AnyShapeStyle(Color.white))
                .frame(width: 34)
                // „Leuchten“ wie im HUD: enger heller Schein und ein weiter weicher
                .shadow(color: style == "stylized" ? .white.opacity(0.9) : .clear, radius: 2)
                .shadow(color: style == "stylized" ? .white.opacity(0.5) : .clear, radius: 6)
        }
        .frame(width: 58, height: 4.5)
    }
}

/// Kachel „Dezibel“: läuft wie beim Vorbild alle 2 s durch grün (65 %), orange (85 %) und rot (voll)
private struct DezibelPreview: View {
    private static let werte = [0.65, 0.85, 1.0]
    @State private var i = 0

    var body: some View {
        DezibelBalken(level: Self.werte[i])
            .frame(width: 58, height: 4.5)
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(2))
                    i = (i + 1) % Self.werte.count
                }
            }
    }
}

/// Vorschau der Wellenform für die Kacheln (Jetzt läuft): sechs Striche, grau, in einer Farbe oder als Verlauf
private struct WellenPreview: View {
    let style: String
    private static let hoehen: [CGFloat] = [7, 14, 10, 17, 12, 6]
    var body: some View {
        let striche = HStack(spacing: 2.2) {
            ForEach(Self.hoehen.indices, id: \.self) { i in
                Capsule().frame(width: 3, height: Self.hoehen[i])
            }
        }
        if style == "gradient" {
            // Breite der sechs Striche samt Lücken, sonst hätte der Verlauf keine eigene Größe
            LinearGradient(colors: BarPreview.cover, startPoint: .leading, endPoint: .trailing)
                .frame(width: 6 * 3 + 5 * 2.2, height: 17)
                .mask(striche)
        } else {
            striche.foregroundStyle(style == "mono" ? Color(white: 0.56) : BarPreview.cover[0])
        }
    }
}

/// Kleine Überschrift über einer Reihe von Kacheln, wenn in einer Karte mehrere Reihen stehen
private struct KachelTitel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 13.5))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, SettingsTheme.rowPadding)
            .padding(.top, 11)
            .padding(.bottom, -2)
    }
}

private func seconds(_ v: Double) -> String {
    String(format: "%.1f s", v).replacingOccurrences(of: ".", with: ",")
}

// MARK: Bereiche

private struct GeneralPane: View {
    /// Wäre mit dieser Wahl Englisch aktiv?
    static func englisch(_ wahl: String) -> Bool { wahl == "en" || (wahl == "system" && !Sprache.systemDeutsch) }

    /// Nische beenden und gleich wieder öffnen (für den Sprachwechsel)
    static func neuStarten() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 0.8; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? p.run()
        NSApp.terminate(nil)
    }

    @AppStorage(Pref.expandOnHover) var expandOnHover = true
    @AppStorage(Pref.hoverDuration) var hoverDuration = 0.1
    @AppStorage(Pref.haptics) var haptics = true
    @AppStorage(Pref.animationTempo) var tempo = "fast"
    @AppStorage(Pref.outlineMode) var outline = "auto"
    @AppStorage(Pref.seitenWechsel) var seitenWechsel = "vertikal"
    @AppStorage(Pref.zweiNebeneinander) var zweiNebeneinander = true
    @AppStorage(Pref.oeffnenDritteln) var oeffnenDritteln = "beides"
    @AppStorage(Pref.hideInFullscreen) var hideInFullscreen = true
    @AppStorage(Pref.missionControlAusblenden) var missionControl = true
    @AppStorage(Pref.hideFromCapture) var hideFromCapture = false
    @AppStorage(Pref.displayChoice) var display = "builtin"
    @AppStorage(Pref.sprache) var sprache = "system"
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        SettingsPage {
            SettingsSection(note: loginError, noteColor: .red) {
                ToggleRow(L("Beim Anmelden öffnen"), isOn: $launchAtLogin)
                ToggleRow(L("Im Vollbild ausblenden"), isOn: $hideInFullscreen)
                ToggleRow(L("In Mission Control ausblenden"),
                          info: L("An: Öffnest du Mission Control, verschwindet die Notch sofort und geht dort auch nicht auf. Aus: Sie bleibt in Mission Control sichtbar und lässt sich öffnen."),
                          isOn: $missionControl)
                ToggleRow(L("In Aufnahmen ausblenden"), isOn: $hideFromCapture)
                PickerRow(L("Anzeigen auf"), selection: $display,
                          options: [("builtin", L("Integriertes Display")), ("main", L("Hauptbildschirm"))], menu: true)
            }
            // Sprache (Richard 11.12.2026): Standard wie der Mac; die Namen stehen in ihrer eigenen Sprache
            SettingsSection(L("Sprache")) {
                PickerRow(L("Sprache"), selection: $sprache,
                          options: [("system", L("Wie der Mac")), ("de", "Deutsch"), ("en", "English")], menu: true)
                if Sprache.englisch != Self.englisch(sprache) {
                    SettingsRow(L("Gilt nach einem Neustart von Nische")) {
                        Button(L("Jetzt neu starten")) { Self.neuStarten() }.buttonStyle(KlackButtonStyle())
                    }
                }
            }
            .onChange(of: launchAtLogin) { _, on in
                // Steht der Schalter schon wie das System (auch nach dem Zurücksetzen unten): nichts tun
                guard on != (SMAppService.mainApp.status == .enabled) else { return }
                do {
                    on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister()
                    loginError = nil
                } catch {
                    loginError = L("Klappt nur, wenn Nische im Ordner „Programme“ liegt.")
                    launchAtLogin = SMAppService.mainApp.status == .enabled
                }
            }

            SettingsSection(L("Animationen")) {
                // „Sofort“ ist raus (Richard 11.12.2026), nur noch Weich und Schnell
                TilePicker(selection: $tempo, options: [("smooth", L("Weich")), ("fast", L("Schnell"))], dark: false) { v, on in
                    Image(systemName: v == "smooth" ? "tortoise.fill" : "hare.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(on ? Color(nsColor: .controlAccentColor) : .secondary)
                }
            }

            SettingsSection(L("Verhalten")) {
                PickerRow(L("Heller Rand"), selection: $outline,
                          options: [("auto", L("Automatisch")), ("off", L("Aus")), ("on", L("Immer an"))], menu: true)
                ToggleRow(L("Haptik"), isOn: $haptics)
                ToggleRow(L("Zwei Funktionen nebeneinander"),
                          info: L("Laufen zwei Funktionen gerade (etwa Musik spielt und eine KI arbeitet), zeigt die offene Notch zuerst beide nebeneinander in einer kleinen Ansicht. Mit Wischen, Tab oder einem Klick auf eine Hälfte kommt jede groß."),
                          isOn: $zweiNebeneinander)
                if zweiNebeneinander {
                    PickerRow(L("Bei zwei Funktionen zugleich"),
                              info: L("Laufen zwei Funktionen, entscheidet die Stelle, an der du die Notch öffnest: links die linke Funktion groß, rechts die rechte groß, in der Mitte beide nebeneinander. „Links und rechts“ teilt nur in zwei Hälften, „Geteilt“ zeigt immer beide."),
                              selection: $oeffnenDritteln,
                              options: [("beides", L("Beides")), ("seiten", L("Links und rechts")), ("geteilt", L("Geteilt"))])
                }
                ToggleRow(L("Beim Darüberfahren öffnen"), isOn: $expandOnHover)
                if expandOnHover {
                    SliderRow(L("Verzögerung"), value: $hoverDuration, range: 0...1, step: 0.1, format: seconds)
                }
            }

            SettingsSection(L("Gesten")) {
                PickerRow(L("Seiten wechseln"), info: L("Nach unten wischen: Zur Seite wischen stellt auf Timer und Pomodoro die Zeit. Zur Seite wischen: Das wechselt immer die Seite, auch auf Timer und Pomodoro, die Zeit stellst du dort mit der Maus. Nach unten wischen dehnt die Notch dann nur, ohne Vibration und ohne Seitenwechsel."),
                          selection: $seitenWechsel,
                          options: [("vertikal", L("Nach unten wischen")), ("horizontal", L("Zur Seite wischen")), ("aus", L("Aus"))], menu: true)
            }
        }
    }
}

private struct AccessibilityNote: View {
    @State private var trusted = AXIsProcessTrusted()
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        Group {
            if !trusted {
                SettingsSection(note: "Ohne Freigabe zeigt macOS weiter seine eigene Anzeige.") {
                    SettingsRow(L("Bedienungshilfen")) {
                        Button(L("Erlauben")) {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }
                        .buttonStyle(KlackButtonStyle())
                    }
                }
            }
        }
        .onReceive(timer) { _ in trusted = AXIsProcessTrusted() }
    }
}

private struct BarStylePicker: View {
    @Binding var style: String
    /// Dritte Kachel: beim Ton „Dezibel“ statt „Leuchten“ (Richard 14.12.2026)
    var dritte: (String, String) = ("stylized", L("Leuchten"))
    var body: some View {
        TilePicker(selection: $style, options: [("white", L("Weiß")), ("accent", L("Akzent")), dritte]) { v, _ in
            BarPreview(style: v)
        }
    }
}

private struct DisplayPane: View {
    @AppStorage(Pref.enableBrightness) var enabled = true
    @AppStorage(Pref.brightnessDuration) var duration = 1.5
    @AppStorage(Pref.hudShowPercentage) var percentage = false
    @AppStorage(Pref.hudHideLabel) var hideLabel = false
    @AppStorage(Pref.brightnessStyle) var style = "white"
    @AppStorage(Pref.tastaturLichtMitBefehl) var tastatur = true
    @AppStorage(Pref.tastaturStil) var tastaturStil = "white"

    var body: some View {
        SettingsPage {
            AccessibilityNote()
            SettingsSection {
                MasterToggle(pane: .display, isOn: $enabled)
                if enabled {
                    SliderRow(L("Anzeigedauer"), value: $duration, range: 1...4, step: 0.5, format: seconds)
                    BarStylePicker(style: $style)
                    ToggleRow(L("Prozent"), isOn: $percentage)
                    ToggleRow(L("Name ausblenden"), isOn: $hideLabel)
                }
            }
            if enabled {
                // Tastaturlicht mit eigenem Balken (Richard 17.12.2026): Weiß, Akzent oder Leuchten
                SettingsSection(L("Tastatur")) {
                    ToggleRow(L("Tastaturlicht mit ⌘"), info: L("Hältst du ⌘ gedrückt, stellen die Helligkeitstasten die Beleuchtung der Tastatur ein statt die des Displays."), isOn: $tastatur)
                    if tastatur { BarStylePicker(style: $tastaturStil) }
                }
            }
        }
    }
}

private struct SoundPane: View {
    @AppStorage(Pref.enableVolume) var enabled = true
    @AppStorage(Pref.volumeDuration) var duration = 1.5
    @AppStorage(Pref.hudShowPercentage) var percentage = false
    @AppStorage(Pref.hudHideLabel) var hideLabel = false
    @AppStorage(Pref.volumeStyle) var style = "white"
    @AppStorage(Pref.soundIcon) var icon = "device"

    var body: some View {
        SettingsPage {
            AccessibilityNote()
            SettingsSection {
                MasterToggle(pane: .sound, isOn: $enabled)
                if enabled {
                    SliderRow(L("Anzeigedauer"), value: $duration, range: 1...4, step: 0.5, format: seconds)
                    BarStylePicker(style: $style, dritte: ("decibel", L("Dezibel")))
                    ToggleRow(L("Prozent"), isOn: $percentage)
                    ToggleRow(L("Name ausblenden"), isOn: $hideLabel)
                    TilePicker(selection: $icon, options: [("symbol", L("Symbol")), ("device", L("Gerät"))]) { v, _ in
                        if v == "symbol" {
                            Image(systemName: "speaker.wave.2.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                        } else {
                            GeraeteWechsel()
                        }
                    }
                }
            }
        }
    }
}

/// Kachel „Gerät“ (Ton): zeigt nacheinander mehrere Geräte (gemessen:
/// AirPods Pro, AirPods, AirPods Max im Wechsel, jeweils mit weichem Übergang)
private struct GeraeteWechsel: View {
    private static let geraete = ["airpodspro", "airpods.gen3", "airpodsmax", "beats.headphones", "homepod.fill", "hifispeaker.fill"]
    @State private var nr = 0
    private let takt = Timer.publish(every: 1.8, on: .main, in: .common).autoconnect()

    var body: some View {
        Image(systemName: Self.geraete[nr % Self.geraete.count])
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 24)
            .id(nr)
            .transition(.opacity.combined(with: .scale(scale: 0.85)).animation(.easeInOut(duration: 0.35)))
            .onReceive(takt) { _ in withAnimation(.easeInOut(duration: 0.35)) { nr += 1 } }
    }
}

private struct NowPlayingPane: View {
    @AppStorage(Pref.enableNowPlaying) var enabled = true
    @AppStorage(Pref.liveWaveform) var liveWave = true
    @AppStorage(Pref.trackPeek) var peek = true
    @AppStorage(Pref.trackPeekDauer) var peekDauer = 2.0
    @AppStorage(Pref.nowPlayingColor) var color = "artwork"
    @AppStorage(Pref.waveformColor) var wellenFarbe = "artwork"
    @AppStorage(Pref.hideWhenSourceFront) var hideFront = false
    @AppStorage(Pref.mediaSource) var source = "system"
    @AppStorage(Pref.seitenWechsel) var seitenWechsel = "vertikal"
    @AppStorage(Pref.swipeToSkip) var swipeToSkip = true

    /// „Jetzt läuft“, Apple Music, Spotify und, falls gewählt, die eigene App mit ihrem Namen
    private var quellen: [(String, String)] {
        var l = [("system", L("Jetzt läuft")), ("music", L("Apple Music")), ("spotify", L("Spotify"))]
        // Aus dem Wert dieser Zeile selbst, nicht noch einmal aus den Einstellungen gelesen: sonst blieb die
        // Zeile leer, wenn beide kurz auseinanderliefen
        if source.hasPrefix(MediaApp.eigenePraefix), source.count > MediaApp.eigenePraefix.count {
            l.append((source, MediaApp.name(String(source.dropFirst(MediaApp.eigenePraefix.count)))))
        }
        return l
    }

    private func appWaehlen() {
        let panel = NSOpenPanel()
        panel.title = L("App für die Wiedergabe")
        panel.prompt = L("Auswählen")
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.begin { antwort in
            guard antwort == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
            source = MediaApp.quelle(fuer: id)
        }
    }

    var body: some View {
        SettingsPage {
            SettingsSection {
                MasterToggle(pane: .nowPlaying, isOn: $enabled)
                if enabled {
                    PickerRow(L("Quelle"),
                              info: L("„Jetzt läuft“ zeigt, was das System gerade meldet, egal aus welcher App. Mit einer bestimmten App zeigt die Notch nur diese. „Andere App …“ nimmt jede App, die ihre Wiedergabe an macOS meldet (zum Beispiel IINA, VLC, Tidal oder einen Browser)."),
                              selection: $source, options: quellen, menu: true,
                              zusatz: [(L("Andere App …"), appWaehlen)])
                    // Ruhedauer und „Neben dem Titel“ sind fest: 3 s, das „E“ steht, wenn der Titel explicit ist
                    // (Richard 14.12.2026)
                    // Grau, eine Farbe des Covers oder ein Verlauf aus zwei Farben des Covers. Wellenform und
                    // Fortschrittsbalken einzeln, frei kombinierbar (Richard 11.12.2026)
                    // Titel und Kacheln je als ein Stück, sonst zieht die Karte eine Linie dazwischen
                    VStack(spacing: 0) {
                        KachelTitel(L("Wellenform"))
                        TilePicker(selection: $wellenFarbe, options: [("mono", L("Monochrom")), ("artwork", L("Farbig")), ("gradient", L("Verlauf"))]) { v, _ in
                            WellenPreview(style: v)
                        }
                    }
                    VStack(spacing: 0) {
                        KachelTitel(L("Fortschrittsbalken"))
                        TilePicker(selection: $color, options: [("mono", L("Monochrom")), ("artwork", L("Farbig")), ("gradient", L("Verlauf"))]) { v, _ in
                            BarPreview(style: v)
                        }
                    }
                    ToggleRow(L("Live-Wellenform"), isOn: $liveWave)
                        .help(L("Die Striche folgen dem Ton, der gerade läuft. macOS fragt einmal nach der Erlaubnis."))
                        .onChange(of: liveWave) { _, _ in LiveAudio.shared.neuStarten() }
                    ToggleRow(L("Bei offener App ausblenden"), isOn: $hideFront)
                    // Wechselt man die Seiten der offenen Notch schon zur Seite, ist die Geste vergeben
                    if seitenWechsel != "horizontal" {
                        ToggleRow(L("Zur Seite wischen wechselt den Song"), isOn: $swipeToSkip)
                    }
                }
            }
            // Erweiterung (Richard 11.12.2026): Unter der Notch erscheint kurz der Titel
            if enabled {
                SettingsSection(L("Erweiterung")) {
                    ToggleRow(L("Schnellvorschau"), info: L("Unter der Notch erscheint kurz eine Zeile mit Titel und Interpret, ohne dass du die Notch öffnest."), isOn: $peek)
                    if peek {
                        SliderRow(L("Vorschau-Dauer"), value: $peekDauer, range: 1...6, step: 1) { "\(Int($0)) s" }
                    }
                }
            }
        }
    }
}

/// Erklärung der Figuren der drei Punkte (Einstellungen → KI-Status)
struct PunkteErklaerung {
    let stand: Stand
    let titel: String
    let text: String
    static let alle: [PunkteErklaerung] = [
        .init(stand: .denkt, titel: L("Denkt"), text: L("Ein Lichtschein wandert über die Punkte: Die KI denkt nach oder schreibt.")),
        .init(stand: .werkzeug, titel: L("Arbeitet mit Werkzeugen"), text: L("Die Punkte drehen sich: Die KI führt Befehle aus, liest oder ändert Dateien.")),
        .init(stand: .wartet, titel: L("Wartet auf dich"), text: L("Großer Punkt mit kleinem Zeichen, das anklopft: eine Frage oder Freigabe.")),
        .init(stand: .fertig, titel: L("Fertig"), text: L("Die Punkte fließen zu einem weißen Punkt zusammen.")),
        .init(stand: .fehler, titel: L("Fehler"), text: L("Die Punkte geraten durcheinander und zucken.")),
        .init(stand: .limit, titel: L("Limit erreicht"), text: L("Die Punkte werden nach rechts kleiner und blasser.")),
    ]
}

struct AIPane: View {
    @AppStorage(Pref.aiEnabled) var enabled = true
    @AppStorage(Pref.aiNotifyDone) var done = true
    @AppStorage(Pref.aiNotifyWaiting) var waiting = true
    @AppStorage(Pref.aiNotifyError) var error = true
    @AppStorage(Pref.aiSound) var sound = false
    @AppStorage(Pref.aiAlertDuration) var alertDuration = 6.0
    @AppStorage(Pref.aiKeepAwake) var keepAwake = false
    @AppStorage(Pref.aiWachZugeklappt) var wachZugeklappt = true
    @State private var zugeklapptBereit = Zugeklappt.eingerichtet
    @AppStorage(Pref.aiLinks) var links = "symbol"
    @AppStorage(Pref.aiRechts) var rechts = "punkte"
    @AppStorage(Pref.aiFarbe) var farbe = "standard"
    @AppStorage(Pref.aiLimitGelb) var limitGelb = 75.0
    @AppStorage(Pref.aiLimitRot) var limitRot = 90.0
    @AppStorage(Pref.aiTonWartet) var tonWartet = L("Pop")
    @AppStorage(Pref.aiTonFertig) var tonFertig = L("Glass")
    @AppStorage(Pref.aiTonFehler) var tonFehler = L("Basso")

    private static let slotsLinks: [(String, String)] = KISlotArt.linksErlaubt.map { ($0.rawValue, $0.titel) }
    private static let slotsRechts: [(String, String)] = KISlotArt.rechtsErlaubt.map { ($0.rawValue, $0.titel) }
    private static let farben: [(String, String)] = KISlotFarbe.allCases.map { ($0.rawValue, $0.titel) }
    private static let toene: [(String, String)] = [("", L("Aus"))] + KITon.auswahl.map { ($0, $0) }
    /// Was die andere Seite schon zeigt, ist hier grau: keine Anzeige doppelt (Richard 11.12.2026).
    /// „Nichts“ darf auf beiden Seiten stehen. „Sitzung und Woche“ enthält beide Limits,
    /// darum sperrt es auch die einzelnen und umgekehrt.
    static func belegt(_ andere: String) -> Set<String> {
        switch KISlotArt(rawValue: andere) {
        case .nichts?, nil: []
        case .beide?: ["beide", "sitzung", "woche"]
        case .sitzung?, .woche?: [andere, "beide"]
        default: [andere]
        }
    }

    /// Alte Werte, die es auf dieser Seite nicht mehr gibt, zeigt die Auswahl als die Voreinstellung
    private var linksWahl: Binding<String> { Binding(get: { KISlotArt.links.rawValue }, set: { links = $0 }) }
    private var rechtsWahl: Binding<String> { Binding(get: { KISlotArt.rechts.rawValue }, set: { rechts = $0 }) }

    static var fremdeHooks: Bool {
        (try? String(contentsOf: TerminalSitzungen.einstellungen, encoding: .utf8))?.contains("threepoint\" --hook") ?? false
    }

    /// „Auch zugeklappt“ ist nur an, wenn es auch eingerichtet ist. Beim ersten Einschalten fragt macOS einmal
    /// nach dem Passwort (legt die Regel an, siehe Zugeklappt); bricht man ab, bleibt der Schalter aus.
    private var zugeklappt: Binding<Bool> {
        Binding(get: { wachZugeklappt && zugeklapptBereit }, set: { an in
            if an, !Zugeklappt.eingerichtet { _ = Zugeklappt.einrichten() }
            zugeklapptBereit = Zugeklappt.eingerichtet
            wachZugeklappt = an && zugeklapptBereit
        })
    }

    var body: some View {
        SettingsPage {
            SettingsSection {
                MasterToggle(pane: .ai, isOn: $enabled)
                if enabled {
                    SliderRow(L("Anzeigedauer"), value: $alertDuration, range: 3...15, step: 1) { "\(Int($0)) s" }
                    ToggleRow(L("Mac wach halten"), info: L("Solange eine KI arbeitet, geht der Mac nicht in den Ruhezustand. Auch in der geöffneten Notch umschaltbar."), isOn: $keepAwake)
                    if keepAwake {
                        ToggleRow(L("Auch zugeklappt"),
                                  info: L("Das MacBook arbeitet weiter, wenn du es zuklappst, solange eine KI arbeitet. Danach schläft es wieder normal. Unter 10 %% Akku ohne Netzteil schläft es trotzdem. Achtung: zugeklappt in der Tasche kann es warm werden.\n\nBeim ersten Einschalten fragt macOS einmal nach deinem Passwort, weil nur der Administrator den Schlaf beim Zuklappen abschalten kann."),
                                  isOn: zugeklappt)
                    }
                }
            }
            if enabled {
                // Eine Farbe für beide Seiten; was eine Seite zeigt, ist bei der anderen grau
                SettingsSection(L("Aussehen")) {
                    // Symbole links, Limits und Arbeitszeit rechts (Richard 14.12.2026)
                    PickerRow(L("Linke Seite"), selection: linksWahl, options: Self.slotsLinks, menu: true, gesperrt: Self.belegt(KISlotArt.rechts.rawValue))
                    PickerRow(L("Rechte Seite"), selection: rechtsWahl, options: Self.slotsRechts, menu: true, gesperrt: Self.belegt(KISlotArt.links.rawValue))
                    PickerRow(L("Farbe"), info: L("Dynamisch: Limits wechseln mit der Auslastung die Farbe, das KI-Zeichen steht in seiner eigenen Farbe. Farbe der KI: alles in der Farbe der KI. Weiß: alles weiß. Akzentfarbe: alles in der Akzentfarbe aus den Systemeinstellungen."),
                              selection: $farbe, options: Self.farben, menu: true)
                    // Grenzen selbst einstellen (Richard 11.12.2026); Rot liegt nie unter Gelb
                    if farbe == KISlotFarbe.standard.rawValue {
                        SliderRow(L("Gelb ab"), value: $limitGelb, range: 5...95, step: 5) { "\(Int($0)) %" }
                            .onChange(of: limitGelb) { _, g in if limitRot < g + 5 { limitRot = g + 5 } }
                        SliderRow(L("Rot ab"), value: $limitRot, range: 10...100, step: 5) { "\(Int($0)) %" }
                            .onChange(of: limitRot) { _, r in if limitGelb > r - 5 { limitGelb = r - 5 } }
                    }
                }
                SettingsSection(L("Was die Punkte bedeuten")) {
                    ForEach(PunkteErklaerung.alle, id: \.titel) { e in
                        SettingsRow(e.titel, info: e.text) {
                            PunkteStandView(stand: e.stand, hoehe: 15)
                                .padding(.horizontal, 8).padding(.vertical, 5)
                                .background(Capsule().fill(Color.black))
                        }
                    }
                }
            }
            KISprechenAbschnitt()
            if enabled {
                SettingsSection(L("Töne")) {
                    ToggleRow(L("Töne"), isOn: $sound)
                    if sound {
                        PickerRow(L("Wartet auf dich"), abspielen: { NSSound(named: tonWartet)?.play() }, selection: $tonWartet, options: Self.toene, menu: true)
                            .onChange(of: tonWartet) { _, n in NSSound(named: n)?.play() }
                        PickerRow(L("Fertig"), abspielen: { NSSound(named: tonFertig)?.play() }, selection: $tonFertig, options: Self.toene, menu: true)
                            .onChange(of: tonFertig) { _, n in NSSound(named: n)?.play() }
                        PickerRow(L("Fehler oder Limit"), abspielen: { NSSound(named: tonFehler)?.play() }, selection: $tonFehler, options: Self.toene, menu: true)
                            .onChange(of: tonFehler) { _, n in NSSound(named: n)?.play() }
                    }
                }
                SettingsSection(L("Melden")) {
                    ToggleRow(L("Wartet"), isOn: $waiting)
                    ToggleRow(L("Fertig"), isOn: $done)
                    ToggleRow(L("Fehler"), isOn: $error)
                }
                // Ganz unten: jede KI einzeln an, aus oder mit eigener Anzeige (Richard 20.12.2026)
                KIEinzelnAbschnitt()
            }
        }
        // Vorschau in der Notch, solange diese Seite zu sehen ist; jede Änderung erscheint dort sofort
        .onAppear { vorschau(true) }
        .onDisappear { vorschau(false) }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { n in
            if (n.object as? NSWindow)?.title == "Nische" { vorschau(false) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { n in
            if (n.object as? NSWindow)?.title == "Nische" { vorschau(true) }
        }
        .onChange(of: [links, rechts, farbe]) { _, _ in
            // Die allgemeine Anzeige verstellt: Die Vorschau zeigt wieder sie, nicht mehr die zuletzt verstellte KI
            AppDelegate.shared?.model.agents.einstellungGeaendert(zeigen: nil)
            AppDelegate.shared?.model.update()
        }
    }

    private func vorschau(_ an: Bool) {
        AppDelegate.shared?.model.kiVorschau(an)
    }
}


private struct BatteryPane: View {
    @AppStorage(Pref.enableBattery) var enabled = true
    @AppStorage(Pref.hideBatteryPercentage) var hidePercent = false
    @AppStorage(Pref.hideBatteryLabel) var hideLabel = false
    @AppStorage(Pref.warnOnLowBattery) var warn = true
    @AppStorage(Pref.lowBatteryThreshold) var threshold = 20.0
    @AppStorage(Pref.playSoundOnLowBattery) var sound = false

    var body: some View {
        SettingsPage {
            SettingsSection {
                MasterToggle(pane: .battery, isOn: $enabled)
                if enabled {
                    ToggleRow(L("Prozent ausblenden"), isOn: $hidePercent)
                    ToggleRow(L("Name ausblenden"), isOn: $hideLabel)
                }
            }
            if enabled {
                SettingsSection(L("Schwacher Akku")) {
                    ToggleRow(L("Warnen"), isOn: $warn)
                    if warn {
                        SliderRow(L("Schwelle"), value: $threshold, range: 5...50, step: 5) { "\(Int($0)) %" }
                        ToggleRow(L("Ton"), abspielen: { NSSound(named: "Funk")?.play() }, isOn: $sound)
                    }
                }
            }
        }
    }
}

private struct ConnectivityPane: View {
    @AppStorage(Pref.enableConnectivity) var enabled = true
    @AppStorage(Pref.connectivityDuration) var duration = 5.0
    @AppStorage(Pref.connectivityStyle) var style = "3d"
    @AppStorage(Pref.connectivityWarn) var warn = true
    @AppStorage(Pref.connectivityThreshold) var threshold = 20.0

    var body: some View {
        SettingsPage {
            SettingsSection {
                MasterToggle(pane: .connectivity, isOn: $enabled)
                if enabled {
                    SliderRow(L("Anzeigedauer"), value: $duration, range: 1...8, step: 0.5, format: seconds)
                    ToggleRow(L("Bei schwachem Akku warnen"), isOn: $warn)
                    if warn {
                        SliderRow(L("Schwelle"), value: $threshold, range: 5...50, step: 5) { "\(Int($0)) %" }
                    }
                    TilePicker(selection: $style, options: [("3d", L("3D-Modell")), ("symbol", L("Symbol"))]) { v, _ in
                        if v == "3d", let u = AirPodsVideo.url(produkt: "0x2027", art: .pro) {
                            SchleifenVideo(url: u).frame(width: 34, height: 34)
                        } else if v == "3d" {
                            AirPods3D(art: .pro).frame(width: 34, height: 26)
                        } else {
                            Image(systemName: "airpodspro")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                    }
                }
            }
        }
    }
}

/// Sperrbildschirm und Weiteres auf einer Seite (Richard 09.12.2026)
/// „Erweitert“: Fokus, Downloads und Sperrbildschirm untereinander auf einer Seite (Richard 11.12.2026)
private struct ErweitertPane: View {
    var body: some View {
        SettingsPage {
            FocusPane()
            DownloadsPane()
            ZwischenablagePane()
            LockScreenPane()
        }
    }
}

/// Kopieren in der Notch anzeigen (Richard 12.12.2026)
private struct ZwischenablagePane: View {
    @AppStorage(Pref.zwischenablageAnzeige) var an = true

    var body: some View {
        // Wie Downloads und die anderen: blaues Symbol, Name, Schalter (Richard 14.12.2026)
        SettingsSection {
            MasterToggle(pane: .erweitert, isOn: $an,
                         info: L("Kopierst du etwas (⌘C oder Kopieren im Menü), zeigt die Notch kurz links die Zwischenablage und rechts einen kleinen Haken. Passwörter aus Passwortmanagern zeigt sie nicht an."),
                         titel: L("Zwischenablage"), symbol: "doc.on.clipboard")
        }
    }
}

private struct FocusPane: View {
    @AppStorage(Pref.enableFocus) var enabled = true
    @AppStorage(Pref.focusDuration) var duration = 5.0
    @AppStorage(Pref.focusShowName) var showName = false

    var body: some View {
        Group {
            SettingsSection {
                MasterToggle(pane: .focus, isOn: $enabled)
                if enabled {
                    SliderRow(L("Anzeigedauer"), value: $duration, range: 1...8, step: 0.5, format: seconds)
                    ToggleRow(L("Name des Fokus zeigen"), isOn: $showName)
                }
            }
        }
    }
}

private struct LockScreenPane: View {
    @AppStorage(Pref.enableLockScreen) var enabled = true
    @AppStorage(Pref.lockSound) var tonSperren = true
    @AppStorage(Pref.unlockSound) var tonEntsperren = true

    var body: some View {
        Group {
            SettingsSection {
                MasterToggle(pane: .lockScreen, isOn: $enabled)
                if enabled {
                    // Sperr- und Entsperrton einzeln (Richard 17.12.2026, vorher ein gemeinsamer Schalter),
                    // jeder Knopf spielt seinen Ton zur Probe
                    ToggleRow(L("Ton beim Sperren"), abspielen: { SperrTon.sperren() }, isOn: $tonSperren)
                    ToggleRow(L("Ton beim Entsperren"), abspielen: { SperrTon.entsperren() }, isOn: $tonEntsperren)
                }
            }
        }
    }
}

/// Timer: Ton, Lautstärke und wie lange er klingelt (Richard 09.12.2026)
private struct TimerPane: View {
    @AppStorage(Pref.timerAn) var enabled = true
    @AppStorage(Pref.timerTon) var ton = L("Glass")
    @AppStorage(Pref.timerWiederholen) var wiederholen = true
    @AppStorage(Pref.timerKlingelDauer) var klingelDauer = 30.0
    @AppStorage(Pref.pomodoroAn) var pomodoro = false
    @AppStorage(Pref.pomodoroAutomatisch) var pomodoroAuto = false
    @AppStorage(Pref.stoppuhrAn) var stoppuhr = true
    @AppStorage(Pref.stoppuhrRunden) var stoppuhrRunden = false
    @AppStorage(Pref.timerNurMinuten) var timerMinuten = false

    /// „Stumm“, „Wiedergabe stoppen“ (wie beim iPhone), die Töne des Systems und, falls gewählt, der eigene Ton
    private var toene: [(String, String)] {
        var l = [("", L("Stumm")), (NischeTimer.tonStopp, L("Wiedergabe stoppen"))] + KITon.auswahl.map { ($0, $0) }
        if ton.hasPrefix(NischeTimer.eigenerPraefix) {
            l.append((ton, ((String(ton.dropFirst(NischeTimer.eigenerPraefix.count)) as NSString).lastPathComponent as NSString).deletingPathExtension))
        }
        return l
    }
    /// Spielt ein Ton (nicht stumm, nicht „Wiedergabe stoppen“)?
    private var klingt: Bool { !ton.isEmpty && ton != NischeTimer.tonStopp }

    private func tonWaehlen() {
        let panel = NSOpenPanel()
        panel.title = L("Eigener Klingelton")
        panel.prompt = L("Auswählen")
        panel.allowedContentTypes = [.audio]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.begin { antwort in
            guard antwort == .OK, let url = panel.url else { return }
            if let wert = NischeTimer.eigenenTonSetzen(url) { ton = wert } else { NSSound.beep() }
        }
    }

    var body: some View {
        SettingsPage {
            SettingsSection {
                MasterToggle(pane: .timer, isOn: $enabled)
            }
            if enabled {
                SettingsSection(L("Anzeige")) {
                    ToggleRow(L("Nur Minuten"), info: L("In der kleinen Notch steht die Restzeit von Timer und Pomodoro ohne Sekunden da: 15m statt 14:59, ab einer Stunde 1h 12m. Geöffnet siehst du weiter die Sekunden."), isOn: $timerMinuten)
                }
                SettingsSection(L("Pomodoro")) {
                    ToggleRow(L("Pomodoro-Timer"), info: L("Pomodoro teilt sich die Seite mit dem Timer: Der runde Knopf neben „Starten“ wechselt hin, derselbe Knopf, dann mit dem Timer-Symbol, wieder zurück. Beim Wechsel bleibt die gestellte Zeit stehen, sie gilt für beide; dazu kommen Pause und Sitzungen links und rechts neben der Kamera. Nach jeder Sitzung und jeder Pause klingelt es, bis du weiter drückst; erst dann beginnt die Pause bzw. die nächste Sitzung. Nach der letzten Sitzung klingelt es wie beim normalen Timer."), isOn: $pomodoro)
                    if pomodoro {
                        ToggleRow(L("Automatisch weiter"), info: L("Pause und nächste Sitzung beginnen von selbst, jeweils mit einem kurzen Ton. Aus: Es klingelt, bis du weiter drückst (▶ in der Notch); X stellt nur den Ton ab, die nächste Phase wartet weiter. Ist niemand da, hört das Klingeln nach 10 Minuten auf."), isOn: $pomodoroAuto)
                    }
                }
                SettingsSection(L("Stoppuhr")) {
                    ToggleRow(L("Stoppuhr"), info: L("Ein runder Knopf mit Stoppuhr neben „Starten“ öffnet eine Stoppuhr wie in der Uhr-App: rechts Start und Stopp, links Zurück. Läuft sie, steht sie klein in der Notch. Aus: Knopf und Stoppuhr sind weg."), isOn: $stoppuhr)
                    if stoppuhr {
                        ToggleRow(L("Runden"), info: L("Beim Laufen heißt der linke Knopf „Runde“ und misst eine Runde, über den Knöpfen stehen die laufende und die letzte Runde. Angehalten setzt er wie gewohnt zurück."), isOn: $stoppuhrRunden)
                    }
                }
                SettingsSection(L("Klingeln")) {
                    PickerRow(L("Ton"),
                              info: L("„Wiedergabe stoppen“ klingelt nicht, sondern hält an, was gerade läuft (Musik, Podcast, Video), wie beim Timer des iPhones. „Eigener Ton …“ nimmt eine Tondatei von dir (MP3, M4A, WAV, AIFF)."),
                              abspielen: klingt ? { NischeTimer.klingeln() } : nil,
                              selection: $ton, options: toene, menu: true,
                              zusatz: [(L("Eigener Ton …"), tonWaehlen)])
                        .onChange(of: ton) { _, n in NischeTimer.shared.vorschauStoppen(); NischeTimer.klingeln(n) }
                    if klingt {
                        ToggleRow(L("Wiederholen, bis gestoppt"), isOn: $wiederholen)
                        if wiederholen {
                            SliderRow(L("Höchstens"), value: $klingelDauer, range: 10...120, step: 10) { "\(Int($0)) s" }
                        }
                    }
                }
            }
        }
        .onDisappear { NischeTimer.shared.vorschauStoppen() }
    }
}

private struct DownloadsPane: View {
    @AppStorage(Pref.downloadsAn) var enabled = true
    @AppStorage(Pref.downloadFarbe) var farbe = "weiss"
    @AppStorage(Pref.downloadQuelleFarbe) var nachQuelle = true
    @AppStorage(Pref.downloadRestzeit) var restzeit = true
    @AppStorage(Pref.downloadRestKlein) var restKlein = false
    @State private var ordner = DownloadWaechter.eigeneOrdner

    var body: some View {
        Group {
            SettingsSection {
                MasterToggle(pane: .downloads, isOn: $enabled,
                             info: L("Lädt der Browser etwas in einen der Ordner unten (Safari, Chrome, Arc, Ardia, Helium …), zeigt die Notch es wie AirDrop beim iPhone: links das Download-Symbol, rechts ein Ring, der sich füllt, am Ende ein weißer Haken. Offen: Name, Größe und Tempo, Stopp bricht ab, Klick zeigt die fertige Datei im Finder.\n\nDie Notch zeigt, was in den Ordner Downloads geladen wird, dazu in die Ordner, die du darunter hinzufügst."))
                // Die Ordner stehen direkt beim Schalter, in derselben Karte (Richard 11.12.2026)
                if enabled {
                    // Downloads gilt immer und steht nicht in der Liste, nur selbst hinzugefügte Ordner
                    ForEach(ordner, id: \.path) { u in
                        SettingsRow(FileManager.default.displayName(atPath: u.path), subtitle: Self.kurz(u)) {
                            Button(L("Entfernen")) { setzen(ordner.filter { $0 != u }) }
                        }
                    }
                    SettingsRow(L("Ordner hinzufügen")) {
                        Button(L("Auswählen …")) { waehlen() }
                    }
                    // Symbol und Ring in der Notch, in derselben Karte (Richard 14.12.2026)
                    // Restzeit (Richard 19.12.2026): an als Vorgabe, klein in der Notch als Option
                    ToggleRow(L("Restzeit"), info: L("Neben Größe und Tempo steht, wie lange der Download noch braucht. Die Angabe ist ruhig gerechnet: Sie springt nicht mit jeder Schwankung des Tempos, sondern zählt herunter und korrigiert sich erst, wenn sich das Tempo wirklich geändert hat. Steht der Download oder ist die Größe unbekannt, steht keine Zeit da."), isOn: $restzeit)
                    if restzeit {
                        ToggleRow(L("Restzeit in der kleinen Notch"), info: L("Braucht ein Download noch länger als 2 Minuten, stehen in der kleinen Notch rechts die Minuten (36m, ab einer Stunde 1h 05m) und links der Ring. Darunter bleibt es bei Symbol und Ring."), isOn: $restKlein)
                    }
                    PickerRow(L("Farbe"), selection: $farbe, options: [("weiss", L("Weiß")), ("akzent", L("Akzentfarbe"))])
                    ToggleRow(L("Farbe der Website"), info: L("Lädst du etwas von TikTok, YouTube, Instagram, Spotify oder Apple Music, auch über Download-Seiten wie ssstik oder y2mate, färben sich Symbol und Ring in deren Farbe: TikTok türkis, YouTube rot, Instagram lila, Spotify grün, Apple Music weiß. Sonst gilt die Farbe darüber."), isOn: $nachQuelle)
                }
            }
        }
    }

    /// Pfad mit „~“ für den Benutzerordner
    private static func kurz(_ u: URL) -> String {
        (u.path as NSString).abbreviatingWithTildeInPath
    }

    private func setzen(_ l: [URL]) {
        DownloadWaechter.ordnerSetzen(l)
        ordner = DownloadWaechter.eigeneOrdner
    }

    private func waehlen() {
        let panel = NSOpenPanel()
        panel.title = L("Ordner für Downloads")
        panel.prompt = L("Auswählen")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = true
        panel.begin { antwort in
            guard antwort == .OK, !panel.urls.isEmpty else { return }
            setzen(ordner + panel.urls)
        }
    }
}

/// Kalender (Richard 10.12.2026): oben Kalender, Zeit vor Termin, Töne, Farbe,
/// Verhalten und Ansicht; dann „Zeit zu gehen“; was die kleine Anzeige links und rechts zeigt; die Liste der
/// Kalender je mit „Beide / Live-Aktivität / Große Ansicht“. Die Schnellvorschau ist weg (Richard 11.12.2026).
private struct CalendarPane: View {
    @ObservedObject private var standort = Standort.shared
    @AppStorage(Pref.enableCalendar) var enabled = true
    @AppStorage(Pref.timeBeforeEvent) var before = 15.0
    @AppStorage(Pref.calendarSound) var sound = false
    @AppStorage(Pref.useCalendarColor) var color = true
    @AppStorage(Pref.calendarWeather) var wetter = false
    @AppStorage(Pref.calendarIndicators) var markierungen = false
    @AppStorage(Pref.calendarMonthAlways) var monat = false
    @AppStorage(Pref.leaveNotify) var losgehen = false
    @AppStorage(Pref.leaveBuffer) var puffer = 10.0
    @AppStorage(Pref.leaveDuration) var meldeDauer = 8.0
    @AppStorage(Pref.leaveSound) var losTon = true
    @AppStorage(Pref.leaveTransport) var verkehr = "drive"
    @AppStorage(Pref.calendarLinks) var links = "name"
    @AppStorage(Pref.calendarRechts) var rechts = "rest"
    @AppStorage(Pref.kalenderNurMinuten) var nurMinuten = false

    private static let slotsLinks: [(String, String)] = KalenderSlot.linksErlaubt.map { ($0.rawValue, $0.titel) }
    private static let slotsRechts: [(String, String)] = KalenderSlot.rechtsErlaubt.map { ($0.rawValue, $0.titel) }
    private var linksWahl: Binding<String> { Binding(get: { KalenderSlot.links.rawValue }, set: { links = $0 }) }
    private var rechtsWahl: Binding<String> { Binding(get: { KalenderSlot.rechts.rawValue }, set: { rechts = $0 }) }

    var body: some View {
        SettingsPage {
            SettingsSection {
                MasterToggle(pane: .calendar, isOn: $enabled)
                if enabled {
                    SliderRow(L("Zeit vor Termin"), value: $before, range: 5...30, step: 5) { "\(Int($0)) m" }
                    KalenderTonZeile(title: L("Ton bei Kalendertermin"), isOn: $sound) { KalenderTon.termin() }
                    ToggleRow(L("Kalenderfarbe verwenden"), isOn: $color)
                    ToggleRow(L("Wetter an leeren Tagen"), isOn: $wetter)
                    ToggleRow(L("Terminmarkierungen"), isOn: $markierungen)
                    ToggleRow(L("Immer Monatsansicht"), isOn: $monat)
                }
            }
            if enabled {
                SettingsSection {
                    // Pfeil der Ortungsdienste hinter dem Text; Klick fragt oder öffnet die Systemeinstellungen
                    KalenderTonZeile(title: L("Melden, wenn du losmusst"), isOn: $losgehen,
                                     symbol: standort.verweigert ? "location.slash.fill" : "location.fill",
                                     farbe: standort.verweigert ? .orange : Color.secondary.opacity(0.8),
                                     hilfe: standort.verweigert ? L("Ortung ist aus: Systemeinstellungen öffnen") : L("Ortungsdienste")) {
                        standort.einstellungenOeffnen()
                    }
                    if losgehen {
                        SliderRow(L("Puffer"), value: $puffer, range: 5...15, step: 1) { "\(Int($0)) m" }
                        SliderRow(L("Dauer der Meldung"), value: $meldeDauer, range: 2...10, step: 1) { "\(Int($0)) s" }
                        KalenderTonZeile(title: L("Ton bei Meldung"), isOn: $losTon) { KalenderTon.losgehen() }
                        TilePicker(selection: $verkehr, options: [("drive", L("Auto")), ("walk", L("Zu Fuß")), ("transit", L("ÖPNV"))],
                                   dark: false) { v, an in
                            Image(systemName: Losgehen.symbol(v))
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(an ? Color(nsColor: .controlAccentColor) : .secondary)
                        }
                    }
                }
                // Kleine Anzeige vor und während eines Termins: je Seite wählbar (Richard 11.12.2026)
                SettingsSection(L("Anzeige in der Notch"),
                                info: L("Vor und während eines Termins zeigt die Notch links und rechts, was du hier wählst. „Uhrzeit“ ist vor dem Termin der Beginn, danach das Ende. „Restzeit“ läuft rückwärts: erst bis zum Beginn, dann bis zum Ende.")) {
                    // Name oder Symbol links, Zeiten rechts (Richard 14.12.2026)
                    PickerRow(L("Linke Seite"), selection: linksWahl, options: Self.slotsLinks, menu: true)
                    PickerRow(L("Rechte Seite"), selection: rechtsWahl, options: Self.slotsRechts, menu: true)
                    ToggleRow(L("Restzeit nur in Minuten"), info: L("In der kleinen Notch steht die Restzeit bis zum Beginn oder Ende ohne Sekunden da: 15m statt 14:59, ab einer Stunde 1h 12m."), isOn: $nurMinuten)
                }
                KalenderListe()
            }
        }
        .onChange(of: wetter) { _, an in if an { Standort.shared.anfordern(); KalenderWetter.shared.auffrischen() } }
        .onChange(of: losgehen) { _, an in if an { Standort.shared.anfordern() } }
    }

}

/// Schalter mit kleinem Abspielknopf hinter dem Text (Ton vorhören)
private struct KalenderTonZeile: View {
    let title: String
    @Binding var isOn: Bool
    var symbol = "play.circle.fill"
    var farbe = Color.secondary.opacity(0.8)
    var hilfe = L("Vorhören")
    let vorhoeren: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Text(title).font(.system(size: 13.5))
                Button(action: vorhoeren) {
                    Image(systemName: symbol)
                        .font(.system(size: symbol == "play.circle.fill" ? 13 : 11.5, weight: .semibold))
                        .foregroundStyle(farbe)
                }
                .buttonStyle(.plain)
                .help(hilfe)
                .accessibilityLabel(hilfe)
            }
            Spacer(minLength: 8)
            KlackSwitch(isOn: $isOn).accessibilityLabel(title)
        }
        .padding(.horizontal, SettingsTheme.rowPadding)
        .frame(minHeight: SettingsTheme.rowHeight)
    }
}

/// „Calendars“: jeder Kalender mit Haken in seiner Farbe, Name (abonniert: Funkwellen, Geburtstage: Geschenk)
/// und Auswahl, wo seine Termine erscheinen
private struct KalenderListe: View {
    @ObservedObject private var dienst: CalendarService
    @State private var aus = CalendarService.ausgeschaltet()
    @State private var modi: [String: String] = (UserDefaults.standard.dictionary(forKey: Pref.calendarModes) as? [String: String]) ?? [:]

    init() { _dienst = ObservedObject(wrappedValue: CalendarService.shared ?? CalendarService()) }

    var body: some View {
        if !dienst.kalender.isEmpty {
            SettingsSection(L("Kalender")) {
                ForEach(dienst.kalender) { k in zeile(k) }
            }
        }
    }

    private func zeile(_ k: CalendarService.Kalender) -> some View {
        let an = !aus.contains(k.id)
        return HStack(spacing: 10) {
            Button {
                CalendarService.setze(!an, fuer: k.id)
                aus = CalendarService.ausgeschaltet()
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .fill(an ? k.color : Color.primary.opacity(0.12))
                    if an {
                        Image(systemName: "checkmark").font(.system(size: 9.5, weight: .bold)).foregroundStyle(.white)
                    }
                }
                .frame(width: 16, height: 16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(k.title)
            .accessibilityValue(an ? L("An") : L("Aus"))
            HStack(spacing: 6) {
                Text(k.title).font(.system(size: 13.5)).lineLimit(1)
                if k.abonniert {
                    Image(systemName: "dot.radiowaves.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                } else if k.geburtstage {
                    Image(systemName: "gift.fill").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            PopupValue(selection: Binding(get: { modi[k.id] ?? "both" }, set: { m in
                modi[k.id] = m
                CalendarService.setzeModus(m, fuer: k.id)
            }), options: [("both", L("Beide")), ("live", L("Live-Aktivität")), ("expanded", L("Große Ansicht"))], trennerNach: 0)
            .disabled(!an)
        }
        .padding(.horizontal, SettingsTheme.rowPadding)
        .frame(minHeight: SettingsTheme.rowHeight)
    }
}
