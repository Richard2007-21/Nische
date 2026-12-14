import AppKit
import CryptoKit
import SwiftUI

/// Updates für Nische (Richard 10.12.2026: „muss mit GitHub wirklich gut funktionieren“). Es gibt zwei Wege:
///
/// 1. Selbst gebaut (wir beide): Quelle ist das Projekt auf GitHub (`origin`, Zweig `main`). `build.sh` schreibt beim
///    Bauen den Commit und den Projektordner in die Info.plist. „Nach Updates suchen“ holt `origin/main` (git fetch) und
///    prüft, ob dieser Stand schon in der App steckt. „Aktualisieren“ spult den Projektordner auf den GitHub-Stand vor
///    (nur fast-forward, nie mit Gewalt), baut mit build.sh neu und startet die neue App.
/// 2. Aus der DMG installiert (`NischeKanal` = „release“, Richard 11.12.2026): Nische fragt GitHub
///    nach dem neuesten Release, lädt `Nische.dmg`, prüft Prüfsumme, Kennung und Signatur, ersetzt die App und startet
///    neu. Mit „Automatisch aktualisieren“ passiert das von selbst, sobald der Mac ein paar Minuten unbenutzt ist.
@MainActor
final class NischeUpdate: ObservableObject {
    static let shared = NischeUpdate()

    enum Zustand: Equatable {
        case unbekannt, sucht, aktuell, baut
        /// Neueres Release auf GitHub (nur bei Installation aus der DMG): Version zum Anzeigen, z. B. „0.2 (57)“
        case neueVersion(String)
        /// Neuere Commits auf GitHub: Anzahl und der neueste (Kurzname, Betreff, Autor)
        case neu(anzahl: Int, commit: String, betreff: String, autor: String)
        case fehler(String)

        /// Es gibt etwas Neues (Release oder Commits)
        var istNeu: Bool {
            switch self {
            case .neu, .neueVersion: true
            default: false
            }
        }
    }

    @Published private(set) var zustand = Zustand.unbekannt
    /// Was beim Aktualisieren gerade passiert („Lädt von GitHub“, „Baut“)
    @Published private(set) var schritt = ""
    /// Eigene Commits im Projekt, die noch nicht auf GitHub liegen (nur als Hinweis)
    @Published private(set) var nichtHochgeladen = 0

    /// Commit, aus dem diese App gebaut ist („+“ am Ende: mit nicht committeten Änderungen)
    let commit = Bundle.main.object(forInfoDictionaryKey: "NischeCommit") as? String ?? ""
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1"
    let gebaut = Bundle.main.object(forInfoDictionaryKey: "NischeGebaut") as? String ?? ""
    /// Ordner mit `build.sh` (Git-Arbeitskopie des Projekts)
    let quelle: URL? = (Bundle.main.object(forInfoDictionaryKey: "NischeQuelle") as? String).map { URL(fileURLWithPath: $0) }

    /// Aus der DMG von GitHub installiert: Updates kommen als fertige DMG, es gibt keinen Projektordner
    let ausRelease = (Bundle.main.object(forInfoDictionaryKey: "NischeKanal") as? String) == "release"
    /// Laufende Nummer des Baus auf GitHub (unterscheidet zwei Fassungen derselben Version)
    let build = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0

    nonisolated static let zweig = "main"
    private var basis: String { commit.hasSuffix("+") ? String(commit.dropLast()) : commit }

    func suchen() { suchen(still: false) }

    /// `still`: ohne Zutun gesucht (Takt); ein Fehler wird dann nicht gezeigt, neue Änderungen werden bei Ruhe geholt
    private func suchen(still: Bool) {
        guard zustand != .sucht, zustand != .baut else { return }
        if ausRelease { return releaseSuchen(still: still) }
        guard let quelle, !basis.isEmpty else {
            if !still { zustand = .fehler(L("Diese Version weiß nicht, woher sie stammt. Einmal mit build.sh neu bauen.")) }
            return
        }
        let vorher = zustand
        zustand = .sucht
        let b = basis
        Task.detached {
            let (ergebnis, offen) = Self.pruefen(quelle, basis: b)
            await MainActor.run {
                if still, case .fehler = ergebnis { self.zustand = vorher } else { self.zustand = ergebnis }
                self.nichtHochgeladen = offen
                Probe.logAnywhere("update: " + "Suche\(still ? " (still)" : ""): \(ergebnis), nicht hochgeladen: \(offen)")
                if still, case .neu = ergebnis { self.beiRuheInstallieren() }
            }
        }
    }

    /// Holt GitHub und vergleicht. Läuft im Hintergrund.
    nonisolated private static func pruefen(_ quelle: URL, basis b: String) -> (Zustand, Int) {
        guard FileManager.default.fileExists(atPath: quelle.appendingPathComponent(".git").path) else {
            return (.fehler(L("Der Projektordner %@ fehlt oder ist kein Git-Projekt.", quelle.path)), 0)
        }
        guard let fern = git(quelle, ["remote", "get-url", "origin"]).text, !fern.isEmpty else {
            return (.fehler(L("Das Projekt ist noch mit keinem GitHub-Projekt verbunden (origin fehlt).")), 0)
        }
        let holen = git(quelle, ["fetch", "--quiet", "--no-tags", "origin", zweig], zeit: 60)
        guard holen.ok else {
            return (.fehler(holen.zeitAus
                ? L("GitHub antwortet nicht. Später noch einmal versuchen.")
                : L("GitHub ist nicht erreichbar. Gibt es Internet, und bist du bei GitHub angemeldet (gh auth login)?")), 0)
        }
        let ziel = "origin/\(zweig)"
        // Commits im Projekt, die noch nicht auf GitHub sind
        let offen = Int(git(quelle, ["rev-list", "--count", "\(ziel)..HEAD"]).text ?? "") ?? 0
        guard git(quelle, ["cat-file", "-e", "\(b)^{commit}"]).ok else {
            // Gebaut aus einem Commit, den dieses Projekt nicht kennt: sicherheitshalber als neu zeigen
            return (neuesteAenderung(quelle, ziel: ziel, anzahl: 1), offen)
        }
        // Steckt der GitHub-Stand schon in der App? Dann ist sie aktuell (auch wenn sie neuer ist).
        if git(quelle, ["merge-base", "--is-ancestor", ziel, b]).ok {
            return (.aktuell, offen)
        }
        let n = Int(git(quelle, ["rev-list", "--count", "\(b)..\(ziel)"]).text ?? "") ?? 1
        return (neuesteAenderung(quelle, ziel: ziel, anzahl: max(1, n)), offen)
    }

    nonisolated private static func neuesteAenderung(_ quelle: URL, ziel: String, anzahl: Int) -> Zustand {
        let teile = (git(quelle, ["log", "-1", "--format=%h%x1f%s%x1f%an", ziel]).text ?? "").components(separatedBy: "\u{1f}")
        return .neu(anzahl: anzahl,
                    commit: teile.first ?? "",
                    betreff: teile.count > 1 ? teile[1] : "",
                    autor: teile.count > 2 ? teile[2] : "")
    }

    /// GitHub-Stand holen, neu bauen (build.sh, etwa eine Minute) und die neue App starten
    func aktualisieren() {
        if ausRelease { return releaseInstallieren(still: false) }
        guard let quelle, zustand != .baut else { return }
        zustand = .baut
        schritt = L("Lädt von GitHub")
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("nische-build.log")
        Task.detached {
            if let fehler = Self.vorspulen(quelle) {
                await MainActor.run {
                    Probe.logAnywhere("update: " + "Vorspulen fehlgeschlagen: \(fehler)")
                    self.schritt = ""
                    self.zustand = .fehler(fehler)
                }
                return
            }
            await MainActor.run { self.schritt = L("Wird gebaut") }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/zsh")
            p.arguments = ["-lc", "./build.sh > \"\(log.path)\" 2>&1"]
            p.currentDirectoryURL = quelle
            let ok: Bool
            do { try p.run(); p.waitUntilExit(); ok = p.terminationStatus == 0 } catch { ok = false }
            await MainActor.run {
                Probe.logAnywhere("update: " + "Bauen \(ok ? "fertig, Neustart" : "fehlgeschlagen")")
                self.schritt = ""
                guard ok else {
                    self.zustand = .fehler(L("Bauen hat nicht geklappt. Das Protokoll liegt in %@.", log.path))
                    return
                }
                // Neue App nach dem Beenden starten
                let neu = Process()
                neu.executableURL = URL(fileURLWithPath: "/bin/sh")
                // Warten, bis diese App wirklich beendet ist (das Beenden kann länger als 1 s dauern), dann öffnen
                let pid = ProcessInfo.processInfo.processIdentifier
                neu.arguments = ["-c", "while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done; open \"$HOME/Applications/Nische.app\""]
                try? neu.run()
                NSApp.terminate(nil)
            }
        }
    }

    /// Bringt den Projektordner auf den Stand von GitHub. Nur vorspulen (fast-forward): Eigene, nicht hochgeladene
    /// Commits und nicht committete Änderungen bleiben unangetastet. Gibt eine Fehlermeldung zurück oder nil.
    nonisolated private static func vorspulen(_ quelle: URL) -> String? {
        let holen = git(quelle, ["fetch", "--quiet", "--no-tags", "origin", zweig], zeit: 90)
        guard holen.ok else { return L("GitHub ist nicht erreichbar. Gibt es Internet, und bist du bei GitHub angemeldet?") }
        let ziel = "origin/\(zweig)"
        guard let aktuellerZweig = git(quelle, ["rev-parse", "--abbrev-ref", "HEAD"]).text, aktuellerZweig == zweig else {
            return L("Das Projekt steht nicht auf dem Zweig %@. Bitte erst zurückwechseln.", zweig)
        }
        // Projekt hat GitHub schon (gleich oder weiter): nichts zu holen, nur bauen
        if git(quelle, ["merge-base", "--is-ancestor", ziel, "HEAD"]).ok { return nil }
        // Projekt und GitHub sind auseinandergelaufen: nicht selbst zusammenführen
        guard git(quelle, ["merge-base", "--is-ancestor", "HEAD", ziel]).ok else {
            return L("Im Projekt liegen Commits, die nicht auf GitHub sind, und auf GitHub gibt es neue. Das muss erst zusammengeführt werden (git pull), dann noch einmal aktualisieren.")
        }
        let spulen = git(quelle, ["merge", "--ff-only", "--quiet", ziel], zeit: 300)
        guard spulen.ok else {
            if spulen.zeitAus { return L("Git hat beim Vorspulen nicht geantwortet (hängt iCloud?). Im Projektordner „git status“ prüfen.") }
            return L("Im Projekt gibt es nicht gespeicherte Änderungen an Dateien, die das Update auch ändert. Erst committen, dann noch einmal aktualisieren.")
        }
        return nil
    }

    // MARK: Release (Installation aus der DMG)

    private struct Ausgabe: Sendable {
        let version: String
        let build: Int
        let dmg: URL
        let sha256: String
    }

    private var ausgabe: Ausgabe?
    private var takt: Timer?
    private var ruheTakt: Timer?
    nonisolated private static let neuestes = URL(string: "https://api.github.com/repos/Richard2007-21/Nische/releases/latest")!
    nonisolated static let alteFassung = ".Nische-Alt.app"
    nonisolated static let neueFassung = ".Nische-Update.app"

    /// Beim Start: Reste eines Updates wegräumen (nur DMG), kurz danach und alle sechs Stunden suchen.
    /// Auch selbst gebaute Fassungen (aus dem Projektordner) aktualisieren sich jetzt von selbst (Richard 14.12.2026).
    func start() {
        guard takt == nil, ausRelease || quelle != nil else { return }
        if ausRelease {
            let ordner = Bundle.main.bundleURL.deletingLastPathComponent()
            // Erst nach einer Minute: Stürzt die neue Fassung gleich ab, liegt die alte noch daneben
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 60) {
                for name in [Self.alteFassung, Self.neueFassung] {
                    try? FileManager.default.removeItem(at: ordner.appendingPathComponent(name))
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in self?.vonSelbstSuchen() }
        let t = Timer(timeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.vonSelbstSuchen() }
        }
        t.tolerance = 600
        RunLoop.main.add(t, forMode: .common)
        takt = t
    }

    private func vonSelbstSuchen() {
        guard Pref.bool(Pref.autoUpdate), zustand != .sucht, zustand != .baut else { return }
        suchen(still: true)
    }

    /// `still`: ohne Zutun gesucht; ein Fehler (kein Netz) wird dann nicht gezeigt
    private func releaseSuchen(still: Bool) {
        let vorher = zustand
        zustand = .sucht
        var anfrage = URLRequest(url: Self.neuestes)
        anfrage.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        anfrage.timeoutInterval = 20
        URLSession.shared.dataTask(with: anfrage) { daten, _, _ in
            let gefunden = daten.flatMap(Self.lesen)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let gefunden else {
                        Probe.log("update: Release-Suche ohne Ergebnis")
                        self.zustand = still ? vorher : .fehler(L("GitHub ist nicht erreichbar. Später noch einmal versuchen."))
                        return
                    }
                    let neuer = Self.istNeuer(gefunden.version, gefunden.build, als: self.version, self.build)
                    Probe.log("update: Release \(gefunden.version) (\(gefunden.build)), installiert \(self.version) (\(self.build)), neuer=\(neuer)")
                    guard neuer else { self.ausgabe = nil; self.zustand = .aktuell; return }
                    self.ausgabe = gefunden
                    self.zustand = .neueVersion(gefunden.build > 0 ? "\(gefunden.version) (\(gefunden.build))" : gefunden.version)
                    if still { self.beiRuheInstallieren() }
                }
            }
        }.resume()
    }

    /// Antwort von GitHub auswerten. Die laufende Nummer des Baus steht unsichtbar am Ende der Release-Notizen
    /// („<!-- build:57 … -->“, schreibt `.github/workflows/release.yml`).
    nonisolated private static func lesen(_ daten: Data) -> Ausgabe? {
        guard let j = (try? JSONSerialization.jsonObject(with: daten)) as? [String: Any],
              let tag = j["tag_name"] as? String,
              let dateien = j["assets"] as? [[String: Any]],
              let datei = dateien.first(where: { ($0["name"] as? String) == "Nische.dmg" }),
              let link = (datei["browser_download_url"] as? String).flatMap(URL.init(string:)),
              // Nur der Download-Ort der Releases, nur verschlüsselt
              link.scheme == "https", link.host == "github.com",
              // Ohne Prüfsumme lässt sich die DMG nicht prüfen: dann gibt es kein Update
              let summe = datei["digest"] as? String, summe.hasPrefix("sha256:") else { return nil }
        var build = 0
        if let text = j["body"] as? String, let r = text.range(of: #"<!-- build:(\d+)"#, options: .regularExpression) {
            build = Int(text[r].filter(\.isNumber)) ?? 0
        }
        return Ausgabe(version: tag.hasPrefix("v") ? String(tag.dropFirst()) : tag, build: build,
                       dmg: link, sha256: String(summe.dropFirst(7)).lowercased())
    }

    /// 0.3 > 0.2.1 > 0.2; bei gleicher Version entscheidet die laufende Nummer des Baus
    nonisolated static func istNeuer(_ v: String, _ b: Int, als w: String, _ c: Int) -> Bool {
        let x = v.split(separator: ".").map { Int($0) ?? 0 }, y = w.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return b > c
    }

    /// Ohne Zutun installieren, sobald der Mac fünf Minuten unbenutzt ist und in Nische nichts läuft
    private func beiRuheInstallieren() {
        guard ruheTakt == nil else { return }
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, self.zustand.istNeu, Pref.bool(Pref.autoUpdate) else {
                    t.invalidate()
                    self?.ruheTakt = nil
                    return
                }
                let ruhe = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
                guard ruhe > 300, NischeTimer.shared.zustand == .aus, !NischeTimer.shared.klingelt,
                      Diktat.shared.zustand == .ruhe, !(AppDelegate.shared?.einstellungenOffen ?? false) else { return }
                t.invalidate()
                self.ruheTakt = nil
                if self.ausRelease { self.releaseInstallieren(still: true) } else { self.aktualisieren() }
            }
        }
        t.tolerance = 10
        RunLoop.main.add(t, forMode: .common)
        ruheTakt = t
    }

    private func releaseInstallieren(still: Bool) {
        guard zustand != .baut else { return }
        guard let ausgabe else { return releaseSuchen(still: false) }
        let ziel = Bundle.main.bundleURL
        func scheitern(_ text: String) {
            Probe.log("update: Installieren fehlgeschlagen: \(text)")
            schritt = ""
            // Still im Hintergrund: keine Meldung, beim nächsten Suchen ein neuer Versuch
            zustand = still ? .unbekannt : .fehler(text)
        }
        if ziel.path.contains("/AppTranslocation/") || ziel.path.hasPrefix("/Volumes/") {
            return scheitern(L("Nische läuft gerade direkt aus dem Download. Zieh Nische zuerst in den Ordner „Programme“ und starte es von dort."))
        }
        guard FileManager.default.isWritableFile(atPath: ziel.deletingLastPathComponent().path) else {
            return scheitern(L("Keine Schreibrechte im Ordner „%@“.", ziel.deletingLastPathComponent().lastPathComponent))
        }
        zustand = .baut
        schritt = L("Wird geladen")
        URLSession.shared.downloadTask(with: ausgabe.dmg) { ort, _, fehler in
            // Die geladene Datei gibt es nur bis zum Ende dieses Aufrufs: gleich hier weiterarbeiten
            let ergebnis: String? = {
                guard let ort else { return "Download fehlgeschlagen: \(fehler?.localizedDescription ?? "unbekannt")" }
                let arbeit = FileManager.default.temporaryDirectory.appendingPathComponent("NischeUpdate-\(UUID().uuidString)", isDirectory: true)
                defer { try? FileManager.default.removeItem(at: arbeit) }
                do {
                    try FileManager.default.createDirectory(at: arbeit, withIntermediateDirectories: true)
                    let dmg = arbeit.appendingPathComponent("Nische.dmg")
                    try FileManager.default.moveItem(at: ort, to: dmg)
                    return Self.einsetzen(dmg: dmg, arbeit: arbeit, ziel: ziel, summe: ausgabe.sha256)
                } catch { return error.localizedDescription }
            }()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if let ergebnis { return scheitern(ergebnis) }
                    Probe.log("update: \(ausgabe.version) (\(ausgabe.build)) eingesetzt, Neustart")
                    self.schritt = L("Startet neu")
                    // Neue App starten, sobald diese hier wirklich beendet ist
                    let neu = Process()
                    neu.executableURL = URL(fileURLWithPath: "/bin/sh")
                    neu.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; open \"$2\"", "sh",
                                     "\(ProcessInfo.processInfo.processIdentifier)", ziel.path]
                    try? neu.run()
                    NSApp.terminate(nil)
                }
            }
        }.resume()
    }

    /// Prüft die DMG und tauscht die App aus. Gibt eine Fehlermeldung zurück oder nil. Läuft im Hintergrund.
    nonisolated private static func einsetzen(dmg: URL, arbeit: URL, ziel: URL, summe: String) -> String? {
        guard sha256(dmg) == summe else { return L("Die Prüfsumme der DMG stimmt nicht.") }
        let ort = arbeit.appendingPathComponent("mnt", isDirectory: true)
        try? FileManager.default.createDirectory(at: ort, withIntermediateDirectories: true)
        guard werkzeug("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-noautoopen", "-readonly", "-mountpoint", ort.path]) else {
            return L("Die DMG ließ sich nicht öffnen.")
        }
        defer { _ = werkzeug("/usr/bin/hdiutil", ["detach", ort.path, "-force"]) }
        guard let app = (try? FileManager.default.contentsOfDirectory(at: ort, includingPropertiesForKeys: nil))?
            .first(where: { $0.pathExtension == "app" }) else { return L("In der DMG ist keine App.") }
        // Dieselbe App (gleiche Kennung) mit derselben Unterschrift wie die laufende
        guard let id = Bundle(url: app)?.bundleIdentifier, id == Bundle.main.bundleIdentifier, gleicheSignatur(app) else {
            return L("Der Download ließ sich nicht prüfen (andere Signatur).")
        }
        let ordner = ziel.deletingLastPathComponent()
        let neu = ordner.appendingPathComponent(neueFassung), alt = ordner.appendingPathComponent(alteFassung)
        try? FileManager.default.removeItem(at: neu)
        guard werkzeug("/usr/bin/ditto", [app.path, neu.path]) else { return L("Keine Schreibrechte im Ordner „%@“.", ordner.lastPathComponent) }
        // Austausch, noch während Nische läuft: Das laufende Programm ist schon geladen, und ein Fehler lässt sich
        // hier noch melden und rückgängig machen. Die alte Fassung bleibt bis nach dem nächsten Start daneben liegen.
        try? FileManager.default.removeItem(at: alt)
        do { try FileManager.default.moveItem(at: ziel, to: alt) } catch {
            try? FileManager.default.removeItem(at: neu)
            return L("Nische ließ sich nicht ersetzen.")
        }
        do { try FileManager.default.moveItem(at: neu, to: ziel) } catch {
            try? FileManager.default.moveItem(at: alt, to: ziel)
            try? FileManager.default.removeItem(at: neu)
            return L("Nische ließ sich nicht ersetzen.")
        }
        _ = werkzeug("/usr/bin/xattr", ["-dr", "com.apple.quarantine", ziel.path])
        return nil
    }

    /// Trägt die neue App dieselbe Unterschrift wie die laufende? Ist die laufende nur ad hoc signiert (selbst gebaut,
    /// ohne Zertifikat), gibt es nichts zu vergleichen: Dann bleiben HTTPS und die Prüfsumme von GitHub.
    nonisolated private static func gleicheSignatur(_ app: URL) -> Bool {
        var selbst: SecCode?
        var statisch: SecStaticCode?
        guard SecCodeCopySelf([], &selbst) == errSecSuccess, let selbst,
              SecCodeCopyStaticCode(selbst, [], &statisch) == errSecSuccess, let statisch else { return false }
        var info: CFDictionary?
        SecCodeCopySigningInformation(statisch, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
        let flags = ((info as? [String: Any])?[kSecCodeInfoFlags as String] as? NSNumber)?.uint32Value ?? 0
        if flags & SecCodeSignatureFlags.adhoc.rawValue != 0 { return true }
        var anforderung: SecRequirement?
        var neu: SecStaticCode?
        guard SecCodeCopyDesignatedRequirement(statisch, [], &anforderung) == errSecSuccess, let anforderung,
              SecStaticCodeCreateWithPath(app as CFURL, [], &neu) == errSecSuccess, let neu else { return false }
        return SecStaticCodeCheckValidity(neu, SecCSFlags(rawValue: kSecCSCheckNestedCode), anforderung) == errSecSuccess
    }

    /// SHA-256 einer Datei, stückweise gelesen
    nonisolated private static func sha256(_ datei: URL) -> String? {
        guard let h = try? FileHandle(forReadingFrom: datei) else { return nil }
        defer { try? h.close() }
        var summe = SHA256()
        while let stueck = try? h.read(upToCount: 1 << 20), !stueck.isEmpty { summe.update(data: stueck) }
        return summe.finalize().map { String(format: "%02x", $0) }.joined()
    }

    nonisolated private static func werkzeug(_ pfad: String, _ args: [String]) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: pfad)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run(); p.waitUntilExit(); return p.terminationStatus == 0 } catch { return false }
    }

    // MARK: Git

    struct GitErgebnis: Sendable {
        var ok: Bool
        var text: String?
        var zeitAus = false
    }

    /// git mit Zeitlimit (im iCloud-Ordner bleibt git manchmal hängen). Ohne Rückfragen im Terminal.
    nonisolated private static func git(_ ordner: URL, _ args: [String], zeit: TimeInterval = 15) -> GitErgebnis {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["-C", ordner.path] + args
        var env = ProcessInfo.processInfo.environment
        env["GIT_TERMINAL_PROMPT"] = "0"
        // gh als Anmeldehilfe liegt bei Homebrew; Apps starten ohne diesen Pfad
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
        p.environment = env
        let aus = Pipe()
        p.standardOutput = aus
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return GitErgebnis(ok: false, text: nil) }
        // Ausgabe nebenher lesen, sonst blockiert git bei voller Pipe
        final class Puffer: @unchecked Sendable { var daten = Data() }
        let puffer = Puffer()
        let fertig = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            puffer.daten = aus.fileHandleForReading.readDataToEndOfFile()
            fertig.signal()
        }
        let ende = Date().addingTimeInterval(zeit)
        while p.isRunning, Date() < ende { Thread.sleep(forTimeInterval: 0.05) }
        if p.isRunning {
            p.terminate()
            return GitErgebnis(ok: false, text: nil, zeitAus: true)
        }
        fertig.wait()
        let text = String(data: puffer.daten, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return GitErgebnis(ok: p.terminationStatus == 0, text: p.terminationStatus == 0 ? text : nil)
    }
}

/// Seite „Über Nische“: App, Version, Commit, Updates, Diagnoseprotokoll
struct UeberPane: View {
    @ObservedObject private var update = NischeUpdate.shared
    @AppStorage(Pref.diagnoseAn) private var diagnoseAn = false
    @AppStorage(Pref.autoUpdate) private var autoUpdate = true

    /// Einschalten erst nach dem Hinweis, was erfasst wird; Ausschalten löscht das Protokoll
    private var diagnose: Binding<Bool> {
        Binding(get: { diagnoseAn },
                set: { an in
                    if an {
                        guard Diagnose.bestaetigen() else { return }
                        diagnoseAn = true
                        Diagnose.notiz("app", "Diagnoseprotokoll eingeschaltet")
                        Diagnose.start()
                    } else {
                        diagnoseAn = false
                        Diagnose.leeren()
                    }
                })
    }

    var body: some View {
        SettingsPage {
            SettingsSection(L("Softwareupdate"), note: hinweis) {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage ?? NSImage())
                        .resizable()
                        .frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Nische")).font(.system(size: 15, weight: .semibold))
                        Text(update.ausRelease && update.build > 0 ? "Version \(update.version) (\(update.build))" : "Version \(update.version)")
                            .foregroundStyle(.secondary)
                        if !update.commit.isEmpty {
                            Text("Commit \(update.commit)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .textSelection(.enabled)
                        }
                        if !update.gebaut.isEmpty {
                            Text(L("Gebaut am %@ Uhr", update.gebaut))
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, SettingsTheme.rowPadding)
                .padding(.vertical, 12)
                SettingsRow(L("Updates")) { knopf.fixedSize() }
                // Immer sichtbar, auch bei selbst gebauten Fassungen (Richard 14.12.2026)
                ToggleRow(L("Automatisch aktualisieren"),
                          info: update.ausRelease
                            ? L("Nische sucht alle paar Stunden auf GitHub nach einer neuen Version und installiert sie, wenn der Mac gerade nicht benutzt wird. Dabei startet Nische kurz neu.")
                            : L("Nische sucht alle paar Stunden auf GitHub nach neuen Änderungen, holt sie und baut sich neu, wenn der Mac gerade nicht benutzt wird. Dabei startet Nische kurz neu."),
                          isOn: $autoUpdate)
                ToggleRow(L("Diagnoseprotokoll"),
                          info: L("Standardmäßig aus. Hält ausführlich fest, was in Nische passiert, um Fehler zu finden. Bleibt auf diesem Mac, bis du es sicherst."),
                          isOn: diagnose)
                if diagnoseAn {
                    SettingsRow(L("Protokolldatei")) {
                        Button(L("Protokoll sichern")) { Diagnose.sichern() }
                            .buttonStyle(KlackButtonStyle())
                    }
                }
            }
        }
        .onAppear {
            if update.zustand == .unbekannt { update.suchen() }
        }
    }

    @ViewBuilder private var knopf: some View {
        switch update.zustand {
        case .sucht:
            ProgressView().controlSize(.small)
        case .baut:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(update.schritt.isEmpty ? L("Wird gebaut") : update.schritt).foregroundStyle(.secondary)
            }
        case .neu, .neueVersion:
            Button(L("Aktualisieren")) { update.aktualisieren() }
                .buttonStyle(KlackButtonStyle(prominent: true))
        default:
            Button(L("Nach Updates suchen")) { update.suchen() }
                .buttonStyle(KlackButtonStyle())
        }
    }

    private var hinweis: String {
        let text: String
        switch update.zustand {
        case .aktuell: text = L("Nische ist aktuell.")
        case .neu(let n, let c, let betreff, let autor):
            let wer = autor.isEmpty ? "" : L(" von %@", autor)
            text = (n == 1 ? L("Eine neue Änderung") : L("%@ neue Änderungen", n)) + L(" auf GitHub, zuletzt %@%@: „%@“. Aktualisieren holt sie, baut Nische neu (etwa eine Minute) und startet es wieder.", c, wer, betreff)
        case .neueVersion(let v): text = L("Version %@ ist da. Aktualisieren lädt sie von GitHub, ersetzt Nische und startet es wieder.", v)
        case .baut where update.ausRelease: text = L("Nische lädt die neue Version und startet danach von selbst.")
        case .baut: text = L("Nische holt den Stand von GitHub, baut neu und startet danach von selbst.")
        case .fehler(let f): text = f
        default: text = update.ausRelease ? L("Neue Versionen kommen von GitHub.") : L("Neue Versionen kommen vom gemeinsamen Projekt auf GitHub.")
        }
        let n = update.nichtHochgeladen
        guard n > 0 else { return text }
        return text + (n == 1 ? L(" Ein Commit im Projekt ist noch nicht auf GitHub (git push).") : L(" %@ Commits im Projekt sind noch nicht auf GitHub (git push).", n))
    }

}
