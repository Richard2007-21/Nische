import AppKit
import ApplicationServices

/// Tasten, solange der Zeiger über der Notch ist (Richard 07.12.2026): Tab wechselt zur nächsten Funktion
/// (⇧Tab zurück, ist die Notch zu, öffnet Tab sie), ⌘, öffnet die Einstellungen, zweimal ⌘Q beendet Nische.
/// Die Notch wird nie zum aktiven Fenster, deshalb hört ein Abgriff auf die Tastatur mit (braucht die
/// Bedienungshilfen wie Diktat und Lautstärke). Nur diese drei Tasten werden geschluckt, und nur über der Notch.
@MainActor
final class NotchTasten {
    static let shared = NotchTasten()
    /// Ist der Zeiger gerade über der Notch?
    var zeigerDarueber: () -> Bool = { false }
    var model: NotchModel?
    private var tap: CFMachPort?
    private var warten: Timer?
    /// Wann zuletzt ⌘Q über der Notch kam: Erst ein zweites ⌘Q innerhalb von 2 s beendet
    private var beendenAngefragt: Date?

    func start() {
        if AXIsProcessTrusted() { einhaengen(); return }
        warten = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { t in
            MainActor.assumeIsolated {
                guard AXIsProcessTrusted() else { return }
                t.invalidate()
                NotchTasten.shared.einhaengen()
            }
        }
    }

    private func einhaengen() {
        guard tap == nil else { return }
        let maske: CGEventMask = 1 << CGEventType.keyDown.rawValue
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: maske, callback: notchTastenRueckruf, userInfo: nil) else { return }
        tap = t
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0), .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
    }

    fileprivate func wiederAn() { if let tap { CGEvent.tapEnable(tap: tap, enable: true) } }

    /// true = Taste gehört der Notch und wird geschluckt
    fileprivate func taste(_ e: CGEvent) -> Bool {
        // Wartet ein Fenster von Nische (Umbenennen), gehören ihm alle Tasten
        guard NSApp.modalWindow == nil else { return false }
        let code = e.getIntegerValueField(.keyboardEventKeycode)
        let f = e.flags.intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl])
        // Ablage offen und der Zeiger darüber: ihre Tastenkürzel (Vorbild: BarDrop, Richard 16.12.2026). Nicht,
        // solange ein Fenster von Nische wartet (Umbenennen)
        if let model, model.expanded, model.aktuelleSeite == .ablage, Pref.bool(Pref.ablageAn), NSApp.modalWindow == nil,
           !f.contains(.maskControl), zeigerDarueber() {
            let zeichen = (NSEvent(cgEvent: e)?.charactersIgnoringModifiers ?? "").lowercased()
            if code == 43, f == .maskCommand {
                // ⌘, öffnet die Einstellungen der Ablage (nach dem Rückruf: ein Fenster darin hielte den Abgriff an)
                if e.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                    DispatchQueue.main.async {
                        AppDelegate.shared?.openSettings()
                        SettingsNavigation.shared.pane = .ablage
                    }
                }
                return true
            }
            if Ablage.shared.taste(code: code, zeichen: zeichen, befehl: f.contains(.maskCommand), umschalt: f.contains(.maskShift),
                                   wahl: f.contains(.maskAlternate), wiederholt: e.getIntegerValueField(.keyboardEventAutorepeat) != 0,
                                   schliessen: { model.setExpanded(false) }) {
                return true
            }
        }
        // Eigene Taste einer Funktion (Einstellungen → Funktionen), z. B. T öffnet den Timer
        // Erst den Zeiger prüfen (billig), dann die Taste; nur wenn die Notch offen ist oder unter dem Zeiger
        // anschwillt, sonst verschluckte Nische Buchstaben beim Tippen in anderen Apps (Fehleranalyse 09.12.2026)
        if f.isEmpty, code != 48, let model, model.expanded || model.hovering, zeigerDarueber(),
           let z = NSEvent(cgEvent: e)?.charactersIgnoringModifiers, z.count == 1,
           let id = Funktionen.zurTaste(z) {
            if e.getIntegerValueField(.keyboardEventAutorepeat) == 0 { model.zeigeFunktion(id) }
            return true
        }
        guard code == 48 || ((code == 43 || code == 12) && f == .maskCommand) else { return false }
        guard let model, zeigerDarueber() else { return false }
        let wiederholt = e.getIntegerValueField(.keyboardEventAutorepeat) != 0
        Probe.log("Notch-Taste \(code) \(f.contains(.maskCommand) ? "⌘" : "")\(f.contains(.maskShift) ? "⇧" : "")")
        switch code {
        case 48 where f.isEmpty || f == .maskShift:
            guard !wiederholt else { return true }
            if model.expanded { model.blaettern(f == .maskShift ? -1 : 1) } else { model.setExpanded(true) }
            return true
        case 43:
            if !wiederholt { AppDelegate.shared?.openSettings() }
            return true
        case 12:
            // Zweimal drücken: Die Notch sitzt mitten in der Menüleiste, und ein ⌘Q für eine andere App beendete
            // sonst Nische, sobald der Zeiger zufällig darüber stand (Diagnoseprotokoll 11.12.2026, 13:54)
            guard !wiederholt else { return true }
            if let t = beendenAngefragt, Date().timeIntervalSince(t) < 2 {
                // Erst nach dem Rückruf beenden: terminate kehrt nicht zurück, die Taste gälte sonst nie als geschluckt
                DispatchQueue.main.async { NSApp.terminate(nil) }
            } else {
                beendenAngefragt = Date()
                model.showNotice(Notice(symbol: "power", label: "Nochmal ⌘Q zum Beenden"), duration: 2)
            }
            return true
        default:
            return false
        }
    }
}

private func notchTastenRueckruf(_ proxy: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent,
                                 _ info: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        MainActor.assumeIsolated { NotchTasten.shared.wiederAn() }
        return Unmanaged.passUnretained(event)
    }
    let schlucken = MainActor.assumeIsolated { NotchTasten.shared.taste(event) }
    return schlucken ? nil : Unmanaged.passUnretained(event)
}
