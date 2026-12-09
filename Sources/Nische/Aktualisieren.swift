import AppKit
import SwiftUI

/// Updates für Nische (Richard 09.12.2026). Nische hat keinen Server: Die Quelle ist der geteilte Ordner in iCloud,
/// in dem Richard und Johann committen. `build.sh` schreibt beim Bauen den Commit und den Ordner in die Info.plist.
/// „Nach Updates suchen“ vergleicht diesen Commit mit dem neuesten im Ordner; „Aktualisieren“ baut neu und startet.
@MainActor
final class NischeUpdate: ObservableObject {
    static let shared = NischeUpdate()

    enum Zustand: Equatable {
        case unbekannt, sucht, aktuell, baut
        /// Neuere Commits: Anzahl und der neueste (Kurzname, Betreff, Autor)
        case neu(anzahl: Int, commit: String, betreff: String, autor: String)
        case fehler(String)
    }

    @Published private(set) var zustand = Zustand.unbekannt

    /// Commit, aus dem diese App gebaut ist („+“ am Ende: mit nicht committeten Änderungen)
    let commit = Bundle.main.object(forInfoDictionaryKey: "NischeCommit") as? String ?? ""
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1"
    let gebaut = Bundle.main.object(forInfoDictionaryKey: "NischeGebaut") as? String ?? ""
    /// Ordner mit `build.sh` (Projekt in iCloud)
    let quelle: URL? = (Bundle.main.object(forInfoDictionaryKey: "NischeQuelle") as? String).map { URL(fileURLWithPath: $0) }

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
            let ergebnis: Zustand
            if let kopf = Self.git(quelle, ["rev-parse", "--short", "HEAD"]) {
                if kopf == b || kopf.hasPrefix(b) || b.hasPrefix(kopf) {
                    ergebnis = .aktuell
                } else {
                    let n = Int(Self.git(quelle, ["rev-list", "--count", "\(b)..HEAD"]) ?? "") ?? 1
                    let teile = (Self.git(quelle, ["log", "-1", "--format=%s%x1f%an"]) ?? "").components(separatedBy: "\u{1f}")
                    ergebnis = .neu(anzahl: max(1, n), commit: kopf, betreff: teile.first ?? "", autor: teile.count > 1 ? teile[1] : "")
                }
            } else {
                ergebnis = .fehler("Der Projektordner ist gerade nicht lesbar. Ist iCloud fertig geladen?")
            }
            await MainActor.run {
                self.zustand = ergebnis
                Diagnose.notiz("update", "Suche: \(ergebnis)")
            }
        }
    }

    /// Neu bauen (build.sh, etwa eine Minute) und die neue App starten
    func aktualisieren() {
        guard let quelle, zustand != .baut else { return }
        zustand = .baut
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("nische-build.log")
        Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/zsh")
            p.arguments = ["-lc", "./build.sh > \"\(log.path)\" 2>&1"]
            p.currentDirectoryURL = quelle
            let ok: Bool
            do { try p.run(); p.waitUntilExit(); ok = p.terminationStatus == 0 } catch { ok = false }
            await MainActor.run {
                Diagnose.notiz("update", "Bauen \(ok ? "fertig, Neustart" : "fehlgeschlagen")")
                guard ok else {
                    self.zustand = .fehler("Bauen hat nicht geklappt. Das Protokoll liegt in \(log.path).")
                    return
                }
                // Neue App nach dem Beenden starten
                let neu = Process()
                neu.executableURL = URL(fileURLWithPath: "/bin/sh")
                neu.arguments = ["-c", "sleep 1; open \"$HOME/Applications/Nische.app\""]
                try? neu.run()
                NSApp.terminate(nil)
            }
        }
    }

    /// git mit Zeitlimit (im iCloud-Ordner bleibt git manchmal hängen)
    nonisolated private static func git(_ ordner: URL, _ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["-C", ordner.path] + args
        let aus = Pipe()
        p.standardOutput = aus
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let ende = Date().addingTimeInterval(15)
        while p.isRunning, Date() < ende { Thread.sleep(forTimeInterval: 0.05) }
        if p.isRunning { p.terminate(); return nil }
        guard p.terminationStatus == 0 else { return nil }
        let text = String(data: aus.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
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
                Text("Wird gebaut").foregroundStyle(.secondary)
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
        switch update.zustand {
        case .aktuell: return "Nische ist aktuell."
        case .neu(let n, let c, let betreff, let autor):
            let wer = autor.isEmpty ? "" : " von \(autor)"
            return (n == 1 ? "Eine neue Änderung" : "\(n) neue Änderungen") + " im Projekt, zuletzt \(c)\(wer): „\(betreff)“. Aktualisieren baut Nische neu (etwa eine Minute) und startet es wieder."
        case .baut: return "Nische wird aus dem Projekt neu gebaut und startet danach von selbst."
        case .fehler(let text): return text
        default: return "Neue Versionen kommen aus dem gemeinsamen Projekt in iCloud."
        }
    }

}
