import AppKit
import SwiftUI

struct Track: Equatable {
    var title: String
    var artist: String
    var album: String
    var bundleID: String
    var duration: Double
    var elapsed: Double
    var timestamp: Date
    var rate: Double
    var playing: Bool
    /// Freigegebene MediaRemote-Befehle (4/5 = Titel weiter/zurück, 17/18 = Sprung vor/zurück)
    var commands: Set<Int> = []
    var skipInterval: Double = 15
    /// Sprung zurück (Podcasts: 15 s zurück, 30 s vor)
    var backInterval: Double = 15
    /// Tempi, die die Quelle anbietet (Podcasts: 0,8 … 2), und das eingestellte
    var rates: [Double] = []
    var preferredRate: Double?
    /// Als „Explicit“ gekennzeichnet (Apple Music): „E“ neben dem Titel
    var explicit = false

    /// Bietet die Quelle Sprünge an (Videos, Podcasts), gibt es -15/+15 s, sonst Titel zurück/weiter.
    var prefersSeconds: Bool { commands.contains(17) || commands.contains(18) }
    var hasTrackSkip: Bool { !prefersSeconds }

    var identity: String { "\(bundleID)|\(title)|\(artist)|\(album)" }

    func elapsed(at now: Date) -> Double {
        guard playing else { return elapsed }
        let e = elapsed + now.timeIntervalSince(timestamp) * (rate == 0 ? 1 : rate)
        return duration > 0 ? min(max(e, 0), duration) : max(e, 0)
    }
}

/// Liest „Now Playing“ über den MediaRemote-Adapter (perl ist von Apple berechtigt,
/// MediaRemote zu nutzen; das funktioniert auch ab macOS 15.4).
@MainActor
final class NowPlayingService: ObservableObject {
    @Published private(set) var track: Track?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var artworkColor: Color = .white
    /// Zwei Farben des Covers für den Farbverlauf (Einstellung „Verlauf“)
    @Published private(set) var artworkVerlauf: [Color] = [.white, .white]
    /// Wird bei jedem Titelwechsel hochgezählt (für die Cover-Drehung).
    @Published private(set) var trackChange = 0
    /// Zählt Klicks/Wische auf „weiter“ und „zurück“: Die Pfeile rollen dann einmal durch (wie beim Vorbild)
    @Published private(set) var vorZug = 0
    @Published private(set) var zurueckZug = 0
    /// Offen zur Seite wischen (−1…1, > 0 = nächster Titel): Der Zielknopf rückt mit, der Rest wird grau.
    /// Gesprungen wird erst beim Loslassen (NotchController)
    @Published var wischZug: CGFloat = 0
    /// Wann zuletzt abgespielt wurde (für die Ruhedauer nach dem Pausieren)
    private(set) var lastPlaying = Date.distantPast
    /// Favorit (Stern) des laufenden Titels, nur bei Apple Music bekannt
    @Published private(set) var favorite: Bool?

    /// Nur für den Probelauf (`--probe`): ein anderes Cover einsetzen, um die Wende-Animation aufzunehmen.
    func probeArtwork(_ image: NSImage?) {
        artwork = image
        if let image, let c = image.averageColor {
            artworkColor = Color(nsColor: c); artworkVerlauf = image.verlaufsfarben(grund: c).map { Color(nsColor: $0) }
        }
    }
    /// Nur für `--render`: Player wie bei Apple Podcasts zeigen
    func probePodcast() { podcast = true; podcastRate = track?.preferredRate ?? 1 }

    private var process: Process?
    /// Leitung zur Hülle des Adapters (siehe `Kindprozess`): festhalten, solange er läuft
    private var adapterLeitung: Pipe?
    private var lastArtworkHash: Int?
    private var lastIdentity: String?
    private var restartDelay: TimeInterval = 1

    private var adapterDir: URL? {
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent("MediaRemoteAdapter"),
            URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
                .appendingPathComponent("MediaRemoteAdapter"),
        ]
        return candidates.compactMap { $0 }.first {
            FileManager.default.fileExists(atPath: $0.appendingPathComponent("mediaremote-adapter.pl").path)
        }
    }

    private func adapterArgs(_ extra: [String]) -> [String]? {
        guard let dir = adapterDir else { return nil }
        return [dir.appendingPathComponent("mediaremote-adapter.pl").path,
                dir.appendingPathComponent("MediaRemoteAdapter.framework").path] + extra
    }

    func start() {
        watchApps()
        guard process == nil, let args = adapterArgs(["stream", "--no-diff", "--debounce=40"]) else { return }
        // An Nisches Leben gebunden: Nach einem harten Ende (kill -9, Absturz) blieb der Adapter sonst als Waise übrig
        let (p, leitung) = Kindprozess.gebunden("/usr/bin/perl", args)
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        // Lesen, JSON und Cover-Dekodierung laufen im Hintergrund: Auf dem Hauptthread kostete
        // jede Meldung (mit Cover als Base64) sichtbar Bilder beim Öffnen der Notch.
        let parser = StreamParser()
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            parser.feed(d) { payload, art in
                Task { @MainActor in self?.restartDelay = 1; self?.fromSystem(payload, art) }
            }
        }
        p.terminationHandler = { [weak self] beendet in
            Task { @MainActor in
                Probe.log("adapter beendet")
                // Nur wenn es noch der aktuelle Adapter ist: nach stop() und start() liefe sonst ein zweiter
                guard let self, self.process === beendet else { return }
                self.process = nil; self.adapterLeitung = nil
                let delay = self.restartDelay
                self.restartDelay = min(self.restartDelay * 2, 30)
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self.start() }
            }
        }
        do { try p.run(); process = p; adapterLeitung = leitung } catch { process = nil; adapterLeitung = nil }
    }

    func stop() {
        process?.terminationHandler = nil
        process?.terminate()
        process = nil; adapterLeitung = nil
    }

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoPlain = ISO8601DateFormatter()

    /// Für die Bildprüfung: Cover als Base64 direkt mitgeben
    func apply(_ p: [String: Any]) {
        var q = p
        let art = (q.removeValue(forKey: "artworkData") as? String).flatMap { StreamParser.decodeArtwork($0) }
        if let art { q["artworkKey"] = art.key }
        apply(q, prepared: art)
    }

    func apply(_ p: [String: Any], prepared art: PreparedArtwork?) {
        Diagnose.notiz("musik", "meldung playing=\(p["playing"] as? Bool ?? false) app=\(p["bundleIdentifier"] as? String ?? "–") cover=\(art != nil ? "neu" : p["artworkKey"] != nil ? "gleich" : "keins")")
        Probe.log("meldung titel=\(p["title"] as? String ?? "–") playing=\(p["playing"] as? Bool ?? false) rate=\(p["playbackRate"] as? Double ?? -1) cover=\(art != nil ? "neu" : p["artworkKey"] != nil ? "gleich" : "keins") app=\(p["bundleIdentifier"] as? String ?? "–")", privat: true)
        guard let title = p["title"] as? String, !title.isEmpty else {
            track = nil; artwork = nil; lastArtworkHash = nil; lastIdentity = nil
            return
        }
        let ts = (p["timestamp"] as? String).flatMap { Self.iso.date(from: $0) ?? Self.isoPlain.date(from: $0) } ?? Date()
        let t0 = Track(
            title: title,
            artist: p["artist"] as? String ?? "",
            album: p["album"] as? String ?? "",
            bundleID: p["parentApplicationBundleIdentifier"] as? String ?? p["bundleIdentifier"] as? String ?? "",
            duration: p["duration"] as? Double ?? 0,
            elapsed: p["elapsedTime"] as? Double ?? 0,
            timestamp: ts,
            rate: p["playbackRate"] as? Double ?? 1,
            playing: p["playing"] as? Bool ?? false
        )
        var t2 = t0
        t2.explicit = p["isExplicit"] as? Bool ?? false
        for c in p["supportedCommands"] as? [[String: Any]] ?? [] {
            guard (c["enabled"] as? Bool) ?? true, let id = c["id"] as? Int else { continue }
            t2.commands.insert(id)
            let o = c["options"] as? [String: Any] ?? [:]
            // Podcasts meldet die Sprünge als „PreferredIntervals“ (zurück 15, vor 30)
            let iv = ((o["kMRMediaRemoteCommandInfoPreferredIntervalsKey"] ?? o["kMRMediaRemoteOptionSkipInterval"]) as? [Double])?.first
            if id == 17, let iv { t2.skipInterval = iv }
            if id == 18, let iv { t2.backInterval = iv }
            if id == 19 {
                t2.rates = (o["kMRMediaRemoteCommandInfoSupportedPlaybackRates"] as? [Double] ?? []).map { ($0 * 100).rounded() / 100 }
                t2.preferredRate = (o["kMRMediaRemoteCommandInfoPreferredPlaybackRate"] as? Double).map { ($0 * 100).rounded() / 100 }
            }
        }
        // Eben selbst Play/Pause gedrückt: Meldungen mit dem alten Zustand, die noch unterwegs waren, ändern das
        // Symbol nicht mehr. Sonst sprang es kurz zurück und kam erst ~0,4 s später richtig (Richards Aufnahme,
        // 10.12.2026). Gilt, bis die Quelle den neuen Zustand meldet, höchstens 1,5 s.
        if let e = erwartet {
            if Date() > e.bis || t2.identity != e.identity || t2.playing == e.playing {
                erwartet = nil
            } else if let alt = track {
                t2.playing = e.playing
                t2.elapsed = alt.elapsed(at: Date()); t2.timestamp = Date()
            }
        }
        let t = t2
        let changed = t.identity != lastIdentity
        if changed {
            if lastIdentity != nil { trackChange += 1 }
            lastIdentity = t.identity
        }
        if t.playing || track?.playing == true { lastPlaying = Date() }
        track = t

        if let art {
            if art.key != lastArtworkHash {
                lastArtworkHash = art.key
                artwork = art.image
                artworkColor = Color(nsColor: art.color)
                artworkVerlauf = art.verlauf.map { Color(nsColor: $0) }
            }
        } else if let key = p["artworkKey"] as? Int, key == lastArtworkHash {
            // Unverändertes Cover
        } else if changed {
            artwork = nil; lastArtworkHash = nil; artworkColor = .white; artworkVerlauf = [.white, .white]
        }
    }

    // MARK: Quelle „Apple Music“ oder „Spotify“ (statt „Jetzt läuft“ des Systems)

    private var watching = false
    private var activeSource = ""
    private var appTimer: Timer?
    /// Cover, das zuletzt aus der App kam, mit der Kennung des Titels
    private var appArtwork: (id: String, art: PreparedArtwork)?
    /// Titel, für den die App kein Cover liefert, und wie oft schon gefragt wurde. Nach drei Versuchen wird für
    /// diesen Titel nicht mehr gefragt: vorher lief die Cover-Abfrage alle 2 s die ganze Titellänge lang
    private var coverFehlt: (id: String, n: Int)?
    private var artworkRetry: String?
    /// Was „Jetzt läuft“ des Systems zuletzt meldete (Cover als Ersatz, wenn die App selbst keins liefert)
    private var systemBundle = ""
    private var systemArtwork: PreparedArtwork?

    /// Quelle Apple Music, aber gerade läuft Apple Podcasts: dann zeigt und steuert der Player
    /// „Jetzt läuft“ des Systems (Podcasts kennt kein AppleScript).
    @Published private(set) var podcast = false
    static let podcastsBundle = MediaApp.podcastsBundleID
    /// Tempo des Podcasts (beim Pausieren meldet Podcasts Rate 0, darum gemerkt)
    @Published private(set) var podcastRate: Double = 1
    static let podcastRates: [Double] = [0.8, 1, 1.3, 1.5, 1.8, 2]
    /// Steuert der Player gerade die gewählte App per AppleScript (nicht den Podcast)?
    private var appControl: MediaApp? { podcast ? nil : MediaApp.chosen }

    private func watchApps() {
        guard !watching else { return }
        watching = true
        activeSource = Pref.string(Pref.mediaSource)
        for app in [MediaApp.music, .spotify] {
            DistributedNotificationCenter.default().addObserver(forName: app.notification, object: nil, queue: .main) { [weak self] n in
                let m = app == .music ? MusikMeldung(n.userInfo) : nil
                Task { @MainActor in self?.appChanged(app, m) }
            }
        }
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                let id = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                Task { @MainActor in
                    guard let self, let app = MediaApp.chosen, app.bundleID == id else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.refreshApp() }
                }
            }
        }
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.sourceMayHaveChanged() }
        }
        if MediaApp.chosen != nil { startAppTimer(); refreshApp() }
    }

    private func sourceMayHaveChanged() {
        let now = Pref.string(Pref.mediaSource)
        guard now != activeSource else { return }
        activeSource = now
        clear()
        if MediaApp.chosen != nil {
            startAppTimer()
            refreshApp()
        } else {
            appTimer?.invalidate(); appTimer = nil
            // Adapter neu starten: Er meldet dann den aktuellen Stand samt Cover noch einmal
            stop(); start()
        }
    }

    private func clear() {
        track = nil; artwork = nil; lastArtworkHash = nil; lastIdentity = nil
        favorite = nil; appArtwork = nil; artworkRetry = nil; podcast = false
        coverGeprueft = nil
    }
    /// Abfragen der App, die hintereinander gescheitert sind (Musik antwortet nicht, Titel lädt noch)
    private var leseFehler = 0
    /// Titel, für den das Cover schon behandelt ist (geholt, Ersatz genommen oder das alte entfernt)
    private var coverGeprueft: String?

    private func startAppTimer() {
        appTimer?.invalidate()
        // Die Apps melden Titel und Pause von selbst, aber kein Springen im Titel: beim Abspielen nachsehen
        appTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in if self?.track?.playing == true { self?.refreshApp() } }
        }
        appTimer?.tolerance = 0.5
    }

    /// Meldung aus „Jetzt läuft“ des Systems. Ist eine App als Quelle gewählt, zählt sie nicht.
    private func fromSystem(_ p: [String: Any], _ art: PreparedArtwork?) {
        let bundle = p["parentApplicationBundleIdentifier"] as? String ?? p["bundleIdentifier"] as? String ?? ""
        if (p["title"] as? String ?? "").isEmpty {
            systemBundle = ""; systemArtwork = nil
        } else {
            if bundle != systemBundle || p["artworkKey"] == nil { systemArtwork = nil }
            systemBundle = bundle
            if let art { systemArtwork = art }
        }
        if MediaApp.chosen == .music {
            fromSystemPodcast(p, bundle: bundle, art)
            return
        }
        guard MediaApp.chosen == nil else { return }
        // Eigene App als Quelle: Meldungen anderer Apps zählen nicht. Hat eine andere App „Jetzt läuft“
        // übernommen, zeigt die Notch nichts (das System meldet immer nur eine App; die Tasten gingen
        // sonst an die falsche).
        if let eigene = MediaApp.eigene, !bundle.isEmpty, !(p["title"] as? String ?? "").isEmpty,
           !MediaApp.gehoert(bundle, zu: eigene) {
            if track != nil {
                Probe.log("quelle \(eigene): andere App spielt, ausgeblendet")
                clear()
            }
            return
        }
        let before = lastIdentity
        apply(p, prepared: art)
        if track?.bundleID == MediaApp.music.bundleID {
            if lastIdentity != before { favorite = nil; refreshFavorite() }
        } else {
            favorite = nil
        }
    }

    /// Quelle Apple Music: Meldungen von Apple Podcasts übernehmen, sobald dort etwas abspielt
    /// (oder Musik gerade nicht läuft). Musik übernimmt wieder, sobald sie abspielt.
    private func fromSystemPodcast(_ p: [String: Any], bundle: String, _ art: PreparedArtwork?) {
        let title = p["title"] as? String ?? ""
        guard bundle == Self.podcastsBundle, !title.isEmpty else {
            if podcast { podcast = false; clear(); refreshApp() }
            return
        }
        let playing = p["playing"] as? Bool ?? false
        guard podcast || playing || track?.playing != true else { return }
        if !podcast { podcast = true; favorite = nil }
        apply(p, prepared: art ?? (p["artworkKey"] as? Int != lastArtworkHash ? systemArtwork : nil))
        if let r = track?.preferredRate { podcastRate = r }
        else if playing, let r = p["playbackRate"] as? Double, r > 0 { podcastRate = r }
    }

    /// Podcast-Tempo weiterschalten, wie in der Podcasts-App: 1× → 1,3× → 1,5× → 1,8× → 2× → 0,8×
    func cyclePodcastRate() {
        let offered = track?.rates ?? []
        let rates = offered.isEmpty ? Self.podcastRates : offered
        let i = rates.firstIndex { abs($0 - podcastRate) < 0.01 } ?? (rates.firstIndex(of: 1) ?? 0)
        let r = rates[(i + 1) % rates.count]
        podcastRate = r
        if var t = track, t.playing { t.elapsed = t.elapsed(at: Date()); t.timestamp = Date(); t.rate = r; track = t }
        // Die Stufen meldet die Quelle: ein unsinniger Wert darf Int(…) nicht abbrechen lassen
        guard let prozent = Int(exactly: (r * 100).rounded()) else { return }
        run(["speed", String(prozent)])
    }

    /// Musik oder Spotify hat einen Wechsel gemeldet
    private func appChanged(_ app: MediaApp, _ m: MusikMeldung? = nil) {
        if MediaApp.chosen == app {
            if let m { schnellUebernehmen(m) }
            refreshApp()
        } else if MediaApp.chosen == nil, app == .music, track?.bundleID == app.bundleID {
            // Auch der Stern kann in Musik selbst umgeschaltet worden sein
            refreshFavorite()
        }
    }

    private func refreshFavorite() {
        MediaAppScripts.shared.favorite { [weak self] f in
            guard let self, self.track?.bundleID == MediaApp.music.bundleID, !self.sternOffen else { return }
            self.favorite = f
        }
    }

    /// Stand der gewählten App holen und wie eine Meldung des Systems übernehmen
    private func refreshApp() {
        guard let app = MediaApp.chosen else { return }
        guard app.running else {
            if track != nil, !podcast { clear() }
            return
        }
        // Läuft schon eine Abfrage, danach genau eine weitere (statt sie alle hintereinander zu stapeln)
        if lesend { nochmal = true; return }
        lesend = true
        let aufgegeben = coverFehlt.flatMap { $0.n >= 3 ? $0.id : nil }
        MediaAppScripts.shared.read(app, knownID: aufgegeben ?? appArtwork?.id) { [weak self] state, fehler in
            guard let self else { return }
            self.lesend = false
            if self.nochmal { self.nochmal = false; DispatchQueue.main.async { self.refreshApp() } }
            guard MediaApp.chosen == app else { return }
            if self.podcast {
                // Der Podcast bleibt, bis Musik selbst abspielt
                guard state?.playing == true else { return }
                self.podcast = false
            }
            guard let state else {
                // Fehler ist nicht „gestoppt“ (Fehleranalyse 20.12.2026: Musik antwortete nicht oder der Titel lud
                // noch, der Player wurde leer und blieb es bis zum nächsten Titel): Stand behalten, gleich noch
                // einmal fragen, erst nach mehreren Fehlern in Folge leeren
                if fehler, self.track != nil, self.leseFehler < 3 {
                    self.leseFehler += 1
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.refreshApp() }
                    return
                }
                self.leseFehler = 0
                if self.track != nil { self.clear() }
                return
            }
            self.leseFehler = 0
            if state.artwork != nil || state.id == self.appArtwork?.id { self.coverFehlt = nil }
            else if self.coverFehlt?.id == state.id { self.coverFehlt?.n += 1 }
            else { self.coverFehlt = (state.id, 1) }
            // Ohne Änderung nichts neu setzen (alle 2 s käme sonst ein neuer Stand in die Ansicht)
            if let t = self.track, state.artwork == nil, t.title == state.title, t.artist == state.artist, t.album == state.album,
               t.playing == state.playing, abs(t.elapsed(at: Date()) - state.position) < 1.2,
               abs(t.duration - state.duration) < 0.5, self.favorite == state.favorite || self.sternOffen,
               // Nach einem Titelwechsel steht noch das alte Cover: dann erst die Cover-Behandlung unten
               self.coverGeprueft == state.id {
                return
            }
            var p: [String: Any] = [
                "title": state.title, "artist": state.artist, "album": state.album, "bundleIdentifier": app.bundleID,
                "duration": state.duration, "elapsedTime": state.position, "playbackRate": 1.0, "playing": state.playing,
            ]
            var art = state.artwork
            if let art { self.appArtwork = (state.id, art) }
            else if let known = self.appArtwork, known.id == state.id { p["artworkKey"] = known.art.key }
            else if self.systemBundle == app.bundleID, let s = self.systemArtwork {
                // Die App gab kein Cover her (kommt bei gestreamten Titeln vor): das aus „Jetzt läuft“ nehmen
                art = s
            }
            if let art { p["artworkKey"] = art.key }
            // Kein Cover für diesen Titel: das (vorläufig behaltene) alte nicht stehen lassen
            if art == nil, p["artworkKey"] == nil, self.lastArtworkHash != nil, self.appArtwork?.id != state.id {
                self.artwork = nil; self.lastArtworkHash = nil; self.artworkColor = .white; self.artworkVerlauf = [.white, .white]
            }
            self.apply(p, prepared: art)
            self.coverGeprueft = state.id
            if !self.sternOffen { self.favorite = state.favorite }
            if art == nil, p["artworkKey"] == nil, self.artworkRetry != state.id {
                // Das Cover lädt in der App oft erst kurz nach dem Titelwechsel: einmal nachfragen
                self.artworkRetry = state.id
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.refreshApp() }
            }
        }
    }

    /// Stern, den der Nutzer gerade gesetzt hat, bis Musik ihn wirklich übernommen hat (für welchen Titel)
    private var sternWunsch: (wert: Bool, titel: String?)?
    /// Abfragen, die währenddessen ankommen, zeigen noch den alten Stand: nicht übernehmen
    private var sternOffen: Bool { sternWunsch != nil }

    /// Stern: Favorit in Apple Music umschalten.
    /// Musik nimmt kurz nach einer Änderung des Favoriten keine weitere an (gemessen 14.12.2026: nach 4 s noch
    /// ignoriert, nach etwa 10 s wieder angenommen; das Skript meldet dann einfach den alten Stand). Darum
    /// bleibt der Stern so, wie geklickt, und Nische versucht es alle 2 s erneut, bis Musik ihn übernimmt.
    func toggleFavorite() {
        guard track?.bundleID == MediaApp.music.bundleID else { return }
        let on = !(favorite ?? false)
        favorite = on
        sternWunsch = (on, lastIdentity)
        sternSetzen(on, versuch: 1)
    }

    private func sternSetzen(_ on: Bool, versuch: Int) {
        // Wiederholung: Das Skript trifft den Titel, der dann gerade läuft. Nur, wenn der Wunsch noch gilt und
        // derselbe Titel läuft (sonst bekäme der nächste Titel den Stern, oder ein neuerer Klick würde überschrieben)
        if versuch > 1 {
            guard let w = sternWunsch, w.wert == on else { return }
            guard track?.bundleID == MediaApp.music.bundleID, lastIdentity == w.titel else {
                sternWunsch = nil; refreshFavorite(); return
            }
        }
        MediaAppScripts.shared.setFavorite(on) { [weak self] f in
            guard let self, let w = self.sternWunsch, w.wert == on else { return } // inzwischen neu geklickt
            // Anderer Titel läuft: nicht dem neuen den Stern geben
            guard self.track?.bundleID == MediaApp.music.bundleID, self.lastIdentity == w.titel else {
                self.sternWunsch = nil; self.refreshFavorite(); return
            }
            Diagnose.notiz("musik", "stern \(on) versuch \(versuch) → \(f.map { "\($0)" } ?? "fehler")")
            if f == on { self.sternWunsch = nil; self.favorite = on; return }
            if versuch < 8 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.sternSetzen(on, versuch: versuch + 1) }
            } else {
                self.sternWunsch = nil
                self.favorite = f ?? !on
            }
        }
    }

    /// Abfrage der App läuft / soll danach noch einmal laufen
    private var lesend = false
    private var nochmal = false

    /// Musik hat den Wechsel gemeldet: Titel, Interpret und Länge stehen in der Meldung. Sofort zeigen,
    /// ohne die AppleScript-Abfrage abzuwarten; Cover und genaue Stelle kommen mit ihr gleich danach.
    /// Bis dahin bleibt das alte Cover stehen (kein Aufblitzen des leeren Platzhalters).
    private func schnellUebernehmen(_ m: MusikMeldung) {
        guard !podcast, MediaApp.chosen == .music, !m.name.isEmpty, m.zustand != "Stopped" else { return }
        let spielt = m.zustand == "Playing"
        let gleich = track?.title == m.name && track?.artist == m.artist
        var p: [String: Any] = [
            "title": m.name, "artist": m.artist, "album": m.album, "bundleIdentifier": MediaApp.music.bundleID,
            "duration": m.dauer > 0 ? m.dauer : (gleich ? track?.duration ?? 0 : 0),
            "elapsedTime": gleich ? track?.elapsed(at: Date()) ?? 0 : 0,
            "playbackRate": 1.0, "playing": spielt,
        ]
        if let k = lastArtworkHash { p["artworkKey"] = k }
        apply(p, prepared: nil)
    }

    /// Befehl an die gewählte App; danach den Stand neu holen
    private func appCommand(_ app: MediaApp, _ command: String) {
        // Musik: direkter Apple Event, kommt sofort an; Musik meldet den Wechsel dann selbst (playerInfo)
        if MediaAppScripts.shared.schnell(app, command) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.refreshApp() }
            return
        }
        MediaAppScripts.shared.send(app, command) { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self?.refreshApp() }
        }
    }

    // MARK: Steuerung

    func send(_ cmd: Int) {
        guard !fremdeApp else { return }
        run(["send", String(cmd)])
    }
    /// Eigene App als Quelle, aber „Jetzt läuft“ gehört gerade einer anderen: Befehle gingen an die falsche App
    private var fremdeApp: Bool {
        guard MediaApp.chosen == nil, let eigene = MediaApp.eigene, !systemBundle.isEmpty else { return false }
        return !MediaApp.gehoert(systemBundle, zu: eigene)
    }
    /// Probelauf: so tun, als liefe nichts (leerer Player)
    func probeLeeren() { track = nil }
    /// Probelauf: Meldung, als käme sie aus „Jetzt läuft“ des Systems (läuft durch die Auswahl der Quelle)
    func probeSystem(_ p: [String: Any]) { fromSystem(p, nil) }

    /// Nach Play/Pause der erwartete Zustand, bis die Quelle ihn bestätigt (siehe `apply`)
    private var erwartet: (playing: Bool, identity: String, bis: Date)?

    /// Anhalten, was gerade läuft (Timer mit „Wiedergabe stoppen“). Kennt Nische keinen laufenden Titel,
    /// geht „Pause“ trotzdem an „Jetzt läuft“ des Systems.
    func pause() {
        guard let t = track else { send(1); return }
        if t.playing { togglePlayPause() }
    }

    func togglePlayPause() {
        // Gezielt Abspielen (0) oder Pause (1): Umschalten (2) bieten nicht alle Quellen an (YouTube in Safari)
        guard var t = track else {
            // Nichts läuft: Abspielen startet die zuletzt benutzte App wieder (leerer Player)
            if let app = appControl { appCommand(app, "play") } else { send(0) }
            return
        }
        let wasPlaying = t.playing
        t.elapsed = t.elapsed(at: Date()); t.timestamp = Date(); t.playing.toggle()
        erwartet = (t.playing, t.identity, Date().addingTimeInterval(1.5))
        withAnimation(.spring(duration: 0.3, bounce: 0.15)) { track = t }
        if let app = appControl { appCommand(app, wasPlaying ? "pause" : "play"); return }
        if t.commands.contains(wasPlaying ? 1 : 0) || t.commands.isEmpty { send(wasPlaying ? 1 : 0) } else { send(2) }
    }
    func next() {
        vorZug += 1
        if let app = appControl { appCommand(app, "next track"); return }
        if let t = track, t.prefersSeconds { skip(t.skipInterval) } else { send(4) }
    }
    func previous() {
        zurueckZug += 1
        // Musik: „back track“ springt wie die Taste erst an den Anfang, dann zum Titel davor (Spotify macht das von selbst)
        if let app = appControl { appCommand(app, app == .music ? "back track" : "previous track"); return }
        if let t = track, t.prefersSeconds { skip(-t.backInterval) } else { send(5) }
    }
    private func skip(_ d: Double) {
        guard let t = track else { return }
        // Dauer unbekannt (Livestream, Web-Player): nicht auf 0 begrenzen, sonst spränge es an den Anfang
        let ziel = max(0, t.elapsed(at: Date()) + d)
        seek(to: t.duration > 0 ? min(t.duration, ziel) : ziel)
    }
    func seek(to seconds: Double) {
        if var t = track { t.elapsed = seconds; t.timestamp = Date(); track = t }
        if let app = appControl { appCommand(app, "set player position to \(seconds)"); return }
        // Zeiten kommen von der Quelle: NaN oder riesige Werte brächen Int(…) ab, dann lieber nicht springen
        guard let us = Int(exactly: (seconds * 1_000_000).rounded(.towardZero)) else { return }
        run(["seek", String(us)])
    }
    func toggleShuffle() {
        switch MediaApp.chosen {
        case .music: appCommand(.music, "set shuffle enabled to not shuffle enabled")
        case .spotify: appCommand(.spotify, "set shuffling to not shuffling")
        case nil: send(6)
        }
    }
    func toggleRepeat() {
        switch MediaApp.chosen {
        case .music: appCommand(.music, "if song repeat is off then\nset song repeat to all\nelse if song repeat is all then\nset song repeat to one\nelse\nset song repeat to off\nend if")
        case .spotify: appCommand(.spotify, "set repeating to not repeating")
        case nil: send(7)
        }
    }
    func copyTitle() {
        guard let t = track else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString([t.title, t.artist].filter { !$0.isEmpty }.joined(separator: " – "), forType: .string)
    }

    func openSourceApp() {
        guard let id = track?.bundleID,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    private func run(_ extra: [String]) {
        guard let args = adapterArgs(extra) else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }
}

extension NSImage {
    /// Durchschnittsfarbe, kräftiger gezogen, damit sie auf Schwarz gut sichtbar ist.
    var averageColor: NSColor? {
        guard let cg = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let c = NSColor(red: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
        guard let hsb = c.usingColorSpace(.deviceRGB) else { return c }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        hsb.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        // Kräftiger und nicht zu hell, als Farbe für Wellenform und Fortschritt
        // (an zwei Covern abgeglichen, z. B. Mittel 195/68/59 → Ziel 212/56/31)
        return NSColor(hue: h, saturation: min(s * 1.25, 1), brightness: min(max(b * 1.09, 0.75), 0.84), alpha: 1)
    }

    /// Zwei Farben des Covers für den Farbverlauf: die beiden kräftigsten Farbtöne, die
    /// sich deutlich unterscheiden. Hat das Cover nur einen Farbton, `grund` und ein Nachbarton davon (bei grauen
    /// Covern ein helleres Grau).
    func verlaufsfarben(grund: NSColor) -> [NSColor] {
        let e = grund.usingColorSpace(.deviceRGB) ?? grund
        var h1: CGFloat = 0, s1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        e.getHue(&h1, saturation: &s1, brightness: &b1, alpha: &a1)
        let ersatz = [grund, s1 < 0.12 ? NSColor(white: min(1, b1 + 0.12), alpha: 1)
            : NSColor(hue: (h1 + 0.1).truncatingRemainder(dividingBy: 1), saturation: max(0.45, s1 * 0.85), brightness: min(0.95, b1 + 0.08), alpha: 1)]
        let n = 16
        var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let cg = cgImage(forProposedRect: nil, context: nil, hints: nil),
              let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return ersatz }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        // Zwölf Töpfe rund um den Farbkreis; jeder Bildpunkt zählt mit Sättigung × Helligkeit
        let toepfe = 12
        var gewicht = [Double](repeating: 0, count: toepfe)
        var sinus = [Double](repeating: 0, count: toepfe), cosinus = [Double](repeating: 0, count: toepfe)
        var saettigung = [Double](repeating: 0, count: toepfe)
        var summe = 0.0
        for i in 0..<(n * n) {
            let r = Double(px[i * 4]) / 255, g = Double(px[i * 4 + 1]) / 255, b = Double(px[i * 4 + 2]) / 255
            let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
            guard mx > 0.2, d / mx > 0.2 else { continue }
            var h = mx == r ? (g - b) / d : mx == g ? 2 + (b - r) / d : 4 + (r - g) / d
            h = (h / 6).truncatingRemainder(dividingBy: 1); if h < 0 { h += 1 }
            let w = (d / mx) * mx
            let t = min(toepfe - 1, Int(h * Double(toepfe)))
            gewicht[t] += w; sinus[t] += sin(h * 2 * .pi) * w; cosinus[t] += cos(h * 2 * .pi) * w
            saettigung[t] += (d / mx) * w
            summe += w
        }
        func ton(_ t: Int) -> Double { let h = atan2(sinus[t], cosinus[t]) / (2 * .pi); return h < 0 ? h + 1 : h }
        // Kräftig und auf Schwarz gut sichtbar, wie die eine Farbe bei „Farbig“
        func farbe(_ t: Int) -> NSColor {
            NSColor(hue: CGFloat(ton(t)), saturation: CGFloat(min(max(saettigung[t] / gewicht[t] * 1.15, 0.45), 1)), brightness: 0.86, alpha: 1)
        }
        let starke = (0..<toepfe).filter { gewicht[$0] > summe * 0.06 }.sorted { gewicht[$0] > gewicht[$1] }
        guard let erster = starke.first,
              let zweiter = starke.dropFirst().first(where: { min(abs(ton($0) - ton(erster)), 1 - abs(ton($0) - ton(erster))) > 0.09 })
        else { return ersatz }
        return [farbe(erster), farbe(zweiter)]
    }
}


struct PreparedArtwork: @unchecked Sendable {
    let key: Int
    let image: NSImage
    let color: NSColor
    let verlauf: [NSColor]
}

/// Zerlegt den Datenstrom des Adapters zeilenweise, außerhalb des Hauptthreads.
final class StreamParser: @unchecked Sendable {
    private var buffer = Data()
    private var lastKey: Int?
    private let lock = NSLock()

    static func artworkKey(_ b64: String) -> Int {
        var h = Hasher()
        h.combine(b64.count)
        h.combine(b64.prefix(256))
        h.combine(b64.suffix(256))
        return h.finalize()
    }

    static func decodeArtwork(_ b64: String) -> PreparedArtwork? {
        guard let data = Data(base64Encoded: b64, options: .ignoreUnknownCharacters), let img = NSImage(data: data) else { return nil }
        let farbe = img.averageColor ?? .white
        return PreparedArtwork(key: artworkKey(b64), image: img, color: farbe, verlauf: img.verlaufsfarben(grund: farbe))
    }

    func feed(_ d: Data, emit: ([String: Any], PreparedArtwork?) -> Void) {
        lock.lock(); defer { lock.unlock() }
        buffer.append(d)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            guard !line.isEmpty else { continue }
            guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  var payload = obj["payload"] as? [String: Any] else {
                Probe.logAnywhere("zeile unlesbar, \(line.count) Bytes")
                continue
            }
            var art: PreparedArtwork?
            if let b64 = payload.removeValue(forKey: "artworkData") as? String {
                let key = Self.artworkKey(b64)
                payload["artworkKey"] = key
                if key != lastKey, let a = Self.decodeArtwork(b64) { art = a; lastKey = key }
            } else {
                // Meldung ohne Cover: Der Dienst verwirft dann seins, also muss das nächste wieder dekodiert werden
                lastKey = nil
            }
            emit(payload, art)
        }
    }
}

/// Inhalt der Mitteilung `com.apple.Music.playerInfo` (Musik verschickt sie bei jedem Wechsel)
struct MusikMeldung: Sendable {
    let name: String
    let artist: String
    let album: String
    /// Sekunden („Total Time“ kommt in Millisekunden)
    let dauer: Double
    /// „Playing“, „Paused“ oder „Stopped“
    let zustand: String

    init?(_ info: [AnyHashable: Any]?) {
        guard let info, let name = info["Name"] as? String else { return nil }
        self.name = name
        artist = info["Artist"] as? String ?? ""
        album = info["Album"] as? String ?? ""
        dauer = ((info["Total Time"] as? NSNumber)?.doubleValue ?? 0) / 1000
        zustand = info["Player State"] as? String ?? ""
    }
}
