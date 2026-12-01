import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: AppDelegate?

    let media = NowPlayingService()
    let agents = AgentMonitor()
    lazy var model = NotchModel(media: media, agents: agents)
    let hud = HUDService()
    private var controller: NotchController?
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ n: Notification) {
        AppDelegate.shared = self
        Pref.registerDefaults()
        controller = NotchController(model: model)
        media.start()
        agents.start()
        hud.onChange = { [weak self] s, limit in self?.model.showHUD(s, atLimit: limit) }
        hud.start()
    }

    func applicationWillTerminate(_ n: Notification) { media.stop() }

    /// Erneut öffnen (z. B. per Doppelklick im Finder) zeigt die Einstellungen, weil es kein Symbol in der Menüleiste gibt.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings(); return false
    }

    @objc func openSettings() {
        if settingsWindow == nil { settingsWindow = SettingsWindowFactory.make() }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

let args = CommandLine.arguments
if args.contains("--hook") { TerminalSitzungen.hook() }
if let i = args.firstIndex(of: "--render"), i + 1 < args.count {
    MainActor.assumeIsolated { RenderCheck.run(outDir: args[i + 1]) }
    exit(0)
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
