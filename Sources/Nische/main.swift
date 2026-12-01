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
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ n: Notification) {
        AppDelegate.shared = self
        Pref.registerDefaults()
        controller = NotchController(model: model)
        media.start()
        agents.start()
        hud.onChange = { [weak self] s, limit in self?.model.showHUD(s, atLimit: limit) }
        hud.start()
        updateStatusItem()
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateStatusItem() }
        }
    }

    private func updateStatusItem() {
        let want = Pref.bool(Pref.showMenuBarIcon)
        if want, statusItem == nil { setupStatusItem() }
        if !want, let s = statusItem { NSStatusBar.system.removeStatusItem(s); statusItem = nil }
    }

    func applicationWillTerminate(_ n: Notification) { media.stop() }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let img = NSImage(systemSymbolName: "capsule.portrait.fill", accessibilityDescription: "Nische")
        item.button?.image = NSImage(systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: "Nische") ?? img
        let menu = NSMenu()
        menu.addItem(withTitle: "Einstellungen …", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Nische beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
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
