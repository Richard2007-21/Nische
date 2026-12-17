import AppKit
import SwiftUI

/// Töne zum Sperren und Entsperren (Richard 11.12.2026). Töne einer installierten App, falls vorhanden
/// (nur lesen, nichts kopiert), sonst Nisches eigene Töne (Resources/Toene, selbst erzeugt mit toene.py nach den
/// gemessenen Tonhöhen und Längen, Richard 17.12.2026: „GitHub-Version wie meine“), zuletzt die Schloss-Töne von macOS.
enum SperrTon {
    /// Eigener Ton aus der App (Resources/Toene/<name>.caf)
    static func eigener(_ name: String) -> String? {
        Bundle.main.resourceURL?.appendingPathComponent("Toene/\(name).caf").path
    }

    private static var laeuft: NSSound?

    private static func spielen(_ name: String, ersatz: String) {
        let orte = ["/Applications/Alcove.app/Contents/Resources/\(name).caf", eigener(name),
                    "/System/Library/Frameworks/SecurityInterface.framework/Versions/A/Resources/\(ersatz).aif"].compactMap { $0 }
        let ton = orte.lazy.filter { FileManager.default.fileExists(atPath: $0) }
            .compactMap { NSSound(contentsOf: URL(fileURLWithPath: $0), byReference: true) }.first
        laeuft?.stop()
        laeuft = ton ?? NSSound(named: "Tink")
        laeuft?.play()
        Probe.logAnywhere("sperrton \(name): \(ton != nil ? "Datei" : "Ersatz")")
    }

    static func sperren() { spielen("lock", ersatz: "lockClosing") }
    static func entsperren() { spielen("unlock", ersatz: "lockOpening") }
}

/// Sperrbildschirm: Die Notch bleibt sichtbar (Mitteilungen wie Kopfhörer gehen weiter),
/// oben steht ein geschlossenes Schloss. Beim Entsperren öffnet es sich und verschwindet.
@MainActor
final class Sperrbildschirm {
    static let shared = Sperrbildschirm()
    private weak var model: NotchModel?
    /// Fenster neu nach vorn holen (der Sperrbildschirm legt sich sonst darüber)
    var nachVorn: (() -> Void)?
    /// Nach dem Entsperren den Vollbild-Check laufen lassen (sonst bliebe die Notch über einem Vollbild-Video)
    var vollbildPruefen: (() -> Void)?
    private let schlossID = UUID()

    func start(_ model: NotchModel) {
        self.model = model
        let c = DistributedNotificationCenter.default()
        c.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Sperrbildschirm.shared.gesperrt() }
        }
        c.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Sperrbildschirm.shared.entsperrt() }
        }
    }

    func gesperrt() {
        guard let model else { return }
        Probe.log("sperre: gesperrt")
        model.gesperrt = true
        guard Pref.bool(Pref.enableLockScreen) else { model.hidden = true; return }
        if Pref.bool(Pref.lockSound) { SperrTon.sperren() }
        model.hidden = false
        model.inMissionControl = false
        nachVorn?()
        // Nach dem Einblenden des Sperrbildschirms noch einmal nach vorn
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.nachVorn?() }
        zeigeSchloss(offen: false)
    }

    func entsperrt() {
        guard let model else { return }
        Probe.log("sperre: entsperrt")
        model.gesperrt = false
        model.hidden = false
        vollbildPruefen?()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.vollbildPruefen?() }
        guard Pref.bool(Pref.enableLockScreen) else { return }
        if Pref.bool(Pref.unlockSound) { SperrTon.entsperren() }
        zeigeSchloss(offen: true)
    }

    /// Geschlossen bleibt das Schloss, solange gesperrt ist; offen nur kurz
    func zeigeSchloss(offen: Bool) {
        guard let model else { return }
        let n = Notice(symbol: offen ? "lock.open.fill" : "lock.fill", label: "", trailing: .none, id: schlossID, schloss: true)
        withAnimation(.spring(duration: 0.35, bounce: 0.3)) {
            model.showNotice(n, duration: offen ? 1.4 : 24 * 3600)
        }
    }

    /// Eine andere Mitteilung ist abgelaufen: im gesperrten Zustand kommt das Schloss zurück
    func nachMitteilung() {
        guard let model, model.gesperrt, model.notice == nil, Pref.bool(Pref.enableLockScreen) else { return }
        zeigeSchloss(offen: false)
    }
}
