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
    /// Ordner mit den Protokollen (neben dem Projekt)
    var protokolle: URL? { quelle?.deletingLastPathComponent().appendingPathComponent("Protokolle") }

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
            await MainActor.run { self.zustand = ergebnis }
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

    /// Protokolldateien im Ordner „Protokolle“, neueste zuerst
    func protokollDateien() -> [(url: URL, datum: Date)] {
        guard let ordner = protokolle,
              let inhalt = try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }
        return inhalt
            .filter { ["md", "txt", "log"].contains($0.pathExtension.lowercased()) }
            .map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
            .sorted { $0.datum > $1.datum }
    }
}

/// Seite „Über Nische“ wie „Über BarDrop“: App, Version, Commit, Updates, Protokolle, Dank
struct UeberPane: View {
    @ObservedObject private var update = NischeUpdate.shared
    @State private var dateien: [(url: URL, datum: Date)] = []
    @State private var inspiriert = false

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
            }

            SettingsSection("Protokolle", note: "Die Änderungsprotokolle von Richard und Johann und die Build-Protokolle der Macs. Sie liegen im Ordner „Protokolle“ neben dem Projekt in iCloud.") {
                if dateien.isEmpty {
                    SettingsRow("Keine Protokolle gefunden") { EmptyView() }
                }
                ForEach(dateien, id: \.url) { d in
                    SettingsRow(d.url.deletingPathExtension().lastPathComponent, subtitle: datum(d.datum)) {
                        Button("Zeigen") { NSWorkspace.shared.open(d.url) }
                            .buttonStyle(KlackButtonStyle())
                    }
                }
                if let ordner = update.protokolle, !dateien.isEmpty {
                    SettingsRow("Ordner") {
                        Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([ordner]) }
                            .buttonStyle(KlackButtonStyle())
                    }
                }
            }

            SettingsSection("Dank und Quellen") {
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { inspiriert.toggle() }
                } label: {
                    SettingsRow("Inspiriert von", subtitle: "Alcove und BarDrop") {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(inspiriert ? 90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if inspiriert {
                    Verweis(titel: "Alcove", detail: "Vorbild für Form, Bewegung und Funktionen der Notch", url: "https://tryalcove.com")
                    Verweis(titel: "BarDrop", detail: "Vorbild für Aufbau und Gestaltung der Einstellungen", url: "https://github.com/zzuuuiii/BarDrop")
                }
                Verweis(titel: "MediaRemote-Adapter", detail: "Liest den laufenden Titel aus macOS", url: "https://github.com/ungive/mediaremote-adapter")
            }
        }
        .onAppear {
            dateien = update.protokollDateien()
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

    private func datum(_ d: Date) -> String {
        d == .distantPast ? "" : "Geändert " + d.formatted(.relative(presentation: .named).locale(Locale(identifier: "de_DE")))
    }
}

private struct Verweis: View {
    let titel: String
    let detail: String
    let url: String

    var body: some View {
        SettingsRow(titel, subtitle: detail) {
            Link(destination: URL(string: url)!) {
                Image(systemName: "arrow.up.right.circle.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
            }
            .help(url)
        }
    }
}
