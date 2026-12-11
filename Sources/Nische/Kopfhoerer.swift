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
        // Ohne Akkustand (manche Kopfhörer melden keinen): trotzdem die Produktkennung, sie wählt Symbol und Animation
        var ohneStand: KopfhoererAkku?
        for c in controller {
            for eintrag in c["device_connected"] as? [[String: Any]] ?? [] {
                for (n, v) in eintrag {
                    guard n == name || name.isEmpty, let d = v as? [String: Any] else { continue }
                    let a = KopfhoererAkku(links: prozent(d["device_batteryLevelLeft"]),
                                           rechts: prozent(d["device_batteryLevelRight"]),
                                           hülle: prozent(d["device_batteryLevelCase"] ?? d["device_batteryLevelMain"]),
                                           produkt: (d["device_productID"] as? String)?.lowercased())
                    if a.stand != nil { return a }
                    if !name.isEmpty, a.produkt != nil, ohneStand == nil { ohneStand = a }
                }
            }
        }
        return ohneStand
    }
}

// MARK: - Bekannte Geräte

/// Was macOS über gekoppelte Bluetooth-Geräte weiß: Produktkennung, Hersteller und Bauart, nach Name.
/// Damit bekommt jedes Gerät sein passendes Symbol (Richard 11.12.2026: „immer die passenden
/// Kopfhörersymbole“), auch wenn der Name nichts verrät, z. B. umbenannte AirPods oder AirPods 3 und 4,
/// die alle nur „AirPods von …“ heißen. Vorher entschied allein der Name, und jedes unbekannte
/// Bluetooth-Gerät bekam Bügelkopfhörer, auch Lautsprecher.
///
/// Gelesen wird wie beim Akku über `system_profiler` (ohne Bluetooth-Freigabe), im Hintergrund beim Start
/// und bei jedem Wechsel der Ausgabe. Das Ergebnis bleibt gespeichert, damit das Symbol sofort stimmt.
enum GeraeteKatalog {
    struct Info: Equatable {
        var produkt: String?
        var hersteller: String?
        /// „headphones“, „headset“, „speaker“ …
        var typ: String?
    }

    static let geaendert = Notification.Name("Nische.GeraeteKatalog")
    private static let schluessel = "geraeteKatalog"
    private static let schloss = NSLock()
    nonisolated(unsafe) private static var bekannt: [String: Info] = gespeichert()
    nonisolated(unsafe) private static var liest = false

    private static func gespeichert() -> [String: Info] {
        let roh = UserDefaults.standard.dictionary(forKey: schluessel) as? [String: [String: String]] ?? [:]
        return roh.mapValues { Info(produkt: $0["p"], hersteller: $0["h"], typ: $0["t"]) }
    }

    static func info(_ name: String) -> Info? {
        schloss.lock(); defer { schloss.unlock() }
        return bekannt[name]
    }

    /// Im Hintergrund neu lesen (dauert etwa eine Sekunde); meldet `geaendert`, wenn sich etwas getan hat
    static func auffrischen() {
        schloss.lock()
        if liest { schloss.unlock(); return }
        liest = true
        schloss.unlock()
        DispatchQueue.global(qos: .utility).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
            p.arguments = ["SPBluetoothDataType", "-json"]
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            var neu: [String: Info]?
            if (try? p.run()) != nil {
                let data = out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                neu = auswerten(data)
            }
            schloss.lock()
            liest = false
            let anders = neu != nil && neu != bekannt
            if let neu, anders { bekannt = neu }
            schloss.unlock()
            guard let neu, anders else { return }
            UserDefaults.standard.set(neu.mapValues { i -> [String: String] in
                var d: [String: String] = [:]
                d["p"] = i.produkt; d["h"] = i.hersteller; d["t"] = i.typ
                return d
            }, forKey: schluessel)
            DispatchQueue.main.async { NotificationCenter.default.post(name: geaendert, object: nil) }
        }
    }

    /// Alle gekoppelten Geräte. Tragen zwei denselben Namen, zählt das verbundene.
    static func auswerten(_ data: Data) -> [String: Info]? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let controller = json["SPBluetoothDataType"] as? [[String: Any]] else { return nil }
        var l: [String: Info] = [:]
        for c in controller {
            for (liste, verbunden) in [("device_not_connected", false), ("device_connected", true)] {
                for eintrag in c[liste] as? [[String: Any]] ?? [] {
                    for (n, v) in eintrag {
                        guard let d = v as? [String: Any] else { continue }
                        let i = Info(produkt: (d["device_productID"] as? String)?.lowercased(),
                                     hersteller: (d["device_vendorID"] as? String)?.lowercased(),
                                     typ: (d["device_minorType"] as? String)?.lowercased())
                        if verbunden || l[n] == nil { l[n] = i }
                    }
                }
            }
        }
        return l
    }

    // MARK: Symbol

    /// Produktkennungen von Apple (Hersteller 0x004C). AirPods heißen meist nur „AirPods von …“,
    /// die Generation steht allein in der Kennung.
    private static let airpods: [String: String] = [
        "0x2002": "airpods", "0x200f": "airpods",                   // AirPods 1 und 2 (lange Stiele)
        "0x2013": "airpods.gen3",                                   // AirPods 3
        "0x2019": "airpods.gen4", "0x201b": "airpods.gen4",         // AirPods 4, mit und ohne Geräuschunterdrückung
        "0x200e": "airpodspro", "0x2014": "airpodspro",             // AirPods Pro 1 und 2
        "0x2024": "airpodspro", "0x2027": "airpodspro",             // AirPods Pro 2 (USB-C) und Pro 3
        "0x200a": "airpodsmax", "0x201f": "airpodsmax",             // AirPods Max, Lightning und USB-C
    ]
    /// Beats (ebenfalls Hersteller Apple); zählt erst, wenn der Name nichts verrät
    private static let beats: [String: String] = [
        "0x2003": "beats.powerbeats3", "0x2005": "beats.earphones", "0x2006": "beats.headphones",
        "0x2009": "beats.headphones", "0x200b": "beats.powerbeats.pro", "0x200c": "beats.headphones",
        "0x200d": "beats.powerbeats", "0x2010": "beats.earphones", "0x2011": "beats.studiobuds",
        "0x2012": "beats.fit.pro", "0x2016": "beats.studiobuds.plus", "0x2017": "beats.headphones",
        "0x201d": "beats.powerbeats.pro.2", "0x2025": "beats.headphones", "0x2026": "beats.solobuds",
    ]
    /// Wörter im Namen, die einen Lautsprecher verraten (UE BOOM meldet sich bei macOS als Kopfhörer)
    private static let lautsprecher = ["speaker", "lautsprecher", "boom", "soundlink", "sonos", "box", "soundbar",
                                       "soundcore", "stanmore", "flip", "charge", "xtreme"]

    /// Passendes SF Symbol zu einem Gerät; nil, wenn weder Kennung, Name noch Bauart etwas sagen
    static func symbol(name: String, info: Info?) -> String? {
        let n = name.lowercased()
        let apple = info?.hersteller == nil || info?.hersteller == "0x004c"
        if apple, let p = info?.produkt, let s = airpods[p] { return s }
        if n.contains("airpods max") { return "airpodsmax" }
        if n.contains("airpods pro") { return "airpodspro" }
        if n.contains("airpods") { return "airpods" }
        if n.contains("earpods") { return "earpods" }
        if n.contains("homepod mini") { return "homepodmini.fill" }
        if n.contains("homepod") { return "homepod.fill" }
        if n.contains("powerbeats pro") { return "beats.powerbeats.pro" }
        if n.contains("powerbeats") { return "beats.powerbeats" }
        if n.contains("studio buds +") || n.contains("studio buds+") { return "beats.studiobuds.plus" }
        if n.contains("studio buds") { return "beats.studiobuds" }
        if n.contains("fit pro") { return "beats.fit.pro" }
        if n.contains("solo buds") { return "beats.solobuds" }
        if n.contains("beats flex") || n.contains("beatsx") { return "beats.earphones" }
        if n.contains("beats pill") { return "beats.pill" }
        if n.contains("beats") { return "beats.headphones" }
        if apple, let p = info?.produkt, let s = beats[p] { return s }
        if info?.typ == "speaker" || lautsprecher.contains(where: { n.contains($0) }) { return "hifispeaker.fill" }
        if n.contains("headset") || info?.typ == "headset" { return "headset" }
        if n.contains("kopfhörer") || n.contains("headphone") || info?.typ == "headphones" { return "headphones" }
        if n.contains("buds") { return "earbuds" }
        return nil
    }

    static func symbol(name: String) -> String? { symbol(name: name, info: info(name)) }
}

/// Bauart der Kopfhörer, für Symbol und 3D-Modell
enum KopfhoererArt: String {
    case pro, standard, max, andere

    /// Nach der Produktkennung, sonst nach dem Namen (umbenannte AirPods heißen nicht mehr „AirPods“)
    init(name: String, produkt: String?) {
        switch GeraeteKatalog.symbol(name: name, info: .init(produkt: produkt, hersteller: nil, typ: nil)) {
        case "airpodspro": self = .pro
        case "airpodsmax": self = .max
        case "airpods", "airpods.gen3", "airpods.gen4": self = .standard
        default: self = .andere
        }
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
        // AirPods 1 und 2 haben lange Stiele, dafür hat Alcove kein Video: das eigene 3D-Modell
        case "0x2002", "0x200f": nil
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
    /// Die Meldung bleibt ausgeblendet im Baum stehen: Ohne das liefe das Video unsichtbar weiter
    var laeuft = true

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
        if laeuft { v.player.play() }
        return v
    }

    func updateNSView(_ v: Ansicht, context: Context) {
        if laeuft { v.player.play() } else { v.player.pause() }
    }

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
    /// Ausgeblendet ruht das Modell, statt unsichtbar weiter Bilder zu rechnen
    var laeuft = true

    func makeNSView(context: Context) -> SCNView {
        let v = SCNView(frame: .zero, options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
        v.scene = Self.szene(art)
        v.backgroundColor = .clear
        v.wantsLayer = true
        v.layer?.isOpaque = false
        v.antialiasingMode = .multisampling4X
        v.isPlaying = laeuft
        v.rendersContinuously = laeuft
        v.allowsCameraControl = false
        return v
    }

    func updateNSView(_ v: SCNView, context: Context) {
        v.isPlaying = laeuft
        v.rendersContinuously = laeuft
    }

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
        GeraeteKatalog.auffrischen()
        KopfhoererAkku.lesen(name: name) { [weak self] akku in
            guard let self else { return }
            // Schon beim Verbinden schwach: gleich die rote Fassung zeigen
            let schwach = Pref.bool(Pref.connectivityWarn) && (akku?.stand ?? 100) <= Int(Pref.double(Pref.connectivityThreshold))
            self.onNotice?(Self.meldung(name: name, akku: akku, schwach: schwach))
            self.gewarnt = schwach
            if schwach, Pref.bool(Pref.connectivitySound) { NSSound(named: "Funk")?.play() }
        }
        startTimer()
    }

    static func meldung(name: String, akku: KopfhoererAkku?, schwach: Bool) -> Notice {
        let info = GeraeteKatalog.info(name)
        let produkt = akku?.produkt ?? info?.produkt
        let art = KopfhoererArt(name: name, produkt: produkt)
        let level = akku?.stand
        let farbe = schwach ? AlcoveColor.lowBattery : AlcoveColor.iosGruen
        let symbol = GeraeteKatalog.symbol(name: name, info: .init(produkt: produkt, hersteller: info?.hersteller, typ: info?.typ)) ?? art.symbol
        return Notice(symbol: symbol, label: "", tint: .white,
                      trailing: level.map { .ring(level: $0, tint: farbe) } ?? .none,
                      kopfhoerer: art, kopfhoererVideo: AlcoveAnimation.url(produkt: akku?.produkt, art: art))
    }

    /// Kopfhörer mit Kabel: links das Symbol, kein Akku-Ring (sie haben keinen Akku)
    static func kabel(symbol: String) -> Notice {
        Notice(symbol: symbol, label: "", tint: .white, trailing: .none, kopfhoerer: .andere)
    }

    /// Alle 5 Minuten nachsehen, solange Kopfhörer die Ausgabe sind
    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.nachsehen() }
        }
        timer?.tolerance = 30
    }

    private func nachsehen() {
        guard let id = SystemVolume.defaultOutput(), AudioOutput.istBluetooth(id) else {
            timer?.invalidate(); timer = nil; return
        }
        // Ohne Warnung nichts lesen (system_profiler kostet etwa 1 s); der Zeitgeber läuft weiter, falls man sie einschaltet
        guard Pref.bool(Pref.enableConnectivity), Pref.bool(Pref.connectivityWarn) else { return }
        let name = AudioOutput.name(id)
        KopfhoererAkku.lesen(name: name) { [weak self] akku in self?.pruefen(akku, name: name) }
    }

    private func pruefen(_ akku: KopfhoererAkku?, name: String) {
        guard let stand = akku?.stand else { return }
        let schwelle = Int(Pref.double(Pref.connectivityThreshold))
        if stand > schwelle { gewarnt = false; return }
        guard Pref.bool(Pref.enableConnectivity), Pref.bool(Pref.connectivityWarn), !gewarnt else { return }
        gewarnt = true
        onNotice?(Self.meldung(name: name, akku: akku, schwach: true))
        if Pref.bool(Pref.connectivitySound) { NSSound(named: "Funk")?.play() }
    }
}
