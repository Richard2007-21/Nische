import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Kleines Fenster mit dem Diktat-Verlauf, über ein eigenes Tastenkürzel (Richard 07.12.2026). Man sucht sich einen
/// früher gesprochenen Text heraus, Enter oder Klick fügt ihn dort ein, wo man gerade schreibt. Das Fenster nimmt
/// der App vorne den Fokus nicht weg (wie Spotlight), deshalb landet der Text danach in derselben App.
@MainActor
final class DiktatVerlaufFenster {
    static let shared = DiktatVerlaufFenster()
    private var panel: VerlaufPanel?
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    // MARK: Tastenkürzel (Carbon: braucht keine Bedienungshilfen)

    func start() {
        if handler == nil {
            var typ = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                MainActor.assumeIsolated { DiktatVerlaufFenster.shared.umschalten() }
                return noErr
            }, 1, &typ, nil, &handler)
            NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { DiktatVerlaufFenster.shared.kuerzelAnmelden() }
            }
        }
        kuerzelAnmelden()
    }

    private var angemeldet = ""
    func kuerzelAnmelden() {
        let text = Pref.string(Pref.diktatVerlaufTaste)
        guard text != angemeldet else { return }
        angemeldet = text
        if let hotKey { UnregisterEventHotKey(hotKey); self.hotKey = nil }
        let k = DiktatKuerzel(text: text)
        guard !text.isEmpty, let taste = k.taste, !k.sonder.isEmpty else { return }
        var mod: UInt32 = 0
        if k.sonder.contains(.maskCommand) { mod |= UInt32(cmdKey) }
        if k.sonder.contains(.maskAlternate) { mod |= UInt32(optionKey) }
        if k.sonder.contains(.maskControl) { mod |= UInt32(controlKey) }
        if k.sonder.contains(.maskShift) { mod |= UInt32(shiftKey) }
        let id = EventHotKeyID(signature: OSType(0x4E534856), id: 1)   // „NSHV“
        RegisterEventHotKey(UInt32(taste), mod, id, GetApplicationEventTarget(), 0, &hotKey)
    }

    // MARK: Fenster

    func umschalten() {
        if let p = panel, p.isVisible { schliessen(); return }
        zeigen()
    }

    func zeigen() {
        let p = panel ?? VerlaufPanel()
        panel = p
        p.zustand.auswahl = 0
        let ansicht = DiktatVerlaufListe(zustand: p.zustand,
            waehlen: { [weak self] text, nurKopieren in self?.waehlen(text, nurKopieren: nurKopieren) },
            schliessen: { [weak self] in self?.schliessen() })
        p.contentView = NSHostingView(rootView: ansicht)
        // Oben in der Mitte des Bildschirms mit der Maus, etwas unter der Notch
        let maus = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(maus) } ?? NSScreen.main
        if let s = screen?.visibleFrame {
            p.setFrame(NSRect(x: s.midX - VerlaufPanel.groesse.width / 2, y: s.maxY - VerlaufPanel.groesse.height - 70,
                              width: VerlaufPanel.groesse.width, height: VerlaufPanel.groesse.height), display: false)
        }
        p.makeKeyAndOrderFront(nil)
    }

    func schliessen() {
        panel?.orderOut(nil)
        panel?.contentView = nil
    }

    private func waehlen(_ text: String, nurKopieren: Bool) {
        schliessen()
        if nurKopieren {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            Diktat.shared.beiKopiert()
            return
        }
        // Kurz warten, bis die App vorne wieder die Tastatur hat, dann wie beim Diktat einfügen
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { Diktat.shared.ausgeben(text, mitLeerzeichen: false) }
    }
}

/// Fenster ohne Titelleiste, das Tasten bekommt, ohne Nische nach vorne zu holen
final class VerlaufPanel: NSPanel {
    static let groesse = CGSize(width: 520, height: 360)
    let zustand = VerlaufZustand()

    init() {
        super.init(contentRect: NSRect(origin: .zero, size: Self.groesse),
                   styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView], backing: .buffered, defer: false)
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        standardWindowButton(.closeButton)?.isHidden = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
        isMovableByWindowBackground = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        backgroundColor = .clear
        isOpaque = false
        appearance = NSAppearance(named: .darkAqua)
    }

    override var canBecomeKey: Bool { true }

    /// Pfeile und ⌘↩ abfangen, bevor das Suchfeld sie schluckt
    override func sendEvent(_ e: NSEvent) {
        if e.type == .keyDown {
            let befehl = e.modifierFlags.contains(.command)
            switch e.keyCode {
            case 125: MainActor.assumeIsolated { zustand.schritt(1) }; return
            case 126: MainActor.assumeIsolated { zustand.schritt(-1) }; return
            // ↩ fügt ein, ⌘↩ kopiert nur (ein „where“ gälte bei zwei Mustern nur für das letzte)
            case 36, 76: MainActor.assumeIsolated { zustand.nehmen?(befehl) }; return
            case 53: MainActor.assumeIsolated { DiktatVerlaufFenster.shared.schliessen() }; return
            default: break
            }
        }
        super.sendEvent(e)
    }
    // Klick daneben: Fenster zu, wie bei Spotlight
    override func resignKey() {
        super.resignKey()
        MainActor.assumeIsolated { DiktatVerlaufFenster.shared.schliessen() }
    }
}

/// Gewählte Zeile, geteilt zwischen Fenster (Tasten) und Liste
@MainActor
final class VerlaufZustand: ObservableObject {
    @Published var auswahl = 0
    var anzahl = 0
    var nehmen: ((Bool) -> Void)?
    func schritt(_ d: Int) { auswahl = min(max(0, auswahl + d), max(0, anzahl - 1)) }
}

/// Inhalt: Suchfeld und Liste. ↑ ↓ wählen, Enter fügt ein, ⌘Enter kopiert nur, Esc schließt.
struct DiktatVerlaufListe: View {
    @ObservedObject var zustand: VerlaufZustand
    let waehlen: (String, Bool) -> Void
    let schliessen: () -> Void
    @ObservedObject private var verlauf = DiktatVerlauf.shared
    @State private var suche = ""
    @FocusState private var fokus: Bool

    private var treffer: [DiktatVerlauf.Eintrag] {
        let s = suche.trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? verlauf.eintraege : verlauf.eintraege.filter { $0.text.localizedCaseInsensitiveContains(s) }
    }

    var body: some View {
        let liste = treffer
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L("Im Diktat-Verlauf suchen"), text: $suche)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16))
                    .focused($fokus)
            }
            .padding(.horizontal, 14).frame(height: 46)
            Divider().opacity(0.5)
            if liste.isEmpty {
                Text(verlauf.eintraege.isEmpty ? L("Noch nichts diktiert") : L("Nichts gefunden"))
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { leser in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(liste.enumerated()), id: \.element.id) { i, e in
                                zeile(e, gewaehlt: i == zustand.auswahl)
                                    .onTapGesture { waehlen(e.text, false) }
                            }
                        }
                        .padding(6)
                    }
                    .onChange(of: zustand.auswahl) { _, a in
                        guard liste.indices.contains(a) else { return }
                        withAnimation(.easeOut(duration: 0.1)) { leser.scrollTo(liste[a].id) }
                    }
                }
            }
            Divider().opacity(0.5)
            Text(L("↩ einfügen   ⌘↩ nur kopieren   esc schließen"))
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity).frame(height: 26)
        }
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onAppear { fokus = true; aktualisieren(liste) }
        .onChange(of: suche) { _, _ in zustand.auswahl = 0; aktualisieren(treffer) }
        .onChange(of: verlauf.eintraege) { _, _ in aktualisieren(treffer) }
    }

    /// Das Fenster muss wissen, wie viele Zeilen es gibt und was Enter nimmt
    private func aktualisieren(_ liste: [DiktatVerlauf.Eintrag]) {
        zustand.anzahl = liste.count
        zustand.nehmen = { nurKopieren in
            let l = treffer
            guard l.indices.contains(zustand.auswahl) else { return }
            waehlen(l[zustand.auswahl].text, nurKopieren)
        }
    }

    private func zeile(_ e: DiktatVerlauf.Eintrag, gewaehlt: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(e.text)
                .font(.system(size: 13.5))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(Self.wann(e.zeit))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(gewaehlt ? Color.white.opacity(0.8) : .secondary)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(gewaehlt ? Color(nsColor: .controlAccentColor).opacity(0.85) : .clear))
        .contentShape(Rectangle())
    }

    static func wann(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Sprache.locale
        f.dateFormat = Calendar.current.isDateInToday(d) ? "HH:mm" : Calendar.current.isDateInYesterday(d) ? L("'gestern' HH:mm") : "dd.MM. HH:mm"
        return f.string(from: d)
    }
}
