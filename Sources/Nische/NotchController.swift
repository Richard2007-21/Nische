import AppKit
import SwiftUI
import Combine

final class NotchPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        // Ganz oben (gemessen: Ebene 2147483629). Weiter unten legten sich fremde
        // Hinweistexte aus der Menüleiste über die geöffnete Notch.
        level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Eigener Raum außerhalb der Schreibtische, ganz oben. Fenster darin bleiben beim Wechsel des Schreibtischs
/// an ihrer Stelle auf dem Bildschirm stehen. In den normalen Schreibtischen schiebt macOS ein Fenster beim
/// Wischen mit hinaus, auch mit „canJoinAllSpaces“ und „stationary“ (am 04.12.2026 nachgemessen; ein Fenster
/// in diesem Raum liegt in keinem der Schreibtische). Dafür gibt es nur private Aufrufe des Fensterservers.
@MainActor
final class FixedSpace {
    static let shared = FixedSpace()
    private let connection = CGSMainConnectionID()
    private var space: UInt64 = 0

    private init() {
        guard ProcessInfo.processInfo.environment["NISCHE_NOSPACE"] == nil else { return }
        // Der Wert 1 ist Pflicht, sonst zeichnet der Finder Schreibtisch-Symbole in den Raum
        space = CGSSpaceCreate(connection, 1, nil)
        guard space != 0 else { return }
        // 400 = „NotificationCenterAtScreenLock“: liegt über dem Sperrbildschirm (300), so bleibt die Notch
        // auch gesperrt sichtbar. Int32.max (bis 09.12.2026) wirkte dort nicht.
        CGSSpaceSetAbsoluteLevel(connection, space, 400)
        CGSShowSpaces(connection, [space] as CFArray)
    }

    func hold(_ window: NSWindow) {
        guard space != 0, window.windowNumber > 0 else { return }
        // Aus allen anderen Räumen nehmen (7), wie SkyLightWindow; sonst bleibt das Fenster zusätzlich im Schreibtisch
        if let f = Self.addAndRemove {
            f(connection, space, [window.windowNumber] as CFArray, 7)
        } else {
            CGSAddWindowsToSpaces(connection, [window.windowNumber] as CFArray, [space] as CFArray)
        }
    }

    /// Beim Ziehen einer Datei (Ablage): Das Fenster kurz in den aktuellen Schreibtisch holen. Im eigenen Raum
    /// liegt die Notch über dem Bild, das macOS beim Ziehen am Zeiger zeigt, und nimmt das Abgelegte nicht an
    /// (Richard 12.12.2026). `hold` holt es danach zurück.
    func freigeben(_ window: NSWindow) {
        guard space != 0, window.windowNumber > 0, let f = Self.addAndRemove, let aktiv = Self.aktiverRaum?(connection),
              aktiv != 0 else { return }
        _ = f(connection, aktiv, [window.windowNumber] as CFArray, 7)
        // Aus dem eigenen Raum muss es ausdrücklich heraus, das obige nimmt es nur aus den Schreibtischen
        CGSRemoveWindowsFromSpaces(connection, [window.windowNumber] as CFArray, [space] as CFArray)
    }

    private typealias AktiverRaum = @convention(c) (Int32) -> UInt64
    private static let aktiverRaum: AktiverRaum? = {
        guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_NOW),
              let f = dlsym(h, "SLSGetActiveSpace") else { return nil }
        return unsafeBitCast(f, to: AktiverRaum.self)
    }()

    private typealias AddAndRemove = @convention(c) (Int32, UInt64, CFArray, Int32) -> Int32
    private static let addAndRemove: AddAndRemove? = {
        guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_NOW),
              let f = dlsym(h, "SLSSpaceAddWindowsAndRemoveFromSpaces") else { return nil }
        return unsafeBitCast(f, to: AddAndRemove.self)
    }()
}

@_silgen_name("CGSMainConnectionID") private func CGSMainConnectionID() -> Int32
@_silgen_name("CGSSpaceCreate") private func CGSSpaceCreate(_ connection: Int32, _ flag: Int32, _ options: CFDictionary?) -> UInt64
@_silgen_name("CGSSpaceSetAbsoluteLevel") private func CGSSpaceSetAbsoluteLevel(_ connection: Int32, _ space: UInt64, _ level: Int32)
@_silgen_name("CGSShowSpaces") private func CGSShowSpaces(_ connection: Int32, _ spaces: CFArray)
@_silgen_name("CGSAddWindowsToSpaces") private func CGSAddWindowsToSpaces(_ connection: Int32, _ windows: CFArray, _ spaces: CFArray)
@_silgen_name("CGSRemoveWindowsFromSpaces") private func CGSRemoveWindowsFromSpaces(_ connection: Int32, _ windows: CFArray, _ spaces: CFArray)

/// Nimmt Wischgesten auf dem Trackpad an.
final class NotchHostingView<V: View>: NSHostingView<V> {
    var onScroll: ((NSEvent) -> Void)?
    /// Auch an SwiftUI weitergeben (Ablage: zur Seite durch die Objekte blättern)
    var durchreichen: ((NSEvent) -> Bool)?
    override func scrollWheel(with event: NSEvent) {
        if durchreichen?(event) == true { super.scrollWheel(with: event) }
        onScroll?(event)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class NotchController {
    let model: NotchModel
    private let panel = NotchPanel()
    private var hosting: NotchHostingView<NotchRootView>!
    private var monitors: [Any] = []
    private var hoverTimer: DispatchWorkItem?
    private var collapseTimer: DispatchWorkItem?
    private var scrollAccum = CGSize.zero
    private var scrollLocked = false
    private var bag = Set<AnyCancellable>()
    private(set) var screen: NSScreen?

    static let windowSize = CGSize(width: 760, height: 300)
    /// Zwischen Anschwellen und Öffnen liegt etwas mehr als die eingestellte Dauer
    /// (gemessen: 0,166 s bei eingestellten 0,1 s).
    static let hoverLead = 0.065

    init(model: NotchModel) {
        self.model = model
        hosting = NotchHostingView(rootView: NotchRootView(model: model, media: model.media))
        hosting.onScroll = { [weak self] e in self?.scrolled(e) }
        hosting.durchreichen = { [weak self] e in
            guard let self else { return false }
            if e.phase == .began || e.phase == .mayBegin { self.ablageBlaettert = self.zeigerAufAblage }
            return self.ablageBlaettert
        }
        // Teilen in der Ablage: Die Auswahl der Dienste erscheint am Zeiger
        Ablage.shared.anker = { [weak self] in
            guard let self else { return nil }
            let w = self.panel.convertPoint(fromScreen: NSEvent.mouseLocation)
            let p = self.hosting.convert(w, from: nil)
            return (self.hosting, NSRect(x: p.x - 1, y: p.y - 1, width: 2, height: 2))
        }
        // Probelauf: Wischen auf dem Trackpad nachstellen („wisch:dx:dy“), ohne die Maus zu bewegen
        Probe.wischen = { [weak self] dx, dy in self?.probeWisch(dx: dx, dy: dy) }
        Probe.ziehEbene = { [weak self] an in self?.ziehEbene(an) }
        // Dritteln beim Öffnen: Wo steht der Zeiger in der kleinen Notch (0 links … 1 rechts)?
        NotchModel.zeigerAnteil = { [weak self] in
            guard let self, !Probe.active else { return nil }
            let r = self.activeRect, m = NSEvent.mouseLocation
            guard r.width > 0, m.x >= r.minX - 20, m.x <= r.maxX + 20, m.y >= r.minY - 30 else { return nil }
            return min(1, max(0, (m.x - r.minX) / r.width))
        }
        Ablage.shared.beiRausziehen = { [weak self] in self?.rausziehen() }
        Ablage.shared.istUeberNotch = { [weak self] p in
            guard let self else { return false }
            // Nur die Notch selbst (der größere Fangbereich reicht in Fenster und Menüleiste hinein)
            return self.activeRect.insetBy(dx: -10, dy: -10).contains(p)
        }
        panel.contentView = hosting
        layout()
        panel.orderFrontRegardless()
        FixedSpace.shared.hold(panel)

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.layout() }
        }
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.layout()
                self?.model.einstellungGeaendert()
                // Timer ausgeschaltet (Funktionen → „Aus“ oder Allgemein): laufenden Timer und Wecker beenden,
                // sonst klingelte er ohne Anzeige und ohne X weiter (Fehleranalyse 09.12.2026)
                let t = NischeTimer.shared
                if !Pref.bool(Pref.timerAn), t.aktiv || t.klingelt { t.abbrechen(); t.klingelnBeenden() }
            }
        }
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.model.update()
                    // Zweimal prüfen: Der Wechsel ins Vollbild ist nach 0,4 s oft noch nicht fertig
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self?.updateFullscreen() }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self?.updateFullscreen() }
                }
            }
        }
        // Auch beim Start: Läuft gerade eine App im Vollbild, gleich ausgeblendet bleiben
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.updateFullscreen() }

        let mon1 = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseMoved() }
        }
        let mon2 = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .mouseExited]) { [weak self] e in
            MainActor.assumeIsolated { self?.mouseMoved() }
            return e
        }
        let mon3 = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.clickedOutside() }
        }
        // Ziehen zur Ablage: Beginn und Ende eines Ziehvorgangs, in Nische und in anderen Apps
        let mon4 = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] e in
            MainActor.assumeIsolated { self?.maustaste(e.type == .leftMouseDown) }
        }
        let mon5 = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] e in
            MainActor.assumeIsolated { self?.maustaste(e.type == .leftMouseDown) }
            return e
        }
        monitors = [mon1, mon2, mon3, mon4, mon5].compactMap { $0 }

        // Nach jeder Zustandsänderung die Klickfläche neu prüfen.
        model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.mouseMoved(fromUser: false) }
            .store(in: &bag)
        watchMissionControl()
    }

    // MARK: Mission Control

    /// macOS meldet Mission Control nicht. Erkennbar ist es an der Leiste mit den Schreibtischen, die der
    /// WindowManager dann oben über die ganze Breite legt.
    ///
    /// Einstellbar (Richard 14.12.2026, Video in `Desktop/Ki/Nische-Animation/video1740`): ausblenden oder sichtbar
    /// lassen. Beim Ausblenden wird auch im geschlossenen Zustand geprüft: Vorher ging die Notch in Mission Control
    /// unter dem Zeiger auf und blieb halb unscharf liegen, bis die Prüfung sie bemerkte. Jetzt verschwindet sie
    /// sofort ganz (eine offene klappt zu) und kommt erst nach Mission Control weich wieder.
    private var mcPruefung = false
    /// Mission Control ist offen (unabhängig davon, ob die Notch dort ausgeblendet wird)
    private var mcOffen = false
    /// Takt, solange Mission Control offen ist und die Notch sichtbar bleibt (Richard 14.12.2026, Video in
    /// `Desktop/Ki/Nische-Animation/video1835`): Dort kamen keine Mausbewegungen an (der Zeiger lag 9 s auf der
    /// Notch, ohne dass sie reagierte), und das Öffnen sprang in einem Bild auf, weil macOS das Fenster nicht
    /// Bild für Bild neu zeichnete. Der Takt fragt den Zeiger selbst ab und stößt das Zeichnen jedes Bild an.
    private var mcTakt: Timer?

    private func mcOffenSetzen(_ offen: Bool) {
        guard offen != mcOffen else { return }
        mcOffen = offen
        Diagnose.notiz("ablauf", "mission control \(offen ? "offen" : "zu") ausblenden=\(Pref.bool(Pref.missionControlAusblenden))")
        mcTakt?.invalidate(); mcTakt = nil
        guard offen, !Pref.bool(Pref.missionControlAusblenden) else { return }
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let p = NSEvent.mouseLocation
                if p != self.letzterZeiger { self.mouseMoved() }
                if self.model.shown != .closed || self.model.hovering {
                    self.panel.contentView?.needsDisplay = true
                    self.panel.displayIfNeeded()
                }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        mcTakt = t
    }

    private func watchMissionControl() {
        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.mcPruefung else { return }
                let check = !self.model.hidden && !self.model.gesperrt
                guard check, let s = self.screen else {
                    self.mcOffenSetzen(false)
                    if self.model.inMissionControl { withAnimation(.easeOut(duration: 0.2)) { self.model.inMissionControl = false } }
                    return
                }
                // Die Fensterliste abzufragen dauert einige Millisekunden. Auf dem Hauptfaden kostete das
                // während einer Animation Bilder (10.12.2026), darum im Hintergrund.
                self.mcPruefung = true
                let breite = s.frame.width, hoehe = s.frame.height
                DispatchQueue.global(qos: .userInitiated).async {
                    let active = Self.missionControlActive(breite: breite, hoehe: hoehe)
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            self.mcPruefung = false
                            self.mcOffenSetzen(active)
                            // Sichtbar lassen (Allgemein): nur merken, nicht ausblenden
                            let ausblenden = active && Pref.bool(Pref.missionControlAusblenden)
                            guard self.model.inMissionControl != ausblenden else { return }
                            if ausblenden {
                                // Sofort weg, ohne Nachlauf: offene Notch zu, Inhalt ohne Animation ausblenden
                                var t = Transaction(); t.disablesAnimations = true
                                withTransaction(t) { self.model.inMissionControl = true }
                                if self.model.expanded { self.model.setExpanded(false) }
                            } else {
                                withAnimation(.easeOut(duration: 0.2)) { self.model.inMissionControl = false }
                            }
                        }
                    }
                }
            }
        }
        // Der Zeitgeber läuft immer: mit Spielraum kann macOS die Weckungen mit anderen bündeln
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
    }

    nonisolated private static func missionControlActive(breite: CGFloat, hoehe: CGFloat) -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { w in
            guard (w[kCGWindowOwnerName as String] as? String) == "WindowManager",
                  let layer = w[kCGWindowLayer as String] as? Int, layer > 0,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let r = CGRect(dictionaryRepresentation: b as CFDictionary) else { return false }
            return r.width >= breite * 0.9 && r.height < hoehe * 0.5
        }
    }

    // MARK: Bildschirm und Notch-Maße

    static func pickScreen() -> NSScreen? {
        if Pref.string(Pref.displayChoice) == "main" { return NSScreen.screens.first }
        return NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
            ?? NSScreen.screens.first { s in
                (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID)
                    .map { CGDisplayIsBuiltin($0) != 0 } ?? false
            }
            ?? NSScreen.main
    }

    func layout() {
        guard let s = Self.pickScreen() else { return }
        screen = s
        var size: CGSize
        if s.safeAreaInsets.top > 0,
           let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea {
            size = CGSize(width: s.frame.width - l.width - r.width, height: s.safeAreaInsets.top)
        } else {
            // Ohne echte Notch: an der Menüleiste ausrichten.
            let menuBar = s.frame.maxY - s.visibleFrame.maxY
            size = CGSize(width: 190, height: max(24, menuBar > 0 ? menuBar : 24))
        }
        if model.notchSize != size { model.notchSize = size }

        // layout() läuft bei jeder Einstellungsänderung der ganzen App: nur setzen, was sich geändert hat
        let teilen: NSWindow.SharingType = Pref.bool(Pref.hideFromCapture) ? .none : .readOnly
        if panel.sharingType != teilen { panel.sharingType = teilen }
        var geaendert = false
        let w = Self.windowSize
        let frame = NSRect(x: s.frame.midX - w.width / 2, y: s.frame.maxY - w.height, width: w.width, height: w.height)
        if panel.frame != frame { panel.setFrame(frame, display: true); geaendert = true }
        // Nach jeder Änderung am Fenster wieder in den festen Raum legen (siehe FixedSpace). Nur dann: layout()
        // läuft bei jeder geänderten Einstellung, beim Ziehen eines Reglers dutzendfach pro Sekunde.
        if geaendert { FixedSpace.shared.hold(panel) }
    }

    /// Nach dem Entsperren: liegt ein Vollbild vorn, die Notch wieder ausblenden
    func vollbildPruefen() { updateFullscreen() }

    /// Sperrbildschirm: Fenster wieder ganz nach vorn und in den festen Raum
    func nachVorn() {
        panel.orderFrontRegardless()
        FixedSpace.shared.hold(panel)
    }

    /// Zeiger über der Notch (etwas großzügiger als die Fläche selbst), für Tab, ⌘, und ⌘Q
    var zeigerDarueber: Bool {
        !model.hidden && !model.inMissionControl && activeRect.insetBy(dx: -12, dy: -12).contains(NSEvent.mouseLocation)
    }

    /// Aktuelle Fläche der Notch in Bildschirmkoordinaten.
    private var activeRect: NSRect {
        guard let s = screen else { return .zero }
        let size = model.shapeSize
        return NSRect(x: s.frame.midX - size.width / 2, y: s.frame.maxY - size.height, width: size.width, height: size.height)
    }

    // MARK: Maus

    /// Nach dem Schließen öffnet das Darüberfahren erst wieder, wenn der Zeiger die Notch einmal
    /// verlassen hat. Sonst klappte sie unter dem Zeiger sofort wieder auf und vibrierte doppelt.
    private var hoverArmed = true
    private var wasExpanded = false

    private func mouseMoved(fromUser: Bool = true) {
        guard !Probe.active else { return }
        if fromUser { ziehenPruefen() }
        let roh = NSEvent.mouseLocation
        let vorher = letzterZeiger
        letzterZeiger = roh
        guard !model.hidden, !model.inMissionControl, !model.gesperrt else {
            panel.ignoresMouseEvents = true
            if model.hovering { model.setHovering(false) }
            return
        }
        // Ziehen auf dem Timer-Lineal: Fenster und Notch bleiben, bis losgelassen wird
        // Sicherheitsnetz: ohne gedrückte Taste wird nicht mehr gezogen
        if model.festhalten, NSEvent.pressedMouseButtons & 1 == 0 { model.festhalten = false }
        if model.festhalten { collapseTimer?.cancel(); collapseTimer = nil; return }
        let p = fromUser ? kante(roh, vorher: vorher) : roh
        let inside = activeRect.insetBy(dx: -2, dy: -2).contains(p)
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
        if wasExpanded && !model.expanded { hoverArmed = !inside; hoverTimer?.cancel(); hoverTimer = nil }
        wasExpanded = model.expanded
        if !inside { hoverArmed = true }
        // Abgelaufener Timer: Neustart und X sollen sich drücken lassen. Kein Anschwellen, kein Öffnen beim
        // Darüberfahren, und nach dem Wegdrücken öffnet die Notch erst, wenn der Zeiger einmal draußen war.
        let alarm = model.shown == .timerAlarm
        if alarm, inside { hoverArmed = false; hoverTimer?.cancel(); hoverTimer = nil }
        // Unter dem Zeiger schwillt die Form immer an, auch wenn sie gerade nicht öffnen würde
        model.setHovering(inside && !model.expanded && model.shown != .peek && !alarm, stays: !hoverArmed)

        if model.expanded {
            let keep = activeRect.insetBy(dx: -12, dy: -12).contains(p) || unterDerNotch(p)
            if keep { collapseTimer?.cancel(); collapseTimer = nil }
            else if collapseTimer == nil {
                let w = DispatchWorkItem { [weak self] in
                    self?.model.setExpanded(false); self?.collapseTimer = nil
                }
                collapseTimer = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: w)
            }
            return
        }

        guard Pref.bool(Pref.expandOnHover), hoverArmed else { return }
        if inside, fromUser {
            if hoverTimer == nil {
                let w = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.hoverTimer = nil
                    if self.activeRect.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation) {
                        if self.mcOffen { Diagnose.notiz("ablauf", "öffnen in mission control (zeiger)") }
                        self.model.oeffnen(mit: NSEvent.modifierFlags)
                    }
                }
                hoverTimer = w
                DispatchQueue.main.asyncAfter(deadline: .now() + max(0, Pref.double(Pref.hoverDuration)) + Self.hoverLead, execute: w)
            }
        } else if !inside {
            hoverTimer?.cancel(); hoverTimer = nil
        }
    }

    /// Offen: Der Bereich direkt unter der Notch zählt noch dazu (Richard 13.12.2026: fährt man in die geöffnete
    /// Notch und etwas zu weit nach unten, klappte sie schon 12 pt unter dem Rand zu). So breit wie die Notch, bis
    /// 70 pt unter ihren Rand; zur Seite und weiter unten schließt sie wie bisher.
    private func unterDerNotch(_ p: NSPoint) -> Bool {
        let r = activeRect
        guard r.width > 0 else { return false }
        return p.x >= r.minX - 12 && p.x <= r.maxX + 12 && p.y < r.minY && p.y >= r.minY - 70
    }

    /// Kante an der Notch (Richard 10.12.2026: „schnell rein funktioniert nicht immer“). Liegt ein Bildschirm über
    /// dem mit der Notch (LG über dem MacBook), ist dessen Oberkante keine Wand: Fährt man schnell hoch, schießt der
    /// Zeiger durch die Notch auf den anderen Bildschirm, und sie öffnet nicht. Darum: Überquert der Zeiger die
    /// Oberkante innerhalb der Notch, wird er in der Notch aufgefangen, auch der Schwung danach (0,25 s). Wer danach
    /// noch einmal hochdrückt (bis 1,2 s), kommt durch; geöffnet, ohne Öffnen beim Darüberfahren oder nach dem
    /// Schließen gilt die Kante nicht.
    private var letzterZeiger: NSPoint?
    private var gefangenUm = Date.distantPast

    private func kante(_ p: NSPoint, vorher: NSPoint?) -> NSPoint {
        guard let s = screen, let alt = vorher else { return p }
        let seit = Date().timeIntervalSince(gefangenUm)
        let nachlauf = seit < 0.25
        guard nachlauf || (!model.expanded && Pref.bool(Pref.expandOnHover) && hoverArmed && model.shown != .timerAlarm)
        else { return p }
        let oben = s.frame.maxY
        // Von diesem Bildschirm aus über seine Oberkante nach oben
        guard alt.y < oben, alt.y >= s.frame.minY, alt.x >= s.frame.minX, alt.x < s.frame.maxX, p.y >= oben else { return p }
        let t = (oben - alt.y) / max(p.y - alt.y, 0.001)
        let x = alt.x + (p.x - alt.x) * t
        let r = activeRect
        guard x >= r.minX - 4, x <= r.maxX + 4 else { return p }
        // Nur wenn dort wirklich ein Bildschirm anschließt (allein stößt der Zeiger ohnehin oben an)
        guard NSScreen.screens.contains(where: { $0 !== s && abs($0.frame.minY - oben) < 2 && $0.frame.minX <= x && $0.frame.maxX >= x })
        else { return p }
        if !nachlauf {
            if seit < 1.2 { return p }
            gefangenUm = Date()
        }
        let ziel = NSPoint(x: min(max(x, r.minX + 8), r.maxX - 8), y: oben - 4)
        let hauptHoehe = NSScreen.screens.first?.frame.maxY ?? oben
        CGWarpMouseCursorPosition(CGPoint(x: ziel.x, y: hauptHoehe - ziel.y))
        // Sonst stockt der Zeiger nach dem Versetzen kurz
        CGAssociateMouseAndMouseCursorPosition(1)
        letzterZeiger = ziel
        return ziel
    }

    // MARK: Ziehen zur Ablage

    /// Stand der Zwischenablage fürs Ziehen beim Drücken der Maustaste: Ändert er sich danach, wird etwas gezogen
    private var ziehStand = NSPasteboard(name: .drag).changeCount
    private var ziehtEtwas = false
    /// Diese Wischgeste blättert in der Ablage durch die Objekte (Zeiger darauf, mehr Objekte als Platz)
    private var ablageBlaettert = false

    private var zeigerAufAblage: Bool {
        guard model.expanded, model.aktuelleSeite == .ablage, AblageWisch.blaetterbar, let r = AblageWisch.rahmen else { return false }
        let w = panel.convertPoint(fromScreen: NSEvent.mouseLocation)
        return r.contains(CGPoint(x: w.x, y: hosting.bounds.height - w.y))
    }

    private func maustaste(_ gedrueckt: Bool) {
        if gedrueckt {
            ziehStand = NSPasteboard(name: .drag).changeCount
        } else if ziehtEtwas {
            ziehtEtwas = false
            // Etwas später: Das Ablegen selbst läuft noch
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self, !self.ziehtEtwas else { return }
                Ablage.shared.ziehen = false
                self.ziehEbene(false)
            }
        }
    }

    /// Während gezogen wird, liegt die Notch im normalen Schreibtisch direkt unter dem Bild am Zeiger: So sieht man
    /// die Datei über der Notch, und macOS gibt das Abgelegte an sie weiter. Danach wieder ganz oben im eigenen Raum.
    private var ziehModus = false
    private func ziehEbene(_ an: Bool) {
        guard an != ziehModus else { return }
        ziehModus = an
        if an {
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.draggingWindow)) - 1)
            FixedSpace.shared.freigeben(panel)
            // Durchsichtige Stellen lassen das Ziehen trotzdem durch; über der Notch nimmt sie es an
            panel.ignoresMouseEvents = false
        } else {
            panel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + 1)
            FixedSpace.shared.hold(panel)
        }
        Diagnose.notiz("ablage", an ? "Ziehen: Notch unter dem Zeigerbild" : "Ziehen vorbei: Notch wieder ganz oben")
    }

    /// Ein Objekt wird aus der Ablage herausgezogen (Richard 13.12.2026: „soll wirklich da rauskommen“): Die Notch
    /// liegt dabei unter dem Zeigerbild, so sieht man die Datei schon über der Notch. Das Ziehen läuft in macOS,
    /// ohne Mausereignisse an Nische; sein Ende zeigt die losgelassene Maustaste.
    /// Verlässt der Zeiger dabei die Ablage, klappt die Notch zu, damit man auf alles darunter ablegen kann; zurück
    /// an der Notch geht die Ablage wieder auf (Richard 13.12.2026: blieb offen, verdeckte den Schreibtisch und
    /// zeigte beim Zurückziehen die falsche Seite).
    private var rausTakt: Timer?
    private var rausDraussen = 0
    private func rausziehen() {
        ziehEbene(true)
        rausDraussen = 0
        rausTakt?.invalidate()
        rausTakt = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard NSEvent.pressedMouseButtons & 1 == 0 else { self?.rausFolgen(); return }
                t.invalidate()
                self?.rausTakt = nil
                // Ob es als verwendet gilt, entscheidet das Ende des Ziehens in AppKit (Ablage.rausEnde)
                // Kurz warten: macOS legt die Datei noch ab und blendet das Zeigerbild aus
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    guard let self else { return }
                    withAnimation(.easeOut(duration: 0.2)) { Ablage.shared.rausGezogen = nil; Ablage.shared.rausMit = [] }
                    if !self.ziehtEtwas { self.ziehEbene(false) }
                }
            }
        }
    }

    private func rausFolgen() {
        let p = NSEvent.mouseLocation
        if model.expanded, model.aktuelleSeite == .ablage {
            // Kurz draußen (0,15 s), damit es am Rand nicht flackert
            rausDraussen = activeRect.insetBy(dx: -10, dy: -10).contains(p) ? 0 : rausDraussen + 1
            if rausDraussen >= 3 {
                rausDraussen = 0
                collapseTimer?.cancel(); collapseTimer = nil
                model.setExpanded(false)
            }
        } else if let fang = ziehFang(), fang.contains(p), !model.hidden, !model.gesperrt {
            rausDraussen = 0
            collapseTimer?.cancel(); collapseTimer = nil
            model.ablageOeffnen()
        }
    }

    /// Bereich an der Notch, in dem gezogene Dateien die Ablage öffnen (größer als die Notch selbst)
    private func ziehFang() -> NSRect? {
        guard let s = screen else { return nil }
        let breite = max(model.shapeSize.width, model.notchSize.width + 160)
        let hoehe = max(model.shapeSize.height, model.notchSize.height) + 46
        return NSRect(x: s.frame.midX - breite / 2, y: s.frame.maxY - hoehe, width: breite, height: hoehe)
    }

    /// Wird eine Datei, ein Link oder Text gezogen und kommt der Zeiger an die Notch, klappt sie auf und zeigt die
    /// Ablage (auch wenn sie gerade eine andere Seite zeigt). Der Fangbereich ist größer als die Notch selbst.
    private func ziehenPruefen() {
        guard NSEvent.pressedMouseButtons & 1 != 0 else {
            if ziehtEtwas { maustaste(false) }
            return
        }
        if !ziehtEtwas {
            // Was aus der eigenen Ablage herausgezogen wird, soll sie nicht als „Hier loslassen“ wieder anbieten
            guard Ablage.shared.rausGezogen == nil else { return }
            let pb = NSPasteboard(name: .drag)
            guard pb.changeCount != ziehStand else { return }
            let typen = Set(pb.types ?? [])
            let passend: Set<NSPasteboard.PasteboardType> = [.fileURL, .URL, .string, .png, .tiff, NSPasteboard.PasteboardType("public.url")]
            guard !typen.isDisjoint(with: passend) else { return }
            ziehtEtwas = true
            Ablage.shared.ziehen = true
            Ablage.shared.ziehPruefen()
            if Pref.bool(Pref.ablageAn) { ziehEbene(true) }
        }
        guard Pref.bool(Pref.ablageAn), !model.hidden, !model.gesperrt, !model.inMissionControl, let fang = ziehFang() else { return }
        let p = NSEvent.mouseLocation
        guard fang.contains(p) else { return }
        // Die Notch muss das Ziehen annehmen können
        if panel.ignoresMouseEvents, activeRect.insetBy(dx: -2, dy: -2).contains(p) { panel.ignoresMouseEvents = false }
        if !(model.expanded && model.aktuelleSeite == .ablage) {
            collapseTimer?.cancel(); collapseTimer = nil
            model.ablageOeffnen()
        }
    }

    private func clickedOutside() {
        if !Probe.active, model.expanded, !activeRect.contains(NSEvent.mouseLocation) { model.setExpanded(false) }
    }

    // MARK: Gesten

    /// Seitenwechsel nach unten: Richtung, die beim Loslassen gilt (Schwelle erreicht), sonst 0
    private var seitenZiel = 0
    /// Offen nach oben gewischt bis zur Schwelle: beim Loslassen schließen
    private var schliessZiel = false
    private enum Achse { case vertikal, horizontal }
    private var achse: Achse?
    /// Beginn der Geste und letzter senkrechter Weg: ein schneller kurzer Wisch wechselt auch ohne Schwelle
    private var gestenStart = Date.distantPast
    private var seitenDy: CGFloat = 0
    /// Diese Geste verstellt das Timer-Lineal (zur Seite wischen auf der Timer-Seite, Richard 10.12.2026)
    /// Welches Lineal (true = Pomodoro), nil = die Geste verstellt keins
    private var linealSeite: Bool?
    /// Offen zur Seite gewischt bis zur Schwelle: beim Loslassen den Song wechseln (1 = nächster, −1 = voriger)
    private var songZiel = 0
    /// Kommt kein Loslassen an (Zeiger aus der Notch gewandert), wird die Anzeige trotzdem wieder normal
    private var songWischAus: DispatchWorkItem?

    /// Zur Seite wischen auf der offenen Musik-Seite beenden: bei erreichter Schwelle springen, dann federt
    /// der Knopf zurück und die anderen werden wieder weiß (Vorbild: gut 0,15 s, kleiner Überschwinger)
    private func songWischEnde(springen: Bool) {
        songWischAus?.cancel(); songWischAus = nil
        if springen, songZiel != 0 { songZiel > 0 ? model.media.next() : model.media.previous() }
        songZiel = 0
        if model.media.wischZug != 0 {
            withAnimation(.spring(response: 0.26, dampingFraction: 0.68)) { model.media.wischZug = 0 }
        }
    }

    private func scrolled(_ e: NSEvent) {
        guard e.hasPreciseScrollingDeltas, !model.gesperrt else { return }
        if e.phase == .began || e.phase == .mayBegin {
            scrollAccum = .zero; scrollLocked = false; seitenZiel = 0; schliessZiel = false; achse = nil; seitenDy = 0
            if songZiel != 0 || model.media.wischZug != 0 { songWischEnde(springen: false) }
            if let s = linealSeite { LinealWisch.ende[s]?(); linealSeite = nil }
            if e.phase == .began { gestenStart = Date() }
        }
        if e.momentumPhase != [] { return }
        if e.phase == .ended || e.phase == .cancelled {
            if songZiel != 0 || model.media.wischZug != 0 {
                songWischEnde(springen: e.phase == .ended)
                achse = nil; scrollAccum = .zero; scrollLocked = false
                return
            }
            if let s = linealSeite {
                LinealWisch.ende[s]?()
                linealSeite = nil; achse = nil
                scrollAccum = .zero; scrollLocked = false
                return
            }
            // Vertikaler Seitenwechsel: erst beim Loslassen, wenn die Schwelle (mit Vibration) erreicht war.
            // Nach oben gewischt: schließen (Schwelle oder schneller Wisch), sonst federt der Inhalt zurück
            var schliessen = false
            if e.phase == .ended, model.expanded {
                if schliessZiel || schnellerWisch() == -1 { schliessen = true }
                else if seitenZiel != 0 { model.blaettern(seitenZiel) }
                else if let r = schnellerWisch() { model.blaettern(r) }
            }
            if schliessen {
                model.setExpanded(false)
            } else if model.schliessZug != 0 {
                withAnimation(.spring(duration: 0.35, bounce: 0.15)) { model.schliessZug = 0 }
            }
            seitenZiel = 0; schliessZiel = false; achse = nil; seitenDy = 0
            scrollAccum = .zero; scrollLocked = false
            withAnimation(Motion.close) { model.pull = 0 }
            withAnimation(.spring(duration: 0.32, bounce: 0.25)) { model.seitenZug = 0 }
            return
        }
        guard !scrollLocked else { return }
        scrollAccum.width += e.scrollingDeltaX
        scrollAccum.height += e.scrollingDeltaY
        let natural = e.isDirectionInvertedFromDevice
        let dy = natural ? scrollAccum.height : -scrollAccum.height // > 0 = Finger nach unten
        let dx = natural ? scrollAccum.width : -scrollAccum.width   // > 0 = Finger nach rechts
        // Die Achse gilt ab dem ersten deutlichen Ausschlag für die ganze Geste: kein Song-Sprung
        // nach einem Seitenwechsel-Zug, der schräg ausläuft (Fehleranalyse 09.12.2026)
        if achse == nil, max(abs(scrollAccum.width), abs(scrollAccum.height)) > 6 {
            achse = abs(scrollAccum.height) > abs(scrollAccum.width) ? .vertikal : .horizontal
        }
        let vertical = achse.map { $0 == .vertikal } ?? (abs(scrollAccum.height) > abs(scrollAccum.width))
        let wechsel = Pref.string(Pref.seitenWechsel)

        // Timer-Seite: zur Seite wischen verstellt das Lineal wie Ziehen. Im horizontalen Modus nur mit dem Zeiger
        // auf dem Lineal, sonst wechselt es wie überall die Funktion (Richard 10.12.2026)
        // Ablage mit mehr Objekten als Platz: zur Seite wischen blättert durch die Objekte (SwiftUI scrollt selbst)
        if ablageBlaettert, achse == .horizontal { return }

        // Nur eine klar seitliche Geste stellt das Lineal: mindestens doppelt so weit zur Seite wie hoch/runter
        // (Richard 17.12.2026: senkrechtes Scrollen verstellte den Timer)
        if linealSeite == nil, achse == .horizontal, abs(scrollAccum.width) >= 2 * abs(scrollAccum.height), linealWischbar(wechsel) {
            linealSeite = model.aktuelleSeite == .pomodoro
            Probe.log("Lineal per Wischen: Beginn dx=\(Int(scrollAccum.width)) dy=\(Int(scrollAccum.height)) modus=\(wechsel)")
        }
        if let s = linealSeite {
            // Wird die Geste senkrecht, stellt sie das Lineal nicht weiter, und der Rest der Geste tut nichts
            if abs(scrollAccum.height) > abs(scrollAccum.width) {
                Probe.log("Lineal per Wischen: abgebrochen, Geste senkrecht dx=\(Int(scrollAccum.width)) dy=\(Int(scrollAccum.height))")
                LinealWisch.ende[s]?(); linealSeite = nil; scrollLocked = true
                return
            }
            LinealWisch.bewegen[s]?(dx)
            return
        }

        // Timer und Pomodoro bei „Zur Seite wischen“ (Richard 17.12.2026): senkrecht wischen tut dort nichts, fest.
        // Kein Dehnen, kein Schließen. Bei „Nach unten wischen“ geht es dort wie überall (Seitenwechsel)
        if vertical, model.expanded, achse != nil, wechsel == "horizontal", [.timer, .pomodoro].contains(model.aktuelleSeite) {
            if model.seitenZug != 0 { withAnimation(.spring(duration: 0.25)) { model.seitenZug = 0 } }
            if model.schliessZug != 0 { withAnimation(.spring(duration: 0.25)) { model.schliessZug = 0 } }
            seitenZiel = 0; schliessZiel = false; seitenDy = 0
            return
        }

        // Offen nach oben wischen schließt immer (wie beim Vorbild), die Seiten wechselt nur Wischen nach unten
        // (Richard 14.12.2026)
        if vertical, model.expanded, achse != nil {
            if dy < 0 {
                if model.seitenZug != 0 { withAnimation(.spring(duration: 0.25)) { model.seitenZug = 0 } }
                seitenZiel = 0
                schliessenZiehen(dy)
                return
            }
            if model.schliessZug != 0 { withAnimation(.spring(duration: 0.25)) { model.schliessZug = 0 } }
            schliessZiel = false
            if wechsel == "vertikal", seitenWechselVertikal(dy) { return }
            // Zur Seite wischen eingestellt: nach unten dehnt die Notch trotzdem mit, ohne Vibration und Wechsel
            if wechsel == "horizontal", seitenWechselVertikal(dy, wechseln: false) { return }
        }

        // Offen auf der Musik-Seite zur Seite wischen (Vorbild): Der Knopf in Wischrichtung rückt mit dem Finger
        // mit, die anderen werden grau; an der Schwelle vibriert es, gesprungen wird beim Loslassen
        if achse == .horizontal, model.expanded, wechsel != "horizontal", Pref.bool(Pref.swipeToSkip), songWischbar {
            let p = max(-1, min(1, -dx / 40)) // nach links = nächster
            withAnimation(.interactiveSpring(response: 0.3, dampingFraction: 0.86)) { model.media.wischZug = p }
            let ziel = abs(p) >= 1 ? (p > 0 ? 1 : -1) : 0
            if ziel != 0, songZiel == 0 { Haptics.tap() }
            songZiel = ziel
            songWischAus?.cancel()
            let w = DispatchWorkItem { [weak self] in self?.songWischEnde(springen: false) }
            songWischAus = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: w)
            return
        }

        if vertical {
            // Mitziehen bis zur Schwelle, dann auslösen
            let p = max(-1, min(1, dy / 40))
            let towardsOpen = !model.expanded && p > 0
            let towardsClose = model.expanded && p < 0
            // Zu und nach oben gewischt: aktuelle Aktivität wegwischen
            if !model.expanded, dy < -40, model.shown.isCompact || model.shown == .peek {
                scrollLocked = true
                model.dismissCurrent()
                return
            }
            withAnimation(.interactiveSpring(response: 0.2, dampingFraction: 0.86)) {
                model.pull = towardsOpen ? p : (towardsClose ? p * 0.6 : 0)
            }
            if abs(dy) > 40 {
                scrollLocked = true
                withAnimation(Motion.open) { model.pull = 0 }
                model.setExpanded(dy > 0)
            }
        } else if !vertical, abs(scrollAccum.width) > 40 {
            // Die Funktion wechselt nur in der eingestellten Richtung (Richard 10.12.2026): im vertikalen Modus
            // nie über Wischen zur Seite, im horizontalen nie über Wischen nach unten/oben (das öffnet/schließt nur)
            if wechsel == "horizontal", model.expanded {
                // Zur Seite wischen wechselt die Funktion
                scrollLocked = true
                model.blaettern(dx > 0 ? -1 : 1)
            } else if wechsel != "horizontal", Pref.bool(Pref.swipeToSkip), songWischbar {
                // Zur Seite wischen wechselt den Song (wieder da, Richard 09.12.2026): nach links = nächster
                scrollLocked = true
                dx < 0 ? model.media.next() : model.media.previous()
                Haptics.tap()
            }
        }
    }

    /// Probelauf: eine Wischgeste in 12 Schritten (Phasen wie vom Trackpad), danach Loslassen
    private func probeWisch(dx: CGFloat, dy: CGFloat) {
        func ereignis(_ phase: Int64, _ x: CGFloat, _ y: CGFloat) -> NSEvent? {
            guard let c = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                  wheel1: Int32(y), wheel2: Int32(x), wheel3: 0) else { return nil }
            c.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            c.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
            c.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(y))
            c.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(x))
            return NSEvent(cgEvent: c)
        }
        var t = 0.0
        let n = 12
        for i in 0...n + 1 {
            let phase: Int64 = i == 0 ? 1 : i <= n ? 2 : 4
            let sx = i == 0 || i > n ? 0 : dx / CGFloat(n), sy = i == 0 || i > n ? 0 : dy / CGFloat(n)
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in
                if let e = ereignis(phase, sx, sy) { self?.scrolled(e) }
            }
            t += 0.03
        }
    }

    /// Steht die Timer-Seite zum Stellen offen und der Zeiger auf dem Lineal? Nur bei Seiten wechseln „Zur Seite
    /// wischen“: Bei „Nach unten wischen“ stellt Wischen das Lineal nie, fest und nicht einstellbar (Richard
    /// 17.12.2026); mit der Maus ziehen geht immer.
    private func linealWischbar(_ wechsel: String) -> Bool {
        guard model.expanded, [.timer, .pomodoro].contains(model.aktuelleSeite) else { return false }
        // Nur wenn diese Seite das Lineal zeigt: Läuft ein normaler Timer, lässt sich der Pomodoro trotzdem stellen
        let p = model.aktuelleSeite == .pomodoro, t = NischeTimer.shared
        guard !(t.aktiv && (t.pomodoro != nil) == p), LinealWisch.bewegen[p] != nil else { return false }
        guard wechsel == "horizontal", let r = LinealWisch.rahmen[p] else { return false }
        // Zeiger in Fensterkoordinaten (unten links) → SwiftUI (oben links). Vom Zeiger aus gerechnet, nicht vom
        // Ereignis: nachgestellte Gesten (Probelauf) haben kein Fenster
        let w = panel.convertPoint(fromScreen: NSEvent.mouseLocation)
        let zeiger = CGPoint(x: w.x, y: hosting.bounds.height - w.y)
        return r.insetBy(dx: 0, dy: -10).contains(zeiger)
    }

    /// Ist gerade Musik zu sehen (offen auf der Musik-Seite oder klein in der Notch)?
    private var songWischbar: Bool {
        guard model.media.track != nil else { return false }
        if model.expanded { return model.aktuelleSeite == .media }
        return model.showsCompactMedia
    }

    /// Offen nach oben wischen: Der Inhalt folgt dem Finger (unscharf, blass, kleiner), an der Schwelle vibriert es,
    /// beim Loslassen schließt die Notch. Gemessen am Vorbild gut 1 s Fingerweg bis ganz verschwommen.
    private func schliessenZiehen(_ dy: CGFloat) {
        seitenDy = dy
        let schwelle: CGFloat = 60
        let p = min(1, abs(dy) / 100)
        withAnimation(.interactiveSpring(response: 0.28, dampingFraction: 0.86)) { model.schliessZug = p }
        let erreicht = abs(dy) >= schwelle
        if erreicht, !schliessZiel { Haptics.tap() }
        schliessZiel = erreicht
    }

    /// Offen nach unten wischen: Die Notch dehnt sich mit, an der Schwelle vibriert es, beim Loslassen wird
    /// gewechselt (false = nicht behandelt). `wechseln: false` (Seiten wechseln „Zur Seite wischen“): die Notch
    /// dehnt sich genauso mit, aber ohne Vibration und ohne Wechsel (Richard 17.12.2026)
    private func seitenWechselVertikal(_ dy: CGFloat, wechseln: Bool = true) -> Bool {
        let seiten = model.seiten
        let i = seiten.firstIndex(of: model.aktuelleSeite) ?? 0
        let richtung = dy > 0 ? 1 : -1
        // Nach unten geht es nach der letzten Seite wieder zur ersten (Richard 09.12.2026)
        let moeglich = richtung > 0 ? seiten.count > 1 : seiten.indices.contains(i + richtung)
        // Erste Seite, nach oben: wie bisher schließen (vorher angezeigtes Dehnen und Ziel verwerfen)
        if richtung < 0, !moeglich {
            seitenZiel = 0
            if model.seitenZug != 0 { withAnimation(.spring(duration: 0.25)) { model.seitenZug = 0 } }
            return false
        }
        seitenDy = dy
        // Gummiband (Richard 09.12.2026): je weiter gezogen, desto langsamer dehnt sich die Notch, bis 12 pt.
        // Die Vibration kommt erst nach gut 70 pt Fingerweg, danach lässt sie sich noch weiter ziehen.
        // Die träge Feder lässt einen schnellen Wisch nur wenig dehnen, gewechselt wird trotzdem (schnellerWisch)
        let schwelle: CGFloat = 72
        let fest = !wechseln
        var p = 1 - exp(-abs(dy) / 110)
        if !moeglich, !fest { p *= 0.3 }
        withAnimation(.interactiveSpring(response: 0.32, dampingFraction: 0.86)) { model.seitenZug = CGFloat(richtung) * p }
        let erreicht = moeglich && !fest && abs(dy) >= schwelle
        if erreicht, seitenZiel == 0 { Haptics.tap() }
        seitenZiel = erreicht ? richtung : 0
        return true
    }

    /// Kurzer, schneller Wisch (unter 0,3 s, mindestens 18 pt) ohne die Schwelle: trotzdem auslösen.
    /// −1 = nach oben (schließen, in jedem Modus), 1 = nach unten (nächste Seite, nur im vertikalen Modus).
    private func schnellerWisch() -> Int? {
        guard achse == .vertikal, abs(seitenDy) >= 18, Date().timeIntervalSince(gestenStart) < 0.3 else { return nil }
        if seitenDy < 0 { return -1 }
        guard Pref.string(Pref.seitenWechsel) == "vertikal", model.seiten.count > 1 else { return nil }
        return 1
    }

    // MARK: Vollbild

    /// Zählt die Prüfungen: Nur die Antwort der jüngsten zählt
    private var vollbildLauf = 0

    private func updateFullscreen() {
        vollbildLauf += 1
        // Gesperrt: Der Sperrbildschirm sieht wie ein Vollbild aus, zählt aber nicht (Sperrbildschirm.swift)
        if model.gesperrt { model.hidden = !Pref.bool(Pref.enableLockScreen); return }
        guard let app = NSWorkspace.shared.frontmostApplication else { model.hidden = false; return }
        guard Pref.bool(Pref.hideInFullscreen), let s = screen else { model.hidden = false; return }
        let pid = app.processIdentifier, lauf = vollbildLauf
        let mainH = NSScreen.screens.first?.frame.height ?? s.frame.height
        // CG-Koordinaten: Ursprung oben links.
        let target = CGRect(x: s.frame.minX, y: mainH - s.frame.maxY, width: s.frame.width, height: s.frame.height)
        // Im Hintergrund fragen: Antwortet die vorderste App gerade nicht (startet, hängt), stand sonst der
        // Hauptfaden bis zu einer Sekunde, und mit ihm jede Taste im System (die Tasten-Abgriffe laufen dort)
        DispatchQueue.global(qos: .userInitiated).async {
            let full = Self.istVollbild(pid: pid, target: target)
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.vollbildLauf == lauf, !self.model.gesperrt else { return }
                    if self.model.hidden != full { self.model.hidden = full }
                }
            }
        }
    }

    nonisolated private static func istVollbild(pid: pid_t, target: CGRect) -> Bool {
        // Zuerst die Bedienungshilfen fragen: Auf Macs mit Notch liegt ein Vollbild-Fenster unter der Notch
        // (y = 33, nicht bildschirmhoch) und sieht dann genauso aus wie ein maximiertes Fenster.
        if let ax = axVollbild(pid) { return ax }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { w in
            guard (w[kCGWindowOwnerPID as String] as? pid_t) == pid,
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let r = CGRect(dictionaryRepresentation: b as CFDictionary) else { return false }
            return r.equalTo(target)
        }
    }

    /// Ist das vorderste Fenster der App im Vollbild? nil, wenn die Bedienungshilfen es nicht verraten
    /// (keine Freigabe oder die App meldet kein Fenster); dann gilt der Vergleich der Fenstergröße.
    nonisolated private static func axVollbild(_ pid: pid_t) -> Bool? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        for n in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            var w: CFTypeRef?
            guard AXUIElementCopyAttributeValue(app, n as CFString, &w) == .success, let w,
                  CFGetTypeID(w) == AXUIElementGetTypeID() else { continue }
            var v: CFTypeRef?
            if AXUIElementCopyAttributeValue(w as! AXUIElement, "AXFullScreen" as CFString, &v) == .success,
               let an = v as? Bool { return an }
        }
        return nil
    }
}
