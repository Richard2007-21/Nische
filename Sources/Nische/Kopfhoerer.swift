import AppKit
import AVFoundation
import SceneKit
import SwiftUI

// MARK: - Akku der AirPods

/// Akkustand von Bluetooth-Kopfhörern (links, rechts, Case), gelesen über `system_profiler`.
/// Braucht keine Bluetooth-Freigabe. Dauert etwa eine Sekunde, darum immer im Hintergrund.
struct KopfhoererAkku: Equatable {
    var links: Int?
    var rechts: Int?
    var hülle: Int?
    /// Produktkennung (z. B. 0x2027 = AirPods Pro 3), wählt die Animation
    var produkt: String?
    /// Wert für den Ring: der schwächere Stöpsel (wie bei Apple), sonst was da ist
    var stand: Int? { [links, rechts].compactMap { $0 }.min() ?? hülle }

    static func lesen(name: String, fertig: @escaping @MainActor (KopfhoererAkku?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
            p.arguments = ["SPBluetoothDataType", "-json"]
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            var ergebnis: KopfhoererAkku?
            if (try? p.run()) != nil {
                let data = out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                ergebnis = auswerten(data, name: name)
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { fertig(ergebnis) } }
        }
    }

    static func auswerten(_ data: Data, name: String) -> KopfhoererAkku? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let controller = json["SPBluetoothDataType"] as? [[String: Any]] else { return nil }
        func prozent(_ v: Any?) -> Int? {
            guard let s = v as? String else { return nil }
            return Int(s.filter(\.isNumber))
        }
        for c in controller {
            for eintrag in c["device_connected"] as? [[String: Any]] ?? [] {
                for (n, v) in eintrag {
                    guard n == name || name.isEmpty, let d = v as? [String: Any] else { continue }
                    let a = KopfhoererAkku(links: prozent(d["device_batteryLevelLeft"]),
                                           rechts: prozent(d["device_batteryLevelRight"]),
                                           hülle: prozent(d["device_batteryLevelCase"] ?? d["device_batteryLevelMain"]),
                                           produkt: (d["device_productID"] as? String)?.lowercased())
                    if a.stand != nil { return a }
                }
            }
        }
        return nil
    }
}

/// Bauart der Kopfhörer, für Symbol und 3D-Modell
enum KopfhoererArt: String {
    case pro, standard, max, andere

    init(name: String) {
        let n = name.lowercased()
        if n.contains("airpods max") { self = .max }
        else if n.contains("airpods pro") { self = .pro }
        else if n.contains("airpods") { self = .standard }
        else { self = .andere }
    }

    var symbol: String {
        switch self {
        case .pro: "airpodspro"
        case .standard: "airpods.gen3"
        case .max: "airpodsmax"
        case .andere: "headphones"
        }
    }

    /// Ein drehendes 3D-Modell gibt es für AirPods und AirPods Pro
    var hat3D: Bool { self == .pro || self == .standard }
}

// MARK: - Animation aus Alcove

/// Richard (09.12.2026): Die AirPods sollen genau so aussehen wie bei Alcove und auf der Dynamic Island.
/// Ist Alcove installiert, spielt Nische dessen Animation direkt aus der App ab (nur lesen, nichts kopiert,
/// nichts an Alcove geändert). Ohne Alcove (z. B. bei Johann) bleibt das eigene 3D-Modell.
enum AlcoveAnimation {
    static let ordner = URL(fileURLWithPath: "/Applications/Alcove.app/Contents/Resources")

    static func url(produkt: String?, art: KopfhoererArt) -> URL? {
        let name: String? = switch produkt {
        case "0x200e": "airpods-pro"
        case "0x2014", "0x2024": "airpods-pro-2"
        case "0x2027": "airpods-pro-3"
        case "0x2013": "airpods-3"
        case "0x2019", "0x201b": "airpods-4"
        case "0x200a", "0x201f": "airpods-max-silver"
        default:
            // Unbekannte Kennung: nach dem Namen
            switch art {
            case .pro: "airpods-pro-3"
            case .max: "airpods-max-silver"
            case .standard: "airpods-4"
            case .andere: nil
            }
        }
        guard let name else { return nil }
        let u = ordner.appendingPathComponent(name + ".mp4")
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }
}

/// Spielt ein kurzes Video in Dauerschleife ohne Ton (schwarzer Grund wie die Notch)
struct SchleifenVideo: NSViewRepresentable {
    let url: URL

    final class Ansicht: NSView {
        let player = AVQueuePlayer()
        var looper: AVPlayerLooper?
        let schicht = AVPlayerLayer()
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            schicht.player = player
            schicht.videoGravity = .resizeAspect
            layer?.addSublayer(schicht)
            player.isMuted = true
        }
        required init?(coder: NSCoder) { fatalError() }
        override func layout() { super.layout(); schicht.frame = bounds }
    }

    func makeNSView(context: Context) -> Ansicht {
        let v = Ansicht(frame: .zero)
        let item = AVPlayerItem(url: url)
        v.looper = AVPlayerLooper(player: v.player, templateItem: item)
        v.player.play()
        return v
    }

    func updateNSView(_ v: Ansicht, context: Context) {}

    static func dismantleNSView(_ v: Ansicht, coordinator: ()) { v.player.pause() }
}

// MARK: - Ring rechts

/// Akkustand als Ring wie bei Alcove: grün, unter der Schwelle rot. Füllt sich beim Erscheinen.
struct AkkuRing: View {
    let level: Int
    let tint: Color
    @State private var anteil: CGFloat = 0

    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.28), lineWidth: 2.6)
            Circle()
                .trim(from: 0, to: anteil)
                .stroke(tint, style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 16.5, height: 16.5)
        .onAppear {
            withAnimation(.easeOut(duration: 0.9).delay(0.15)) { anteil = CGFloat(min(100, max(1, level))) / 100 }
        }
        .onChange(of: level) { _, l in
            withAnimation(.easeOut(duration: 0.4)) { anteil = CGFloat(min(100, max(1, l))) / 100 }
        }
    }
}

// MARK: - 3D-Modell

/// Zwei AirPods, die sich langsam drehen (eigenes, einfaches 3D-Modell mit SceneKit).
struct AirPods3D: NSViewRepresentable {
    let art: KopfhoererArt

    func makeNSView(context: Context) -> SCNView {
        let v = SCNView(frame: .zero, options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
        v.scene = Self.szene(art)
        v.backgroundColor = .clear
        v.wantsLayer = true
        v.layer?.isOpaque = false
        v.antialiasingMode = .multisampling4X
        v.isPlaying = true
        v.rendersContinuously = true
        v.allowsCameraControl = false
        return v
    }

    func updateNSView(_ v: SCNView, context: Context) {}

    static func szene(_ art: KopfhoererArt) -> SCNScene {
        let s = SCNScene()
        let paar = SCNNode()
        let links = stoepsel(art)
        links.position = SCNVector3(-0.62, 0, 0)
        let rechts = stoepsel(art)
        rechts.scale = SCNVector3(-1, 1, 1)
        rechts.position = SCNVector3(0.62, 0, 0)
        paar.addChildNode(links)
        paar.addChildNode(rechts)
        paar.eulerAngles.x = 0.12
        paar.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 3.2)))
        s.rootNode.addChildNode(paar)

        let kamera = SCNNode()
        kamera.camera = SCNCamera()
        kamera.camera?.fieldOfView = 30
        kamera.position = SCNVector3(0, -0.2, 3.7)
        s.rootNode.addChildNode(kamera)

        let licht = SCNNode()
        licht.light = SCNLight()
        licht.light?.type = .directional
        licht.light?.intensity = 1150
        licht.eulerAngles = SCNVector3(-0.6, 0.5, 0)
        s.rootNode.addChildNode(licht)
        let fuell = SCNNode()
        fuell.light = SCNLight()
        fuell.light?.type = .ambient
        fuell.light?.intensity = 330
        s.rootNode.addChildNode(fuell)
        return s
    }

    private static func material(_ farbe: NSColor, glanz: CGFloat) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .blinn
        m.diffuse.contents = farbe
        m.specular.contents = NSColor(white: glanz, alpha: 1)
        m.shininess = 0.6
        return m
    }

    /// Ein Stöpsel: Kopf, Ohrstück (Pro: Silikon), Stiel nach unten
    private static func stoepsel(_ art: KopfhoererArt) -> SCNNode {
        let n = SCNNode()
        let weiss = material(NSColor(white: 0.97, alpha: 1), glanz: 0.9)

        let kopf = SCNNode(geometry: SCNSphere(radius: 0.42))
        kopf.geometry?.materials = [weiss]
        kopf.scale = SCNVector3(1, 0.92, 0.86)
        n.addChildNode(kopf)

        let ohr = SCNNode(geometry: SCNSphere(radius: art == .pro ? 0.27 : 0.22))
        ohr.geometry?.materials = [art == .pro ? material(NSColor(white: 0.88, alpha: 1), glanz: 0.2) : weiss]
        ohr.position = SCNVector3(0.3, 0.02, 0.12)
        n.addChildNode(ohr)

        // Schwarzes Gitter (Mikrofon) vorn am Kopf
        let gitter = SCNNode(geometry: SCNCylinder(radius: 0.08, height: 0.02))
        gitter.geometry?.materials = [material(NSColor(white: 0.12, alpha: 1), glanz: 0.3)]
        gitter.eulerAngles.x = .pi / 2
        gitter.position = SCNVector3(-0.1, 0.12, 0.36)
        n.addChildNode(gitter)

        let lang: CGFloat = art == .pro ? 0.78 : 1.0
        let stiel = SCNNode(geometry: SCNCapsule(capRadius: 0.13, height: lang))
        stiel.geometry?.materials = [weiss]
        stiel.position = SCNVector3(-0.16, -Float(lang) / 2 - 0.12, -0.02)
        stiel.eulerAngles.z = -0.08
        n.addChildNode(stiel)
        return n
    }
}

// MARK: - Wächter

/// Meldet verbundene Kopfhörer wie Alcove (links AirPods, rechts Akku-Ring) und warnt bei schwachem Akku.
@MainActor
final class KopfhoererWaechter {
    var onNotice: ((Notice) -> Void)?
    private var timer: Timer?
    private var gewarnt = false

    /// Ausgabe hat auf Bluetooth-Kopfhörer gewechselt
    func verbunden(name: String) {
        KopfhoererAkku.lesen(name: name) { [weak self] akku in
            guard let self else { return }
            // Schon beim Verbinden schwach: gleich die rote Fassung zeigen
            let schwach = Pref.bool(Pref.connectivityWarn) && (akku?.stand ?? 100) <= Int(Pref.double(Pref.connectivityThreshold))
            self.onNotice?(Self.meldung(name: name, akku: akku, schwach: schwach))
            self.gewarnt = schwach
            if schwach, Pref.bool(Pref.connectivitySound), FokusWaechter.shared.erlaubt("connectivity") { NSSound(named: "Funk")?.play() }
        }
        startTimer()
    }

    static func meldung(name: String, akku: KopfhoererAkku?, schwach: Bool) -> Notice {
        let art = KopfhoererArt(name: name)
        let level = akku?.stand
        let farbe = schwach ? AlcoveColor.lowBattery : AlcoveColor.iosGruen
        return Notice(symbol: art.symbol, label: "", tint: .white,
                      trailing: level.map { .ring(level: $0, tint: farbe) } ?? .none,
                      kopfhoerer: art, kopfhoererVideo: AlcoveAnimation.url(produkt: akku?.produkt, art: art))
    }

    /// Alle 5 Minuten nachsehen, solange Kopfhörer die Ausgabe sind
    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.nachsehen() }
        }
    }

    private func nachsehen() {
        guard let id = SystemVolume.defaultOutput(), AudioOutput.istBluetooth(id) else {
            timer?.invalidate(); timer = nil; return
        }
        KopfhoererAkku.lesen(name: AudioOutput.name(id)) { [weak self] akku in self?.pruefen(akku, name: AudioOutput.name(id)) }
    }

    private func pruefen(_ akku: KopfhoererAkku?, name: String? = nil) {
        guard let stand = akku?.stand else { return }
        let schwelle = Int(Pref.double(Pref.connectivityThreshold))
        if stand > schwelle { gewarnt = false; return }
        guard Pref.bool(Pref.enableConnectivity), Pref.bool(Pref.connectivityWarn), !gewarnt else { return }
        gewarnt = true
        let n = name ?? SystemVolume.defaultOutput().map(AudioOutput.name) ?? ""
        onNotice?(Self.meldung(name: n, akku: akku, schwach: true))
        if Pref.bool(Pref.connectivitySound), FokusWaechter.shared.erlaubt("connectivity") { NSSound(named: "Funk")?.play() }
    }
}
