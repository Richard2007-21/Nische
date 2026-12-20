import AppKit

/// Musik-Apps, die Nische direkt befragt (Einstellung „Quelle“), statt über „Jetzt läuft“ des Systems.
/// So zeigt die Notch nur diese App, auch wenn gerade ein Browser-Video „Jetzt läuft“ übernommen hat.
/// Dafür dienen Mitteilungen der Apps (`com.apple.Music.playerInfo`,
/// `com.spotify.client.PlaybackStateChanged`) und Apple Events. Braucht einmalig die Freigabe
/// „Nische möchte Musik steuern“ (Datenschutz & Sicherheit → Automation).
enum MediaApp: String {
    case music, spotify

    var bundleID: String { self == .music ? "com.apple.Music" : "com.spotify.client" }
    /// Mitteilung, die die App bei jedem Wechsel (Titel, Abspielen, Pause) verschickt
    var notification: Notification.Name {
        Notification.Name(self == .music ? "com.apple.Music.playerInfo" : "com.spotify.client.PlaybackStateChanged")
    }
    /// Nie von selbst starten: Ein Apple Event an eine beendete App würde sie öffnen
    var running: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }

    /// Die in den Einstellungen gewählte App; nil bei „Jetzt läuft“
    /// Apple Podcasts (ohne AppleScript): läuft bei Quelle Apple Music über „Jetzt läuft“ mit
    static let podcastsBundleID = "com.apple.podcasts"
    static var chosen: MediaApp? { MediaApp(rawValue: Pref.string(Pref.mediaSource)) }

    // MARK: Eigene App als Quelle (Richard 11.12.2026: „eine eigene App auswählen“)

    /// Einstellung „Quelle“ = „app:<Bundle-ID>“: Die Notch zeigt „Jetzt läuft“ des Systems nur, wenn es von
    /// dieser App kommt. So kann jede App Quelle sein, auch ohne AppleScript (IINA, VLC, Tidal, ein Browser …).
    static let eigenePraefix = "app:"
    static var eigene: String? {
        let s = Pref.string(Pref.mediaSource)
        guard s.hasPrefix(eigenePraefix), s.count > eigenePraefix.count else { return nil }
        return String(s.dropFirst(eigenePraefix.count))
    }

    /// Kommt eine Meldung mit dieser Kennung von der gewählten App? Auch Hilfsprozesse zählen
    /// („com.google.Chrome.helper“ gehört zu „com.google.Chrome“).
    static func gehoert(_ bundle: String, zu app: String) -> Bool {
        let b = bundle.lowercased(), a = app.lowercased()
        return b == a || b.hasPrefix(a + ".")
    }

    /// Wert der Einstellung für eine gewählte App: Musik und Spotify bekommen ihre eigene, genauere Anbindung
    static func quelle(fuer bundle: String) -> String {
        switch bundle {
        case MediaApp.music.bundleID: MediaApp.music.rawValue
        case MediaApp.spotify.bundleID: MediaApp.spotify.rawValue
        default: eigenePraefix + bundle
        }
    }

    /// Name der App für die Anzeige (ohne „.app“); ist sie nicht mehr installiert, die Kennung
    static func name(_ bundle: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return bundle }
        let n = FileManager.default.displayName(atPath: url.path)
        return n.hasSuffix(".app") ? String(n.dropLast(4)) : n
    }
}

struct MediaAppState: @unchecked Sendable {
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var position: Double
    var playing: Bool
    /// Kennung des Titels in der App (für das Cover: nur bei einem neuen Titel laden)
    var id: String
    /// Nur Apple Music: Favorit (Stern)
    var favorite: Bool?
    var artwork: PreparedArtwork?
}

/// Führt die AppleScripts aus, nacheinander und außerhalb des Hauptthreads (eine hängende App soll die Notch nicht anhalten).
final class MediaAppScripts: @unchecked Sendable {
    static let shared = MediaAppScripts()
    private let queue = DispatchQueue(label: "Nische.MediaAppScripts", qos: .userInitiated)
    private var compiled: [String: NSAppleScript] = [:]
    /// Das letzte Skript endete mit einem Fehler (nur in `queue` gelesen und gesetzt)
    private var gescheitert = false

    private func run(_ app: MediaApp, _ body: String) -> NSAppleEventDescriptor? {
        guard app.running else { return nil }
        let source = "with timeout of 3 seconds\ntell application id \"\(app.bundleID)\"\n\(body)\nend tell\nend timeout"
        let script: NSAppleScript
        if let s = compiled[source] { script = s } else {
            guard let s = NSAppleScript(source: source) else { return nil }
            // Befehle mit eingesetztem Wert (Springen im Titel) nicht merken: jeder wäre ein neuer Eintrag für immer
            if !body.hasPrefix("set player position") { compiled[source] = s }
            script = s
        }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            gescheitert = true
            // -1728 („Can't get …“): Titel ohne Cover oder gerade kein Titel. Normal, kein Fehler (Fehleranalyse
            // 17.12.2026: stand dutzendfach im Protokoll)
            if (error[NSAppleScript.errorNumber] as? Int) == -1728 { return nil }
            Probe.logAnywhere("skript \(app.rawValue) fehler \(error[NSAppleScript.errorNumber] ?? "?") \(error[NSAppleScript.errorMessage] ?? "")")
            return nil
        }
        return result
    }

    /// Stand der App. `knownID`: Titel, dessen Cover schon da ist (dann wird es nicht noch einmal geholt).
    /// Ergebnis nil: App läuft nicht, spielt nichts oder die Freigabe fehlt. `fehler`: nil wegen eines Fehlers
    /// (App antwortet nicht, Titel lädt noch), nicht weil nichts läuft.
    func read(_ app: MediaApp, knownID: String?, done: @escaping @MainActor (MediaAppState?, _ fehler: Bool) -> Void) {
        queue.async {
            self.gescheitert = false
            let state = self.state(app, knownID: knownID)
            let fehler = state == nil && self.gescheitert
            Task { @MainActor in done(state, fehler) }
        }
    }

    private func state(_ app: MediaApp, knownID: String?) -> MediaAppState? {
        let body: String
        switch app {
        case .music:
            body = """
            if player state is stopped then return {}
            set t to current track
            set f to false
            try
            set f to favorited of t
            end try
            set d to 0
            try
            set d to duration of t
            end try
            return {name of t, artist of t, album of t, d, player position, (player state is playing), f, (persistent ID of t), ""}
            """
        case .spotify:
            body = """
            if player state is stopped then return {}
            set t to current track
            return {name of t, artist of t, album of t, (duration of t) / 1000, player position, (player state is playing), false, id of t, artwork url of t}
            """
        }
        guard let r = run(app, body), r.numberOfItems >= 9 else { return nil }
        func text(_ i: Int) -> String { r.atIndex(i)?.stringValue ?? "" }
        var s = MediaAppState(title: text(1), artist: text(2), album: text(3),
                              duration: r.atIndex(4)?.doubleValue ?? 0, position: r.atIndex(5)?.doubleValue ?? 0,
                              playing: r.atIndex(6)?.booleanValue ?? false, id: text(8),
                              favorite: app == .music ? r.atIndex(7)?.booleanValue : nil)
        guard !s.title.isEmpty else { return nil }
        if s.id != knownID {
            var data: Data?
            switch app {
            case .music: data = run(app, "return raw data of artwork 1 of current track")?.data
            case .spotify: data = URL(string: text(9)).flatMap { try? Data(contentsOf: $0) }
            }
            if let data, !data.isEmpty, let image = NSImage(data: data), image.size.width > 0 {
                var h = Hasher()
                h.combine(app.rawValue); h.combine(s.id)
                let farbe = image.averageColor ?? .white
                s.artwork = PreparedArtwork(key: h.finalize(), image: image, color: farbe, verlauf: image.verlaufsfarben(grund: farbe))
            }
        }
        return s
    }

    // MARK: Schnelle Befehle (Richard 09.12.2026: „nächster Song dauert“)

    /// Eigene Reihe für Befehle: Sie warten nicht hinter einer laufenden Abfrage (Titel + Cover ≈ 0,4 s)
    private let befehle = DispatchQueue(label: "Nische.MediaAppBefehle", qos: .userInteractive)
    /// Codes aus Musiks Skript-Wörterbuch (com.apple.Music.sdef, Suite „hook“)
    private static let musikCodes = ["next track": L("Next"), "back track": L("Back"), "play": L("Play"), "pause": "Paus"]
    private static func code(_ s: String) -> FourCharCode { s.utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }

    /// Befehl als direkter Apple Event an Musik: ohne AppleScript-Übersetzung und ohne auf Antwort zu warten.
    /// false, wenn es dafür keinen Code gibt (dann wie bisher per AppleScript).
    func schnell(_ app: MediaApp, _ command: String) -> Bool {
        guard app == .music, let c = Self.musikCodes[command], app.running else { return false }
        befehle.async {
            let ev = NSAppleEventDescriptor(eventClass: Self.code("hook"), eventID: Self.code(c),
                                            targetDescriptor: NSAppleEventDescriptor(bundleIdentifier: app.bundleID),
                                            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
            do { _ = try ev.sendEvent(options: [.noReply], timeout: 2) }
            catch { Probe.logAnywhere("befehl \(command) fehler \(error)") }
        }
        return true
    }

    /// Befehl ohne Ergebnis (Abspielen, Weiter, Springen …)
    func send(_ app: MediaApp, _ command: String, done: (@MainActor () -> Void)? = nil) {
        queue.async {
            _ = self.run(app, command)
            if let done { Task { @MainActor in done() } }
        }
    }

    /// Favorit des laufenden Titels in Apple Music lesen
    func favorite(done: @escaping @MainActor (Bool?) -> Void) {
        queue.async {
            let f = self.run(.music, "if player state is stopped then return false\nreturn favorited of current track")?.booleanValue
            Task { @MainActor in done(f) }
        }
    }

    /// Favorit setzen; meldet den Stand zurück, den Musik danach wirklich hat
    func setFavorite(_ on: Bool, done: @escaping @MainActor (Bool?) -> Void) {
        queue.async {
            let f = self.run(.music, "set favorited of current track to \(on)\nreturn favorited of current track")?.booleanValue
            Task { @MainActor in done(f) }
        }
    }
}
