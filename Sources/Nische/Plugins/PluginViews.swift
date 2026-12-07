import AppKit
import SwiftUI

// MARK: - Bausteine in den Flügeln

struct PluginElementView: View {
    let element: PluginElement

    private static let schrift = Font.system(size: 10.5, weight: .semibold).monospacedDigit()

    var body: some View {
        switch element {
        case .symbol(let name, let farbe):
            Image(systemName: name).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(farbe ?? .white)
        case .text(let text, let farbe):
            Text(text).font(Self.schrift).foregroundStyle(farbe ?? .white).lineLimit(1).frame(maxWidth: 96)
        case .image(let url):
            if let bild = NSImage(contentsOf: url) {
                Image(nsImage: bild).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    .frame(width: 18, height: 18).clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
        case .ring(let wert, let farbe):
            ZStack {
                Circle().stroke(Color(white: 0.22), lineWidth: 2.4)
                Circle().trim(from: 0, to: wert).stroke(farbe ?? .white, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 13, height: 13)
        case .countdown(let bis, let farbe):
            TimelineView(.periodic(from: bis, by: 1)) { ctx in
                Text(Arbeitszeit.text(max(0, bis.timeIntervalSince(ctx.date) + 0.5))).font(Self.schrift).foregroundStyle(farbe ?? .white)
                    .lineLimit(1).fixedSize()
            }
        case .stopwatch(let seit, let farbe):
            TimelineView(.periodic(from: seit, by: 1)) { ctx in
                Text(Arbeitszeit.text(ctx.date.timeIntervalSince(seit))).font(Self.schrift).foregroundStyle(farbe ?? .white)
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

    var body: some View {
        let a = host.gezeigt?.aktivitaet
        HStack(spacing: 0) {
            Group { if let e = a?.leading { PluginElementView(element: e) } }
                .padding(.leading, 8)
                .frame(width: wing, alignment: .leading)
            Spacer(minLength: 0)
            Group { if let e = a?.trailing { PluginElementView(element: e) } }
                .padding(.trailing, 9.3)
                .frame(width: wing, alignment: .trailing)
        }
        .frame(height: notch.height)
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
            if let s = p?.symbol { Image(systemName: s).font(.system(size: 12, weight: .medium)).foregroundStyle(Color(white: 0.5)) }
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

            if !inhalt.buttons.isEmpty {
                HStack(spacing: 8) {
                    ForEach(inhalt.buttons) { b in PluginKnopf(knopf: b) { PluginHost.shared.knopf(plugin, b) } }
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 12)
            }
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

struct PluginPane: View {
    @ObservedObject var host = PluginHost.shared

    var body: some View {
        SettingsPage {
            SettingsSection(note: "Ein Plugin zeigt etwas links und rechts in der Notch, auf Wunsch eine Zeile darunter und mehr in der geöffneten Ansicht. Form und Bewegung der Notch bleiben, wie sie sind. Plugins kommen als Datei mit der Endung .nische (Doppelklick oder „Importieren“). Wie man eins schreibt, steht in Plugins.md im Projekt.",
                            trailing: {
                HStack(spacing: 6) {
                    Button("Importieren …") { PluginImport.waehlen() }.buttonStyle(KlackButtonStyle())
                    Button("Ordner") { NSWorkspace.shared.open(PluginHost.ordner) }.buttonStyle(KlackButtonStyle())
                    Button("Neu laden") { host.neuLaden() }.buttonStyle(KlackButtonStyle())
                }
            }) {
                if host.plugins.isEmpty, host.unlesbar.isEmpty {
                    SettingsRow("Noch keine Plugins") { EmptyView() }
                }
                ForEach(host.plugins) { e in PluginZeile(eintrag: e, host: host) }
                ForEach(host.unlesbar, id: \.ordner) { u in
                    SettingsRow(u.ordner.lastPathComponent, subtitle: "Nicht lesbar: \(u.grund)") {
                        Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([u.ordner]) }.buttonStyle(KlackButtonStyle())
                    }
                }
            }
        }
    }
}

/// Eine Zeile der Liste: Symbol, Name, Kurzbeschreibung, Schalter. Klick oder „Einstellungen“ öffnet das
/// eigene Fenster des Plugins (Richard 07.12.2026: alle Plugins aufgereiht, jedes mit eigenem Einstellungsfenster).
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
                    if eintrag.eingebaut { PluginMarke(text: "Beispiel") }
                }
                if let f = eintrag.fehler {
                    Text(f).font(.system(size: 11)).foregroundStyle(f.hasPrefix("Lädt") ? Color.secondary : .red).lineLimit(2)
                } else {
                    Text(m.beschreibung.isEmpty ? "Version \(m.version)" : m.beschreibung)
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Button {
                PluginFenster.zeige(eintrag.id)
            } label: {
                Image(systemName: "slider.horizontal.3").font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(KlackButtonStyle())
            .help("Einstellungen von \(m.name)")
            KlackSwitch(isOn: an).accessibilityLabel(m.name)
        }
        .padding(.horizontal, SettingsTheme.rowPadding)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(hover ? 0.04 : 0))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { PluginFenster.zeige(eintrag.id) }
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

// MARK: - Eigenes Fenster je Plugin

/// Ein Fenster pro Plugin, im Stil der Einstellungen. Öffnet man es erneut, kommt das vorhandene nach vorn.
@MainActor
enum PluginFenster {
    private static var offen: [String: NSWindow] = [:]
    static let groesse = NSSize(width: 440, height: 520)

    static func zeige(_ id: String) {
        if let w = offen[id] {
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let w = PluginNSWindow(contentRect: NSRect(origin: .zero, size: groesse),
                               styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                               backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.titlebarSeparatorStyle = .none
        w.title = PluginHost.shared.name(id)
        w.toolbar = NSToolbar(identifier: "NischePlugin")
        if #available(macOS 26.0, *) { w.toolbarStyle = .unifiedCompact } else { w.toolbarStyle = .unified }
        w.standardWindowButton(.zoomButton)?.isEnabled = false
        w.isReleasedWhenClosed = false
        w.isOpaque = false
        w.backgroundColor = .clear
        w.appearance = SettingsDarstellung.aussehen
        w.contentView = NSHostingView(rootView: PluginEinstellungen(id: id))
        w.setContentSize(groesse)
        // Leicht versetzt neben dem Einstellungsfenster, damit mehrere Fenster nicht genau übereinander liegen
        if let haupt = NSApp.windows.first(where: { $0 is SettingsNSWindow && $0.isVisible }) {
            let versatz = CGFloat(offen.count) * 24
            w.setFrameTopLeftPoint(NSPoint(x: haupt.frame.maxX + 12 + versatz, y: haupt.frame.maxY - versatz))
        } else {
            w.center()
        }
        offen[id] = w
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
            MainActor.assumeIsolated { _ = offen.removeValue(forKey: id) }
        }
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Plugin entfernt: sein Fenster schließen
    static func schliesse(_ id: String) { offen[id]?.close() }
}

final class PluginNSWindow: NSWindow {
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53, event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty { close() }
        else { super.keyDown(with: event) }
    }
}

/// Inhalt des Plugin-Fensters: Kopf, Ein/Aus und Vorrang, eigene Einstellungen aus dem Manifest, Info, Knöpfe
struct PluginEinstellungen: View {
    let id: String
    @ObservedObject var host = PluginHost.shared

    var body: some View {
        Group {
            if let e = host.plugins.first(where: { $0.id == id }) {
                inhalt(e)
            } else {
                Text("Dieses Plugin ist nicht mehr installiert.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SettingsTheme.contentBackdrop)
        .background(SettingsBackdrop().ignoresSafeArea())
        .ignoresSafeArea()
    }

    private func inhalt(_ e: PluginHost.Eintrag) -> some View {
        let m = e.manifest
        let an = Binding(get: { host.istAn(e) }, set: { host.setze(e, an: $0) })
        let vorrang = Binding(get: { host.vorrang(m.id) },
                              set: { UserDefaults.standard.set($0, forKey: PluginHost.vorrangSchluessel(m.id)); host.objectWillChange.send() })
        return VStack(alignment: .leading, spacing: 0) {
            // Kopf auf Höhe der Ampel, wie die Überschrift der Einstellungen
            HStack(spacing: 12) {
                PluginSymbol(manifest: m, groesse: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.name).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                    Text(["Version \(m.version)", m.autor].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 22)
            .padding(.top, 46)
            .padding(.bottom, 14)

            SettingsPage {
                if !m.beschreibung.isEmpty || e.fehler != nil {
                    VStack(alignment: .leading, spacing: 6) {
                        if !m.beschreibung.isEmpty {
                            Text(m.beschreibung).font(.system(size: 12.5)).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let f = e.fehler {
                            Text(f).font(.system(size: 12)).foregroundStyle(f.hasPrefix("Lädt") ? Color.secondary : .red)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 8)
                }

                SettingsSection("Anzeige") {
                    ToggleRow("Eingeschaltet", isOn: an)
                    ToggleRow("Vor Musik und KI-Status zeigen",
                              info: "Läuft gleichzeitig Musik oder arbeitet eine KI, steht dieses Plugin trotzdem in der Notch.",
                              isOn: vorrang)
                }

                if !m.einstellungen.isEmpty {
                    SettingsSection("Einstellungen",
                                    note: host.istAn(e) ? "Eine Änderung startet das Plugin neu." : "Gilt, sobald das Plugin eingeschaltet ist.") {
                        ForEach(m.einstellungen) { s in PluginEinstellungZeile(eintrag: e, einstellung: s, host: host) }
                    }
                }

                if !m.rechte.isEmpty || !m.tools.isEmpty {
                    SettingsSection("Rechte") {
                        ForEach(m.rechte.sorted(), id: \.self) { r in
                            SettingsRow(PluginRechte.text(r).prefix(1).uppercased() + PluginRechte.text(r).dropFirst()) {
                                Image(systemName: r == "network" ? "network" : r == "run" ? "terminal" : "doc.on.clipboard")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        ForEach(m.tools, id: \.id) { t in
                            SettingsRow(t.name, subtitle: "lädt nach: \(URL(string: t.url)?.host ?? t.url)") { EmptyView() }
                        }
                    }
                }
            } footer: {
                HStack(spacing: 6) {
                    Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([e.ordner]) }
                        .buttonStyle(KlackButtonStyle())
                    Spacer()
                    if !e.eingebaut {
                        Button("Entfernen") {
                            PluginFenster.schliesse(e.id)
                            host.entfernen(e)
                        }
                        .buttonStyle(KlackButtonStyle(destructive: true))
                    }
                }
                .padding(.horizontal, 8)
            }
        }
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
