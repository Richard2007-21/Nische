import SwiftUI
import AppKit
import ServiceManagement
import UniformTypeIdentifiers

// MARK: Fenster

/// Einstellungen wie bei Alcove (gemessen, siehe Vorlage.md): Seitenleiste mit Gruppen, Karten,
/// Kacheln mit Vorschau statt Segmentschaltern. Bausteine aus BarDrop.
enum SettingsWindowFactory {
    static let size = NSSize(width: 620, height: 690)

    static func make() -> NSWindow {
        let window = SettingsNSWindow(contentRect: NSRect(origin: .zero, size: size),
                                      styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                                      backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        window.title = "Nische"
        // Leere Symbolleiste (ohne Glas-Leiste): höhere Titelleiste, die Ampel sitzt wie bei Alcove auf Höhe der Überschrift
        window.toolbar = NSToolbar(identifier: "NischeSettings")
        // Ab macOS 26 kompakt: Ampel aus Liquid Glass wie in BarDrop
        if #available(macOS 26.0, *) { window.toolbarStyle = .unifiedCompact } else { window.toolbarStyle = .unified }
        // Wie bei Alcove alle drei Knöpfe; Vergrößern ist ausgegraut (feste Größe)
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
    case general, funktionen, battery, connectivity, focus, display, sound, nowPlaying, calendar, timer, downloads, ai, lockScreen, dictation, plugins, erweitert, ueber
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "Allgemein"
        case .funktionen: "Funktionen"
        case .battery: "Akku"
        case .connectivity: "Kopfhörer"
        case .focus: "Fokus"
        case .calendar: "Kalender"
        case .timer: "Timer"
        case .downloads: "Downloads"
        case .display: "Display"
        case .sound: "Ton"
        case .nowPlaying: "Jetzt läuft"
        case .ai: "KI-Status"
        case .lockScreen: "Sperrbildschirm"
        case .dictation: "Diktat"
        case .plugins: "Plugins"
        case .erweitert: "Erweitert"
        case .ueber: "Über Nische"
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
        case .plugins: Color(red: 0.36, green: 0.72, blue: 0.42)
        case .erweitert: Color(white: 0.45)
        case .ueber: Color(white: 0.5)
        }
    }

    /// Seiten in der Seitenleiste, von oben nach unten: oben groß die Seiten, die man öfter braucht …
    static let seitenleiste: [SettingsPane] = [
        .general, .funktionen, .nowPlaying, .calendar, .ai, .dictation, .plugins,
    ]
    /// … darunter klein unter „Erweitert“ die kleinen Anzeigen, die man einmal einstellt
    /// (Richard 11.12.2026: „mehrere Punkte unter Erweitert, nur ganz klein angezeigt, z. B. Sperrbildschirm“)
    static let erweiterteSeiten: [SettingsPane] = [
        .battery, .connectivity, .display, .sound, .focus, .timer, .downloads, .lockScreen,
    ]

    /// Eintrag in der Seitenleiste: „Erweitert“ gibt es nicht mehr, dort lag nur noch der Sperrbildschirm
    var leiste: SettingsPane { self == .erweitert ? .lockScreen : self }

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

/// Uhr wie bei Alcove: hellgraue Kachel, schwarze Zeiger und ein orangefarbener Sekundenzeiger, zeigt die echte Uhrzeit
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
        // Ohne Scrollen (Richard 09.12.2026). Oben groß die Hauptseiten, darunter klein die Gruppe „Erweitert“
        // (Richard 11.12.2026). Plugins stehen nicht einzeln in der Leiste: Ihre Seiten öffnet man aus der Liste unter „Plugins“.
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SettingsPane.seitenleiste) { row($0) }
            Text("Erweitert")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 9)
                .padding(.top, 14)
                .padding(.bottom, 3)
            VStack(alignment: .leading, spacing: 1) {
                ForEach(SettingsPane.erweiterteSeiten) { row($0, klein: true) }
            }
            Spacer(minLength: 0)
            // Ganz unten wie bei BarDrop (Richard 09.12.2026)
            row(.ueber)
        }
        .padding(.horizontal, 12)
        .padding(.top, 46)
        .padding(.bottom, 14)
    }

    private func row(_ item: SettingsPane, klein: Bool = false) -> some View {
        SidebarRow(symbol: item.symbol, tint: item.tint, title: item.title, selected: navigation.markiert == item, klein: klein) {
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
                .help("Zurück zu Plugins")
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
            case .focus: SettingsPage { FocusPane() }
            case .lockScreen, .erweitert: ErweitertPane()
            case .calendar: CalendarPane()
            case .timer: TimerPane()
            case .downloads: DownloadsPane()
            case .display: DisplayPane()
            case .sound: SoundPane()
            case .nowPlaying: NowPlayingPane()
            case .ai: AIPane()
            case .dictation: DiktatPane()
            case .plugins: PluginPane()
            case .ueber: UeberPane()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .id(navigation.pane.leiste)
    }
}

/// Kleines Zeichen der App: schwarze Notch-Form auf dunkler Kachel.
struct NotchGlyph: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(LinearGradient(colors: [Color(white: 0.32), Color(white: 0.18)], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .top) {
                NotchShape(ear: 2.5, corner: 4).fill(.black).frame(width: 14, height: 6.5)
            }
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
    }
}

private struct SidebarRow: View {
    let symbol: String
    let tint: Color
    let title: String
    let selected: Bool
    /// Kleine Zeile der Gruppe „Erweitert“: kleineres Zeichen, kleinere Schrift, flacher
    var klein = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: klein ? 8 : 10) {
                SymbolTile(symbol: symbol, tint: tint, size: klein ? 16 : 22)
                    .frame(width: klein ? 18 : 22)
                Text(title).font(.system(size: klein ? 12.5 : 14))
                    .foregroundStyle(klein && !selected ? Color.primary.opacity(0.78) : Color.primary).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, klein ? 9 : 8)
            .padding(.trailing, 8)
            .frame(height: klein ? 27 : 38)
            .background(
                RoundedRectangle(cornerRadius: klein ? 8 : 11, style: .continuous)
                    .fill(selected ? SettingsTheme.sidebarSelection : Color.primary.opacity(hovering ? 0.04 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

// MARK: Bausteine wie bei Alcove

/// Hauptschalter einer Seite: kleines blaues Zeichen, Name, Schalter.
struct MasterToggle: View {
    let pane: SettingsPane
    @Binding var isOn: Bool
    var info: String?

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                if pane.symbol == JetztLaeuftIcon.name {
                    JetztLaeuftBalken().fill(pane.glyphTint).frame(width: 22, height: 22).frame(width: 16, height: 16)
                } else {
                    Image(systemName: pane.glyph)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(pane.glyphTint)
                        .frame(width: 16)
                }
                Text(pane.title).font(.system(size: 13.5))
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
    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Color(white: 0.25))
            Capsule().fill(style == "accent" ? AnyShapeStyle(Color(nsColor: .controlAccentColor))
                           : style == "decibel" ? AnyShapeStyle(LinearGradient(colors: [AlcoveColor.charging, AlcoveColor.amber], startPoint: .leading, endPoint: .trailing))
                           : AnyShapeStyle(Color.white))
                .frame(width: 34)
                .shadow(color: style == "stylized" ? .white.opacity(0.7) : .clear, radius: 4)
        }
        .frame(width: 58, height: 4.5)
    }
}

private func seconds(_ v: Double) -> String {
    String(format: "%.1f s", v).replacingOccurrences(of: ".", with: ",")
}

// MARK: Bereiche

private struct GeneralPane: View {
    @AppStorage(Pref.expandOnHover) var expandOnHover = true
    @AppStorage(Pref.hoverDuration) var hoverDuration = 0.1
    @AppStorage(Pref.haptics) var haptics = true
    @AppStorage(Pref.animationTempo) var tempo = "fast"
    @AppStorage(Pref.outlineMode) var outline = "auto"
    @AppStorage(Pref.swipeToToggle) var swipeToToggle = true
    @AppStorage(Pref.seitenWechsel) var seitenWechsel = "vertikal"
    @AppStorage(Pref.swipeToSkip) var swipeToSkip = true
    @AppStorage(Pref.hideInFullscreen) var hideInFullscreen = true
    @AppStorage(Pref.hideFromCapture) var hideFromCapture = false
    @AppStorage(Pref.hideWhileGaming) var hideGaming = false
    @AppStorage(Pref.swipeToDismiss) var swipeDismiss = true
    @AppStorage(Pref.displayChoice) var display = "builtin"
    @AppStorage(Pref.idleActivity) var idle = "calendar"
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        SettingsPage {
            SettingsSection(note: loginError, noteColor: .red) {
                ToggleRow("Beim Anmelden öffnen", isOn: $launchAtLogin)
                ToggleRow("Im Vollbild ausblenden", isOn: $hideInFullscreen)
                ToggleRow("Beim Spielen ausblenden", isOn: $hideGaming)
                ToggleRow("In Aufnahmen ausblenden", isOn: $hideFromCapture)
                PickerRow("Ruhe-Aktivität", selection: $idle,
                          options: [("calendar", "Kalender"), ("none", "Keine")], menu: true)
                PickerRow("Anzeigen auf", selection: $display,
                          options: [("builtin", "Integriertes Display"), ("main", "Hauptbildschirm")], menu: true)
            }
            .onChange(of: launchAtLogin) { _, on in
                do {
                    on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister()
                    loginError = nil
                } catch {
                    loginError = "Klappt nur, wenn Nische im Ordner „Programme“ liegt."
                    launchAtLogin = SMAppService.mainApp.status == .enabled
                }
            }

            SettingsSection("Animationen") {
                TilePicker(selection: $tempo, options: [("smooth", "Weich"), ("fast", "Schnell"), ("instant", "Sofort")], dark: false) { v, on in
                    Image(systemName: v == "smooth" ? "tortoise.fill" : v == "fast" ? "hare.fill" : "bolt.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(on ? Color(nsColor: .controlAccentColor) : .secondary)
                }
            }

            SettingsSection("Verhalten") {
                PickerRow("Heller Rand", selection: $outline,
                          options: [("auto", "Automatisch"), ("off", "Aus"), ("on", "Immer an")], menu: true)
                ToggleRow("Haptik", isOn: $haptics)
                ToggleRow("Beim Darüberfahren öffnen", isOn: $expandOnHover)
                if expandOnHover {
                    SliderRow("Verzögerung", value: $hoverDuration, range: 0...1, step: 0.1, format: seconds)
                }
            }

            SettingsSection("Gesten") {
                ToggleRow("Wischen zum Öffnen", isOn: $swipeToToggle)
                PickerRow("Seiten wechseln", selection: $seitenWechsel,
                          options: [("vertikal", "Nach unten wischen"), ("horizontal", "Zur Seite wischen"), ("aus", "Aus")], menu: true)
                if seitenWechsel != "horizontal" {
                    ToggleRow("Zur Seite wischen wechselt den Song", isOn: $swipeToSkip)
                }
                ToggleRow("Nach oben wischen zum Ausblenden", isOn: $swipeDismiss)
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
                    SettingsRow("Bedienungshilfen") {
                        Button("Erlauben") {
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
    var third: (String, String) = ("stylized", "Leuchten")
    var body: some View {
        TilePicker(selection: $style, options: [("white", "Weiß"), ("accent", "Akzent"), third]) { v, _ in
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

    var body: some View {
        SettingsPage {
            AccessibilityNote()
            SettingsSection {
                MasterToggle(pane: .display, isOn: $enabled)
                if enabled {
                    SliderRow("Dauer", value: $duration, range: 0.5...4, step: 0.5, format: seconds)
                    BarStylePicker(style: $style)
                    ToggleRow("Prozent", isOn: $percentage)
                    ToggleRow("Name ausblenden", isOn: $hideLabel)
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
                    SliderRow("Dauer", value: $duration, range: 0.5...4, step: 0.5, format: seconds)
                    BarStylePicker(style: $style, third: ("decibel", "Dezibel"))
                    ToggleRow("Prozent", isOn: $percentage)
                    ToggleRow("Name ausblenden", isOn: $hideLabel)
                    TilePicker(selection: $icon, options: [("symbol", "Symbol"), ("device", "Gerät")]) { v, _ in
                        Image(systemName: v == "symbol" ? "speaker.wave.2.fill" : "airpodspro")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
            }
        }
    }
}

private struct NowPlayingPane: View {
    @AppStorage(Pref.enableNowPlaying) var enabled = true
    @AppStorage(Pref.idleDuration) var idle = 3.0
    @AppStorage(Pref.artworkFlip) var flip = true
    @AppStorage(Pref.compactWaveform) var wave = true
    @AppStorage(Pref.liveWaveform) var liveWave = true
    @AppStorage(Pref.trackPeek) var peek = true
    @AppStorage(Pref.nowPlayingColor) var color = "artwork"
    @AppStorage(Pref.hideWhenSourceFront) var hideFront = false
    @AppStorage(Pref.hideTitleExtras) var extras = false
    @AppStorage(Pref.extraControl) var control = "none"
    @AppStorage(Pref.showRemainingTime) var remaining = true
    @AppStorage(Pref.mediaSource) var source = "system"

    /// „Jetzt läuft“, Apple Music, Spotify und, falls gewählt, die eigene App mit ihrem Namen
    private var quellen: [(String, String)] {
        var l = [("system", "Jetzt läuft"), ("music", "Apple Music"), ("spotify", "Spotify")]
        // Aus dem Wert dieser Zeile selbst, nicht noch einmal aus den Einstellungen gelesen: sonst blieb die
        // Zeile leer, wenn beide kurz auseinanderliefen
        if source.hasPrefix(MediaApp.eigenePraefix), source.count > MediaApp.eigenePraefix.count {
            l.append((source, MediaApp.name(String(source.dropFirst(MediaApp.eigenePraefix.count)))))
        }
        return l
    }

    private func appWaehlen() {
        let panel = NSOpenPanel()
        panel.title = "App für die Wiedergabe"
        panel.prompt = "Auswählen"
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
                    PickerRow("Quelle",
                              info: "„Jetzt läuft“ zeigt, was das System gerade meldet, egal aus welcher App. Mit einer bestimmten App zeigt die Notch nur diese. „Andere App …“ nimmt jede App, die ihre Wiedergabe an macOS meldet (zum Beispiel IINA, VLC, Tidal oder einen Browser).",
                              selection: $source, options: quellen, menu: true,
                              zusatz: [("Andere App …", appWaehlen)])
                    SliderRow("Ruhedauer", value: $idle, range: 0...10, step: 1) { "\(Int($0)) s" }
                    TilePicker(selection: $color, options: [("mono", "Monochrom"), ("artwork", "Farbig"), ("gradient", "Hell")]) { v, _ in
                        HStack(spacing: 2.5) {
                            ForEach(0..<6, id: \.self) { i in
                                Capsule().fill(v == "mono" ? Palette.secondary
                                               : v == "artwork" ? Color(red: 0.98, green: 0.45, blue: 0.3) : Color(red: 1, green: 0.72, blue: 0.6))
                                    .frame(width: 2, height: [6, 12, 8, 14, 7, 10][i])
                            }
                        }
                    }
                    ToggleRow("Wellenform", isOn: $wave)
                    if wave {
                        ToggleRow("Live-Wellenform", isOn: $liveWave)
                            .help("Die Striche folgen dem Ton, der gerade läuft. macOS fragt einmal nach der Erlaubnis.")
                            .onChange(of: liveWave) { _, _ in LiveAudio.shared.neuStarten() }
                    }
                    ToggleRow("Neuen Titel kurz anzeigen", isOn: $peek)
                    ToggleRow("Cover drehen", isOn: $flip)
                    ToggleRow("Bei offener App ausblenden", isOn: $hideFront)
                    ToggleRow("Titelzusätze ausblenden", isOn: $extras)
                    ToggleRow("Restzeit statt Länge", isOn: $remaining)
                    TilePicker(selection: $control, options: [("none", "Keiner"), ("shuffle", "Mischen"), ("repeat", "Wiederholen"), ("copy", "Kopieren")], dark: false) { v, on in
                        Image(systemName: v == "none" ? "circle.slash" : v == "shuffle" ? "shuffle" : v == "repeat" ? "repeat" : "link")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(on ? Color(nsColor: .controlAccentColor) : .secondary)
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
        .init(stand: .denkt, titel: "Denkt", text: "Ein Lichtschein wandert über die Punkte: Die KI denkt nach oder schreibt."),
        .init(stand: .werkzeug, titel: "Arbeitet mit Werkzeugen", text: "Die Punkte drehen sich: Die KI führt Befehle aus, liest oder ändert Dateien."),
        .init(stand: .wartet, titel: "Wartet auf dich", text: "Großer Punkt mit kleinem Zeichen, das anklopft: eine Frage oder Freigabe."),
        .init(stand: .fertig, titel: "Fertig", text: "Die Punkte fließen zu einem weißen Punkt zusammen."),
        .init(stand: .fehler, titel: "Fehler", text: "Die Punkte geraten durcheinander und zucken."),
        .init(stand: .limit, titel: "Limit erreicht", text: "Die Punkte werden nach rechts kleiner und blasser."),
    ]
}

private struct AIPane: View {
    @AppStorage(Pref.aiEnabled) var enabled = true
    @AppStorage(Pref.aiNotifyDone) var done = true
    @AppStorage(Pref.aiNotifyWaiting) var waiting = true
    @AppStorage(Pref.aiNotifyError) var error = true
    @AppStorage(Pref.aiSound) var sound = false
    @AppStorage(Pref.aiAlertDuration) var alertDuration = 6.0
    @AppStorage(Pref.aiKeepAwake) var keepAwake = false
    @AppStorage(Pref.aiWachZugeklappt) var wachZugeklappt = true
    @State private var zugeklapptBereit = Zugeklappt.eingerichtet
    @State private var zugeklapptFehler: String?
    @AppStorage(Pref.aiChatApps) var chatApps = true
    @AppStorage(Pref.aiLinks) var links = "symbol"
    @AppStorage(Pref.aiRechts) var rechts = "punkte"
    @AppStorage(Pref.aiLinksFarbe) var linksFarbe = "standard"
    @AppStorage(Pref.aiRechtsFarbe) var rechtsFarbe = "standard"
    @AppStorage(Pref.aiTonWartet) var tonWartet = "Pop"
    @AppStorage(Pref.aiTonFertig) var tonFertig = "Glass"
    @AppStorage(Pref.aiTonFehler) var tonFehler = "Basso"
    @State private var terminal = TerminalSitzungen.eingerichtet

    private static let slots: [(String, String)] = KISlotArt.allCases.map { ($0.rawValue, $0.titel) }
    private static let farben: [(String, String)] = KISlotFarbe.allCases.map { ($0.rawValue, $0.titel) }
    private static let toene: [(String, String)] = [("", "Aus")] + KITon.auswahl.map { ($0, $0) }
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

    static var hooksFromThreepoint: Bool {
        (try? String(contentsOf: TerminalSitzungen.einstellungen, encoding: .utf8))?.contains("threepoint\" --hook") ?? false
    }

    var body: some View {
        SettingsPage {
            SettingsSection {
                MasterToggle(pane: .ai, isOn: $enabled)
                if enabled {
                    SliderRow("Dauer", value: $alertDuration, range: 3...15, step: 1) { "\(Int($0)) s" }
                    ToggleRow("Mac wach halten", info: "Solange eine KI arbeitet, geht der Mac nicht in den Ruhezustand. Auch in der geöffneten Notch umschaltbar.", isOn: $keepAwake)
                    if keepAwake {
                        ToggleRow("Auch zugeklappt",
                                  info: "Das MacBook arbeitet weiter, wenn du es zuklappst, solange eine KI arbeitet. Danach schläft es wieder normal. Unter 10 % Akku ohne Netzteil schläft es trotzdem. Achtung: zugeklappt in der Tasche kann es warm werden.",
                                  isOn: $wachZugeklappt)
                        if wachZugeklappt {
                            SettingsRow(zugeklapptBereit ? "Eingerichtet" : "Einmal einrichten",
                                        subtitle: zugeklapptFehler ?? (zugeklapptBereit ? "Nische darf den Schlaf beim Zuklappen ab- und wieder einschalten."
                                                                       : "Braucht einmal dein Passwort, weil nur der Administrator den Schlaf beim Zuklappen abschalten kann.")) {
                                Button(zugeklapptBereit ? "Entfernen" : "Einrichten …") {
                                    zugeklapptFehler = zugeklapptBereit ? Zugeklappt.entfernen() : Zugeklappt.einrichten()
                                    zugeklapptBereit = Zugeklappt.eingerichtet
                                }
                            }
                        }
                    }
                }
            }
            KISprechenAbschnitt()
            if enabled {
                SettingsSection("Was die Punkte bedeuten") {
                    ForEach(PunkteErklaerung.alle, id: \.titel) { e in
                        SettingsRow(e.titel, subtitle: e.text) {
                            PunkteStandView(stand: e.stand, hoehe: 15)
                                .padding(.horizontal, 8).padding(.vertical, 5)
                                .background(Capsule().fill(Color.black))
                        }
                    }
                }
                SettingsSection("Linke Seite", note: "Solange diese Seite offen ist, zeigt die Notch oben die Anzeige als Vorschau.") {
                    PickerRow("Anzeige", selection: $links, options: Self.slots, menu: true, gesperrt: Self.belegt(rechts))
                    PickerRow("Farbe", selection: $linksFarbe, options: Self.farben, menu: true)
                }
                SettingsSection("Rechte Seite",
                                note: "„Standard“ ist weiß, Limits ab 75 % gelb und ab 90 % rot. „Farbe der KI“ färbt passend zum Anbieter, bei Claude orange. Bei geöffneter Notch stehen Sitzungs- und Wochenlimit unter den Chats. Die Limits kommen aus T3 Code (Claude).") {
                    PickerRow("Anzeige", selection: $rechts, options: Self.slots, menu: true, gesperrt: Self.belegt(links))
                    PickerRow("Farbe", selection: $rechtsFarbe, options: Self.farben, menu: true)
                }
                SettingsSection("Töne") {
                    ToggleRow("Töne", isOn: $sound)
                    if sound {
                        PickerRow("Wartet auf dich", selection: $tonWartet, options: Self.toene, menu: true)
                            .onChange(of: tonWartet) { _, n in NSSound(named: n)?.play() }
                        PickerRow("Fertig", selection: $tonFertig, options: Self.toene, menu: true)
                            .onChange(of: tonFertig) { _, n in NSSound(named: n)?.play() }
                        PickerRow("Fehler oder Limit", selection: $tonFehler, options: Self.toene, menu: true)
                            .onChange(of: tonFehler) { _, n in NSSound(named: n)?.play() }
                    }
                }
                SettingsSection("Melden") {
                    ToggleRow("Wartet", isOn: $waiting)
                    ToggleRow("Fertig", isOn: $done)
                    ToggleRow("Fehler", isOn: $error)
                }
                SettingsSection("Quellen") {
                    if Self.hooksFromThreepoint {
                        SettingsRow("Claude Code im Terminal", subtitle: "Über Threepoint") { EmptyView() }
                    } else {
                        ToggleRow("Claude Code im Terminal",
                                  info: "Trägt Hooks in ~/.claude/settings.json ein, vorher mit Sicherung.",
                                  isOn: $terminal)
                            .onChange(of: terminal) { _, on in
                                if !TerminalSitzungen.einrichten(on) { terminal = TerminalSitzungen.eingerichtet }
                            }
                    }
                    ToggleRow("Chat-Apps", info: "ChatGPT, Gemini, Claude und andere, über die Bedienungshilfen.", isOn: $chatApps)
                }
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
        .onChange(of: [links, rechts, linksFarbe, rechtsFarbe]) { _, _ in AppDelegate.shared?.model.update() }
    }

    private func vorschau(_ an: Bool) {
        AppDelegate.shared?.agents.vorschau = an
        AppDelegate.shared?.model.update()
    }
}


private struct BatteryPane: View {
    @AppStorage(Pref.enableBattery) var enabled = true
    @AppStorage(Pref.hideBatteryPercentage) var hidePercent = false
    @AppStorage(Pref.hideBatteryLabel) var hideLabel = false
    @AppStorage(Pref.warnOnLowBattery) var warn = true
    @AppStorage(Pref.lowBatteryThreshold) var threshold = 20.0
    @AppStorage(Pref.playSoundOnLowBattery) var sound = false
    @AppStorage(Pref.notifyOnLowPowerMode) var lowPower = true

    var body: some View {
        SettingsPage {
            SettingsSection {
                MasterToggle(pane: .battery, isOn: $enabled)
                if enabled {
                    ToggleRow("Prozent ausblenden", isOn: $hidePercent)
                    ToggleRow("Name ausblenden", isOn: $hideLabel)
                    ToggleRow("Bei Stromsparmodus melden", isOn: $lowPower)
                }
            }
            if enabled {
                SettingsSection("Schwacher Akku") {
                    ToggleRow("Warnen", isOn: $warn)
                    if warn {
                        SliderRow("Schwelle", value: $threshold, range: 5...50, step: 5) { "\(Int($0)) %" }
                        ToggleRow("Ton", isOn: $sound)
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
    @AppStorage(Pref.connectivitySound) var sound = true

    var body: some View {
        SettingsPage {
            SettingsSection {
                MasterToggle(pane: .connectivity, isOn: $enabled)
                if enabled {
                    SliderRow("Dauer", value: $duration, range: 1...8, step: 0.5, format: seconds)
                    ToggleRow("Bei schwachem Akku warnen", isOn: $warn)
                    if warn {
                        SliderRow("Schwelle", value: $threshold, range: 5...50, step: 5) { "\(Int($0)) %" }
                        ToggleRow("Ton bei schwachem Akku", isOn: $sound)
                    }
                    TilePicker(selection: $style, options: [("3d", "3D-Modell"), ("symbol", "Symbol")]) { v, _ in
                        if v == "3d", let u = AlcoveAnimation.url(produkt: "0x2027", art: .pro) {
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
private struct ErweitertPane: View {
    var body: some View {
        SettingsPage {
            LockScreenPane()
        }
    }
}

private struct FocusPane: View {
    @AppStorage(Pref.enableFocus) var enabled = true
    @AppStorage(Pref.focusDuration) var duration = 5.0
    @AppStorage(Pref.focusSleepSound) var sleepSound = false
    @AppStorage(Pref.focusReplaceWaveform) var replaceWave = false
    @AppStorage(Pref.focusShowName) var showName = false
    @AppStorage("focusAllow.battery") var akku = true
    @AppStorage("focusAllow.connectivity") var kopfhoerer = true
    @AppStorage("focusAllow.display") var display = true
    @AppStorage("focusAllow.sound") var ton = true

    var body: some View {
        Group {
            SettingsSection {
                MasterToggle(pane: .focus, isOn: $enabled)
                if enabled {
                    SliderRow("Dauer", value: $duration, range: 1...8, step: 0.5, format: seconds)
                    ToggleRow("Ton beim Schlafen-Fokus", isOn: $sleepSound)
                    ToggleRow("Wellenform während Fokus ersetzen", isOn: $replaceWave)
                    ToggleRow("Name des Fokus zeigen", isOn: $showName)
                }
            }
            if enabled {
                SettingsSection("Erlaubt während Fokus") {
                    ToggleRow("Akku", isOn: $akku)
                    ToggleRow("Kopfhörer", isOn: $kopfhoerer)
                    ToggleRow("Display", isOn: $display)
                    ToggleRow("Ton", isOn: $ton)
                }
            }
        }
    }
}

private struct LockScreenPane: View {
    @AppStorage(Pref.enableLockScreen) var enabled = true
    @AppStorage(Pref.lockIcon) var lock = true
    @AppStorage(Pref.lockSound) var tonSperren = false
    @AppStorage(Pref.unlockSound) var tonEntsperren = true

    var body: some View {
        Group {
            SettingsSection {
                MasterToggle(pane: .lockScreen, isOn: $enabled)
                if enabled {
                    ToggleRow("Schloss anzeigen", isOn: $lock)
                }
            }
            if enabled {
                // Wie bei Alcove; beim Einschalten spielt der Ton einmal zur Probe
                SettingsSection("Töne") {
                    ToggleRow("Ton beim Entsperren", isOn: $tonEntsperren)
                        .onChange(of: tonEntsperren) { _, an in if an { SperrTon.entsperren() } }
                    ToggleRow("Ton beim Sperren", isOn: $tonSperren)
                        .onChange(of: tonSperren) { _, an in if an { SperrTon.sperren() } }
                }
            }
        }
    }
}

/// Timer: Ton, Lautstärke und wie lange er klingelt (Richard 09.12.2026)
private struct TimerPane: View {
    @AppStorage(Pref.timerAn) var enabled = true
    @AppStorage(Pref.timerTon) var ton = "Glass"
    @AppStorage(Pref.timerLautstaerke) var lautstaerke = 1.0
    @AppStorage(Pref.timerWiederholen) var wiederholen = true
    @AppStorage(Pref.timerKlingelDauer) var klingelDauer = 30.0

    private static let toene: [(String, String)] = [("", "Stumm")] + KITon.auswahl.map { ($0, $0) }

    var body: some View {
        SettingsPage {
            SettingsSection {
                MasterToggle(pane: .timer, isOn: $enabled)
            }
            if enabled {
                SettingsSection("Klingeln") {
                    PickerRow("Ton", selection: $ton, options: Self.toene, menu: true)
                        .onChange(of: ton) { _, n in NischeTimer.klingeln(n) }
                    if !ton.isEmpty {
                        SliderRow("Lautstärke", value: $lautstaerke, range: 0.1...1, step: 0.05) { "\(Int(($0 * 100).rounded())) %" }
                            .onChange(of: lautstaerke) { a, n in
                                // Vorschau erst, wenn der Wert sich deutlich geändert hat: sonst klingt es beim Ziehen dauernd
                                if Int(a * 10) != Int(n * 10) { NischeTimer.klingeln() }
                            }
                    }
                    ToggleRow("Wiederholen, bis gestoppt", isOn: $wiederholen)
                    if wiederholen {
                        SliderRow("Höchstens", value: $klingelDauer, range: 10...120, step: 5) { "\(Int($0)) s" }
                    }
                }
            }
        }
    }
}

private struct DownloadsPane: View {
    @AppStorage(Pref.downloadsAn) var enabled = true
    @State private var ordner = DownloadWaechter.gewaehlteOrdner

    var body: some View {
        SettingsPage {
            SettingsSection {
                MasterToggle(pane: .downloads, isOn: $enabled,
                             info: "Lädt der Browser etwas in einen der Ordner unten (Safari, Chrome, Arc, Ardia, Helium …), zeigt die Notch es wie AirDrop beim iPhone: links das Download-Symbol, rechts ein Ring, der sich füllt, am Ende ein weißer Haken. Offen: Name, Größe und Tempo, Stopp bricht ab, Klick zeigt die fertige Datei im Finder.")
            }
            if enabled {
                SettingsSection("Ordner", note: "Die Notch zeigt, was gerade in diese Ordner geladen wird. Ohne eigene Auswahl ist es der Ordner Downloads.") {
                    ForEach(ordner, id: \.path) { u in
                        SettingsRow(FileManager.default.displayName(atPath: u.path), subtitle: Self.kurz(u)) {
                            Button("Entfernen") { setzen(ordner.filter { $0 != u }) }
                                // Der Ordner Downloads als einziger Eintrag ist die Vorgabe und bleibt
                                .disabled(ordner.count == 1 && Self.istStandard(u))
                        }
                    }
                    SettingsRow("Ordner hinzufügen") {
                        Button("Auswählen …") { waehlen() }
                    }
                }
            }
        }
    }

    private static func istStandard(_ u: URL) -> Bool {
        u.standardizedFileURL.path == DownloadWaechter.standardOrdner.standardizedFileURL.path
    }

    /// Pfad mit „~“ für den Benutzerordner
    private static func kurz(_ u: URL) -> String {
        (u.path as NSString).abbreviatingWithTildeInPath
    }

    private func setzen(_ l: [URL]) {
        DownloadWaechter.ordnerSetzen(l)
        ordner = DownloadWaechter.gewaehlteOrdner
    }

    private func waehlen() {
        let panel = NSOpenPanel()
        panel.title = "Ordner für Downloads"
        panel.prompt = "Auswählen"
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

/// Kalender 1:1 wie Alcoves Seite „Calendar“ (Richard 10.12.2026): oben Kalender, Zeit vor Termin, Töne, Farbe,
/// Verhalten und Ansicht; dann „Zeit zu gehen“; die Liste der Kalender je mit „Beide / Live-Aktivität / Große
/// Ansicht“; unten „Erweiterung“ mit der Vorschau (Quick Peek).
private struct CalendarPane: View {
    @ObservedObject private var standort = Standort.shared
    @AppStorage(Pref.enableCalendar) var enabled = true
    @AppStorage(Pref.timeBeforeEvent) var before = 15.0
    @AppStorage(Pref.calendarSound) var sound = false
    @AppStorage(Pref.hourlyChime) var chime = false
    @AppStorage(Pref.useCalendarColor) var color = true
    @AppStorage(Pref.calendarDuringEventsOff) var waehrendAus = false
    @AppStorage(Pref.calendarWeather) var wetter = false
    @AppStorage(Pref.calendarIndicators) var markierungen = false
    @AppStorage(Pref.calendarMonthAlways) var monat = false
    @AppStorage(Pref.leaveNotify) var losgehen = false
    @AppStorage(Pref.leaveBuffer) var puffer = 10.0
    @AppStorage(Pref.leaveDuration) var meldeDauer = 8.0
    @AppStorage(Pref.leaveSound) var losTon = true
    @AppStorage(Pref.leaveTransport) var verkehr = "drive"
    @AppStorage(Pref.calendarPeek) var peek = true
    @AppStorage(Pref.peekBefore) var peekVorher = false
    @AppStorage(Pref.peekStarting) var peekBeginn = true
    @AppStorage(Pref.calendarPeekDuration) var peekDauer = 4.0
    @AppStorage(Pref.peekColoredIndicator) var peekFarbig = true

    var body: some View {
        SettingsPage {
            SettingsSection {
                MasterToggle(pane: .calendar, isOn: $enabled)
                if enabled {
                    SliderRow("Zeit vor Termin", value: $before, range: 5...30, step: 5, jederSchritt: true) { "\(Int($0)) m" }
                    KalenderTonZeile(title: "Ton bei Kalendertermin", isOn: $sound) { KalenderTon.termin() }
                    KalenderTonZeile(title: "Stündlicher Gong", isOn: $chime) { KalenderTon.gong() }
                    ToggleRow("Kalenderfarbe verwenden", isOn: $color)
                    ToggleRow("Aktivität während Terminen aus", isOn: $waehrendAus)
                    ToggleRow("Wetter an leeren Tagen", isOn: $wetter)
                    ToggleRow("Terminmarkierungen", isOn: $markierungen)
                    ToggleRow("Immer Monatsansicht", isOn: $monat)
                }
            }
            if enabled {
                SettingsSection {
                    // Pfeil der Ortungsdienste hinter dem Text wie bei Alcove; Klick fragt oder öffnet die Systemeinstellungen
                    KalenderTonZeile(title: "Melden, wenn du losmusst", isOn: $losgehen,
                                     symbol: standort.verweigert ? "location.slash.fill" : "location.fill",
                                     farbe: standort.verweigert ? .orange : Color.secondary.opacity(0.8),
                                     hilfe: standort.verweigert ? "Ortung ist aus: Systemeinstellungen öffnen" : "Ortungsdienste") {
                        standort.einstellungenOeffnen()
                    }
                    if losgehen {
                        SliderRow("Puffer", value: $puffer, range: 5...15, step: 1) { "\(Int($0)) m" }
                        SliderRow("Dauer der Meldung", value: $meldeDauer, range: 2...10, step: 1, jederSchritt: true) { "\(Int($0)) s" }
                        KalenderTonZeile(title: "Ton bei Meldung", isOn: $losTon) { KalenderTon.losgehen() }
                        TilePicker(selection: $verkehr, options: [("drive", "Auto"), ("walk", "Zu Fuß"), ("transit", "ÖPNV")],
                                   dark: false) { v, an in
                            Image(systemName: Losgehen.symbol(v))
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(an ? Color(nsColor: .controlAccentColor) : .secondary)
                        }
                    }
                }
                KalenderListe()
                SettingsSection("Erweiterung") {
                    HStack(spacing: 10) {
                        HStack(spacing: 8) {
                            Image(systemName: "eyeglasses")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(SettingsPane.calendar.glyphTint)
                                .frame(width: 18)
                            Text("Schnellvorschau").font(.system(size: 13.5))
                        }
                        Spacer(minLength: 8)
                        KlackSwitch(isOn: $peek).accessibilityLabel("Schnellvorschau")
                    }
                    .padding(.horizontal, SettingsTheme.rowPadding)
                    .frame(minHeight: SettingsTheme.rowHeight)
                    if peek {
                        ToggleRow("Vor Beginn", isOn: $peekVorher)
                        ToggleRow("Bei Beginn", isOn: $peekBeginn)
                        SliderRow("Vorschau-Dauer", value: $peekDauer, range: 1...6, step: 1, jederSchritt: true) { "\(Int($0)) s" }
                        ToggleRow("Farbige Kalendermarkierung", isOn: $peekFarbig)
                    }
                }
            }
        }
        // Alcoves Bereich ist 5 bis 30 Minuten in Fünferschritten; ältere Werte (1 bis 60) passend runden
        .onAppear { if before < 5 || before > 30 || before.truncatingRemainder(dividingBy: 5) != 0 { before = min(30, max(5, (before / 5).rounded() * 5)) } }
        .onChange(of: wetter) { _, an in if an { Standort.shared.anfordern(); KalenderWetter.shared.auffrischen() } }
        .onChange(of: losgehen) { _, an in if an { Standort.shared.anfordern() } }
    }

}

/// Schalter mit kleinem Abspielknopf hinter dem Text (Ton vorhören), wie bei Alcove
private struct KalenderTonZeile: View {
    let title: String
    @Binding var isOn: Bool
    var symbol = "play.circle.fill"
    var farbe = Color.secondary.opacity(0.8)
    var hilfe = "Vorhören"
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
            SettingsSection("Kalender") {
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
            .accessibilityValue(an ? "An" : "Aus")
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
            }), options: [("both", "Beide"), ("live", "Live-Aktivität"), ("expanded", "Große Ansicht")], trennerNach: 0)
            .disabled(!an)
        }
        .padding(.horizontal, SettingsTheme.rowPadding)
        .frame(minHeight: SettingsTheme.rowHeight)
    }
}
