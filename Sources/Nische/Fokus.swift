import AppKit
import SwiftUI

/// Fokus-Anzeige wie bei Alcove (Richard 09.12.2026): links das Symbol des Fokus (Mond, Bett, …),
/// rechts „An“ in der Farbe des Fokus oder „Aus“ in Grau.
///
/// macOS meldet den Fokus nicht öffentlich. Wie Alcove liest Nische das Systemprotokoll mit
/// (`log stream`, Meldung „Did receive state update“ von donotdisturbd). Darin stehen Name, Kennung,
/// Symbol und Farbe des aktiven Fokus. Keine zusätzliche Freigabe nötig.
@MainActor
final class FokusWaechter: ObservableObject {
    static let shared = FokusWaechter()

    struct Fokus: Equatable {
        var name: String
        var kennung: String
        var symbol: String
        var farbe: Color
    }

    /// Aktiver Fokus, nil = aus
    @Published private(set) var aktiv: Fokus?
    /// Zuletzt aktiver Fokus (für „Aus“ mit dem passenden Symbol)
    private var zuletzt: Fokus?
    var onNotice: ((Notice) -> Void)?
    private var prozess: Process?
    /// Schreibende Seite der Leitung zur Hülle: Endet Nische (auch per pkill oder Absturz), schließt das System
    /// sie, die Hülle liest das Ende und beendet `log stream`. Ohne Abfrage-Schleife (vorher alle 3 s ein `sleep`).
    private var leitung: Pipe?
    private var neustart: TimeInterval = 2
    /// Soll der Mitleser laufen (Fokus eingeschaltet)? Sonst startet ihn das Beenden nicht neu.
    private var gewollt = false
    private var beobachtet = false

    /// Mitleser nach der Einstellung „Fokus“ an- oder ausschalten, auch wenn sie sich später ändert
    func beobachten() {
        if !beobachtet {
            beobachtet = true
            NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { FokusWaechter.shared.abgleichen() }
            }
        }
        abgleichen()
    }

    private func abgleichen() {
        if Pref.bool(Pref.enableFocus) { gewollt = true; start() } else if gewollt { stop() }
    }

    func start() {
        guard prozess == nil, gewollt else { return }
        let p = Process()
        let huelle = """
        exec 3<&0
        "$@" </dev/null & L=$!
        (cat <&3 >/dev/null; kill $L 2>/dev/null) & W=$!
        exec 3<&-
        trap 'kill $L $W 2>/dev/null; exit 0' TERM
        wait $L
        kill $W 2>/dev/null
        """
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", huelle, "sh",
                       "/usr/bin/log", "stream", "--style", "ndjson", "--predicate",
                       "process == \"donotdisturbd\" AND eventMessage BEGINSWITH \"Did receive state update\""]
        let ein = Pipe()
        p.standardInput = ein
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        let leser = ZeilenLeser()
        out.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            for zeile in leser.zeilen(d) {
                guard let j = try? JSONSerialization.jsonObject(with: zeile) as? [String: Any],
                      let text = j["eventMessage"] as? String else { continue }
                let neu = Self.auswerten(text)
                DispatchQueue.main.async { MainActor.assumeIsolated { FokusWaechter.shared.gemeldet(neu) } }
            }
        }
        let beginn = Date()
        p.terminationHandler = { beendet in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let w = FokusWaechter.shared
                    guard w.prozess === beendet else { return }
                    w.prozess = nil; w.leitung = nil
                    guard w.gewollt else { return }
                    // Lief er länger, war es kein Startfehler: wieder mit kurzer Wartezeit beginnen
                    if Date().timeIntervalSince(beginn) > 60 { w.neustart = 2 }
                    let d = w.neustart
                    w.neustart = min(w.neustart * 2, 60)
                    DispatchQueue.main.asyncAfter(deadline: .now() + d) { w.start() }
                }
            }
        }
        do { try p.run(); prozess = p; leitung = ein } catch { prozess = nil; leitung = nil }
        stand()
    }

    func stop() {
        gewollt = false
        prozess?.terminate()
        prozess = nil; leitung = nil
        if aktiv != nil { aktiv = nil }
    }

    /// .some(nil) = Fokus aus, .some(f) = an, nil = Meldung nicht lesbar
    nonisolated static func auswerten(_ ganz: String) -> Fokus?? {
        // Nur der neue Zustand zählt. Dahinter steht „previousState: …“ mit dem alten: Beim Einschalten enthält
        // er „activeModeConfiguration: (null)“, das wurde als „aus“ gelesen und die Anzeige kam nie (11.12.2026).
        let text = ganz.range(of: "; previousState:").map { String(ganz[..<$0.lowerBound]) } ?? ganz
        guard let s = text.range(of: "suppressionState: ") else { return nil }
        let zustand = text[s.upperBound...].prefix { $0 != ";" }
        if zustand == "inactive" || text.contains("activeModeConfiguration: (null)") { return .some(nil) }
        guard let a = text.range(of: "activeModeConfiguration: ") else { return nil }
        let rest = String(text[a.upperBound...])
        func feld(_ name: String) -> String? {
            guard let r = rest.range(of: name + ": ") else { return nil }
            return String(rest[r.upperBound...].prefix { $0 != ";" && $0 != ">" })
        }
        guard let kennung = feld("modeIdentifier") else { return nil }
        let name = (feld("name") ?? "Fokus").trimmingCharacters(in: .whitespaces)
        let symbol = feld("symbolImageName").flatMap { $0 == "(null)" ? nil : $0 } ?? "moon.fill"
        return .some(Fokus(name: name, kennung: kennung, symbol: symbol, farbe: farbe(feld("tintColorName") ?? "")))
    }

    nonisolated static func farbe(_ name: String) -> Color {
        switch name {
        case "systemIndigoColor": Color(nsColor: .systemIndigo)
        case "systemPurpleColor": Color(nsColor: .systemPurple)
        case "systemBlueColor": Color(nsColor: .systemBlue)
        case "systemTealColor": Color(nsColor: .systemTeal)
        case "systemCyanColor": Color(nsColor: .systemCyan)
        case "systemMintColor": Color(nsColor: .systemMint)
        case "systemGreenColor": Color(nsColor: .systemGreen)
        case "systemYellowColor": Color(nsColor: .systemYellow)
        case "systemOrangeColor": Color(nsColor: .systemOrange)
        case "systemRedColor": Color(nsColor: .systemRed)
        case "systemPinkColor": Color(nsColor: .systemPink)
        case "systemBrownColor": Color(nsColor: .systemBrown)
        case "systemGrayColor": Color(nsColor: .systemGray)
        default: Color(nsColor: .systemIndigo)
        }
    }

    /// Beim Start: letzten Zustand aus dem Protokoll der letzten Stunden holen (ohne Meldung), damit auch das
    /// erste „Aus“ nach dem Start das richtige Symbol zeigt und „Wellenform ersetzen“ sofort stimmt
    private var angefragt = false
    private func stand() {
        guard !angefragt else { return }
        angefragt = true
        DispatchQueue.global(qos: .utility).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/log")
            p.arguments = ["show", "--last", "12h", "--style", "ndjson", "--predicate",
                           "process == \"donotdisturbd\" AND eventMessage BEGINSWITH \"Did receive state update\""]
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return }
            let d = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            var letzter: Fokus?? = nil
            for zeile in d.split(separator: 0x0A) {
                guard let j = try? JSONSerialization.jsonObject(with: zeile) as? [String: Any],
                      let text = j["eventMessage"] as? String, let f = Self.auswerten(text) else { continue }
                letzter = .some(f)
            }
            guard case .some(let f) = letzter else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let w = FokusWaechter.shared
                    // Kam inzwischen schon eine echte Meldung, gilt die
                    guard !w.liveGemeldet else { return }
                    w.aktiv = f
                    if let f { w.zuletzt = f }
                    Probe.log("fokus stand beim Start: \(f?.name ?? "aus")")
                }
            }
        }
    }
    private var liveGemeldet = false

    /// Probelauf: eine echte Protokollmeldung durch denselben Weg schicken wie der Mitleser
    func probe(meldung text: String) {
        let neu = Self.auswerten(text)
        switch neu {
        case .some(.some(let f)): Probe.log("fokus gelesen: an \(f.name) \(f.symbol)")
        case .some(.none): Probe.log("fokus gelesen: aus")
        case .none: Probe.log("fokus gelesen: nicht lesbar")
        }
        gemeldet(neu)
    }

    private func gemeldet(_ neu: Fokus??) {
        liveGemeldet = true
        guard case .some(let f) = neu, f != aktiv else { return }
        neustart = 2
        let vorher = aktiv
        aktiv = f
        if let f { zuletzt = f }
        guard Pref.bool(Pref.enableFocus) else { return }
        // Wechsel von einem Fokus direkt zum nächsten: nur „An“ für den neuen
        if let f {
            onNotice?(Self.meldung(f, an: true))
            if Pref.bool(Pref.focusSleepSound), f.kennung.contains("sleep") { NSSound(named: "Blow")?.play() }
        } else if let alt = vorher ?? zuletzt {
            onNotice?(Self.meldung(alt, an: false))
        }
    }

    static func meldung(_ f: Fokus, an: Bool) -> Notice {
        let grau = Color(white: 0.45)
        return Notice(symbol: f.symbol, label: Pref.bool(Pref.focusShowName) ? f.name : "",
                      tint: an ? f.farbe : grau,
                      trailing: .farbtext(an ? "An" : "Aus", an ? f.farbe : grau),
                      fokus: true)
    }

    /// Darf diese Mitteilung während eines Fokus erscheinen? (Einstellungen → Fokus → Erlaubte Mitteilungen)
    func erlaubt(_ art: String) -> Bool {
        guard aktiv != nil, Pref.bool(Pref.enableFocus) else { return true }
        return UserDefaults.standard.object(forKey: "focusAllow." + art) as? Bool ?? true
    }
}

/// Teilt den Datenstrom in Zeilen (außerhalb des Hauptthreads)
private final class ZeilenLeser: @unchecked Sendable {
    private var puffer = Data()
    private let lock = NSLock()
    func zeilen(_ d: Data) -> [Data] {
        lock.lock(); defer { lock.unlock() }
        puffer.append(d)
        var aus: [Data] = []
        while let i = puffer.firstIndex(of: 0x0A) {
            aus.append(puffer[puffer.startIndex..<i])
            puffer.removeSubrange(puffer.startIndex...i)
        }
        return aus
    }
}

/// Symbol des Fokus statt der Wellenform (Einstellung „Wellenform während Fokus ersetzen“)
struct FokusSymbol: View {
    @ObservedObject var fokus = FokusWaechter.shared
    var body: some View {
        if let f = fokus.aktiv {
            Image(systemName: f.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(f.farbe)
                .contentTransition(.symbolEffect(.replace))
        }
    }
}
