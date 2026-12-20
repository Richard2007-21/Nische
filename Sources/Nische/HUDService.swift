import AppKit
import CoreAudio
import AudioToolbox
import ApplicationServices

/// `tastatur`: Beleuchtung der Tastatur (⌘ + Helligkeitstasten, Richard 17.12.2026)
enum HUDKind: Equatable { case volume, brightness, tastatur }

struct HUDState: Equatable {
    var kind: HUDKind
    var level: Double
    var muted: Bool
}

// MARK: - Lautstärke (CoreAudio)

enum SystemVolume {
    static func defaultOutput() -> AudioDeviceID? {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        let s = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return s == noErr && id != 0 ? id : nil
    }

    private static var volumeAddr = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    private static var muteAddr = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)

    static var isControllable: Bool {
        guard let d = defaultOutput() else { return false }
        var settable: DarwinBoolean = false
        return AudioObjectHasProperty(d, &volumeAddr)
            && AudioObjectIsPropertySettable(d, &volumeAddr, &settable) == noErr && settable.boolValue
    }

    static var volume: Double {
        get {
            guard let d = defaultOutput() else { return 0 }
            var v = Float32(0); var size = UInt32(MemoryLayout<Float32>.size)
            AudioObjectGetPropertyData(d, &volumeAddr, 0, nil, &size, &v)
            // Fremde Audiotreiber melden mitunter Unsinn: NaN bräche später bei Int(…) in der Anzeige ab
            return v.isFinite ? Double(v) : 0
        }
        set {
            guard let d = defaultOutput() else { return }
            var v = Float32(min(max(newValue, 0), 1))
            AudioObjectSetPropertyData(d, &volumeAddr, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
        }
    }

    static var muted: Bool {
        get {
            guard let d = defaultOutput(), AudioObjectHasProperty(d, &muteAddr) else { return false }
            var m = UInt32(0); var size = UInt32(MemoryLayout<UInt32>.size)
            AudioObjectGetPropertyData(d, &muteAddr, 0, nil, &size, &m)
            return m != 0
        }
        set {
            guard let d = defaultOutput(), AudioObjectHasProperty(d, &muteAddr) else { return }
            var m = UInt32(newValue ? 1 : 0)
            AudioObjectSetPropertyData(d, &muteAddr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m)
        }
    }
}

// MARK: - Helligkeit (DisplayServices, privat)

enum SystemBrightness {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let getFn: Get? = dlsym(handle, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: Get.self) }
    private static let setFn: Set? = dlsym(handle, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: Set.self) }

    static var builtInDisplay: CGDirectDisplayID {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16); var n: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &n)
        return ids.prefix(Int(n)).first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID()
    }

    /// Lässt sich die Helligkeit hier wirklich lesen? Ohne eingebautes Display (Deckel zu am Monitor) scheitert das
    /// oft. Dann bleibt die Taste beim System, statt verschluckt zu werden und einen erfundenen Wert zu zeigen.
    static var isAvailable: Bool {
        guard let getFn, setFn != nil else { return false }
        var b: Float = 0
        return getFn(builtInDisplay, &b) == 0
    }

    static var brightness: Double {
        get {
            var b: Float = 0
            _ = getFn?(builtInDisplay, &b)
            return b.isFinite ? Double(b) : 0   // privater Aufruf: NaN nicht weiterreichen
        }
        set { _ = setFn?(builtInDisplay, Float(min(max(newValue, 0), 1))) }
    }
}

// MARK: - Tastaturbeleuchtung (CoreBrightness, privat)

/// Beleuchtung der eingebauten Tastatur über `KeyboardBrightnessClient` (wie die Tasten F5/F6 älterer MacBooks)
@MainActor
enum SystemTastaturLicht {
    private typealias Get = @convention(c) (AnyObject, Selector, UInt64) -> Float
    private typealias Set = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool
    private static let klient: NSObject? = {
        _ = dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY)
        return (NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type)?.init()
    }()
    /// Kennung der eingebauten Tastatur (erste mit Beleuchtung)
    private static let tastatur: UInt64? = {
        guard let k = klient, k.responds(to: Selector(("copyKeyboardBacklightIDs"))),
              let ids = k.perform(Selector(("copyKeyboardBacklightIDs")))?.takeRetainedValue() as? [NSNumber] else { return nil }
        return ids.first?.uint64Value
    }()
    private static let getSel = Selector(("brightnessForKeyboard:"))
    private static let setSel = Selector(("setBrightness:forKeyboard:"))

    static var isAvailable: Bool {
        guard let k = klient, tastatur != nil else { return false }
        return k.responds(to: getSel) && k.responds(to: setSel)
    }

    static var brightness: Double {
        get {
            guard let k = klient, let id = tastatur, let imp = k.method(for: getSel) else { return 0 }
            let b = unsafeBitCast(imp, to: Get.self)(k, getSel, id)
            return b.isFinite ? Double(b) : 0
        }
        set {
            guard let k = klient, let id = tastatur, let imp = k.method(for: setSel) else { return }
            _ = unsafeBitCast(imp, to: Set.self)(k, setSel, Float(min(max(newValue, 0), 1)), id)
        }
    }
}

// MARK: - Tasten abfangen und eigene Anzeige zeigen

/// Fängt Lautstärke- und Helligkeitstasten ab (braucht Bedienungshilfen),
/// ändert den Wert selbst und unterdrückt so die Systemanzeige.
@MainActor
final class HUDService {
    /// Taste gedrückt (auch jede Wiederholung beim Halten): neuer Stand, und ob der Wert schon am Anschlag war
    var onChange: ((HUDState, Bool) -> Void)?
    /// Taste losgelassen; true, wenn der letzte Druck am Anschlag war
    var onRelease: ((Bool) -> Void)?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var brightnessTarget: Double?
    private var brightnessTimer: Timer?
    private var tastaturZiel: Double?
    private var tastaturTimer: Timer?
    private var trustTimer: Timer?
    /// Tasten, deren Drücken wir abgefangen haben. Nur deren Loslassen wird ebenfalls abgefangen;
    /// sonst bleibt bei macOS eine Taste „gedrückt“ und die Lautstärke läuft bis zum Anschlag.
    private var swallowedDown: Set<Int> = []
    /// War der letzte Druck am Anschlag (Wert ließ sich nicht weiter ändern)?
    private var lastAtLimit = false

    private static let step = 1.0 / 16.0
    private static let fineStep = 1.0 / 64.0

    func start() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if AXIsProcessTrustedWithOptions(opts) {
            installTap()
        } else {
            // Warten, bis die Berechtigung erteilt ist.
            trustTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] t in
                // Läuft schon im Hauptfaden: ohne Umweg über einen Task kommt nach invalidate() nichts mehr nach
                MainActor.assumeIsolated {
                    guard t.isValid, let self, AXIsProcessTrusted() else { return }
                    t.invalidate(); self.installTap()
                }
            }
            trustTimer?.tolerance = 0.5
        }
    }

    private func installTap() {
        guard tap == nil else { return }
        let mask: CGEventMask = (1 << 14) | (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: mask, callback: hudTapCallback, userInfo: me) else { return }
        tap = t
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
    }

    fileprivate func reenable() { if let tap { CGEvent.tapEnable(tap: tap, enable: true) } }

    /// true = Ereignis wird verschluckt.
    fileprivate func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let fine = event.flags.contains(.maskShift) && event.flags.contains(.maskAlternate)
        let befehl = event.flags.contains(.maskCommand)
        if type.rawValue == 14 {
            guard let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else { return false }
            let code = (ns.data1 & 0xFFFF_0000) >> 16
            let down = ((ns.data1 & 0xFF00) >> 8) == 0xA
            switch code {
            case 0, 1, 7, 2, 3: return key(code, down: down, fine: fine, befehl: befehl)
            default: return false
            }
        }
        // Neuere Apple-Tastaturen schicken Helligkeit als normale Taste (144/145).
        let key = event.getIntegerValueField(.keyboardEventKeycode)
        if key == 144 || key == 145 { return self.key(Int(key), down: type != .keyUp, fine: fine, befehl: befehl) }
        return false
    }

    /// Eine der Tasten wurde gedrückt oder losgelassen. Codes: 0 lauter, 1 leiser, 7 stumm, 2 heller, 3 dunkler
    /// (NX_KEYTYPE_…); 144/145 heller/dunkler auf neueren Tastaturen. true = Ereignis wird verschluckt.
    /// Der Probelauf ruft das direkt auf (ohne Bedienungshilfen).
    @discardableResult
    func key(_ code: Int, down: Bool, fine: Bool = false, befehl: Bool = false) -> Bool {
        if !down {
            guard swallowedDown.remove(code) != nil else { return false }
            onRelease?(lastAtLimit)
            return true
        }
        switch code {
        case 0, 1, 7:
            guard Pref.bool(Pref.enableVolume), SystemVolume.isControllable else { return false }
            volumeKey(code, fine: fine)
        default:
            // Mit ⌘: Tastaturbeleuchtung statt Display (Richard 17.12.2026)
            if befehl, Pref.bool(Pref.enableBrightness), Pref.bool(Pref.tastaturLichtMitBefehl), SystemTastaturLicht.isAvailable {
                tastaturKey(up: code == 2 || code == 144, fine: fine)
                break
            }
            guard Pref.bool(Pref.enableBrightness), SystemBrightness.isAvailable else { return false }
            brightnessKey(up: code == 2 || code == 144, fine: fine)
        }
        swallowedDown.insert(code)
        return true
    }

    private func volumeKey(_ code: Int, fine: Bool) {
        let step = fine ? Self.fineStep : Self.step
        var v = SystemVolume.volume
        var m = SystemVolume.muted
        let before = v
        switch code {
        case 7: m.toggle(); SystemVolume.muted = m
        case 0:
            if m { m = false; SystemVolume.muted = false }
            v = min(1, (v / step).rounded() * step + step); SystemVolume.volume = v
        default:
            v = max(0, (v / step).rounded() * step - step); SystemVolume.volume = v
            if v == 0 { m = true; SystemVolume.muted = true } else if m { m = false; SystemVolume.muted = false }
        }
        let atLimit = (code == 0 && before >= 0.999) || (code == 1 && before <= 0.001)
        lastAtLimit = atLimit
        onChange?(HUDState(kind: .volume, level: v, muted: m), atLimit)
    }

    private func brightnessKey(up: Bool, fine: Bool) {
        let step = fine ? Self.fineStep : Self.step
        let current = brightnessTarget ?? SystemBrightness.brightness
        let target = min(1, max(0, (current / step).rounded() * step + (up ? step : -step)))
        brightnessTarget = target
        let atLimit = (up && current >= 0.999) || (!up && current <= 0.001)
        lastAtLimit = atLimit
        onChange?(HUDState(kind: .brightness, level: target, muted: false), atLimit)
        animateBrightness(to: target)
    }

    private func tastaturKey(up: Bool, fine: Bool) {
        let step = fine ? Self.fineStep : Self.step
        let current = tastaturZiel ?? SystemTastaturLicht.brightness
        let target = min(1, max(0, (current / step).rounded() * step + (up ? step : -step)))
        tastaturZiel = target
        let atLimit = (up && current >= 0.999) || (!up && current <= 0.001)
        lastAtLimit = atLimit
        onChange?(HUDState(kind: .tastatur, level: target, muted: false), atLimit)
        tastaturTimer?.invalidate()
        let start = SystemTastaturLicht.brightness, began = Date(), duration = 0.12
        tastaturTimer = Self.zeitgeber(1 / 60) { [weak self] t in
            MainActor.assumeIsolated {
                guard t.isValid else { return }
                let p = min(1, Date().timeIntervalSince(began) / duration)
                SystemTastaturLicht.brightness = start + (target - start) * (1 - pow(1 - p, 3))
                if p >= 1 { t.invalidate(); self?.tastaturZiel = nil }
            }
        }
    }

    /// Zeitgeber, der auch läuft, während ein Menü offen ist oder ein Regler gezogen wird (die Tasten kommen dann
    /// auch an; sonst zählte die Anzeige weiter und die Helligkeit blieb stehen)
    private static func zeitgeber(_ takt: TimeInterval, _ lauf: @escaping @Sendable (Timer) -> Void) -> Timer {
        let t = Timer(timeInterval: takt, repeats: true, block: lauf)
        RunLoop.main.add(t, forMode: .common)
        return t
    }

    private func animateBrightness(to target: Double) {
        brightnessTimer?.invalidate()
        // Immer zügig und weich übergehend (Richard 09.12.2026: keine eigene Einstellung, und das Tempo der
        // Animationen unter Allgemein gilt nur für die Notch)
        let duration = 0.12
        let start = SystemBrightness.brightness
        let began = Date()
        brightnessTimer = Self.zeitgeber(1 / 120) { [weak self] t in
            // Der Zeitgeber läuft schon im Hauptfaden. Über einen Task käme ein Takt des alten Zeitgebers noch nach
            // invalidate() an: Er schriebe einen alten Zwischenwert und löschte das Ziel der nächsten Bewegung.
            MainActor.assumeIsolated {
                guard t.isValid else { return }
                let p = min(1, Date().timeIntervalSince(began) / duration)
                let eased = 1 - pow(1 - p, 3)
                SystemBrightness.brightness = start + (target - start) * eased
                if p >= 1 { t.invalidate(); self?.brightnessTarget = nil }
            }
        }
    }
}

private func hudTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                            refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let service = Unmanaged<HUDService>.fromOpaque(refcon).takeUnretainedValue()
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        MainActor.assumeIsolated { service.reenable() }
        return Unmanaged.passUnretained(event)
    }
    let swallow = MainActor.assumeIsolated { service.handle(type, event) }
    return swallow ? nil : Unmanaged.passUnretained(event)
}
