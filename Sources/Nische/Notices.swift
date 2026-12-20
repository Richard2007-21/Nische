import AppKit
import SwiftUI
import IOKit.ps
import CoreAudio

/// Kurze Mitteilung im Stil der HUDs (Akku, Kopfhörer).
struct Notice: Equatable {
    /// Breite eines Flügels: so breit, dass der Name ganz passt (mindestens wie die HUDs)
    var wing: CGFloat {
        // Akku: nur so breit, wie das Gezeigte braucht (Richard 11.12.2026: sah mit ausgeblendetem Namen und
        // Prozent riesig aus). Beide Flügel sind gleich breit, die Notch wächst also symmetrisch.
        if case .battery(let level, _) = trailing {
            func breite(_ s: String) -> CGFloat {
                ceil((s as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)]).width)
            }
            let akku = BatteryGlyph.breite + 11.5 + 6
            let prozent = breite("\(level) %") + 2
            switch (akkuName, akkuProzent) {
            // Name links, Prozent und Akku rechts
            case (true, true): return min(150, max(breite(label) + 12 + 8, prozent + 5 + akku))
            case (true, false): return min(150, max(breite(label) + 12 + 8, akku))
            // Ohne Name: Prozent links, Akku rechts
            case (false, true): return max(prozent + 12 + 6, akku)
            // Nur der Akku
            case (false, false): return akku
            }
        }
        // Nur Symbol und Haken (z. B. kopiert): direkt neben der Notch, nicht breiter
        if label.isEmpty, case .haken = trailing { return 34 }
        if label.isEmpty, case .symbol = trailing { return 34 }
        // Kopfhörer: links die AirPods, rechts der Akku-Ring
        if label.isEmpty, kopfhoerer != nil { return 44 }
        if schloss { return 34 }
        if fokus, label.isEmpty { return 46 }
        let w = (label as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)]).width
        return min(150, max(92.5, ceil(w) + 9 + 18 + 7 + 10))
    }
    enum Trailing: Equatable {
        case battery(level: Int, charging: Bool)
        case text(String)
        /// Grüner Haken (z. B. „in die Zwischenablage kopiert“)
        case haken
        /// Nur ein Symbol rechts (z. B. Papierflieger: an die KI gesendet)
        case symbol(String)
        /// Akku als Ring (Kopfhörer)
        case ring(level: Int, tint: Color)
        /// Kurzer Text in eigener Farbe (Fokus „An“/„Aus“)
        case farbtext(String, Color)
        case none
    }
    var symbol: String
    var label: String
    var tint: Color = .white
    var trailing: Trailing = .none
    /// Statt des Symbols links das Symbol dieser App (Bundle-ID), z. B. T3 Code beim Senden an die KI
    var app: String? = nil
    /// Kopfhörer: links (je nach Einstellung) die sich drehenden AirPods statt des Symbols
    var kopfhoerer: KopfhoererArt? = nil
    /// Animation der Kopfhörer aus einer installierten App, falls vorhanden (siehe AirPodsVideo)
    var kopfhoererVideo: URL? = nil
    var id = UUID()
    /// Schloss im Sperrbildschirm (geht beim Entsperren auf)
    var schloss = false
    /// Fokus-Meldung (Symbol federt beim Erscheinen)
    var fokus = false
    var isBattery: Bool { if case .battery = trailing { return true } else { return false } }
    /// Akku-Meldungen wie auf dem iPhone: links nur das Wort, rechts Prozent und Akku in der Farbe
    var ohneSymbol: Bool { isBattery }
    /// Akku: Name und Prozent zeigen? (Einstellungen → Akku)
    var akkuName: Bool { !label.isEmpty && !Pref.bool(Pref.hideBatteryLabel) }
    var akkuProzent: Bool { !Pref.bool(Pref.hideBatteryPercentage) }
}

// MARK: - Akku

@MainActor
final class BatteryWatcher {
    var onNotice: ((Notice) -> Void)?
    private var source: CFRunLoopSource?
    private var lastCharging: Bool?
    private var lastLevel: Int?
    private var warned = false

    static func read() -> (level: Int, charging: Bool, plugged: Bool)? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            let cur = d[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = d[kIOPSMaxCapacityKey] as? Int ?? 100
            let charging = d[kIOPSIsChargingKey] as? Bool ?? false
            let plugged = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            return (Int((Double(cur) / Double(Swift.max(max, 1)) * 100).rounded()), charging, plugged)
        }
        return nil
    }

    func start() {
        let me = Unmanaged.passUnretained(self).toOpaque()
        if let s = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let w = Unmanaged<BatteryWatcher>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { w.changed() }
        }, me)?.takeRetainedValue() {
            source = s
            CFRunLoopAddSource(CFRunLoopGetMain(), s, .defaultMode)
        }
        if let b = Self.read() { lastCharging = b.plugged; lastLevel = b.level }
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.powerModeChanged() }
        }
    }

    private func changed() {
        guard let b = Self.read() else { return }
        guard Pref.bool(Pref.enableBattery) else {
            // Aus: den Stand trotzdem mitführen. Sonst meldete das Einschalten später „Laden“, obwohl das Netzteil
            // längst steckt
            lastCharging = b.plugged; lastLevel = b.level
            if b.plugged || b.level > Int(Pref.double(Pref.lowBatteryThreshold)) { warned = false }
            return
        }
        if let was = lastCharging, was != b.plugged, b.plugged {
            // iPhone: Stromsparmodus gelb, sonst unter 20 % rot, darüber grün
            onNotice?(Notice(symbol: "bolt.fill", label: L("Laden"), tint: Self.farbe(level: b.level, sonst: NotchFarbe.iosGruen),
                             trailing: .battery(level: b.level, charging: true)))
        }
        lastCharging = b.plugged
        let threshold = Int(Pref.double(Pref.lowBatteryThreshold))
        if !b.plugged, b.level <= threshold, (lastLevel ?? 100) > threshold || !warned, Pref.bool(Pref.warnOnLowBattery) {
            warned = true
            onNotice?(Notice(symbol: "battery.25percent", label: L("Akku schwach"), tint: Self.farbe(level: b.level, sonst: NotchFarbe.lowBattery),
                             trailing: .battery(level: b.level, charging: false)))
            if Pref.bool(Pref.playSoundOnLowBattery) { NSSound(named: "Funk")?.play() }
        }
        if b.plugged || b.level > threshold { warned = false }
        lastLevel = b.level
    }

    private func powerModeChanged() {
        // Stromsparmodus meldet sie immer, wenn Akku an ist (Einstellung entfernt, Richard 14.12.2026)
        guard Pref.bool(Pref.enableBattery) else { return }
        let on = ProcessInfo.processInfo.isLowPowerModeEnabled
        let level = Self.read()?.level ?? 0
        onNotice?(Notice(symbol: on ? "bolt.badge.automatic.fill" : "bolt.fill", label: on ? L("Stromsparmodus") : L("Stromsparmodus aus"),
                         tint: Self.farbe(level: level, sonst: .white), trailing: .battery(level: level, charging: Self.read()?.plugged ?? false)))
    }

    /// Farbe des Akkus wie beim iPhone (Richard 07.12.2026): Stromsparmodus an → immer gelb. Rot nur bei wenig Akku
    /// (20 % oder weniger) ohne Stromsparmodus. Sonst die Farbe der Meldung (grün beim Laden, weiß).
    static func farbe(level: Int, sonst: Color) -> Color {
        if ProcessInfo.processInfo.isLowPowerModeEnabled { return NotchFarbe.iosGelb }
        if level <= 20 { return NotchFarbe.lowBattery }
        return sonst
    }
}

// MARK: - Kopfhörer und Lautsprecher

/// Meldet, wenn die Tonausgabe auf ein anderes Gerät wechselt (AirPods verbunden, Kopfhörer eingesteckt …).
/// Braucht keine Bluetooth-Freigabe.
@MainActor
final class OutputWatcher {
    var onNotice: ((Notice) -> Void)? { didSet { kopfhoerer.onNotice = onNotice } }
    private var last: AudioDeviceID?
    private let kopfhoerer = KopfhoererWaechter()

    func start() {
        last = SystemVolume.defaultOutput()
        GeraeteKatalog.auffrischen()
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.changed() }
        }
    }

    private func changed() {
        guard let id = SystemVolume.defaultOutput(), id != last else { return }
        last = id
        // Das Zeichen der Ausgabe im Player (unten rechts) stimmt sofort wieder
        NotificationCenter.default.post(name: GeraeteKatalog.geaendert, object: nil)
        // Gemeldet wird nur, wenn „Verbindungen“ an ist, und nie der Wechsel zurück auf die eingebauten
        // Lautsprecher: „… Verbunden“ passte dort nicht.
        guard Pref.bool(Pref.enableConnectivity) else { return }
        // Kopfhörer mit Kabel an der Klinkenbuchse: macOS führt sie als eingebautes Gerät, darum kam bisher
        // gar nichts (Richard 11.12.2026). Jetzt das Kopfhörer-Symbol wie bei Bluetooth, nur ohne Akku-Ring.
        if AudioOutput.istKlinke(id) {
            Probe.log("ausgabe: Kabelkopfhörer an der Klinke")
            onNotice?(KopfhoererWaechter.kabel(symbol: "headphones"))
            return
        }
        guard AudioOutput.transport(id) != kAudioDeviceTransportTypeBuiltIn else { return }
        let name = AudioOutput.name(id)
        // Bluetooth-Kopfhörer: AirPods links, Akku-Ring rechts, ohne Text
        if AudioOutput.istBluetooth(id) { kopfhoerer.verbunden(name: name); return }
        let symbol = AudioOutput.symbol(for: id)
        // Kopfhörer mit Kabel über USB-C (EarPods, Adapter): ebenfalls nur das Symbol
        if AudioOutput.istKopfhoererSymbol(symbol) {
            Probe.log("ausgabe: Kabelkopfhörer \(symbol)")
            onNotice?(KopfhoererWaechter.kabel(symbol: symbol))
            return
        }
        let short = name.count > 22 ? String(name.prefix(21)) + "…" : name
        onNotice?(Notice(symbol: symbol, label: short, trailing: .text(L("Verbunden"))))
    }
}

// MARK: - Ansicht

struct NoticeView: View {
    /// Die letzte Meldung bleibt ausgeblendet stehen: Video und 3D-Modell laufen nur, solange sie zu sehen ist
    @Environment(\.notchActive) private var aktiv
    let notice: Notice
    let notch: CGSize

    var body: some View {
        let wing = notice.wing
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                if let app = notice.app {
                    AppIcon(bundleID: app, size: 18)
                } else if let v = notice.kopfhoererVideo, Pref.string(Pref.connectivityStyle) != "symbol" {
                    SchleifenVideo(url: v, laeuft: aktiv).frame(width: 35, height: 35)
                } else if let k = notice.kopfhoerer, k.hat3D, Pref.string(Pref.connectivityStyle) != "symbol" {
                    AirPods3D(art: k, laeuft: aktiv).frame(width: 30, height: 24)
                } else if notice.kopfhoerer != nil {
                    // Zweifarbig wie in der Lautstärkeanzeige: weiß, die Lautsprechergitter grau
                    Image(systemName: notice.symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color(white: 0.45))
                        .frame(width: 26)
                } else if !notice.ohneSymbol {
                    Image(systemName: notice.symbol)
                        .font(.system(size: notice.schloss ? 13 : 11.5, weight: .semibold))
                        .foregroundStyle(notice.tint)
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffect(.bounce, value: notice.fokus ? notice.id : nil)
                        .frame(width: 18)
                }
                if !notice.label.isEmpty, !notice.isBattery || notice.akkuName {
                    Text(notice.label)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                } else if case .battery(let level, _) = notice.trailing, notice.akkuProzent {
                    // Ohne Name steht die Zahl links und der Akku allein rechts: so bleibt die Meldung schmal
                    Text("\(level) %")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(notice.tint)
                        .lineLimit(1).fixedSize()
                }
            }
            .padding(.leading, notice.ohneSymbol ? 12 : 9)
            .frame(width: wing, alignment: .leading)
            Spacer(minLength: 0)
            Group {
                switch notice.trailing {
                case .battery(let level, let charging):
                    // Wie auf dem iPhone: Zahl und Akku beide in der Farbe des Zustands
                    HStack(spacing: 5) {
                        if notice.akkuProzent, notice.akkuName {
                            Text("\(level) %")
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .foregroundStyle(notice.tint)
                        }
                        BatteryGlyph(level: level, tint: notice.tint, charging: charging)
                    }
                case .haken:
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(NotchFarbe.iosGruen)
                case .farbtext(let t, let farbe):
                    Text(t).font(.system(size: 12, weight: .semibold)).foregroundStyle(farbe)
                case .ring(let level, let tint):
                    AkkuRing(level: level, tint: tint)
                case .symbol(let s):
                    Image(systemName: s)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                case .text(let t):
                    Text(t).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.secondary)
                case .none:
                    EmptyView()
                }
            }
            .padding(.trailing, 11.5)
            .frame(width: wing, alignment: .trailing)
        }
        .frame(height: notch.height)
    }
}

/// Kleiner Akku wie in der Menüleiste
struct BatteryGlyph: View {
    let level: Int
    let tint: Color
    /// Am Strom: Blitz im Akku wie bei iOS
    var charging = false
    /// Breite samt Pol
    static let breite: CGFloat = 25.5

    var body: some View {
        HStack(spacing: 1) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(tint.opacity(0.32))
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(tint)
                    .frame(width: max(2, 21 * CGFloat(min(100, max(0, level))) / 100))
                    .padding(1)
                if charging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 8, weight: .black))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.5), radius: 0.5)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(width: 23, height: 11)
            RoundedRectangle(cornerRadius: 1).fill(tint.opacity(0.32)).frame(width: 1.5, height: 4)
        }
    }
}


/// Farben der Meldungen
enum NotchFarbe {
    static let charging = Color(.sRGB, red: 0.553, green: 0.922, blue: 0.573)
    /// iOS-Systemfarben (dunkel) für die Akku-Meldungen wie auf dem iPhone
    static let iosGruen = Color(.sRGB, red: 0.188, green: 0.820, blue: 0.345)
    static let iosGelb = Color(.sRGB, red: 1, green: 0.839, blue: 0.039)
    static let lowBattery = Color(.sRGB, red: 0.98, green: 0.388, blue: 0.459)
    static let rose = Color(.sRGB, red: 0.957, green: 0.247, blue: 0.369)
}
