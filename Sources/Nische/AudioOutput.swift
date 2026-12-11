import CoreAudio
import AppKit

/// Ausgabegeräte: Symbol fürs aktuelle Gerät und Umschalten über ein Menü.
enum AudioOutput {
    struct Device { let id: AudioDeviceID; let name: String }

    static func name(_ id: AudioDeviceID) -> String {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var n: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &n) == noErr, let s = n?.takeRetainedValue() else { return "" }
        return s as String
    }

    static func transport(_ id: AudioDeviceID) -> UInt32 {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var t = UInt32(0); var size = UInt32(4)
        AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &t)
        return t
    }

    static func uid(_ id: AudioDeviceID) -> String {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var n: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &n) == noErr, let s = n?.takeRetainedValue() else { return "" }
        return s as String
    }

    /// Woher ein eingebautes Gerät spielt: „ispk“ Lautsprecher, „hdpn“ Kopfhörerbuchse
    static func datenquelle(_ id: AudioDeviceID) -> UInt32? {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDataSource, mScope: kAudioDevicePropertyScopeOutput,
                                              mElement: kAudioObjectPropertyElementMain)
        var q = UInt32(0); var size = UInt32(4)
        return AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &q) == noErr ? q : nil
    }

    /// Kopfhörer mit Kabel an der Klinkenbuchse (Richard 11.12.2026: Dafür kam kein Kopfhörer-Symbol).
    /// macOS führt sie als eingebautes Gerät: eigene Kennung „BuiltInHeadphoneOutputDevice“, Quelle „hdpn“,
    /// Name „Externe Kopfhörer“. Eines davon genügt.
    static func istKlinke(_ id: AudioDeviceID) -> Bool {
        istKlinke(transport: transport(id), uid: uid(id), quelle: datenquelle(id), name: name(id))
    }

    static func istKlinke(transport: UInt32, uid: String, quelle: UInt32?, name: String) -> Bool {
        guard transport == kAudioDeviceTransportTypeBuiltIn else { return false }
        let n = name.lowercased()
        return uid == "BuiltInHeadphoneOutputDevice" || quelle == 0x6864_706E // „hdpn“
            || n.contains("kopfhörer") || n.contains("headphone") || n.contains("headset")
    }

    /// Zeigt das Symbol Kopfhörer (und nicht Lautsprecher, Bildschirm …)?
    static func istKopfhoererSymbol(_ s: String) -> Bool {
        s.hasPrefix("airpods") || s.hasPrefix("beats.") && s != "beats.pill" || ["earpods", "earbuds", "headphones", "headset"].contains(s)
    }

    static var outputs: [Device] {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(0)
        AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size)
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids)
        return ids.filter { id in
            var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioDevicePropertyScopeOutput,
                                               mElement: kAudioObjectPropertyElementMain)
            var s = UInt32(0)
            return AudioObjectGetPropertyDataSize(id, &a, 0, nil, &s) == noErr && s > 0
        }.map { Device(id: $0, name: name($0)) }
    }

    static func setDefault(_ id: AudioDeviceID) {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var v = id
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &v)
    }

    static func istBluetooth(_ id: AudioDeviceID) -> Bool {
        let t = transport(id)
        return t == kAudioDeviceTransportTypeBluetooth || t == kAudioDeviceTransportTypeBluetoothLE
    }

    static func symbol(for id: AudioDeviceID?) -> String {
        guard let id else { return "laptopcomputer" }
        if istKlinke(id) { return "headphones" }
        // Der eingebaute Lautsprecher zuerst: Sein Name („MacBook Pro-Lautsprecher“) träfe sonst die
        // Erkennung von Bluetooth-Lautsprechern nach dem Namen
        if transport(id) == kAudioDeviceTransportTypeBuiltIn { return "laptopcomputer" }
        // Erst das genaue Gerät (Produktkennung, Name, Bauart: AirPods jeder Generation, EarPods, Beats,
        // Lautsprecher …). Kabelkopfhörer am Klinkenanschluss melden sich als eingebautes Gerät mit eigenem Namen.
        if let s = GeraeteKatalog.symbol(name: name(id)) { return s }
        switch transport(id) {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "tv"
        case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
        default: return "hifispeaker"
        }
    }

    static var currentSymbol: String { symbol(for: SystemVolume.defaultOutput()) }

    @MainActor static func showMenu() {
        let menu = NSMenu()
        let current = SystemVolume.defaultOutput()
        for d in outputs {
            let item = ClosureMenuItem(d.name) { setDefault(d.id) }
            item.state = d.id == current ? .on : .off
            item.image = NSImage(systemSymbolName: symbol(for: d.id), accessibilityDescription: nil)
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}
