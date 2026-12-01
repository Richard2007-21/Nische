import SwiftUI
import AppKit
import ServiceManagement

// MARK: Fenster

/// Einstellungen wie bei Alcove (gemessen, siehe Vorlage.md): Seitenleiste mit Gruppen, Karten,
/// Kacheln mit Vorschau statt Segmentschaltern. Bausteine aus BarDrop.
enum SettingsWindowFactory {
    static let size = NSSize(width: 620, height: 687)

    static func make() -> NSWindow {
        let window = SettingsNSWindow(contentRect: NSRect(origin: .zero, size: size),
                                      styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                                      backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        window.toolbar = NSToolbar(identifier: "NischeSettings")
        if #available(macOS 26.0, *) { window.toolbarStyle = .unifiedCompact } else { window.toolbarStyle = .unified }
        window.title = "Nische"
        // Wie bei Alcove alle drei Knöpfe; Vergrößern ist ausgegraut (feste Größe)
        window.standardWindowButton(.zoomButton)?.isEnabled = false
        window.isMovableByWindowBackground = false
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: .darkAqua)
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
        case (126, true): SettingsNavigation.shared.move(by: -1)
        case (125, true): SettingsNavigation.shared.move(by: 1)
        default: super.keyDown(with: event)
        }
    }
}

final class SettingsNavigation: ObservableObject {
    static let shared = SettingsNavigation()
    @Published var pane: SettingsPane = .general

    func move(by step: Int) {
        let all = SettingsPane.allCases
        guard let i = all.firstIndex(of: pane), all.indices.contains(i + step) else { return }
        pane = all[i + step]
    }
}

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, display, sound, nowPlaying, ai
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "Allgemein"
        case .display: "Display"
        case .sound: "Ton"
        case .nowPlaying: "Now Playing"
        case .ai: "KI"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .display: "sun.max.fill"
        case .sound: "speaker.wave.2.fill"
        case .nowPlaying: "play.fill"
        case .ai: "sparkles"
        }
    }

    var tint: Color {
        switch self {
        case .general: Color(white: 0.55)
        case .display: Color(red: 0.66, green: 0.38, blue: 0.98)
        case .sound: Color(red: 0.86, green: 0.33, blue: 0.9)
        case .nowPlaying: Color(red: 0.96, green: 0.3, blue: 0.36)
        case .ai: Color(red: 0.86, green: 0.5, blue: 0.27)
        }
    }

    /// Farbe des kleinen Zeichens im Hauptschalter
    var glyphTint: Color { Color(red: 0.25, green: 0.52, blue: 1) }
}

struct SymbolTile: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 22

    var body: some View {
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

struct SettingsRoot: View {
    @ObservedObject private var navigation = SettingsNavigation.shared

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 224)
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
        VStack(alignment: .leading, spacing: 0) {
            row(.general)
            group("Mitteilungen")
            row(.display)
            row(.sound)
            group("Live-Aktivitäten")
            row(.nowPlaying)
            row(.ai)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.top, 52)
        .padding(.bottom, 14)
    }

    private func group(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 9)
            .padding(.top, 22)
            .padding(.bottom, 8)
    }

    private func row(_ item: SettingsPane) -> some View {
        SidebarRow(item: item, selected: navigation.pane == item) { navigation.pane = item }
    }

    @ViewBuilder private var detail: some View {
        if #available(macOS 26.0, *) {
            pane
                .safeAreaBar(edge: .top, spacing: 0) { header.frame(height: 50) }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                header.frame(height: 52)
                pane
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            SymbolTile(symbol: navigation.pane.symbol, tint: navigation.pane.tint, size: 24)
            Text(navigation.pane.title).font(.system(size: 17, weight: .semibold))
        }
        .padding(.leading, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var pane: some View {
        Group {
            switch navigation.pane {
            case .general: GeneralPane()
            case .display: DisplayPane()
            case .sound: SoundPane()
            case .nowPlaying: NowPlayingPane()
            case .ai: AIPane()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .id(navigation.pane)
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
    let item: SettingsPane
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                SymbolTile(symbol: item.symbol, tint: item.tint)
                Text(item.title).font(.system(size: 14)).foregroundStyle(.primary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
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

// MARK: Bausteine wie bei Alcove

/// Hauptschalter einer Seite: kleines blaues Zeichen, Name, Schalter.
private struct MasterToggle: View {
    let pane: SettingsPane
    @Binding var isOn: Bool
    var info: String?

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: pane.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(pane.glyphTint)
                    .frame(width: 16)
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
                                .fill(dark ? Color.black : Color.white.opacity(on ? 0.16 : 0.08))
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
            Capsule().fill(style == "accent" ? Color(nsColor: .controlAccentColor) : .white)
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
    @AppStorage(Pref.hoverDuration) var hoverDuration = 0.3
    @AppStorage(Pref.haptics) var haptics = true
    @AppStorage(Pref.swipeToToggle) var swipeToToggle = true
    @AppStorage(Pref.hideInFullscreen) var hideInFullscreen = true
    @AppStorage(Pref.showMenuBarIcon) var menuBarIcon = true
    @AppStorage(Pref.forceSimulatedNotch) var simulated = false
    @AppStorage(Pref.notchWidthAdjust) var widthAdjust = 0.0
    @AppStorage(Pref.notchHeightAdjust) var heightAdjust = 0.0
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        SettingsPage {
            SettingsSection(note: loginError, noteColor: .red) {
                ToggleRow("Beim Anmelden öffnen", isOn: $launchAtLogin)
                ToggleRow("Im Vollbild ausblenden", isOn: $hideInFullscreen)
                ToggleRow("Notch simulieren", info: "Für Bildschirme ohne Notch, etwa einen externen Monitor.", isOn: $simulated)
                ToggleRow("Symbol in der Menüleiste",
                          info: "Ohne Symbol erreichst du die Einstellungen mit einem Rechtsklick auf die Notch.",
                          isOn: $menuBarIcon)
            }
            .onChange(of: launchAtLogin) { _, on in
                do {
                    on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister()
                    loginError = nil
                } catch {
                    loginError = "Das hat nicht geklappt. Leg Nische in den Ordner „Programme“ und versuch es erneut."
                    launchAtLogin = SMAppService.mainApp.status == .enabled
                }
            }

            SettingsSection("Verhalten") {
                ToggleRow("Haptik am Trackpad", isOn: $haptics)
                ToggleRow("Beim Darüberfahren öffnen", isOn: $expandOnHover)
                if expandOnHover {
                    SliderRow("Verzögerung", value: $hoverDuration, range: 0...1, step: 0.1, format: seconds)
                }
                ToggleRow("Wischen zum Öffnen und Schließen",
                          info: "Mit zwei Fingern auf der Notch nach unten wischen öffnet sie, nach oben schließt sie.",
                          isOn: $swipeToToggle)
            }

            SettingsSection("Feinabstimmung") {
                SliderRow("Breite der Notch", value: $widthAdjust, range: -20...20, step: 1) { v in
                    v == 0 ? "Auto" : String(format: "%+.0f", v)
                }
                SliderRow("Höhe der Notch", value: $heightAdjust, range: -6...6, step: 1) { v in
                    v == 0 ? "Auto" : String(format: "%+.0f", v)
                }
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
                SettingsSection(note: "Ohne diese Freigabe zeigt macOS weiter seine eigene Anzeige.") {
                    SettingsRow("Bedienungshilfen erlauben") {
                        Button("Öffnen") {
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

private struct DisplayPane: View {
    @AppStorage(Pref.enableBrightness) var enabled = true
    @AppStorage(Pref.hudDuration) var duration = 1.5
    @AppStorage(Pref.hudShowPercentage) var percentage = false
    @AppStorage(Pref.hudProgressStyle) var style = "stylized"
    @AppStorage(Pref.brightnessSpeed) var speed = "fast"

    var body: some View {
        SettingsPage {
            AccessibilityNote()
            SettingsSection {
                MasterToggle(pane: .display, isOn: $enabled, info: "Ersetzt die Helligkeitsanzeige von macOS.")
                if enabled {
                    SliderRow("Dauer", value: $duration, range: 0.5...4, step: 0.5, format: seconds)
                    TilePicker(selection: $style, options: [("white", "Weiß"), ("accent", "Akzent"), ("stylized", "Leuchten")]) { v, _ in
                        BarPreview(style: v)
                    }
                    ToggleRow("Prozent anzeigen", isOn: $percentage)
                    TilePicker(selection: $speed, options: [("smooth", "Weich"), ("fast", "Schnell"), ("instant", "Sofort")], dark: false) { v, on in
                        Image(systemName: v == "smooth" ? "tortoise.fill" : v == "fast" ? "hare.fill" : "bolt.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(on ? Color(nsColor: .controlAccentColor) : .secondary)
                    }
                }
            }
        }
    }
}

private struct SoundPane: View {
    @AppStorage(Pref.enableVolume) var enabled = true
    @AppStorage(Pref.hudDuration) var duration = 1.5
    @AppStorage(Pref.hudShowPercentage) var percentage = false
    @AppStorage(Pref.hudProgressStyle) var style = "stylized"

    var body: some View {
        SettingsPage {
            AccessibilityNote()
            SettingsSection {
                MasterToggle(pane: .sound, isOn: $enabled, info: "Ersetzt die Lautstärkeanzeige von macOS.")
                if enabled {
                    SliderRow("Dauer", value: $duration, range: 0.5...4, step: 0.5, format: seconds)
                    TilePicker(selection: $style, options: [("white", "Weiß"), ("accent", "Akzent"), ("stylized", "Leuchten")]) { v, _ in
                        BarPreview(style: v)
                    }
                    ToggleRow("Prozent anzeigen", isOn: $percentage)
                }
            }
        }
    }
}

private struct NowPlayingPane: View {
    @AppStorage(Pref.enableNowPlaying) var enabled = true
    @AppStorage(Pref.swipeToSkip) var swipeToSkip = true
    @AppStorage(Pref.artworkFlip) var flip = true
    @AppStorage(Pref.compactWaveform) var wave = true
    @AppStorage(Pref.nowPlayingColor) var color = "mono"

    var body: some View {
        SettingsPage {
            SettingsSection {
                MasterToggle(pane: .nowPlaying, isOn: $enabled,
                             info: "Zeigt, was gerade läuft: Musik, Spotify, Podcasts, Videos im Browser.")
                if enabled {
                    TilePicker(selection: $color, options: [("mono", "Monochrom"), ("artwork", "Farbig")]) { v, _ in
                        HStack(spacing: 2.5) {
                            ForEach(0..<6, id: \.self) { i in
                                Capsule().fill(v == "mono" ? Palette.secondary : Color(red: 0.98, green: 0.45, blue: 0.3))
                                    .frame(width: 2, height: [6, 12, 8, 14, 7, 10][i])
                            }
                        }
                    }
                    ToggleRow("Wellenform neben der Notch", isOn: $wave)
                    ToggleRow("Cover dreht sich beim Titelwechsel", isOn: $flip)
                    ToggleRow("Seitlich wischen zum Überspringen",
                              info: "Mit zwei Fingern auf der Notch nach links oder rechts wischen.",
                              isOn: $swipeToSkip)
                }
            }
        }
    }
}

private struct AIPane: View {
    @AppStorage(Pref.aiEnabled) var enabled = true
    @AppStorage(Pref.aiNotifyDone) var done = true
    @AppStorage(Pref.aiNotifyWaiting) var waiting = true
    @AppStorage(Pref.aiNotifyError) var error = true
    @AppStorage(Pref.aiNotifyWhenFront) var whenFront = false
    @AppStorage(Pref.aiSound) var sound = false
    @AppStorage(Pref.aiAlertDuration) var alertDuration = 6.0
    @AppStorage(Pref.aiKeepAwake) var keepAwake = false
    @AppStorage(Pref.aiChatApps) var chatApps = true
    @State private var terminal = TerminalSitzungen.eingerichtet

    static var hooksFromThreepoint: Bool {
        (try? String(contentsOf: TerminalSitzungen.einstellungen, encoding: .utf8))?.contains("threepoint\" --hook") ?? false
    }

    var body: some View {
        SettingsPage {
            SettingsSection {
                MasterToggle(pane: .ai, isOn: $enabled,
                             info: "Erkennt Chats in T3 Code, Claude Code, Codex und weiteren Agenten. Arbeitet eine KI, wächst die Notch zur Seite.")
                if enabled {
                    SliderRow("Dauer der Meldung", value: $alertDuration, range: 3...15, step: 1) { "\(Int($0)) s" }
                    ToggleRow("Ton", isOn: $sound)
                    ToggleRow("Auch melden, wenn die App vorne ist", isOn: $whenFront)
                }
            }
            if enabled {
                SettingsSection("Melden, wenn ein Chat …") {
                    ToggleRow("auf dich wartet", isOn: $waiting)
                    ToggleRow("fertig ist", isOn: $done)
                    ToggleRow("einen Fehler hat", isOn: $error)
                }
                SettingsSection("Quellen") {
                    if Self.hooksFromThreepoint {
                        SettingsRow("Claude Code im Terminal", subtitle: "Über Threepoint eingerichtet") { EmptyView() }
                    } else {
                        ToggleRow("Claude Code im Terminal",
                                  info: "Trägt kleine Hooks in ~/.claude/settings.json ein. Vorher wird eine Sicherung angelegt.",
                                  isOn: $terminal)
                            .onChange(of: terminal) { _, on in
                                if !TerminalSitzungen.einrichten(on) { terminal = TerminalSitzungen.eingerichtet }
                            }
                    }
                    ToggleRow("Chat-Apps wie ChatGPT und Gemini",
                              info: "Liest über die Bedienungshilfen, ob gerade eine Antwort entsteht.",
                              isOn: $chatApps)
                }
                SettingsSection {
                    ToggleRow("Mac wach halten, solange eine KI arbeitet",
                              info: "Verhindert den Ruhezustand, der Bildschirm darf trotzdem ausgehen.",
                              isOn: $keepAwake)
                }
            }
        }
    }
}
