import AppKit
import SwiftUI

// MARK: - Bilder

/// Bilder der Plugins: Dateien direkt, https-Adressen einmal geladen und behalten (die Notch zeichnet ihre Ansichten
/// oft neu, AsyncImage würde dabei jedes Mal neu laden und flackern)
@MainActor
final class PluginBilder: ObservableObject {
    static let shared = PluginBilder()
    @Published private var geladen: [URL: NSImage] = [:]
    /// Gerade unterwegs, oder fehlgeschlagen und bis zu diesem Zeitpunkt gesperrt (nicht bei jedem Neuzeichnen neu fragen)
    private var laedt: [URL: Date] = [:]
    /// Bilder aus dem Plugin-Ordner: einmal von der Platte lesen statt bei jedem Neuzeichnen
    private var dateien: [URL: NSImage] = [:]

    func bild(_ url: URL) -> NSImage? {
        if url.isFileURL {
            if let b = dateien[url] { return b }
            guard let b = NSImage(contentsOf: url) else { return nil }
            if dateien.count > 200 { dateien.removeAll() }
            dateien[url] = b
            return b
        }
        if let b = geladen[url] { return b }
        if let bis = laedt[url], bis > Date() { return nil }
        laedt[url] = .distantFuture
        Task { [weak self] in
            let antwort = try? await URLSession.shared.data(from: url)
            guard let self else { return }
            guard let (d, r) = antwort, (r as? HTTPURLResponse)?.statusCode == 200, d.count < 2_000_000,
                  let b = NSImage(data: d) else {
                // Kein Netz, Zeitüberschreitung: nach einer Minute darf es wieder versucht werden
                self.laedt[url] = Date().addingTimeInterval(60)
                return
            }
            self.laedt[url] = nil
            if self.geladen.count > 200 { self.geladen.removeAll() }
            self.geladen[url] = b
        }
        return nil
    }

    /// Nach „Neu laden“ der Plugins: geänderte Bilddateien wieder von der Platte lesen
    func dateienVergessen() { dateien.removeAll() }
}

struct PluginBild: View {
    @ObservedObject private var bilder = PluginBilder.shared
    let url: URL
    let groesse: CGFloat
    var ecke: CGFloat = 4

    var body: some View {
        if let b = bilder.bild(url) {
            Image(nsImage: b).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                .frame(width: groesse, height: groesse).clipShape(RoundedRectangle(cornerRadius: ecke, style: .continuous))
        } else {
            Color.clear.frame(width: groesse, height: groesse)
        }
    }
}

// MARK: - Bausteine in den Flügeln

/// Countdowns dieses Plugins nur in Minuten? Setzen die Ansichten, die wissen, welches Plugin sie zeigen.
private struct PluginNurMinutenKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var pluginNurMinuten: Bool {
        get { self[PluginNurMinutenKey.self] }
        set { self[PluginNurMinutenKey.self] = newValue }
    }
}

struct PluginElementView: View {
    @Environment(\.pluginNurMinuten) private var nurMinuten
    /// Restzeit eines Countdowns: mit Sekunden oder (Einstellung je Plugin) nur Minuten
    static func rest(_ s: TimeInterval, _ nurMinuten: Bool) -> String {
        nurMinuten ? NischeTimer.minutenText(max(0, s)) : Arbeitszeit.text(max(0, s + 0.5))
    }
    let element: PluginElement

    private static let schrift = Font.system(size: 10.5, weight: .semibold).monospacedDigit()

    var body: some View {
        switch element {
        case .symbol(let name, let farbe):
            Image(systemName: name).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(farbe ?? .white)
        case .text(let text, let farbe):
            Text(text).font(Self.schrift).foregroundStyle(farbe ?? .white).lineLimit(1).frame(maxWidth: 96)
        case .bigText(let text, let farbe):
            Text(text).font(.system(size: 14, weight: .semibold).monospacedDigit()).foregroundStyle(farbe ?? .white)
                .lineLimit(1).frame(maxWidth: 96)
        case .image(let url):
            PluginBild(url: url, groesse: 18)
        case .ring(let wert, let farbe):
            ZStack {
                Circle().stroke(Color(white: 0.22), lineWidth: 2.4)
                Circle().trim(from: 0, to: wert).stroke(farbe ?? .white, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 13, height: 13)
        case .countdown(let bis, let farbe):
            TimelineView(.periodic(from: bis, by: 1)) { ctx in
                Text(Self.rest(bis.timeIntervalSince(ctx.date), nurMinuten)).font(Self.schrift).foregroundStyle(farbe ?? .white)
                    .lineLimit(1).fixedSize()
            }
        case .stopwatch(let seit, let farbe):
            TimelineView(.periodic(from: seit, by: 1)) { ctx in
                Text(nurMinuten ? NischeTimer.minutenText(ctx.date.timeIntervalSince(seit), aufrunden: false)
                                : Arbeitszeit.text(ctx.date.timeIntervalSince(seit))).font(Self.schrift).foregroundStyle(farbe ?? .white)
                    .lineLimit(1).fixedSize()
            }
        case .dots(let stand, let farbe):
            PunkteStandView(stand: stand, hoehe: 15).colorMultiply(farbe ?? .white)
        case .row(let teile):
            HStack(spacing: 4) {
                ForEach(Array(teile.enumerated()), id: \.offset) { _, e in PluginElementView(element: e) }
            }
        }
    }
}

/// Kompakt: links und rechts je ein Baustein des Plugins, wie die Musik-Anzeige
struct PluginCompactView: View {
    @ObservedObject var host = PluginHost.shared
    let notch: CGSize
    let wing: CGFloat
    /// Arbeitet zugleich eine KI: rechts ihre Punkte statt des rechten Bausteins (Richard 14.12.2026, wie Timer und KI)
    var punkte: PunkteLauf?
    /// Für die eingestellte KI-Anzeige (sonst nur die Punkte)
    var agents: AgentMonitor? = nil
    /// Läuft zugleich Musik: rechts ihr Cover
    var media: NowPlayingService?
    /// Nur für die Bildprüfung: dieses Plugin statt des gezeigten
    var plugin: String?

    var body: some View {
        let id = plugin ?? host.gezeigt?.id
        let a = plugin.flatMap { host.aktivitaeten[$0] } ?? host.gezeigt?.aktivitaet
        HStack(spacing: 0) {
            Group { if let e = a?.leading { PluginElementView(element: e) } }
                .padding(.leading, 8)
                .frame(width: wing, alignment: .leading)
            Spacer(minLength: 0)
            Group {
                if let punkte {
                    KIPartner(lauf: punkte, agents: agents).transition(.unscharfBlenden)
                } else if let media {
                    CoverKlein(media: media).transition(.unscharfBlenden)
                } else if let e = a?.trailing {
                    PluginElementView(element: e).transition(.unscharfBlenden)
                }
            }
                .padding(.trailing, 9.3)
                .frame(width: wing, alignment: .trailing)
        }
        .frame(height: notch.height)
        .environment(\.pluginNurMinuten, PluginHost.nurMinuten(id))
    }
}

/// Zeile unter der Notch (wie beim Titelwechsel): Symbol und Text, mittig
struct PluginPeekView: View {
    @ObservedObject var host = PluginHost.shared
    let width: CGFloat
    /// Die letzte Zeile bleibt beim Ausblenden stehen
    @State private var letzte: PluginPeek?

    var body: some View {
        let p = host.peek ?? letzte
        HStack(spacing: 5) {
            if let s = p?.symbol { Image(systemName: s).font(.system(size: 12, weight: .medium)).foregroundStyle(p?.farbe ?? Color(white: 0.5)) }
            Text(p?.text ?? "").font(.system(size: 13.4, weight: .medium)).foregroundStyle(Color(white: 0.68)).lineLimit(1)
        }
        .padding(.horizontal, 20)
        .frame(width: width)
        .padding(.top, 45.25)
        .onChange(of: host.peek) { _, neu in if let neu { letzte = neu } }
    }
}

/// Geöffnet: Kopf, bis zu drei Zeilen, Knöpfe
struct PluginExpandedView: View {
    let plugin: String
    let inhalt: PluginExpanded
    let notch: CGSize

    var body: some View {
        koerper.environment(\.pluginNurMinuten, PluginHost.nurMinuten(plugin))
    }

    @ViewBuilder private var koerper: some View {
        if let sb = inhalt.scoreboard {
            VStack(spacing: 0) {
                PluginScoreboardView(sb: sb)
                Spacer(minLength: 0)
                knoepfe
            }
            .padding(.top, notch.height + 8)
            .padding(.horizontal, 20)
        } else {
            liste
        }
    }

    @ViewBuilder private var knoepfe: some View {
        if !inhalt.buttons.isEmpty {
            HStack(spacing: 8) {
                ForEach(inhalt.buttons) { b in PluginKnopf(knopf: b) { PluginHost.shared.knopf(plugin, b) } }
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 12)
        }
    }

    private var liste: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                if let s = inhalt.symbol {
                    Image(systemName: s)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(inhalt.color ?? .white)
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(white: 0.11)))
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(inhalt.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    if let u = inhalt.subtitle, !u.isEmpty { Text(u).font(.system(size: 13)).foregroundStyle(Palette.secondary) }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(height: 40)

            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(inhalt.items.enumerated()), id: \.offset) { _, i in zeile(i) }
            }
            .padding(.top, 6)

            Spacer(minLength: 0)
            knoepfe
        }
        .padding(.top, notch.height + 4)
        .padding(.horizontal, 22)
    }

    @ViewBuilder private func zeile(_ i: PluginItem) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(i.label ?? "").foregroundStyle(Palette.secondary)
                Spacer(minLength: 4)
                if let w = i.value { Text(w).foregroundStyle(i.color ?? .white) }
            }
            .font(.system(size: 12, weight: .medium).monospacedDigit())
            .lineLimit(1)
            if let b = i.bar {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(white: 0.147))
                        Capsule().fill(i.color ?? .white).frame(width: g.size.width * b)
                    }
                }
                .frame(height: 4)
            }
        }
    }
}

/// Spielstand wie die Live-Aktivität auf dem iPhone: Wappen und Name außen, Zahlen und Ligabild in der Mitte,
/// darunter Punkt und Minute
private struct PluginScoreboardView: View {
    let sb: PluginScoreboard
    @Environment(\.pluginNurMinuten) private var nurMinuten

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            seite(sb.links)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    zahl(sb.links)
                    Group {
                        if let u = sb.mitteBild { PluginBild(url: u, groesse: 30, ecke: 6) }
                        else if let s = sb.mitteSymbol { Image(systemName: s).font(.system(size: 20, weight: .semibold)).foregroundStyle(.white) }
                        else { Text("–").font(.system(size: 22, weight: .semibold)).foregroundStyle(Palette.secondary) }
                    }
                    .frame(width: 40)
                    zahl(sb.rechts)
                }
                .frame(height: 46)
                if let bis = sb.mitteCountdown {
                    TimelineView(.periodic(from: bis, by: 1)) { ctx in
                        Text(PluginElementView.rest(bis.timeIntervalSince(ctx.date), nurMinuten))
                            .font(.system(size: 13, weight: .medium).monospacedDigit()).foregroundStyle(.white).lineLimit(1)
                    }
                    .frame(height: 22)
                } else if let t = sb.mitteText, !t.isEmpty {
                    HStack(spacing: 5) {
                        if let p = sb.punkt { Circle().fill(p).frame(width: 6, height: 6) }
                        Text(t).font(.system(size: 13, weight: .medium).monospacedDigit()).foregroundStyle(.white).lineLimit(1)
                    }
                    .frame(height: 22)
                }
            }
            .frame(maxWidth: .infinity)
            seite(sb.rechts)
        }
    }

    private func seite(_ s: PluginScoreboard.Seite) -> some View {
        VStack(spacing: 0) {
            Group {
                if let u = s.bild { PluginBild(url: u, groesse: 40, ecke: 6) } else { Color.clear.frame(width: 40, height: 40) }
            }
            .frame(height: 46)
            Text(s.name).font(.system(size: 13, weight: .medium)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
                .frame(height: 22)
        }
        .frame(width: 92)
    }

    private func zahl(_ s: PluginScoreboard.Seite) -> some View {
        Text(s.wert).font(.system(size: 30, weight: .semibold).monospacedDigit()).foregroundStyle(.white)
            .lineLimit(1).minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .top) {
                // Rote Marken (z. B. rote Karten) klein über der Zahl
                if s.marken > 0 {
                    HStack(spacing: 2) {
                        ForEach(0..<s.marken, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 1, style: .continuous).fill(Color(red: 1, green: 0.27, blue: 0.23)).frame(width: 4, height: 6)
                        }
                    }
                    .offset(y: -6)
                }
            }
    }
}

private struct PluginKnopf: View {
    let knopf: PluginButton
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 5) {
            if let s = knopf.symbol { Image(systemName: s).font(.system(size: 12, weight: .semibold)) }
            if let t = knopf.title { Text(t).font(.system(size: 12, weight: .semibold)).lineLimit(1) }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(Capsule().fill(Color(white: hover ? 0.2 : 0.13)))
        .contentShape(Capsule())
        .alwaysHover { h in withAnimation(.easeOut(duration: 0.14)) { hover = h } }
        .onTapGesture(perform: action)
    }
}

// MARK: - Einstellungen

/// Einstellungen → Plugins: die Liste aller Plugins und, nach Klick (oder in der Seitenleiste), die Seite eines Plugins.
/// Beides im Einstellungsfenster, kein eigenes Fenster (Richard 07.12.2026: „im eigenen Bereich wie die KI-Anzeige“).
/// Eine einzige Bildlaufansicht für alle Unterseiten, siehe `SettingsPage.page`.
struct PluginPane: View {
    @ObservedObject var host = PluginHost.shared
    @ObservedObject var navigation = SettingsNavigation.shared

    var body: some View {
        let e = navigation.plugin.flatMap { id in host.plugins.first { $0.id == id } }
        SettingsPage(page: navigation.plugin ?? "") {
            if let e { PluginSeite(eintrag: e, host: host) } else { liste }
        } footer: {
            if let e { PluginSeitenFuss(eintrag: e, host: host) }
        }
    }

    @ViewBuilder private var liste: some View {
        SettingsSection(note: L("Ein Plugin zeigt etwas links und rechts in der Notch, auf Wunsch eine Zeile darunter und mehr in der geöffneten Ansicht. Form und Bewegung der Notch bleiben, wie sie sind. Plugins kommen als Datei mit der Endung .nische (Doppelklick oder „Importieren“). Selbst bauen: unten die Anleitung für eine KI kopieren."),
                        trailing: {
            HStack(spacing: 6) {
                Button(L("Importieren …")) { PluginImport.waehlen() }.buttonStyle(KlackButtonStyle())
                Button(L("Ordner")) { NSWorkspace.shared.open(PluginHost.ordner) }.buttonStyle(KlackButtonStyle())
                Button(L("Neu laden")) { host.neuLaden() }.buttonStyle(KlackButtonStyle())
            }
        }) {
            if host.plugins.isEmpty, host.unlesbar.isEmpty {
                SettingsRow(L("Noch keine Plugins")) { EmptyView() }
            }
            ForEach(host.plugins) { e in PluginZeile(eintrag: e, host: host) }
            ForEach(host.unlesbar, id: \.ordner) { u in
                SettingsRow(u.ordner.lastPathComponent, subtitle: "Nicht lesbar: \(u.grund)") {
                    Button(L("Im Finder zeigen")) { NSWorkspace.shared.activateFileViewerSelecting([u.ordner]) }.buttonStyle(KlackButtonStyle())
                }
            }
        }
        // Damit auch andere Plugins bauen können (Richard 13.12.2026): Anleitung und Referenz für eine KI
        SettingsSection(L("Selbst bauen")) {
            SettingsRow(L("Anleitung für eine KI"),
                        subtitle: L("Kopiert eine Anleitung samt Referenz. In einen Chat mit einer KI einfügen und darunter beschreiben, was das Plugin tun soll.")) {
                Button(kopiert ? L("Kopiert") : L("Kopieren")) {
                    guard let t = PluginAnleitung.text() else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(t, forType: .string)
                    kopiert = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { kopiert = false }
                }
                .buttonStyle(KlackButtonStyle())
                .disabled(PluginAnleitung.text() == nil)
            }
        }
    }
    @State private var kopiert = false
}

/// Anleitung für eine KI (Plugin-Prompt.md) mit der Referenz (Plugins.md) dahinter; build.sh legt beide in die App
enum PluginAnleitung {
    static func text() -> String? {
        let b = Bundle.main
        guard let p = b.url(forResource: "Plugin-Prompt", withExtension: "md", subdirectory: "Anleitung"),
              let r = b.url(forResource: "Plugins", withExtension: "md", subdirectory: "Anleitung"),
              let prompt = try? String(contentsOf: p, encoding: .utf8),
              let referenz = try? String(contentsOf: r, encoding: .utf8) else { return nil }
        // Der Kopf vor der ersten Linie erklärt nur dem Menschen, wie man die Anleitung benutzt
        let ab = prompt.range(of: "\n---\n").map { String(prompt[$0.upperBound...]) } ?? prompt
        return ab.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n" + referenz
    }
}

/// Eine Zeile der Liste: Symbol, Name, Kurzbeschreibung, Schalter. Klick öffnet die Seite des Plugins.
/// Meldung „Lädt …“ (grau) statt eines Fehlers (rot), in beiden Sprachen
func pluginLaedtNoch(_ f: String) -> Bool { f.hasPrefix("Lädt") || f.hasPrefix(L("Lädt %@ …", "").components(separatedBy: " ").first ?? "Lädt") }

private struct PluginZeile: View {
    let eintrag: PluginHost.Eintrag
    @ObservedObject var host: PluginHost
    @State private var hover = false

    var body: some View {
        let m = eintrag.manifest
        let an = Binding(get: { host.istAn(eintrag) }, set: { host.setze(eintrag, an: $0) })
        HStack(spacing: 10) {
            PluginSymbol(manifest: m, groesse: 28)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(m.name).font(.system(size: 13.5))
                    if eintrag.eingebaut { PluginMarke(text: L("Beispiel")) }
                    if m.ablage != nil { PluginMarke(text: L("Ablage")) }
                }
                if let f = eintrag.fehler {
                    Text(f).font(.system(size: 11)).foregroundStyle(pluginLaedtNoch(f) ? Color.secondary : .red).lineLimit(2)
                } else {
                    Text(m.beschreibung.isEmpty ? "Version \(m.version)" : m.beschreibung)
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            KlackSwitch(isOn: an).accessibilityLabel(m.name)
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, SettingsTheme.rowPadding)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(hover ? 0.04 : 0))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { SettingsNavigation.shared.zeigePlugin(eintrag.id) }
        .help(L("Einstellungen von %@", m.name))
    }
}

/// Kachel mit dem Symbol aus dem Manifest
private struct PluginSymbol: View {
    let manifest: PluginManifest
    var groesse: CGFloat = 26

    var body: some View {
        Image(systemName: manifest.symbol)
            .font(.system(size: groesse * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: groesse, height: groesse)
            .background(RoundedRectangle(cornerRadius: groesse * 0.27, style: .continuous).fill(manifest.farbe))
    }
}

private struct PluginMarke: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(Capsule().fill(Color.primary.opacity(0.08)))
    }
}

// MARK: - Seite eines Plugins

/// Beschreibung, Ein/Aus und Vorrang, Favoriten, eigene Einstellungen aus dem Manifest, Rechte
struct PluginSeite: View {
    let eintrag: PluginHost.Eintrag
    @ObservedObject var host: PluginHost

    var body: some View {
        let e = eintrag, m = e.manifest
        let an = Binding(get: { host.istAn(e) }, set: { host.setze(e, an: $0) })
        let vorrang = Binding(get: { host.vorrang(m.id) },
                              set: { UserDefaults.standard.set($0, forKey: PluginHost.vorrangSchluessel(m.id)); host.objectWillChange.send() })
        let favoriten = m.einstellungen.filter { $0.art == .favorites }
        let sonstige = m.einstellungen.filter { $0.art != .favorites }

        VStack(alignment: .leading, spacing: 6) {
            Text(["Version \(m.version)", m.autor].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.system(size: 11.5)).foregroundStyle(.secondary)
            if !m.beschreibung.isEmpty {
                Text(m.beschreibung).font(.system(size: 12.5)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let f = e.fehler {
                Text(f).font(.system(size: 12)).foregroundStyle(pluginLaedtNoch(f) ? Color.secondary : .red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 8)

        SettingsSection(L("Anzeige")) {
            ToggleRow(L("Eingeschaltet"), isOn: an)
            ToggleRow(L("Vor Musik und KI-Status zeigen"),
                      info: L("Läuft gleichzeitig Musik oder arbeitet eine KI, steht dieses Plugin trotzdem in der Notch."),
                      isOn: vorrang)
            ToggleRow(L("Countdowns nur in Minuten"),
                      info: L("Countdowns und Stoppuhren dieses Plugins zeigen keine Sekunden: 15m statt 14:59, ab einer Stunde 1h 12m."),
                      isOn: Binding(get: { PluginHost.nurMinuten(m.id) },
                                    set: { UserDefaults.standard.set($0, forKey: PluginHost.nurMinutenSchluessel(m.id)); host.objectWillChange.send() }))
        }

        ForEach(favoriten) { s in PluginFavoriten(eintrag: e, einstellung: s, host: host) }

        if !sonstige.isEmpty {
            SettingsSection(L("Einstellungen"),
                            note: host.istAn(e) ? L("Eine Änderung startet das Plugin neu.") : L("Gilt, sobald das Plugin eingeschaltet ist.")) {
                ForEach(sonstige) { s in PluginEinstellungZeile(eintrag: e, einstellung: s, host: host) }
            }
        }

        if !m.rechte.isEmpty || !m.tools.isEmpty {
            SettingsSection(L("Rechte")) {
                ForEach(m.rechte.sorted(), id: \.self) { r in
                    SettingsRow(PluginRechte.text(r).prefix(1).uppercased() + PluginRechte.text(r).dropFirst()) {
                        Image(systemName: r == "network" ? "network" : r == "run" ? "terminal" : "doc.on.clipboard")
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(m.tools, id: \.id) { t in
                    SettingsRow(t.name, subtitle: L("lädt nach: %@", URL(string: t.url)?.host ?? t.url)) { EmptyView() }
                }
            }
        }
    }
}

private struct PluginSeitenFuss: View {
    let eintrag: PluginHost.Eintrag
    @ObservedObject var host: PluginHost

    var body: some View {
        HStack(spacing: 6) {
            Button(L("Im Finder zeigen")) { NSWorkspace.shared.activateFileViewerSelecting([eintrag.ordner]) }
                .buttonStyle(KlackButtonStyle())
            Spacer()
            if !eintrag.eingebaut {
                Button(L("Entfernen")) {
                    SettingsNavigation.shared.plugin = nil
                    host.entfernen(eintrag)
                }
                .buttonStyle(KlackButtonStyle(destructive: true))
            }
        }
        .padding(.horizontal, 8)
    }
}

/// Einstellung aus dem Manifest: Schalter, Auswahl (Menü) oder Textfeld
private struct PluginEinstellungZeile: View {
    let eintrag: PluginHost.Eintrag
    let einstellung: PluginEinstellung
    @ObservedObject var host: PluginHost

    var body: some View {
        let s = einstellung
        let wert = Binding(get: { host.wert(eintrag, s) }, set: { host.setze(eintrag, s, $0) })
        SettingsRow(s.titel, info: s.info) {
            switch s.art {
            case .toggle:
                KlackSwitch(isOn: Binding(get: { wert.wrappedValue == "true" }, set: { wert.wrappedValue = $0 ? "true" : "false" }))
                    .accessibilityLabel(s.titel)
            case .choice:
                Picker("", selection: wert) {
                    ForEach(s.optionen, id: \.wert) { o in Text(o.titel).tag(o.wert) }
                }
                .labelsHidden().fixedSize()
            case .text:
                PluginTextfeld(wert: wert).frame(width: 170)
            case .favorites:
                EmptyView()
            }
        }
    }
}

/// Textfeld, das erst mit Enter oder beim Verlassen übernimmt (jede Änderung startet das Plugin neu)
private struct PluginTextfeld: View {
    @Binding var wert: String
    @State private var text = ""
    @FocusState private var fokus: Bool

    var body: some View {
        TextField("", text: $text)
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 12))
            .focused($fokus)
            .onAppear { text = wert }
            .onSubmit { wert = text }
            .onChange(of: fokus) { _, f in if !f, text != wert { wert = text } }
    }
}

// MARK: - Favoriten (`favorites`)

/// Eigener Abschnitt: oben rechts ein Plus, das eine kleine Auswahl öffnet (eine Seite je Gruppe, z. B. Ligen und Vereine).
/// Dort setzt man Sternchen, die markierten stehen dann hier untereinander (Richard 07.12.2026).
private struct PluginFavoriten: View {
    let eintrag: PluginHost.Eintrag
    let einstellung: PluginEinstellung
    @ObservedObject var host: PluginHost
    @State private var auswahl = false

    private struct Gewaehlt: Identifiable {
        let gruppe: PluginFavoritGruppe
        let option: PluginOption
        var id: String { gruppe.id + ":" + option.wert }
    }

    var body: some View {
        let s = einstellung
        let f = host.favoriten(eintrag, s)
        let gewaehlt: [Gewaehlt] = s.gruppen.flatMap { g -> [Gewaehlt] in
            let alle = host.optionen(eintrag, s, g)
            return (f[g.id] ?? []).map { w in Gewaehlt(gruppe: g, option: alle.first { $0.wert == w } ?? PluginOption(wert: w, titel: w)) }
        }
        SettingsSection(s.titel, info: s.info, trailing: {
            Button { auswahl = true } label: {
                Image(systemName: "plus").font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(KlackButtonStyle())
            .help(L("%@ hinzufügen", s.gruppen.map(\.titel).joined(separator: L(" oder "))))
            .popover(isPresented: $auswahl, arrowEdge: .bottom) {
                PluginFavoritenAuswahl(eintrag: eintrag, einstellung: s, host: host)
            }
        }) {
            if gewaehlt.isEmpty {
                SettingsRow(L("Noch nichts ausgewählt"), subtitle: L("Mit + %@ mit Sternchen markieren", s.gruppen.map(\.titel).joined(separator: L(" und ")))) { EmptyView() }
            }
            ForEach(gewaehlt) { g in
                FavoritZeile(eintrag: eintrag, option: g.option, untertitel: g.option.untertitel ?? g.gruppe.titel, an: true) {
                    host.setzeFavorit(eintrag, s, gruppe: g.gruppe.id, wert: g.option.wert, an: false)
                }
                .padding(.horizontal, SettingsTheme.rowPadding - 4)
                .frame(minHeight: 40)
            }
        }
    }
}

/// Die kleine Auswahl im Popover: Gruppen oben, Suche, Liste mit Sternchen
struct PluginFavoritenAuswahl: View {
    let eintrag: PluginHost.Eintrag
    let einstellung: PluginEinstellung
    @ObservedObject var host: PluginHost
    @State private var gruppe = ""
    @State private var suche = ""

    private static func normal(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current) }

    var body: some View {
        let s = einstellung
        let g = s.gruppen.first { $0.id == gruppe } ?? s.gruppen[0]
        let gesetzt = Set(host.favoriten(eintrag, s)[g.id] ?? [])
        let q = Self.normal(suche.trimmingCharacters(in: .whitespaces))
        let alle = host.optionen(eintrag, s, g)
        let liste = q.isEmpty ? alle : alle.filter { Self.normal([$0.titel, $0.untertitel ?? "", $0.stichworte ?? ""].joined(separator: " ")).contains(q) }

        VStack(spacing: 10) {
            if s.gruppen.count > 1 {
                Picker("", selection: Binding(get: { g.id }, set: { gruppe = $0; suche = "" })) {
                    ForEach(s.gruppen) { g in Text(g.titel).tag(g.id) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            TextField("\(g.titel) suchen", text: $suche)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12.5))
            ScrollView {
                LazyVStack(spacing: 0) {
                    if alle.isEmpty {
                        Text(host.istAn(eintrag) ? L("Die Liste lädt noch …") : L("Die Liste kommt, sobald das Plugin eingeschaltet ist."))
                            .font(.system(size: 12)).foregroundStyle(.secondary).padding(.top, 30)
                    } else if liste.isEmpty {
                        Text(L("Nichts gefunden")).font(.system(size: 12)).foregroundStyle(.secondary).padding(.top, 30)
                    }
                    ForEach(liste) { o in
                        let an = gesetzt.contains(o.wert)
                        FavoritZeile(eintrag: eintrag, option: o, untertitel: o.untertitel, an: an) {
                            host.setzeFavorit(eintrag, s, gruppe: g.id, wert: o.wert, an: !an)
                        }
                        .padding(.horizontal, 6)
                        .frame(height: 34)
                    }
                }
            }
            .frame(height: 300)
        }
        .padding(12)
        .frame(width: 300)
    }
}

/// Bild oder Symbol, Name, Unterzeile, Sternchen. Ein Klick auf die Zeile setzt oder entfernt das Sternchen.
private struct FavoritZeile: View {
    let eintrag: PluginHost.Eintrag
    let option: PluginOption
    let untertitel: String?
    let an: Bool
    let umschalten: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 9) {
            FavoritBild(eintrag: eintrag, option: option).frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 0) {
                Text(option.titel).font(.system(size: 13)).lineLimit(1)
                if let u = untertitel, !u.isEmpty { Text(u).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 6)
            Image(systemName: an ? "star.fill" : "star")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(an ? Color.yellow : Color.secondary.opacity(hover ? 0.9 : 0.5))
                .contentTransition(.symbolEffect(.replace))
        }
        .padding(.horizontal, 4)
        .frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(hover ? 0.05 : 0)))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { umschalten() } }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(an ? [.isButton, .isSelected] : .isButton)
    }
}

/// Wappen, Logo oder Symbol einer Option: https nur mit Recht „network“, sonst eine Datei im Plugin-Ordner
private struct FavoritBild: View {
    let eintrag: PluginHost.Eintrag
    let option: PluginOption

    var body: some View {
        if let b = option.bild, b.hasPrefix("https://"), eintrag.manifest.rechte.contains("network"), let u = URL(string: b) {
            AsyncImage(url: u) { bild in bild.resizable().scaledToFit() } placeholder: { ersatz.opacity(0.4) }
        } else if let b = option.bild, !b.contains(".."), !b.hasPrefix("/"),
                  let bild = NSImage(contentsOf: eintrag.ordner.appendingPathComponent(b)) {
            Image(nsImage: bild).resizable().scaledToFit()
        } else {
            ersatz
        }
    }

    @ViewBuilder private var ersatz: some View {
        if let s = option.symbol {
            Image(systemName: s).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
        } else {
            Text(String(option.titel.prefix(1)).uppercased())
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.secondary.opacity(0.5)))
        }
    }
}
