import SwiftUI
import AppKit
import ServiceManagement

// MARK: Fenster

/// Einstellungen im Stil von BarDrop (Seitenleiste mit farbigen Kacheln, Karten), aber wie Alcove
/// dunkel und stärker durchscheinend, ohne Ampelknöpfe. Schließen mit Esc oder ⌘W.
enum SettingsWindowFactory {
    static let size = NSSize(width: 660, height: 560)

    static func make() -> NSWindow {
        let window = SettingsNSWindow(contentRect: NSRect(origin: .zero, size: size),
                                      styleMask: [.titled, .closable, .fullSizeContentView],
                                      backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        window.title = "Nische"
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(b)?.isHidden = true
        }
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
        case (53, true): close()                                  // Esc
        case (126, true): SettingsNavigation.shared.move(by: -1)  // ↑
        case (125, true): SettingsNavigation.shared.move(by: 1)   // ↓
        default:
            if modifiers == .command, event.charactersIgnoringModifiers == "w" { close(); return }
            super.keyDown(with: event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "w" { close(); return true }
        return super.performKeyEquivalent(with: event)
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
    case general, nowPlaying, huds, ai
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "Allgemein"
        case .nowPlaying: "Now Playing"
        case .huds: "Lautstärke & Helligkeit"
        case .ai: "KI"
        }
    }

    var sidebarTitle: String {
        switch self {
        case .huds: "HUDs"
        default: title
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .nowPlaying: "music.note"
        case .huds: "speaker.wave.2.fill"
        case .ai: "sparkles"
        }
    }

    var tint: Color {
        switch self {
        case .general: Color(white: 0.55)
        case .nowPlaying: Color(red: 0.98, green: 0.24, blue: 0.36)
        case .huds: Color(red: 0.2, green: 0.47, blue: 1)
        case .ai: Color(red: 0.85, green: 0.47, blue: 0.24)
        }
    }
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
                .frame(width: 210)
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
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                NotchGlyph().frame(width: 22, height: 22)
                Text("Nische").font(.system(size: 15, weight: .semibold))
            }
            .padding(.horizontal, 9)
            .padding(.bottom, 14)
            ForEach(SettingsPane.allCases) { item in
                SidebarRow(item: item, selected: navigation.pane == item) { navigation.pane = item }
            }
            Spacer(minLength: 0)
            Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 9)
        }
        .padding(.horizontal, 12)
        .padding(.top, 22)
        .padding(.bottom, 14)
    }

    @ViewBuilder private var detail: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                SymbolTile(symbol: navigation.pane.symbol, tint: navigation.pane.tint, size: 24)
                Text(navigation.pane.title).font(.system(size: 17, weight: .semibold))
            }
            .padding(.leading, 18)
            .frame(height: 58)
            Group {
                switch navigation.pane {
                case .general: GeneralPane()
                case .nowPlaying: NowPlayingPane()
                case .huds: HUDPane()
                case .ai: AIPane()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(navigation.pane)
            .transition(.opacity)
        }
        .animation(.easeOut(duration: 0.15), value: navigation.pane)
    }
}

/// Kleines Zeichen der App: schwarze Notch-Form auf heller Kachel.
struct NotchGlyph: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(LinearGradient(colors: [Color(white: 0.32), Color(white: 0.18)], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .top) {
                NotchShape(top: 2.5, bottom: 4).fill(.black).frame(width: 14, height: 6.5)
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
            HStack(spacing: 9) {
                SymbolTile(symbol: item.symbol, tint: item.tint)
                Text(item.sidebarTitle).font(.system(size: 14)).foregroundStyle(.primary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .frame(height: 38)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? SettingsTheme.sidebarSelection : Color.primary.opacity(hovering ? 0.04 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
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
            SettingsSection("App", note: loginError, noteColor: .red) {
                ToggleRow("Beim Anmelden öffnen", isOn: $launchAtLogin)
                ToggleRow("Haptik am Trackpad", isOn: $haptics)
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

            SettingsSection("Öffnen") {
                ToggleRow("Beim Darüberfahren öffnen", isOn: $expandOnHover)
                if expandOnHover {
                    SliderRow("Verzögerung", value: $hoverDuration, range: 0...1, step: 0.1) {
                        String(format: "%.1f s", $0).replacingOccurrences(of: ".", with: ",")
                    }
                }
                ToggleRow("Wischen zum Öffnen und Schließen",
                          info: "Auf der Notch mit zwei Fingern nach unten wischen öffnet sie, nach oben schließt sie.",
                          isOn: $swipeToToggle)
                ToggleRow("Im Vollbild ausblenden", isOn: $hideInFullscreen)
            }

            SettingsSection("Feinabstimmung",
                            info: "Nur nötig, wenn die Form nicht genau auf der Kamera-Aussparung sitzt.") {
                ToggleRow("Notch simulieren", info: "Für Bildschirme ohne Notch, etwa einen externen Monitor.",
                          isOn: $simulated)
                SliderRow("Breite", value: $widthAdjust, range: -20...20, step: 1) { v in
                    v == 0 ? "Standard" : String(format: "%+.0f pt", v)
                }
                SliderRow("Höhe", value: $heightAdjust, range: -6...6, step: 1) { v in
                    v == 0 ? "Standard" : String(format: "%+.0f pt", v)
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
    @AppStorage(Pref.nowPlayingColor) var color = "artwork"

    var body: some View {
        SettingsPage {
            SettingsSection {
                ToggleRow("Now Playing in der Notch",
                          info: "Zeigt, was gerade läuft: Musik, Spotify, Podcasts, Videos im Browser.",
                          isOn: $enabled)
            }
            if enabled {
                SettingsSection("Darstellung") {
                    PickerRow("Farbe der Wellenform", selection: $color,
                              options: [("artwork", "Cover"), ("mono", "Weiß")])
                    ToggleRow("Wellenform neben der Notch", isOn: $wave)
                    ToggleRow("Cover dreht sich beim Titelwechsel", isOn: $flip)
                }
                SettingsSection("Gesten") {
                    ToggleRow("Seitlich wischen zum Überspringen",
                              info: "Mit zwei Fingern auf der Notch nach links oder rechts wischen.",
                              isOn: $swipeToSkip)
                }
            }
        }
    }
}

private struct HUDPane: View {
    @AppStorage(Pref.enableVolume) var volume = true
    @AppStorage(Pref.enableBrightness) var brightness = true
    @AppStorage(Pref.hudDuration) var duration = 1.5
    @AppStorage(Pref.hudShowPercentage) var percentage = false
    @AppStorage(Pref.hudProgressStyle) var style = "stylized"
    @AppStorage(Pref.brightnessSpeed) var speed = "fast"
    @State private var trusted = AXIsProcessTrusted()
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        SettingsPage {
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
            SettingsSection("Ersetzen", info: "Statt der Anzeige von macOS erscheint der Wert in der Notch.") {
                ToggleRow("Lautstärke", isOn: $volume)
                ToggleRow("Helligkeit", isOn: $brightness)
            }
            SettingsSection("Darstellung") {
                PickerRow("Balken", selection: $style,
                          options: [("stylized", "Leuchtend"), ("white", "Weiß"), ("accent", "Akzentfarbe")])
                ToggleRow("Prozent anzeigen", isOn: $percentage)
                SliderRow("Anzeigedauer", value: $duration, range: 0.5...4, step: 0.5) {
                    String(format: "%.1f s", $0).replacingOccurrences(of: ".", with: ",")
                }
            }
            if brightness {
                SettingsSection("Helligkeit") {
                    PickerRow("Übergang", selection: $speed,
                              options: [("instant", "Sofort"), ("fast", "Schnell"), ("smooth", "Weich")])
                }
            }
        }
        .onReceive(timer) { _ in trusted = AXIsProcessTrusted() }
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
    @State private var terminalByThreepoint = AIPane.hooksFromThreepoint

    static var hooksFromThreepoint: Bool {
        (try? String(contentsOf: TerminalSitzungen.einstellungen, encoding: .utf8))?.contains("threepoint\" --hook") ?? false
    }

    var body: some View {
        SettingsPage {
            SettingsSection {
                ToggleRow("KI-Status in der Notch",
                          info: "Erkennt Chats in T3 Code, Claude Code, Codex und weiteren Agenten. Arbeitet eine KI, wächst die Notch zur Seite; wartet sie auf dich oder ist sie fertig, kommt eine kurze Meldung.",
                          isOn: $enabled)
            }
            if enabled {
                SettingsSection("Melden, wenn ein Chat …") {
                    ToggleRow("auf dich wartet", isOn: $waiting)
                    ToggleRow("fertig ist", isOn: $done)
                    ToggleRow("einen Fehler hat", isOn: $error)
                }
                SettingsSection("Meldung") {
                    ToggleRow("Auch melden, wenn die App vorne ist", isOn: $whenFront)
                    ToggleRow("Ton", isOn: $sound)
                    SliderRow("Dauer", value: $alertDuration, range: 3...15, step: 1) { "\(Int($0)) s" }
                }
                SettingsSection("Quellen") {
                    if terminalByThreepoint {
                        SettingsRow("Claude Code im Terminal", subtitle: "Über Threepoint eingerichtet") { EmptyView() }
                    } else {
                        ToggleRow("Claude Code im Terminal", info: "Trägt kleine Hooks in ~/.claude/settings.json ein. Vorher wird eine Sicherung angelegt.",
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
