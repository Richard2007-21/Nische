import AppKit
import SwiftUI

// MARK: - Notch: links Mikrofon, rechts Pegel

struct DiktatCompactView: View {
    @ObservedObject var diktat = Diktat.shared
    @AppStorage(Pref.diktatFarbe) private var farbwahl = "weiss"
    @AppStorage(Pref.kiSprechenStil) private var kiStil = "ki"
    let notch: CGSize
    let wing: CGFloat

    var body: some View {
        let erkennt = diktat.zustand == .erkennt
        let ki = diktat.ziel == .ki
        // Mikrofon und Striche weiß oder in der Akzentfarbe des Systems (Einstellungen → Diktat)
        let farbe = farbwahl == "akzent" ? Color(nsColor: .controlAccentColor) : Color.white
        // „Mit der KI sprechen“ mit bekannter KI: ihr Zeichen links, alles leuchtet in ihrer Farbe (Richard 12.12.2026)
        // „Bunt“ (Einstellungen → KI-Status → Mit der KI sprechen): wie früher Funkeln und bunte Striche
        let anbieter = ki && kiStil != "bunt" ? diktat.kiAnbieter : nil
        let verlauf = anbieter.map(KIFarben.verlauf(fuer:)) ?? KIFarben.verlauf
        let laut = Double(diktat.pegel.suffix(3).max() ?? 0)
        HStack(spacing: 0) {
            Group {
                if let anbieter {
                    AnbieterSymbol(anbieter: anbieter, size: 15)
                        .shadow(color: anbieter.leuchtFarbe.opacity(0.35 + 0.65 * min(1, laut * 1.3)), radius: 3 + 4 * min(1, laut * 1.3))
                } else {
                    // Ohne bekannte KI: Funkeln in den Farben des Leuchtens statt des Mikrofons
                    Image(systemName: ki ? "sparkles" : "mic.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ki ? AnyShapeStyle(LinearGradient(colors: verlauf, startPoint: .topLeading, endPoint: .bottomTrailing))
                                            : AnyShapeStyle(farbe))
                        .shadow(color: ki ? verlauf[1].opacity(0.4 + 0.6 * Double(diktat.pegel.last ?? 0)) : .clear, radius: 4)
                }
            }
            // Blass, bis das Mikrofon wirklich offen ist (und beim Umsetzen)
            .opacity(erkennt ? 0.55 : diktat.bereit ? 1 : 0.35)
            .padding(.leading, 9)
            .frame(width: wing, alignment: .leading)
            .animation(.easeOut(duration: 0.2), value: anbieter)
            Spacer(minLength: 0)
            DiktatStriche(pegel: diktat.pegel, erkennt: erkennt, ki: ki, farbe: farbe, verlauf: verlauf)
                .padding(.trailing, 9.3)
                .frame(width: wing, alignment: .trailing)
        }
        .frame(height: notch.height)
        .animation(.easeOut(duration: 0.15), value: erkennt)
        .animation(.easeOut(duration: 0.18), value: diktat.bereit)
    }
}

/// Farben für „Mit der KI sprechen“: Die Pegel-Striche leuchten darin, nicht der Rand der Notch
/// (Richard 07.12.2026: „dieses Sprechteil soll leuchten“, so unterscheidet es sich vom normalen Diktat).
enum KIFarben {
    static let verlauf: [Color] = [Color(red: 0.35, green: 0.55, blue: 1), Color(red: 0.72, green: 0.42, blue: 1),
                                   Color(red: 1, green: 0.38, blue: 0.62), Color(red: 1, green: 0.62, blue: 0.3),
                                   Color(red: 0.35, green: 0.55, blue: 1)]

    /// Verlauf in der Farbe einer KI: hell, eigene Farbe, etwas dunkler, warm aufgehellt, und wieder hell (läuft im Kreis)
    static func verlauf(fuer a: Anbieter) -> [Color] {
        let c = a.leuchtFarbe
        return [c.mix(with: .white, by: 0.4), c, c.mix(with: .black, by: 0.18), c.mix(with: .white, by: 0.2), c.mix(with: .white, by: 0.4)]
    }
}

extension Anbieter {
    /// Farbe des Leuchtens beim Sprechen: die Erkennungsfarbe, bei Gemini das Blau seines Zeichens
    var leuchtFarbe: Color { farbe }
}

/// Neun Striche: bei der Aufnahme die letzten Lautstärken, beim Umsetzen eine ruhige Welle.
/// Bei „Mit der KI sprechen“ farbig mit wanderndem Verlauf und weichem Schein.
struct DiktatStriche: View {
    @Environment(\.notchActive) private var active
    let pegel: [Float]
    let erkennt: Bool
    var ki = false
    /// Farbe der Striche beim normalen Diktat
    var farbe = Color.white
    /// Farben des Leuchtens bei „Mit der KI sprechen“ (bunt oder in der Farbe der KI)
    var verlauf = KIFarben.verlauf

    /// Lautstärke gerade eben (0…1), für die Stärke des Leuchtens; beim Umsetzen ruhig mittel
    private var laut: Float { erkennt ? 0.45 : min(1, (pegel.suffix(3).max() ?? 0) * 1.3) }

    var body: some View {
        if erkennt {
            Bildtakt(intervall: 1 / 30, pausiert: !active) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate
                striche { i in 3 + 5 * CGFloat((sin(t * 7 - Double(i) * 0.75) + 1) / 2) }
                    .opacity(0.7)
            }
        } else {
            striche { i in 2.5 + 10.5 * CGFloat(pegel.indices.contains(i) ? pegel[i] : 0) }
                .animation(.linear(duration: 0.07), value: pegel)
        }
    }

    @ViewBuilder private func striche(_ hoehe: @escaping (Int) -> CGFloat) -> some View {
        let form = HStack(spacing: 1.3) {
            ForEach(0..<Diktat.striche, id: \.self) { i in
                Capsule().fill(.white).frame(width: 1.67, height: hoehe(i))
            }
        }
        .frame(height: 13)
        if ki {
            form.hidden().overlay {
                Bildtakt(intervall: 1 / 30, pausiert: !active) { ctx in
                    // Zwei Durchgänge des Verlaufs, um einen verschoben: läuft ohne Sprung im Kreis
                    let t = CGFloat(ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.5) / 2.5)
                    let verlauf = LinearGradient(colors: verlauf + verlauf.dropFirst(),
                                                 startPoint: UnitPoint(x: -t, y: 0.5), endPoint: UnitPoint(x: 2 - t, y: 0.5))
                    // Wie das Leuchten von Siri: je lauter, desto heller und weiter der Schein
                    let l = CGFloat(laut)
                    ZStack {
                        verlauf.mask(form).blur(radius: 3 + 5 * l).opacity(0.45 + 0.55 * l).scaleEffect(1 + 0.25 * l)
                        verlauf.mask(form).blur(radius: 1.5)
                        verlauf.mask(form).brightness(0.08 + 0.12 * l)
                    }
                }
            }
        } else {
            // Die Striche sind weiß gezeichnet: Malnehmen mit der Farbe färbt sie ein
            form.colorMultiply(farbe)
        }
    }
}

// MARK: - Einstellungen

struct DiktatPane: View {
    @AppStorage(Pref.diktatAn) var an = true
    @AppStorage(Pref.diktatModus) var modus = "beides"
    @AppStorage(Pref.diktatSprache) var sprache = "auto"
    @AppStorage(Pref.diktatAusgabe) var ausgabe = "einfuegen"
    @AppStorage(Pref.diktatZwischenablage) var zwischenablage = true
    @AppStorage(Pref.diktatStumm) var stumm = true
    @AppStorage(Pref.diktatFarbe) var farbe = "weiss"
    @ObservedObject var modelle = DiktatModelle.shared
    @ObservedObject var verlauf = DiktatVerlauf.shared

    private static let sprachen: [(String, String)] = [
        ("auto", L("Automatisch")), ("de", L("Deutsch")), ("en", L("Englisch")), ("fr", L("Französisch")), ("es", L("Spanisch")),
        ("it", L("Italienisch")), ("nl", L("Niederländisch")), ("pl", L("Polnisch")), ("pt", L("Portugiesisch")), ("tr", L("Türkisch")),
        ("ru", L("Russisch")), ("uk", L("Ukrainisch")),
    ]

    private var modusHinweis: String {
        switch modus {
        case "halten": L("Kürzel gedrückt halten und sprechen. Loslassen setzt den Text um.")
        case "umschalten": L("Kürzel einmal drücken und sprechen. Noch einmal drücken oder Enter setzt den Text um.")
        default: L("Gedrückt halten und loslassen, oder kurz tippen: Dann läuft die Aufnahme, bis du das Kürzel noch einmal drückst oder Enter. Esc verwirft.")
        }
    }

    var body: some View {
        SettingsPage {
            SettingsSection {
                MasterToggle(pane: .dictation, isOn: $an)
                if an {
                    SettingsRow(L("Tastenkürzel")) { DiktatKuerzelFeld() }
                    PickerRow(L("Auslösen"), info: modusHinweis, selection: $modus,
                              options: [("beides", L("Halten oder tippen")), ("halten", L("Gedrückt halten")), ("umschalten", L("Einmal drücken"))], menu: true)
                    ToggleRow(L("Ton beim Aufnehmen stumm"), info: L("Solange das Diktat aufnimmt, ist der Ton des Macs aus. Danach ist er wieder an."), isOn: $stumm)
                    // Mikrofon und Striche in der Notch (Richard 11.12.2026)
                    PickerRow(L("Farbe"), selection: $farbe, options: [("weiss", L("Weiß")), ("akzent", L("Akzentfarbe"))])
                }
            }
            if an {
                SettingsSection(L("Text")) {
                    PickerRow(L("Sprache"), selection: $sprache, options: Self.sprachen, menu: true)
                    PickerRow(L("Ausgabe"), selection: $ausgabe, options: [("einfuegen", L("Am Cursor einfügen")), ("kopieren", L("Nur kopieren")), ("beides", L("Einfügen und kopieren"))], menu: true)
                    if ausgabe == "einfuegen" {
                        ToggleRow(L("Zwischenablage danach zurücklegen"), isOn: $zwischenablage)
                    }
                }

                SettingsSection(L("Sprachmodelle"),
                                info: L("Die Modelle laufen ganz auf diesem Mac. Was schon im Hugging-Face-Zwischenspeicher liegt, benutzt Nische mit.")) {
                    // Nur fünf, ohne „Weitere Modelle“ (Richard 11.12.2026)
                    ForEach(beste) { m in DiktatModellZeile(modell: m, modelle: modelle) }
                    // Wieder da (Richard 14.12.2026): ein Modell, das nicht in der Liste steht
                    DiktatEigenesModellZeile(modelle: modelle)
                }

                SettingsSection(L("Verlauf", schluessel: "Verlauf (Liste)"), trailing: {
                    if !verlauf.eintraege.isEmpty {
                        Button(L("Leeren")) { verlauf.leeren() }.buttonStyle(KlackButtonStyle())
                    }
                }) {
                    SettingsRow(L("Verlauf öffnen"), info: L("Kleines Fenster zum Heraussuchen und Einfügen. ⌫ beim Aufnehmen schaltet es ab.")) {
                        DiktatKuerzelFeld(schluessel: Pref.diktatVerlaufTaste, standard: "k:9:786432", nurMitTaste: true)
                    }
                    if verlauf.eintraege.isEmpty {
                        SettingsRow(L("Noch nichts diktiert")) { EmptyView() }
                    } else {
                        ForEach(verlauf.eintraege) { e in DiktatVerlaufZeile(eintrag: e, verlauf: verlauf) }
                    }
                }
            }
        }
    }

    /// Die besten für Deutsch (Stand 07.12.2026): schnell und genau zuerst. Das erste ist das vorgeschlagene
    /// (Parakeet Ultra, das Richard selbst benutzt, 11.12.2026).
    static let besteIDs = ["parakeet-ultra", "parakeet-tdt-0.6b-v3", "whisper-large-v3-turbo", "canary-1b-v2", "whisper-large-v3",
                           "Voxtral-Mini-4B-Realtime-2602", "cohere-transcribe-03-2026"]

    /// Genau fünf (Richard 11.12.2026): zuerst das gewählte Modell und eines, das gerade lädt, dann die besten für Deutsch.
    private var beste: [DiktatModell] {
        _ = modelle.stand
        return Self.besteListe(modelle)
    }

    static func besteListe(_ modelle: DiktatModelle) -> [DiktatModell] {
        var liste = modelle.alle.filter { modelle.gewaehlt?.id == $0.id }
        liste += modelle.alle.filter { modelle.fortschritt[$0.id] != nil && !liste.contains($0) }
        // Eigene Modelle stehen immer in der Liste
        liste += modelle.alle.filter { $0.eigen && !liste.contains($0) }
        for id in Self.besteIDs where liste.count < 5 {
            if let m = modelle.alle.first(where: { $0.id == id }), !liste.contains(m) { liste.append(m) }
        }
        for m in modelle.alle where liste.count < 5 && m.kannDeutsch && m.empfohlen && !liste.contains(m) { liste.append(m) }
        return liste
    }
}

/// „Eigenes Modell“: Link zu einer GGUF-Datei einfügen und laden. Das Modell steht danach in der Liste.
private struct DiktatEigenesModellZeile: View {
    @ObservedObject var modelle: DiktatModelle
    @State private var link = ""
    @State private var fehler: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(L("Eigenes Modell")).font(.system(size: 13.5))
                InfoButton(L("Lädt ein Sprachmodell, das nicht in der Liste steht. Füge den Link zu einer GGUF-Datei ein, die zur Engine transcribe.cpp passt (zum Beispiel von Hugging Face, Sammlung „handy-computer“). Nach dem Laden prüft Nische, ob sich das Modell öffnen lässt; es steht dann in der Liste."))
            }
            HStack(spacing: 8) {
                TextField("https://huggingface.co/…/modell.gguf", text: $link)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .onSubmit(laden)
                Button(L("Laden", schluessel: "Laden (Modell)"), action: laden)
                    .buttonStyle(KlackButtonStyle())
                    .disabled(link.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let fehler {
                Text(fehler).font(.system(size: 11)).foregroundStyle(.red)
            }
        }
        .padding(.horizontal, SettingsTheme.rowPadding)
        .padding(.vertical, 9)
    }

    private func laden() {
        fehler = modelle.eigenesLaden(link)
        if fehler == nil { link = "" }
    }
}

private struct DiktatModellZeile: View {
    let modell: DiktatModell
    @ObservedObject var modelle: DiktatModelle

    var body: some View {
        let da = modelle.istDa(modell)
        let aktiv = modelle.gewaehlt?.id == modell.id
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(modell.name).font(.system(size: 13.5))
                    if modell.id == DiktatPane.besteIDs.first { marke(L("Vorgeschlagen")) }
                    if modell.live { marke("live") }
                }
                Text(modell.zeile)
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                if let f = modelle.fehler[modell.id] {
                    Text(f).font(.system(size: 11)).foregroundStyle(.red)
                }
            }
            Spacer(minLength: 8)
            if let p = modelle.fortschritt[modell.id] {
                ProgressView(value: p).frame(width: 70)
                Text("\(Int(p * 100)) %").font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary).frame(width: 34, alignment: .trailing)
                Button { modelle.abbrechen(modell) } label: { Image(systemName: "xmark") }.buttonStyle(KlackButtonStyle())
            } else if da {
                if aktiv {
                    Label(L("Aktiv"), systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(nsColor: .controlAccentColor))
                } else {
                    Button(L("Wählen")) { modelle.waehlen(modell) }.buttonStyle(KlackButtonStyle())
                }
                if !modelle.nurImCache(modell) {
                    Button { modelle.loeschen(modell) } label: { Image(systemName: "trash") }
                        .buttonStyle(KlackButtonStyle())
                        .help(L("Modell von diesem Mac löschen"))
                }
            } else {
                Button(L("Laden", schluessel: "Laden (Modell)")) { modelle.laden(modell) }.buttonStyle(KlackButtonStyle())
                // Eigenes Modell, das nicht geladen ist (z. B. nach einem Fehler): wieder aus der Liste nehmen
                if modell.eigen {
                    Button { modelle.loeschen(modell) } label: { Image(systemName: "trash") }
                        .buttonStyle(KlackButtonStyle())
                        .help(L("Aus der Liste entfernen"))
                }
            }
        }
        .padding(.horizontal, SettingsTheme.rowPadding)
        .padding(.vertical, 7)
        .frame(minHeight: SettingsTheme.rowHeight)
    }

    private func marke(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(Capsule().fill(Color.primary.opacity(0.08)))
    }
}

private struct DiktatVerlaufZeile: View {
    let eintrag: DiktatVerlauf.Eintrag
    @ObservedObject var verlauf: DiktatVerlauf
    @State private var kopiert = false

    private static let zeit: DateFormatter = {
        let f = DateFormatter()
        f.locale = Sprache.locale
        f.doesRelativeDateFormatting = true
        f.dateStyle = .short
        f.timeStyle = .short
        return f
    }()

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(eintrag.text)
                    .font(.system(size: 13))
                    .lineLimit(4)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(Self.zeit.string(from: eintrag.zeit)) · \(Int(eintrag.dauer.rounded())) s · \(eintrag.modell)")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(eintrag.text, forType: .string)
                kopiert = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { kopiert = false }
            } label: { Image(systemName: kopiert ? "checkmark" : "doc.on.doc") }
                .buttonStyle(KlackButtonStyle())
                .help(L("Text kopieren"))
            Button { verlauf.loeschen(eintrag) } label: { Image(systemName: "xmark") }
                .buttonStyle(KlackButtonStyle())
                .help(L("Eintrag löschen"))
        }
        .padding(.horizontal, SettingsTheme.rowPadding)
        .padding(.vertical, 8)
    }
}

/// Feld für das Tastenkürzel: anklicken, dann die gewünschte Taste oder Kombination drücken
/// (auch nur Sondertasten wie Fn allein oder ⌃⌥). Esc bricht ab.
struct DiktatKuerzelFeld: View {
    @AppStorage private var text: String
    /// Nur Taste mit Sondertaste (für Kürzel, die das System meldet, z. B. das Verlaufsfenster); ⌫ löscht das Kürzel
    var nurMitTaste = false
    @State private var nimmtAuf = false

    init(schluessel: String = Pref.diktatTaste, standard: String = "fn", nurMitTaste: Bool = false) {
        _text = AppStorage(wrappedValue: standard, schluessel)
        self.nurMitTaste = nurMitTaste
    }
    @State private var monitor: Any?
    @State private var gehalten: CGEventFlags = []

    var body: some View {
        Button(nimmtAuf ? L("Taste drücken …") : text.isEmpty ? L("Aus") : DiktatKuerzel(text: text).anzeige) {
            nimmtAuf ? ende() : start()
        }
        .buttonStyle(KlackButtonStyle(prominent: nimmtAuf))
        .onDisappear { ende() }
    }

    private func start() {
        nimmtAuf = true
        gehalten = []
        DiktatTaste.pausiert = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { e in
            let m = Self.sonder(e.modifierFlags)
            if e.type == .keyDown {
                if e.keyCode == 53, m.isEmpty { ende(); return nil }
                if nurMitTaste {
                    if e.keyCode == 51, m.isEmpty { text = ""; ende(); return nil }
                    guard !m.subtracting(.maskSecondaryFn).isEmpty else { NSSound.beep(); return nil }
                }
                // Pfeil- und F-Tasten melden Fn von selbst mit: nicht ins Kürzel nehmen
                text = DiktatKuerzel(taste: Int(e.keyCode), sonder: m.subtracting(.maskSecondaryFn)).text
                ende()
                return nil
            }
            if nurMitTaste { return e }
            if !m.isEmpty { gehalten.formUnion(m) }
            else if !gehalten.isEmpty {
                // Alle Sondertasten wieder los: Die Kombination allein ist das Kürzel
                text = DiktatKuerzel(taste: nil, sonder: gehalten).text
                ende()
            }
            return e
        }
    }

    private func ende() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        nimmtAuf = false
        DiktatTaste.pausiert = false
    }

    private static func sonder(_ f: NSEvent.ModifierFlags) -> CGEventFlags {
        var m: CGEventFlags = []
        if f.contains(.command) { m.insert(.maskCommand) }
        if f.contains(.option) { m.insert(.maskAlternate) }
        if f.contains(.control) { m.insert(.maskControl) }
        if f.contains(.shift) { m.insert(.maskShift) }
        if f.contains(.function) { m.insert(.maskSecondaryFn) }
        return m
    }
}
