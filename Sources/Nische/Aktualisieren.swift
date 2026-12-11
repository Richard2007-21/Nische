import AppKit
import SwiftUI

/// Updates für Nische (Richard 10.12.2026: „muss mit GitHub wirklich gut funktionieren“).
/// Quelle ist das private Projekt auf GitHub (`origin`, Zweig `main`). `build.sh` schreibt beim Bauen den Commit
/// und den Projektordner in die Info.plist. „Nach Updates suchen“ holt `origin/main` (git fetch) und prüft, ob dieser
/// Stand schon in der App steckt. „Aktualisieren“ spult den Projektordner auf den GitHub-Stand vor (nur fast-forward,
/// nie mit Gewalt), baut mit build.sh neu und startet die neue App.
@MainActor
final class NischeUpdate: ObservableObject {
    static let shared = NischeUpdate()

    enum Zustand: Equatable {
        case unbekannt, sucht, aktuell, baut
        /// Neuere Commits auf GitHub: Anzahl und der neueste (Kurzname, Betreff, Autor)
        case neu(anzahl: Int, commit: String, betreff: String, autor: String)
        case fehler(String)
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

    nonisolated static let zweig = "main"
    private var basis: String { commit.hasSuffix("+") ? String(commit.dropLast()) : commit }

    func suchen() {
        guard zustand != .sucht, zustand != .baut else { return }
        guard let quelle, !basis.isEmpty else {
            zustand = .fehler("Diese Version weiß nicht, woher sie stammt. Einmal mit build.sh neu bauen.")
            return
        }
        zustand = .sucht
        let b = basis
        Task.detached {
            let (ergebnis, offen) = Self.pruefen(quelle, basis: b)
            await MainActor.run {
                self.zustand = ergebnis
                self.nichtHochgeladen = offen
                Probe.logAnywhere("update: " + "Suche: \(ergebnis), nicht hochgeladen: \(offen)")
            }
        }
    }

    /// Holt GitHub und vergleicht. Läuft im Hintergrund.
    nonisolated private static func pruefen(_ quelle: URL, basis b: String) -> (Zustand, Int) {
        guard FileManager.default.fileExists(atPath: quelle.appendingPathComponent(".git").path) else {
            return (.fehler("Der Projektordner \(quelle.path) fehlt oder ist kein Git-Projekt."), 0)
        }
        guard let fern = git(quelle, ["remote", "get-url", "origin"]).text, !fern.isEmpty else {
            return (.fehler("Das Projekt ist noch mit keinem GitHub-Projekt verbunden (origin fehlt)."), 0)
        }
        let holen = git(quelle, ["fetch", "--quiet", "--no-tags", "origin", zweig], zeit: 60)
        guard holen.ok else {
            return (.fehler(holen.zeitAus
                ? "GitHub antwortet nicht. Später noch einmal versuchen."
                : "GitHub ist nicht erreichbar. Gibt es Internet, und bist du bei GitHub angemeldet (gh auth login)?"), 0)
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
        guard let quelle, zustand != .baut else { return }
        zustand = .baut
        schritt = "Lädt von GitHub"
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
            await MainActor.run { self.schritt = "Wird gebaut" }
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
                    self.zustand = .fehler("Bauen hat nicht geklappt. Das Protokoll liegt in \(log.path).")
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
        guard holen.ok else { return "GitHub ist nicht erreichbar. Gibt es Internet, und bist du bei GitHub angemeldet?" }
        let ziel = "origin/\(zweig)"
        guard let aktuellerZweig = git(quelle, ["rev-parse", "--abbrev-ref", "HEAD"]).text, aktuellerZweig == zweig else {
            return "Das Projekt steht nicht auf dem Zweig \(zweig). Bitte erst zurückwechseln."
        }
        // Projekt hat GitHub schon (gleich oder weiter): nichts zu holen, nur bauen
        if git(quelle, ["merge-base", "--is-ancestor", ziel, "HEAD"]).ok { return nil }
        // Projekt und GitHub sind auseinandergelaufen: nicht selbst zusammenführen
        guard git(quelle, ["merge-base", "--is-ancestor", "HEAD", ziel]).ok else {
            return "Im Projekt liegen Commits, die nicht auf GitHub sind, und auf GitHub gibt es neue. Das muss erst zusammengeführt werden (git pull), dann noch einmal aktualisieren."
        }
        let spulen = git(quelle, ["merge", "--ff-only", "--quiet", ziel], zeit: 300)
        guard spulen.ok else {
            if spulen.zeitAus { return "Git hat beim Vorspulen nicht geantwortet (hängt iCloud?). Im Projektordner „git status“ prüfen." }
            return "Im Projekt gibt es nicht gespeicherte Änderungen an Dateien, die das Update auch ändert. Erst committen, dann noch einmal aktualisieren."
        }
        return nil
    }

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

/// Seite „Über Nische“ wie „Über BarDrop“: App, Version, Commit, Updates, Diagnoseprotokoll
struct UeberPane: View {
    @ObservedObject private var update = NischeUpdate.shared
    @AppStorage(Pref.diagnoseAn) private var diagnoseAn = false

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
            SettingsSection("Softwareupdate", note: hinweis) {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage ?? NSImage())
                        .resizable()
                        .frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Nische").font(.system(size: 15, weight: .semibold))
                        Text("Version \(update.version)").foregroundStyle(.secondary)
                        if !update.commit.isEmpty {
                            Text("Commit \(update.commit)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .textSelection(.enabled)
                        }
                        if !update.gebaut.isEmpty {
                            Text("Gebaut am \(update.gebaut) Uhr")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, SettingsTheme.rowPadding)
                .padding(.vertical, 12)
                SettingsRow("Updates") { knopf.fixedSize() }
                ToggleRow("Diagnoseprotokoll",
                          info: "Standardmäßig aus. Hält ausführlich fest, was in Nische passiert, um Fehler zu finden. Bleibt auf diesem Mac, bis du es sicherst.",
                          isOn: diagnose)
                if diagnoseAn {
                    SettingsRow("Protokolldatei") {
                        Button("Protokoll sichern") { Diagnose.sichern() }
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
                Text(update.schritt.isEmpty ? "Wird gebaut" : update.schritt).foregroundStyle(.secondary)
            }
        case .neu:
            Button("Aktualisieren") { update.aktualisieren() }
                .buttonStyle(KlackButtonStyle(prominent: true))
        default:
            Button("Nach Updates suchen") { update.suchen() }
                .buttonStyle(KlackButtonStyle())
        }
    }

    private var hinweis: String {
        let text: String
        switch update.zustand {
        case .aktuell: text = "Nische ist aktuell."
        case .neu(let n, let c, let betreff, let autor):
            let wer = autor.isEmpty ? "" : " von \(autor)"
            text = (n == 1 ? "Eine neue Änderung" : "\(n) neue Änderungen") + " auf GitHub, zuletzt \(c)\(wer): „\(betreff)“. Aktualisieren holt sie, baut Nische neu (etwa eine Minute) und startet es wieder."
        case .baut: text = "Nische holt den Stand von GitHub, baut neu und startet danach von selbst."
        case .fehler(let f): text = f
        default: text = "Neue Versionen kommen vom gemeinsamen Projekt auf GitHub."
        }
        let n = update.nichtHochgeladen
        guard n > 0 else { return text }
        return text + (n == 1 ? " Ein Commit im Projekt ist noch nicht auf GitHub (git push)." : " \(n) Commits im Projekt sind noch nicht auf GitHub (git push).")
    }

}
