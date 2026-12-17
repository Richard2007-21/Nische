import AppKit
import SwiftUI

/// Einstellungen → Ablage: Aktionen unten in der Ablage (bis zu fünf), Anzeige in der Notch, Erweiterungen
struct AblagePane: View {
    @AppStorage(Pref.ablageAn) var an = true
    @AppStorage(Pref.ablageHinweis) var hinweis = true
    @AppStorage(Pref.ablageDauerhaft) var dauerhaft = false
    @AppStorage(Pref.ablageNamen) var namen = "alle"
    @AppStorage(Pref.ablageFarbe) var farbe = "akzent"
    @AppStorage(Pref.ablageZaehler) var zaehler = false
    @AppStorage(Pref.ablageLeerenKnopf) var leerenKnopf = false
    @AppStorage(Pref.ablageStapel) var stapel = 2.0
    @AppStorage(Pref.ablageNachVerwenden) var nachVerwenden = "rausziehen"
    @AppStorage(Pref.ablageAutoEntfernen) var autoEntfernen = 0.0
    @AppStorage(Pref.ablageFinder) var finder = "original"
    @AppStorage(Pref.ablageWebBilder) var webBilder = true
    @AppStorage(Pref.ablageBildschirmfotos) var bildschirmfotos = false
    @ObservedObject var ablage = Ablage.shared
    @ObservedObject var plugins = PluginHost.shared

    /// Installierte Erweiterungen für die Ablage (Plugins mit `actionTitle`)
    private var erweiterungen: [PluginHost.Eintrag] { plugins.plugins.filter { $0.manifest.ablage != nil } }

    var body: some View {
        SettingsPage {
            SettingsSection {
                MasterToggle(pane: .ablage, isOn: $an, info: L("Dateien, Links und Texte in die Notch ziehen: Sie bleiben dort liegen, bis du sie herausziehst oder entfernst. Zieht man etwas an die Notch, geht sie von selbst auf. Liegt etwas in der Ablage, ist sie nur einmal Tab oder einmal Wischen entfernt."))
            }
            if an {
                SettingsSection(L("Aktionen"), info: L("Bis zu fünf Aktionen stehen unten in der Ablage. Etwas darauf ziehen führt sie aus, ein Klick wendet sie auf die ausgewählten Objekte an. Ordner nehmen Dateien auf (mit gedrückter Wahltaste als Kopie), ihr Inhalt wird nicht angezeigt. Einen Ordner oder eine App heftest du auch an, indem du sie auf „Anheften“ in der Ablage ziehst; sind alle fünf Plätze belegt, halte sie kurz über einen angehefteten Ordner, dann ersetzt sie ihn."),
                                note: ablage.aktionen.count >= AblageAktion.hoechstens ? L("Es sind schon fünf Aktionen da. Entferne eine, um eine andere hinzuzufügen.") : nil,
                                trailing: { hinzufuegen }) {
                    if ablage.aktionen.isEmpty {
                        SettingsRow(L("Keine Aktionen")) { EmptyView() }
                    }
                    ForEach(Array(ablage.aktionen.enumerated()), id: \.element.id) { i, a in
                        AktionZeile(aktion: a, erste: i == 0, letzte: i == ablage.aktionen.count - 1)
                    }
                }
                SettingsSection(L("Darstellung")) {
                    PickerRow(L("Namen anzeigen"), info: L("Namen unter den Aktionen unten in der Ablage. „Nur Ordner“ zeigt sie nur bei angehefteten Ordnern, Apps stehen dann ohne Namen da."),
                              selection: $namen, options: [("alle", L("Alle")), ("ordner", L("Nur Ordner")), ("keine", L("Keine"))])
                    PickerRow(L("Farbe"), info: L("Farbe des Rahmens und der Hinweise, wenn du etwas in die Ablage ziehst, und der Auswahl."),
                              selection: $farbe, options: [("akzent", L("Akzentfarbe")), ("weiss", L("Weiß"))])
                    ToggleRow(L("Anzahl oben links"), info: L("In der offenen Ablage links neben der Kamera: Ablage-Symbol mit der Zahl der Objekte darin."), isOn: $zaehler)
                    ToggleRow(L("Leeren oben rechts"), info: L("In der offenen Ablage rechts neben der Kamera: ein X, das die Ablage leert. Die Dateien selbst bleiben, wo sie sind."), isOn: $leerenKnopf)
                }
                SettingsSection(L("Anzeige in der Notch")) {
                    ToggleRow(L("Nach dem Ablegen zeigen"), info: L("Kurz nach dem Ablegen erscheint klein in der Notch links eine Vorschau und rechts, wie viele Objekte in der Ablage liegen."), isOn: $hinweis)
                    ToggleRow(L("Solange etwas drin ist"), info: L("Die kleine Anzeige bleibt stehen, solange etwas in der Ablage liegt und sonst nichts läuft."), isOn: $dauerhaft)
                }
                // Stapel, Entfernen, Dateien und Automatisch hinzufügen (Vorbild: BarDrop, Richard 16.12.2026)
                SettingsSection(L("Stapel")) {
                    PickerRow(L("Stapel bilden"), info: L("Legst du mehrere Objekte auf einmal ab, liegen sie als ein Stapel in der Ablage. Ein Klick wählt alle aus, ein Doppelklick öffnet den Stapel, Herausziehen nimmt alle mit."),
                              selection: $stapel, options: [(0.0, L("Nie")), (2.0, L("Ab 2 Objekten")), (3.0, L("Ab 3 Objekten")), (5.0, L("Ab 5 Objekten"))], menu: true)
                }
                SettingsSection(L("Entfernen")) {
                    // Kurze Werte: sonst bleibt dem Titel zu wenig Platz und er bricht mitten im Wort um („Verwende-n“)
                    PickerRow(L("Nach dem Verwenden"), info: L("Was mit einem Objekt passiert, nachdem du es aus der Ablage gezogen oder eine Aktion darauf angewendet hast. Die Datei selbst bleibt, sie verschwindet nur aus der Ablage."),
                              selection: $nachVerwenden, options: [("behalten", L("Behalten")), ("rausziehen", L("Nach Rausziehen entfernen")),
                                                                   ("aktion", L("Nach Aktion entfernen")), ("beides", L("Nach beidem entfernen"))], menu: true)
                    PickerRow(L("Automatisch entfernen"), info: L("Objekte, die so lange in der Ablage liegen, verschwinden von selbst daraus. Die Dateien selbst bleiben."),
                              selection: $autoEntfernen, options: [(0.0, L("Nie")), (3600.0, L("Nach 1 Stunde")), (86400.0, L("Nach 1 Tag")), (604800.0, L("Nach 1 Woche"))], menu: true)
                }
                SettingsSection(L("Dateien")) {
                    PickerRow(L("Dateien aus dem Finder"), info: L("Original: Die Datei wird in die Ablage verschoben und ist im Finder weg, bis du sie herausziehst. Entfernst du sie aus der Ablage, kommt sie an ihren alten Ort zurück. Kopie: Die Ablage legt eine Kopie an, das Original bleibt im Finder."),
                              selection: $finder, options: [("original", L("Original")), ("kopie", L("Kopie"))])
                    ToggleRow(L("Bilder aus dem Web als PNG/JPEG"), info: L("Bilder aus dem Browser (WebP, AVIF und andere) werden als PNG gesichert, wenn sie durchsichtige Stellen haben, sonst als JPEG. So öffnet sie jede App."), isOn: $webBilder)
                }
                SettingsSection(L("Automatisch hinzufügen")) {
                    ToggleRow(L("Neue Bildschirmfotos"), info: L("Jedes neue Bildschirmfoto landet von selbst in der Ablage."), isOn: $bildschirmfotos)
                }
                SettingsSection(L("Tastenkürzel"), note: L("Die Tasten wirken, solange die Ablage offen ist und der Zeiger über der Notch steht.")) {
                    ForEach(AblageKuerzel.alle) { k in
                        SettingsRow(k.titel) {
                            Text(k.tasten)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 9).padding(.vertical, 3)
                                .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.35)))
                        }
                    }
                }
                SettingsSection(L("Erweiterungen"), note: L("Erweiterungen sind Plugins mit einer Aktion für die Ablage. Man findet und verwaltet sie unter Plugins, eingeschaltet erscheinen sie hier und unten in der Ablage. Wie man eine schreibt, steht in Plugins.md (Abschnitt Ablage)."),
                                trailing: {
                    Button(L("Alle Plugins")) { SettingsNavigation.shared.pane = .plugins }.buttonStyle(KlackButtonStyle())
                }) {
                    if erweiterungen.isEmpty {
                        SettingsRow(L("Keine Erweiterungen installiert")) { EmptyView() }
                    }
                    ForEach(erweiterungen) { e in ErweiterungZeile(eintrag: e, host: plugins) }
                }
                SettingsSection {
                    SettingsRow(L("Ablage leeren"), subtitle: ablage.anzahl == 1 ? L("1 Objekt") : L("%@ Objekte", ablage.anzahl)) {
                        Button(L("Leeren")) { ablage.leeren() }
                            .buttonStyle(KlackButtonStyle())
                            .disabled(ablage.anzahl == 0)
                    }
                }
            }
        }
        .onChange(of: bildschirmfotos) { _, _ in Ablage.shared.bildschirmfotosPruefen() }
        .onChange(of: an) { _, _ in Ablage.shared.bildschirmfotosPruefen() }
    }

    /// Plus oben rechts: eingebaute Aktionen, Ordner oder App anheften, eingeschaltete Erweiterungen
    private var hinzufuegen: some View {
        let voll = ablage.aktionen.count >= AblageAktion.hoechstens
        let da = Set(ablage.aktionen.filter { $0.art != .ordner && $0.art != .app }.map { "\($0.art.rawValue)|\($0.pfad ?? "")" })
        let eingebaut: [AblageAktion.Art] = [.airdrop, .teilen, .mail, .nachrichten, .zwischenablage, .papierkorb]
        return Menu {
            ForEach(eingebaut, id: \.self) { art in
                let a = AblageAktion(art: art)
                Button(a.titel) { dazu(a) }.disabled(da.contains("\(art.rawValue)|"))
            }
            Divider()
            Button(L("Ordner anheften …")) { anheften(ordner: true) }
            Button(L("App anheften …")) { anheften(ordner: false) }
            let an = erweiterungen.filter { plugins.istAn($0) }
            if !an.isEmpty {
                Divider()
                ForEach(an) { e in
                    Button(e.manifest.ablage?.titel ?? e.manifest.name) { dazu(AblageAktion(art: .erweiterung, pfad: e.id)) }
                        .disabled(da.contains("erweiterung|\(e.id)"))
                }
            }
        } label: {
            Label(L("Hinzufügen"), systemImage: "plus")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .disabled(voll)
    }

    private func dazu(_ a: AblageAktion) {
        guard ablage.aktionen.count < AblageAktion.hoechstens else { return }
        ablage.setzeAktionen(ablage.aktionen + [a])
    }

    private func anheften(ordner: Bool) {
        let panel = NSOpenPanel()
        panel.title = ordner ? L("Ordner anheften") : L("App anheften")
        panel.prompt = L("Anheften")
        panel.canChooseDirectories = ordner
        panel.canChooseFiles = !ordner
        panel.allowsMultipleSelection = false
        if !ordner {
            panel.allowedContentTypes = [.application]
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
        }
        panel.begin { antwort in
            guard antwort == .OK, let u = panel.url else { return }
            dazu(AblageAktion(art: ordner ? .ordner : .app, pfad: u.path))
        }
    }
}

/// Eine Aktion in der Liste: Symbol wie in der Notch, Name, was sie tut; verschieben und entfernen
private struct AktionZeile: View {
    let aktion: AblageAktion
    let erste: Bool
    let letzte: Bool
    @ObservedObject private var ablage = Ablage.shared

    var body: some View {
        HStack(spacing: 10) {
            AblageAktionSymbol(aktion: aktion, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(aktion.titel).font(.system(size: 13.5))
                Text(fehlt ?? aktion.hilfe)
                    .font(.system(size: 11))
                    .foregroundStyle(fehlt != nil ? Color.orange : .secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                knopf("chevron.up", L("Nach vorn"), aus: erste) { schieben(-1) }
                knopf("chevron.down", L("Nach hinten"), aus: letzte) { schieben(1) }
                knopf("minus.circle.fill", L("Entfernen"), aus: false) {
                    ablage.setzeAktionen(ablage.aktionen.filter { $0.id != aktion.id })
                }
            }
        }
        .padding(.horizontal, SettingsTheme.rowPadding)
        .padding(.vertical, 7)
    }

    /// Ordner oder App gibt es nicht mehr, Erweiterung ist aus oder entfernt
    private var fehlt: String? {
        switch aktion.art {
        case .ordner, .app:
            return aktion.pfad.map { FileManager.default.fileExists(atPath: $0) } == true ? nil : L("Nicht mehr vorhanden")
        case .erweiterung:
            guard let e = aktion.erweiterung else { return L("Nicht mehr installiert") }
            return PluginHost.shared.istAn(e) ? nil : L("Ausgeschaltet (unter Plugins einschalten)")
        default: return nil
        }
    }

    private func knopf(_ symbol: String, _ hilfe: String, aus: Bool, _ tun: @escaping () -> Void) -> some View {
        Button(action: tun) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(symbol.hasPrefix("minus") ? Color.red.opacity(0.85) : .secondary)
        .disabled(aus)
        .opacity(aus ? 0.3 : 1)
        .help(hilfe)
    }

    private func schieben(_ r: Int) {
        var l = ablage.aktionen
        guard let i = l.firstIndex(of: aktion), l.indices.contains(i + r) else { return }
        l.swapAt(i, i + r)
        ablage.setzeAktionen(l)
    }
}

/// Eine Erweiterung: Symbol, Name, Schalter; Klick öffnet ihre Einstellungen unter Plugins
private struct ErweiterungZeile: View {
    let eintrag: PluginHost.Eintrag
    @ObservedObject var host: PluginHost
    @State private var hover = false

    var body: some View {
        let m = eintrag.manifest
        let an = Binding(get: { host.istAn(eintrag) }, set: { host.setze(eintrag, an: $0) })
        HStack(spacing: 10) {
            AblageAktionSymbol(aktion: AblageAktion(art: .erweiterung, pfad: eintrag.id), size: 30)
                .environment(\.colorfulIcons, true)
            VStack(alignment: .leading, spacing: 1) {
                Text(m.name).font(.system(size: 13.5))
                if let f = eintrag.fehler {
                    Text(f).font(.system(size: 11)).foregroundStyle(f.hasPrefix(L("Lädt")) ? Color.secondary : .red).lineLimit(2)
                } else {
                    Text(m.beschreibung).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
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
    }
}
