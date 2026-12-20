import AppKit
import SwiftUI
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// Farbe der Ablage (Rahmen beim Darüberziehen, Hinweise, Auswahl): Akzentfarbe des Systems oder Weiß
/// (Einstellungen → Ablage → Darstellung, Richard 13.12.2026). Jede Ansicht, die sie nutzt, liest dafür
/// `@AppStorage(Pref.ablageFarbe)`, damit sie beim Umstellen sofort neu zeichnet.
private var ablageBlau: Color {
    Pref.string(Pref.ablageFarbe) == "weiss" ? .white : Color(nsColor: .controlAccentColor)
}
/// Schrift und Zeichen auf einer Fläche in der Ablage-Farbe (auf Weiß schwarz)
private var aufAblageFarbe: Color { Pref.string(Pref.ablageFarbe) == "weiss" ? .black : .white }

/// Fläche der Objekte in Fensterkoordinaten (SwiftUI, oben links): Wischen zur Seite blättert dort durch die
/// Objekte statt die Seite zu wechseln (NotchController)
enum AblageWisch {
    static var rahmen: CGRect?
    /// Mehr Objekte, als nebeneinander passen
    static var blaetterbar = false
    /// Bildprüfung: ohne Ablegeflächen und ohne Bildlauf (der Renderer zeichnet beides nicht)
    static var render = false
}

extension View {
    /// Ablegefläche (in der Bildprüfung weggelassen)
    @ViewBuilder func ablageZiel(_ ziel: AblageZiel) -> some View {
        if AblageWisch.render { self } else { onDrop(of: Ablage.typen, delegate: ziel) }
    }
}

// MARK: - Seite in der geöffneten Notch

/// Ablage: oben, was abgelegt wurde (Dateien, Links, Texte), unten bis zu fünf Aktionen. Neben der Kamera links
/// „Ablage“ mit der Anzahl, rechts „Leeren“.
struct AblageSeite: View {
    @ObservedObject var ablage = Ablage.shared
    @ObservedObject var plugins = PluginHost.shared
    let notch: CGSize
    /// Nur für die Bildprüfung: feste Aktionen statt der eingestellten
    var aktionenFest: [AblageAktion]?
    @State private var ueberFlaeche = false
    @AppStorage(Pref.ablageFarbe) private var farbe = "akzent"
    @AppStorage(Pref.ablageKnoepfe) private var knoepfe = false

    var body: some View {
        let aktionen = aktionenFest ?? ablage.sichtbareAktionen
        // Ein Ordner oder eine App wird gezogen und es ist noch Platz: Feld „Anheften“ am Ende
        let neu = ablage.ziehAnheften.flatMap { a in
            !ablage.istAngeheftet(a) && ablage.aktionen.count < AblageAktion.hoechstens ? a : nil
        }
        let anzahl = aktionen.count + (neu == nil ? 0 : 1)
        VStack(spacing: 8) {
            Color.clear.frame(height: notch.height - 2)
            flaeche
                .frame(height: anzahl == 0 ? 120 : 66)
            if anzahl > 0 {
                HStack(spacing: 0) {
                    ForEach(aktionen) { a in
                        AktionKachel(aktion: a)
                            .frame(maxWidth: .infinity)
                    }
                    if let neu {
                        AnheftenKachel(aktion: neu)
                            .frame(maxWidth: .infinity)
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                    }
                }
                .frame(height: 54)
                .padding(.horizontal, anzahl < 4 ? 30 : 0)
                .animation(.spring(duration: 0.3, bounce: 0.2), value: neu?.pfad)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        // Neben der Kamera wie auf der KI-Seite runde Knöpfe (Richard 12.12.2026): links die Ablage mit der Anzahl,
        // rechts Leeren (nur, wenn etwas drin liegt)
        .overlay(alignment: .topLeading) {
            let ohr = max(0, (345 - notch.width) / 2)
            Group {
                if ablage.offenerStapel != nil {
                    // Im geöffneten Stapel: zurück zur ganzen Ablage (wie ⌘↑ oder esc)
                    Button { ablage.stapelVerlassen() } label: {
                        ZStack {
                            Circle().fill(Color(white: 0.17))
                            Image(systemName: "chevron.left")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(Color(white: 0.75))
                        }
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(L("Stapel verlassen"))
                    .transition(.scale.combined(with: .opacity))
                } else if knoepfe {
                    AblageZaehler(anzahl: ablage.anzahl)
                }
            }
            .frame(width: ohr, height: notch.height)
            .offset(x: -4)
            .animation(.spring(duration: 0.3, bounce: 0.2), value: ablage.offenerStapel)
        }
        .overlay(alignment: .topTrailing) {
            let ohr = max(0, (345 - notch.width) / 2)
            LeerenKnopf(sichtbar: knoepfe && ablage.anzahl > 0) { ablage.leeren() }
                .frame(width: ohr, height: notch.height)
                .offset(x: 4)
        }
        .animation(.spring(duration: 0.3, bounce: 0.1), value: aktionen.map(\.id))
    }

    /// Fläche für die Objekte: leer ein gestrichelter Rahmen mit Hinweis, sonst die Objekte nebeneinander
    private var flaeche: some View {
        let form = RoundedRectangle(cornerRadius: 15, style: .continuous)
        let leer = ablage.objekte.isEmpty && ablage.platzhalter.isEmpty
        return ZStack {
            // Beim Ziehen ist die Fläche immer blau umrandet, damit klar ist, wo es hineingeht; darüber kräftiger
            let zieht = ablage.ziehen || ueberFlaeche
            // Zieht man etwas hinein, nur das Feld mit dem Hinweis, ohne die Objekte, die schon drin liegen
            // (Richard 17.12.2026); die eigene herausgezogene Datei bleibt dagegen in ihrer Reihe sichtbar
            let nurFeld = leer || (zieht && ablage.rausGezogen == nil)
            form.fill(ueberFlaeche ? ablageBlau.opacity(0.2) : zieht ? ablageBlau.opacity(0.07)
                      : Color(white: leer ? 0.035 : 0.06))
            if leer, ablage.ablegenLaeuft {
                // Eben abgelegt, wird noch gelesen: ruhig leer, gleich erscheint das Objekt
                Color.clear
            } else if nurFeld {
                form.strokeBorder(zieht ? ablageBlau.opacity(ueberFlaeche ? 1 : 0.7) : Color(white: 0.24),
                                  style: StrokeStyle(lineWidth: ueberFlaeche ? 2 : 1.4, dash: ueberFlaeche ? [] : [5, 4]))
                HStack(spacing: 8) {
                    // Ruhig, ohne Hüpfen (Richard 13.12.2026: „dieses Blinken ist unnötig“)
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 17, weight: .semibold))
                    Text(ablage.ziehen ? L("Hier loslassen") : L("Dateien hierher ziehen"))
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .foregroundStyle(zieht ? ablageBlau : Palette.secondary)
            } else {
                ObjektReihe(objekte: ablage.objekte, platzhalter: ablage.platzhalter, auswahl: ablage.auswahl)
                    .opacity(zieht ? 0.45 : 1)
                if zieht {
                    form.strokeBorder(ablageBlau.opacity(ueberFlaeche ? 1 : 0.7),
                                      style: StrokeStyle(lineWidth: ueberFlaeche ? 2 : 1.4, dash: ueberFlaeche ? [] : [5, 4]))
                    Label(L("Hier loslassen"), systemImage: "plus.circle.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(ablageBlau)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(Color.black.opacity(0.75)))
                        .allowsHitTesting(false)
                }
            }
        }
        .background(GeometryReader { g in
            Color.clear
                .onAppear { AblageWisch.rahmen = g.frame(in: .global) }
                .onChange(of: g.frame(in: .global)) { _, r in AblageWisch.rahmen = r }
        })
        .onDisappear { AblageWisch.rahmen = nil }
        .ablageZiel(AblageZiel(ueber: $ueberFlaeche, fertig: true, annehmen: { _ in
            // Die eigene Datei zurück auf die Ablage: kein „Hier loslassen“, sie gleitet einfach an ihren Platz zurück
            guard Ablage.shared.rausGezogen == nil else { return false }
            Ablage.shared.ziehPruefen(); return true
        }) { inhalt in
            // Links für den Downloader lädt er gleich (wie beim Vorbild), der Rest kommt wie immer in die Ablage
            Ablage.shared.hinzufuegen(PluginHost.shared.automatisch(inhalt), ausFinder: true)
        })
        .scaleEffect(ueberFlaeche ? 1.02 : 1)
        .animation(.easeOut(duration: 0.15), value: ueberFlaeche)
        .animation(.easeOut(duration: 0.2), value: ablage.ziehen)
    }
}

/// Linkes Ohr: Ablage-Symbol im runden Knopf, daran die Anzahl als kleines Abzeichen
private struct AblageZaehler: View {
    let anzahl: Int
    @AppStorage(Pref.ablageFarbe) private var farbe = "akzent"

    var body: some View {
        ZStack {
            Circle().fill(Color(white: 0.17))
            Image(systemName: anzahl > 0 ? "tray.full.fill" : "tray.fill")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Color(white: 0.55))
        }
        .frame(width: 24, height: 24)
        .overlay(alignment: .topTrailing) {
            if anzahl > 0 {
                Text("\(anzahl)")
                    .font(.system(size: 9, weight: .bold).monospacedDigit())
                    .foregroundStyle(aufAblageFarbe)
                    .padding(.horizontal, 3.5)
                    .frame(minWidth: 14, minHeight: 14)
                    .background(Capsule().fill(ablageBlau))
                    .offset(x: 6, y: -3)
                    .contentTransition(.numericText())
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.3, bounce: 0.3), value: anzahl)
        .help(L("Ablage"))
    }
}

/// Rechtes Ohr: X im runden Knopf leert die Ablage (die Dateien selbst bleiben, wo sie sind)
private struct LeerenKnopf: View {
    let sichtbar: Bool
    let leeren: () -> Void
    @State private var ueber = false

    var body: some View {
        Button(action: leeren) {
            ZStack {
                Circle().fill(Color(white: ueber ? 0.25 : 0.17))
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(ueber ? Color.white : Color(white: 0.55))
            }
            .frame(width: 24, height: 24)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { ueber = $0 }
        .help(L("Ablage leeren"))
        .opacity(sichtbar ? 1 : 0)
        .scaleEffect(sichtbar ? 1 : 0.6)
        .allowsHitTesting(sichtbar)
        .animation(.spring(duration: 0.3, bounce: 0.2), value: sichtbar)
        .animation(.easeOut(duration: 0.12), value: ueber)
    }
}

/// Eine Kachel in der Reihe: ein Objekt oder ein Stapel gemeinsam abgelegter Objekte
private enum ReihenEintrag: Identifiable {
    case einzeln(AblageObjekt)
    case stapel(UUID, [AblageObjekt])
    var id: UUID {
        switch self {
        case .einzeln(let o): o.id
        case .stapel(let id, _): id
        }
    }

    /// Einheiten wie im Modell (Ablage.einheiten): Stapel ab zwei Objekten, im geöffneten Stapel alles einzeln
    @MainActor static func bilden(_ objekte: [AblageObjekt]) -> [ReihenEintrag] {
        Ablage.shared.einheiten().map { $0.objekte.count > 1 ? .stapel($0.id, $0.objekte) : .einzeln($0.objekte[0]) }
    }
}

/// Objekte nebeneinander; passen nicht alle, lässt sich mit zwei Fingern zur Seite blättern
private struct ObjektReihe: View {
    let objekte: [AblageObjekt]
    var platzhalter: [Ablage.Platzhalter] = []
    let auswahl: Set<UUID>
    @AppStorage(Pref.ablageStapel) private var stapelAb = 2.0
    @ObservedObject private var ablage = Ablage.shared

    @ViewBuilder private func kachel(_ e: ReihenEintrag) -> some View {
        switch e {
        case .einzeln(let o): ObjektKachel(objekt: o, gewaehlt: auswahl.contains(o.id))
        case .stapel(let id, let l): StapelKachel(stapel: id, objekte: l, gewaehlt: l.allSatisfy { auswahl.contains($0.id) })
        }
    }

    var body: some View {
        GeometryReader { g in
            let breite: CGFloat = 56, abstand: CGFloat = 4
            let passen = Int((g.size.width - 12 + abstand) / (breite + abstand))
            let eintraege = ReihenEintrag.bilden(objekte)
            let anzahl = eintraege.count + platzhalter.count
            if AblageWisch.render {
                HStack(spacing: abstand) {
                    ForEach(eintraege.prefix(passen)) { e in kachel(e).frame(width: breite) }
                }
                .padding(.horizontal, 6)
                .frame(width: g.size.width, height: g.size.height, alignment: eintraege.count <= passen ? .center : .leading)
            } else {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: abstand) {
                        ForEach(eintraege) { e in
                            kachel(e)
                                .frame(width: breite)
                                .id(e.id)
                                .transition(.scale(scale: 0.6).combined(with: .opacity))
                        }
                        ForEach(platzhalter) { p in
                            PlatzhalterKachel(platz: p)
                                .frame(width: breite)
                                .id(p.id)
                                .transition(.opacity)
                        }
                    }
                    .padding(.horizontal, 6)
                    .frame(minWidth: g.size.width, alignment: anzahl <= passen ? .center : .leading)
                    .frame(height: g.size.height)
                    // Klick ins Leere hebt die Auswahl auf (wie im Finder)
                    .background(Color.white.opacity(0.001).onTapGesture {
                        Ablage.shared.auswahl = []
                        Ablage.shared.auswahlAnker = nil; Ablage.shared.auswahlFokus = nil
                    })
                }
                .scrollDisabled(anzahl <= passen)
                .onChange(of: Ablage.shared.auswahlFokus) { _, f in
                    if let f { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(f) } }
                }
                .onAppear { AblageWisch.blaetterbar = anzahl > passen }
                .onChange(of: anzahl) { _, n in
                    AblageWisch.blaetterbar = n > passen
                    // Neu Abgelegtes ist zu sehen
                    let letztes = platzhalter.last?.id ?? eintraege.last?.id
                    if let letztes { withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(letztes, anchor: .trailing) } }
                }
            }
            }
        }
    }
}

/// Ein Objekt: Vorschau und Name. Klick wählt aus (für die Aktionen), Doppelklick öffnet, Herausziehen legt es
/// woanders ab. Unter dem Zeiger erscheint oben rechts ein X zum Entfernen.
/// Ein Link, den der Downloader gerade lädt: Ring mit dem Fortschritt, darunter der Stand („42 %“) oder die Seite.
/// Ist die Datei da, nimmt sie diesen Platz ein.
private struct PlatzhalterKachel: View {
    let platz: Ablage.Platzhalter
    @ObservedObject private var ablage = Ablage.shared

    var body: some View {
        let lauf = ablage.fortschritt[platz.plugin]
        let host = (platz.url.host(percentEncoded: false) ?? platz.url.absoluteString).replacingOccurrences(of: "www.", with: "")
        VStack(spacing: 4) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.07))
                DownloadRing(anteil: lauf?.anteil ?? 0, fertig: lauf?.fertig == true, unbestimmt: lauf?.anteil == nil, strich: 2.2,
                             stopp: true,
                             quelle: DownloadQuelle.erkennen(platz.url.absoluteString) ?? lauf?.quelle)
                    .frame(width: 22, height: 22)
            }
            .frame(width: 36, height: 36)
            Text(lauf.map { $0.fertig ? L("Fertig") : $0.text.isEmpty ? host : $0.text } ?? host)
                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                .foregroundStyle(Color(white: 0.6))
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 3)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        // Klick bricht den Download ab (Richard 17.12.2026)
        .onTapGesture { if lauf?.fertig != true { PluginHost.shared.abbrechen(platz.plugin) } }
        .help(L("Klicken bricht den Download ab"))
    }
}

/// Grauer Kasten hinter dem Symbol eines ausgewählten Objekts, wie im Finder
private struct AuswahlKasten: View {
    let an: Bool
    var body: some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(Color.white.opacity(an ? 0.17 : 0))
            .padding(-4)
    }
}

private struct ObjektKachel: View {
    let objekt: AblageObjekt
    let gewaehlt: Bool
    @State private var ueber = false
    @AppStorage(Pref.ablageFarbe) private var farbe = "akzent"
    @ObservedObject private var ablage = Ablage.shared

    var body: some View {
        let lauf = ablage.lauf(fuer: objekt.url)
        VStack(spacing: 4) {
            Group {
                if let lauf {
                    // Die Erweiterung (Downloader) bearbeitet dieses Objekt: Ladering an seinem Platz
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.07))
                        DownloadRing(anteil: lauf.anteil ?? 0, fertig: lauf.fertig, unbestimmt: lauf.anteil == nil, strich: 2.2,
                                     stopp: true,
                                     quelle: lauf.quelle ?? DownloadQuelle.erkennen(objekt.url.absoluteString))
                            .frame(width: 22, height: 22)
                    }
                    .frame(width: 36, height: 36)
                    .transition(.opacity)
                } else {
                    ObjektBild(objekt: objekt, groesse: 36)
                }
            }
                // Ausgewählt wie im Finder (Richard 17.12.2026): grauer Kasten hinter dem Symbol, der Name blau
                .background { AuswahlKasten(an: gewaehlt) }
            Text(lauf.flatMap { $0.fertig ? L("Fertig") : $0.text.isEmpty ? nil : $0.text } ?? objekt.name)
                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                .foregroundStyle(gewaehlt ? aufAblageFarbe : Color(white: 0.78))
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 4).padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(gewaehlt ? ablageBlau : .clear))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(ueber && !gewaehlt ? 0.07 : 0)))
        .overlay { if !AblageWisch.render { ziehFlaeche } }
        .overlay(alignment: .topTrailing) {
            if ueber {
                Button { Ablage.shared.entfernen(objekt.id) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Color.black, Color(white: 0.75))
                }
                .buttonStyle(.plain)
                .offset(x: 2, y: 2)
                .transition(.opacity)
            }
        }
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { ueber = h } }
        // Wird es gerade herausgezogen, steht es blass da
        .opacity(ablage.rausGezogen == objekt.id || ablage.rausMit.contains(objekt.id) ? 0.35 : 1)
        .help(objekt.istLink ? objekt.url.absoluteString : objekt.url.path)
    }

    private func oeffnen() { NSWorkspace.shared.open(objekt.url) }

    private var ziehFlaeche: ZiehFlaeche {
        let o = objekt
        var menue: [(String, () -> Void)] = [(L("Öffnen"), { NSWorkspace.shared.open(o.url) })]
        if o.url.isFileURL {
            menue.append((L("Vorschau"), {
                Ablage.shared.auswahl = [o.id]
                AblageVorschau.shared.umschalten()
            }))
            menue.append((L("Im Finder zeigen"), { NSWorkspace.shared.activateFileViewerSelecting([o.url]) }))
            menue.append((L("Umbenennen"), {
                Ablage.shared.auswahl = [o.id]
                Ablage.shared.umbenennen()
            }))
        }
        menue.append((L("Kopieren"), {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([o.url as NSURL])
        }))
        menue.append((L("Aus der Ablage entfernen"), { Ablage.shared.entfernen(o.id) }))
        return ZiehFlaeche(einheit: o.id, doppelklick: { NSWorkspace.shared.open(o.url) },
                           beimStart: { ueber = false }, menue: menue)
    }
}

/// Stapel (Vorbild: BarDrop „Stapel bilden“): gemeinsam abgelegte Objekte liegen übereinander, daneben ihre Anzahl.
/// Klick wählt alle aus, Doppelklick öffnet den Stapel, Herausziehen nimmt alle Dateien mit.
private struct StapelKachel: View {
    let stapel: UUID
    let objekte: [AblageObjekt]
    let gewaehlt: Bool
    @State private var ueber = false
    @AppStorage(Pref.ablageFarbe) private var farbe = "akzent"
    @ObservedObject private var ablage = Ablage.shared

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                // Bis zu drei Vorschauen, die hinteren leicht gedreht und versetzt
                ForEach(Array(objekte.prefix(3).enumerated().reversed()), id: \.element.id) { i, o in
                    ObjektBild(objekt: o, groesse: 32)
                        .shadow(color: .black.opacity(0.45), radius: 1.5, y: 0.5)
                        .rotationEffect(.degrees(Double(i) * 7))
                        .offset(x: CGFloat(i) * 2.5, y: CGFloat(-i) * 1.5)
                }
            }
            .frame(width: 36, height: 36)
            .overlay(alignment: .topTrailing) {
                Text("\(objekte.count)")
                    .font(.system(size: 9, weight: .bold).monospacedDigit())
                    .foregroundStyle(aufAblageFarbe)
                    .padding(.horizontal, 3.5)
                    .frame(minWidth: 14, minHeight: 14)
                    .background(Capsule().fill(ablageBlau))
                    .offset(x: 6, y: -4)
            }
            .background { AuswahlKasten(an: gewaehlt) }
            Text(L("%@ Objekte", objekte.count))
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(gewaehlt ? aufAblageFarbe : Color(white: 0.78))
                .lineLimit(1)
                .padding(.horizontal, 4).padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(gewaehlt ? ablageBlau : .clear))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(ueber && !gewaehlt ? 0.07 : 0)))
        .opacity(ablage.rausGezogen == stapel || objekte.contains { ablage.rausMit.contains($0.id) } ? 0.35 : 1)
        // Mehrere Dateien auf einmal ziehen geht nur über AppKit: Die Fläche darüber nimmt Klick, Doppelklick,
        // Rechtsklick und Ziehen an
        .overlay {
            if !AblageWisch.render {
                ziehFlaeche
            }
        }
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { ueber = h } }
        .help(objekte.map(\.name).joined(separator: "\n"))
    }

    private var ziehFlaeche: ZiehFlaeche {
        let st = stapel
        let urls: [URL] = objekte.map(\.url)
        let menue: [(String, () -> Void)] = [
            (L("Alle öffnen"), { for u in urls { NSWorkspace.shared.open(u) } }),
            (L("Im Finder zeigen"), { NSWorkspace.shared.activateFileViewerSelecting(urls.filter(\.isFileURL)) }),
            (L("Stapel öffnen"), { Ablage.shared.stapelOeffnen(st) }),
            (L("Stapel auflösen"), { Ablage.shared.aufloesen(st) }),
            (L("Aus der Ablage entfernen"), { Ablage.shared.entfernen(st) }),
        ]
        return ZiehFlaeche(einheit: st, doppelklick: { Ablage.shared.stapelOeffnen(st) },
                           beimStart: { ueber = false }, menue: menue)
    }
}

/// AppKit-Fläche über einer Kachel (Objekt oder Stapel): zieht die Dateien (NSDraggingSession, der Finder verschiebt
/// sie wie aus einem Finder-Fenster) und meldet, ob das Ablegen geklappt hat. Nimmt auch Klick, Doppelklick und
/// Rechtsklick an.
private struct ZiehFlaeche: NSViewRepresentable {
    /// Objekt oder Stapel unter der Fläche
    let einheit: UUID
    let doppelklick: () -> Void
    let beimStart: () -> Void
    let menue: [(String, () -> Void)]

    func makeNSView(context: Context) -> Flaeche { Flaeche() }
    func updateNSView(_ v: Flaeche, context: Context) { v.teile = self }

    final class Flaeche: NSView, NSDraggingSource {
        var teile: ZiehFlaeche?
        private var unten: NSEvent?
        private var gezogen = false
        /// Die gezogenen Objekte (beim Start festgehalten: ein neues Ziehen ändert sie nicht)
        private var gezogeneIds = Set<UUID>()
        private var menueZiele: [MenueZiel] = []

        override func mouseDown(with e: NSEvent) { unten = e; gezogen = false }

        override func mouseDragged(with e: NSEvent) {
            guard let teile, let unten, !gezogen else { return }
            let a = unten.locationInWindow, b = e.locationInWindow
            guard hypot(b.x - a.x, b.y - a.y) > 3 else { return }
            gezogen = true
            let ort = convert(a, from: nil)
            // Ist die Kachel ausgewählt, kommt die ganze Auswahl mit (wie im Finder), sonst nur sie
            let objekte = MainActor.assumeIsolated { Ablage.shared.ziehBeginn(teile.einheit) }
            guard !objekte.isEmpty else { return }
            gezogeneIds = Set(objekte.map(\.id))
            let items = objekte.enumerated().map { i, o -> NSDraggingItem in
                let item = NSDraggingItem(pasteboardWriter: o.url as NSURL)
                let groesse: CGFloat = 44
                let r = NSRect(x: ort.x - groesse / 2 + CGFloat(i) * 3, y: ort.y - groesse / 2 - CGFloat(i) * 3, width: groesse, height: groesse)
                item.setDraggingFrame(r, contents: MainActor.assumeIsolated { ObjektBild.ziehBild(o) })
                return item
            }
            teile.beimStart()
            MainActor.assumeIsolated { Ablage.shared.beiRausziehen() }
            let s = beginDraggingSession(with: Array(items), event: unten, source: self)
            s.draggingFormation = .stack
            s.animatesToStartingPositionsOnCancelOrFail = true
        }

        override func mouseUp(with e: NSEvent) {
            defer { unten = nil }
            guard !gezogen else { return }
            guard let teile else { return }
            if e.clickCount >= 2 { teile.doppelklick() }
            else { MainActor.assumeIsolated { Ablage.shared.klickAuf(teile.einheit, e.modifierFlags) } }
        }

        func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor c: NSDraggingContext) -> NSDragOperation {
            c == .outsideApplication ? [.copy, .move, .generic] : [.copy, .generic]
        }

        func draggingSession(_ s: NSDraggingSession, endedAt p: NSPoint, operation: NSDragOperation) {
            let ids = gezogeneIds
            MainActor.assumeIsolated { Ablage.shared.rausEnde(ids, punkt: p, ergebnis: operation) }
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            guard let teile else { return nil }
            let m = NSMenu()
            menueZiele = teile.menue.map { MenueZiel(tun: $0.1) }
            for (i, eintrag) in teile.menue.enumerated() {
                if i == teile.menue.count - 1 { m.addItem(.separator()) }
                let item = NSMenuItem(title: eintrag.0, action: #selector(MenueZiel.los), keyEquivalent: "")
                item.target = menueZiele[i]
                m.addItem(item)
            }
            return m
        }

        final class MenueZiel: NSObject {
            let tun: () -> Void
            init(tun: @escaping () -> Void) { self.tun = tun }
            @objc func los() { tun() }
        }
    }
}

/// Vorschau einer Datei (Quick Look, sonst das Symbol des Finders) oder Link-Kachel
struct ObjektBild: View {
    let objekt: AblageObjekt
    let groesse: CGFloat
    @State private var vorschau: NSImage?

    var body: some View {
        Group {
            if objekt.istLink {
                RoundedRectangle(cornerRadius: groesse * 0.22, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 0.24), Color(white: 0.15)], startPoint: .top, endPoint: .bottom))
                    .overlay(Image(systemName: "link").font(.system(size: groesse * 0.42, weight: .semibold)).foregroundStyle(Color(white: 0.85)))
                    .frame(width: groesse, height: groesse)
            } else if let v = vorschau ?? Self.zwischenspeicher.object(forKey: schluessel) {
                Image(nsImage: v)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: groesse, height: groesse)
                    .transition(.opacity)
            } else if keineVorschau {
                Image(nsImage: NSWorkspace.shared.icon(forFile: objekt.url.path))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: groesse, height: groesse)
                    .transition(.opacity)
            } else {
                // Solange die Vorschau lädt, nichts (vorher kurz das leere Dokument-Symbol, dann sprang das Bild hinein)
                Color.clear.frame(width: groesse, height: groesse)
            }
        }
        .animation(.easeOut(duration: 0.18), value: vorschau != nil || keineVorschau)
        .task(id: objekt.url) { await laden() }
    }

    @State private var keineVorschau = false
    /// Fertige Vorschauen je Datei und Größe: Kleine Anzeige, Seite und Ziehbild laden sie nicht jedes Mal neu
    @MainActor private static let zwischenspeicher = NSCache<NSString, NSImage>()

    /// Bild am Zeiger beim Herausziehen: die Vorschau der Kachel, sonst das Symbol des Finders
    @MainActor static func ziehBild(_ o: AblageObjekt) -> NSImage {
        if let v = zwischenspeicher.object(forKey: "\(o.url.path)|36.0" as NSString) { return v }
        return NSWorkspace.shared.icon(forFile: o.url.isFileURL ? o.url.path : "/System/Library/CoreServices/Finder.app")
    }
    private var schluessel: NSString { "\(objekt.url.path)|\(groesse)" as NSString }

    private func laden() async {
        if let v = Self.zwischenspeicher.object(forKey: schluessel) { vorschau = v; return }
        guard objekt.url.isFileURL, FileManager.default.fileExists(atPath: objekt.url.path) else { keineVorschau = true; return }
        let skala = NSScreen.main?.backingScaleFactor ?? 2
        let anfrage = QLThumbnailGenerator.Request(fileAt: objekt.url, size: CGSize(width: groesse, height: groesse), scale: skala,
                                                   representationTypes: .thumbnail)
        guard let t = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: anfrage) else { keineVorschau = true; return }
        Self.zwischenspeicher.setObject(t.nsImage, forKey: schluessel)
        vorschau = t.nsImage
    }
}

/// Eine Aktion unten: Symbol und Name. Darauf ziehen führt sie aus (sie wird dabei größer), ein Klick wendet sie
/// auf die ausgewählten Objekte an. Läuft eine Erweiterung, zeigt ein Ring den Fortschritt.
private struct AktionKachel: View {
    let aktion: AblageAktion
    @ObservedObject private var ablage = Ablage.shared
    @AppStorage(Pref.ablageNamen) private var namen = "alle"
    @AppStorage(Pref.ablageFarbe) private var farbe = "akzent"
    @State private var ueber = false
    @State private var zeiger = false
    @State private var gedrueckt = false
    /// Alle fünf Plätze belegt, ein Ordner wird gezogen und kurz über diesem Ordner gehalten: Loslassen ersetzt ihn
    @State private var ersetzen = false
    /// Beim Loslassen stand „Ersetzen“: dieser Ordner oder diese App kommt an den Platz
    @State private var ersetzenMit: AblageAktion?
    /// ⌘ Ziehen (Vorbild: BarDrop): verschiebt die Aktion, nach oben oder unten aus der Reihe entfernt sie
    @State private var verschiebung: CGSize = .zero
    @State private var befehlZiehen = false
    @State private var breite: CGFloat = 60
    /// Mitte des Symbols in der Kachel: Das schwebende Symbol sitzt beim Herausziehen genau dort am Zeiger
    @State private var symbolMitte: CGPoint = .zero
    @Environment(\.colorfulIcons) private var bunt

    /// Dieser Platz darf beim Ziehen eines Ordners ersetzt werden
    private var ersetzbar: Bool {
        guard aktion.art == .ordner || aktion.art == .app, let a = ablage.ziehAnheften else { return false }
        return ablage.aktionen.count >= AblageAktion.hoechstens && !ablage.istAngeheftet(a)
    }

    private var nameSichtbar: Bool {
        switch namen {
        case "keine": return false
        // Wirklich nur Ordner: Apps (z. B. Photoshop) nur als Symbol (Richard 17.12.2026)
        case "ordner": return aktion.art == .ordner
        default: return true
        }
    }

    var body: some View {
        let lauf = aktion.art == .erweiterung ? aktion.pfad.flatMap { ablage.fortschritt[$0] } : nil
        VStack(spacing: 3) {
            // Die Aktion bleibt in ihrer eigenen Farbe, auch beim Laden (Richard 17.12.2026)
            AblageAktionSymbol(aktion: aktion, size: 34)
                .overlay {
                    if ersetzen {
                        ZStack {
                            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(ablageBlau.opacity(0.85))
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(aufAblageFarbe)
                        }
                        .frame(width: 36, height: 36)
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                .scaleEffect(ueber ? 1.2 : gedrueckt ? 0.92 : zeiger ? 1.06 : 1)
                .background(GeometryReader { g in
                    let r = g.frame(in: .named("aktionKachel"))
                    Color.clear
                        .onAppear { symbolMitte = CGPoint(x: r.midX, y: r.midY) }
                        .onChange(of: r) { _, r in symbolMitte = CGPoint(x: r.midX, y: r.midY) }
                })
            // Ohne Namen bleibt die Zeile leer stehen: So stehen alle Symbole auf einer Höhe
            // Stand („42 %“) steht in der Kachel des Links, die Aktion behält ihren Namen
            Text(ersetzen ? L("Ersetzen") : aktion.titel)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(ersetzen ? ablageBlau : ueber ? Color.white : Color(white: 0.7))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 62)
                .opacity(nameSichtbar || lauf != nil || ersetzen ? 1 : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .coordinateSpace(name: "aktionKachel")
        .onHover { zeiger = $0 }
        .background(GeometryReader { g in Color.clear.onAppear { breite = g.size.width }.onChange(of: g.size.width) { _, w in breite = w } })
        .offset(verschiebung)
        // Aus der Reihe gezogen: Hier unsichtbar, das Symbol schwebt über allem am Zeiger (sonst schnitt es der
        // Rand der Notch ab und es verschwand einfach; Richard 17.12.2026)
        // Schon ab ein paar Punkten nach oben oder unten (Rausziehen, nicht Verschieben in der Reihe) schwebt es über
        // der ganzen Notch samt Unschärfe (Richard 17.12.2026)
        .opacity(befehlZiehen && Self.raus(verschiebung) ? 0 : 1)
        .zIndex(befehlZiehen ? 1 : 0)
        .onTapGesture { if !befehlZiehen { Ablage.shared.ausfuehrenAufAuswahl(aktion) } }
        .simultaneousGesture(DragGesture(minimumDistance: 0)
            .onChanged { w in
                if !gedrueckt { gedrueckt = true; befehlZiehen = NSEvent.modifierFlags.contains(.command) }
                guard befehlZiehen else { return }
                verschiebung = w.translation
                if Self.raus(w.translation) {
                    let griff = CGPoint(x: w.startLocation.x - symbolMitte.x, y: w.startLocation.y - symbolMitte.y)
                    SchwebeSymbol.shared.zeigen(aktion, bunt: bunt, griff: griff, entfernt: abs(w.translation.height) > 40)
                } else {
                    SchwebeSymbol.shared.verstecken()
                }
            }
            .onEnded { w in
                gedrueckt = false
                guard befehlZiehen else { return }
                if abs(w.translation.height) > 40 { SchwebeSymbol.shared.verpuffen() } else { SchwebeSymbol.shared.verstecken() }
                aktionAbsetzen(w.translation)
                withAnimation(.spring(duration: 0.3, bounce: 0.2)) { verschiebung = .zero }
                DispatchQueue.main.async { befehlZiehen = false }
            })
        .ablageZiel(AblageZiel(ueber: $ueber, verschieben: (aktion.art == .ordner || aktion.art == .papierkorb) && !ersetzen,
                               // „Ersetzen“ beim Loslassen festhalten: Bis die Dateien gelesen sind, ist es schon
                               // zurückgesetzt, dann würde der Ordner stattdessen in den alten verschoben
                               loslassen: { ersetzenMit = ersetzen ? Ablage.shared.ziehAnheften : nil },
                                                       annehmen: { info in
            let dateien = info.hasItemsConforming(to: [.fileURL])
            let links = !dateien && info.hasItemsConforming(to: [.url])
            let text = !dateien && !links && info.hasItemsConforming(to: [.plainText, .utf8PlainText])
            let bild = !dateien && !links && info.hasItemsConforming(to: [.image])
            Ablage.shared.ziehPruefen()
            return aktion.nimmt(dateien: dateien || bild, links: links, text: text)
        }) { inhalt in
            if let neu = ersetzenMit {
                ersetzenMit = nil
                ersetzen = false
                Ablage.shared.anheften(neu, statt: aktion.id)
            } else {
                Ablage.shared.ausfuehren(aktion, inhalt)
            }
        })
        // Kurz darüber halten (0,8 s), dann ersetzt der gezogene Ordner diesen
        .task(id: ueber && ersetzbar) {
            guard ueber && ersetzbar else { ersetzen = false; return }
            try? await Task.sleep(for: .seconds(0.8))
            if !Task.isCancelled, ueber, ersetzbar { ersetzen = true; Haptics.tap() }
        }
        .animation(.spring(duration: 0.25, bounce: 0.3), value: ersetzen)
        .help(aktion.hilfe)
        .animation(.spring(duration: 0.28, bounce: 0.35), value: ueber)
        .animation(.spring(duration: 0.2, bounce: 0.3), value: zeiger)
        .animation(.spring(duration: 0.15), value: gedrueckt)
        .animation(.easeOut(duration: 0.2), value: lauf != nil)
        // Notch geht mitten im Ziehen zu: kein Symbol hängen lassen
        .onDisappear { if befehlZiehen { SchwebeSymbol.shared.verstecken() } }
    }

    /// Beim ⌘ Ziehen deutlich nach oben oder unten statt zur Seite: Die Aktion wird herausgezogen
    private static func raus(_ w: CGSize) -> Bool { abs(w.height) > 12 && abs(w.height) > abs(w.width) * 0.6 || abs(w.height) > 40 }

    /// ⌘ Ziehen losgelassen: weit nach oben oder unten heißt entfernen, sonst um so viele Plätze verschieben
    private func aktionAbsetzen(_ weg: CGSize) {
        var l = ablage.aktionen
        guard let i = l.firstIndex(where: { $0.id == aktion.id }) else { return }
        if abs(weg.height) > 40 {
            l.remove(at: i)
        } else {
            // Die Reihe zeigt nur sichtbare Aktionen (ohne fehlende Ordner, ausgeschaltete Erweiterungen): dort zählen
            let sicht = ablage.sichtbareAktionen
            guard let si = sicht.firstIndex(where: { $0.id == aktion.id }) else { return }
            let sz = min(sicht.count - 1, max(0, si + Int((weg.width / max(breite, 1)).rounded())))
            guard sz != si else { return }
            let nachbar = sicht[sz].id
            let a = l.remove(at: i)
            guard let ni = l.firstIndex(where: { $0.id == nachbar }) else { return }
            l.insert(a, at: sz > si ? ni + 1 : ni)
        }
        withAnimation(.spring(duration: 0.3, bounce: 0.2)) { ablage.setzeAktionen(l) }
        Haptics.tap()
    }
}

/// Erscheint am Ende der Aktionen, wenn ein Ordner oder eine App gezogen wird und noch Platz ist: dort loslassen
/// heftet sie an. Danach nimmt der Ordner alles auf, was man auf ihn zieht.
private struct AnheftenKachel: View {
    let aktion: AblageAktion
    @State private var ueber = false
    @AppStorage(Pref.ablageFarbe) private var farbe = "akzent"

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(ablageBlau.opacity(ueber ? 0.3 : 0.12))
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(ablageBlau.opacity(ueber ? 1 : 0.7), style: StrokeStyle(lineWidth: 1.4, dash: ueber ? [] : [4, 3]))
                Image(systemName: "pin.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ablageBlau)
            }
            .frame(width: 34, height: 34)
            .scaleEffect(ueber ? 1.2 : 1)
            Text(L("Anheften"))
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(ueber ? Color.white : ablageBlau)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .ablageZiel(AblageZiel(ueber: $ueber, verschieben: false, annehmen: { info in info.hasItemsConforming(to: [.fileURL]) }) { _ in
            Ablage.shared.anheften(aktion)
        })
        .help(L("Ordner unten anheften"))
        .animation(.spring(duration: 0.28, bounce: 0.35), value: ueber)
    }
}

/// Ziel zum Ablegen: meldet, wann etwas darüber gezogen wird (mit einem Tippen), und liest beim Loslassen
/// Dateien, Links und Texte
struct AblageZiel: DropDelegate {
    @Binding var ueber: Bool
    var verschieben = false
    /// Nach dem Ablegen sofort „nicht mehr ziehen“: Sonst sprang der Rahmen für 0,3 s auf gestrichelt zurück und
    /// „Hier loslassen“ lag noch über dem eben Abgelegten (blinkte, Richard 13.12.2026)
    var fertig = false
    /// Sofort beim Loslassen, vor dem Lesen: Was jetzt gilt (z. B. „Ersetzen“), kann bis zum Ablegen schon
    /// zurückgesetzt sein
    var loslassen: (() -> Void)? = nil
    let annehmen: (DropInfo) -> Bool
    let ablegen: ([Abgelegt]) -> Void

    func validateDrop(info: DropInfo) -> Bool { annehmen(info) }

    func dropEntered(info: DropInfo) {
        guard annehmen(info) else { return }
        ueber = true
        Haptics.tap()
    }

    /// Etwas verzögert: Beim Loslassen meldet SwiftUI zuerst das Verlassen und dann das Ablegen. Sofort
    /// zurückgesetzt, war der Rahmen für ein Bild gestrichelt, bevor er ausblendete (Blinken)
    func dropExited(info: DropInfo) {
        let ueber = $ueber
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { ueber.wrappedValue = false }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard annehmen(info) else { return DropProposal(operation: .forbidden) }
        return DropProposal(operation: verschieben && !NSEvent.modifierFlags.contains(.option) ? .move : .copy)
    }

    func performDrop(info: DropInfo) -> Bool {
        loslassen?()
        // Wahltaste (kopieren statt verschieben) so, wie sie beim Loslassen stand, nicht erst nach dem Lesen
        Ablage.shared.wahltasteBeimLoslassen = NSEvent.modifierFlags.contains(.option)
        let ablegen: ([Abgelegt]) -> Void = { inhalt in
            self.ablegen(inhalt)
            Ablage.shared.wahltasteBeimLoslassen = nil
        }
        if fertig {
            Ablage.shared.ablegenLaeuft = true
            withAnimation(.easeOut(duration: 0.2)) { ueber = false; Ablage.shared.ziehen = false }
        } else { ueber = false }
        // Dateien zuerst als Datei: Mit allen Typen auf einmal liefert macOS bei einer Textdatei nur ihren Inhalt
        // Nur Einträge, die wirklich Dateien sind: Bei einem Link liefert macOS hier einen leeren Eintrag, dann
        // landete gar nichts in der Ablage (Fehler bis 13.12.2026)
        let dateien = info.itemProviders(for: [.fileURL]).filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        // Sprachmemos & Co. versprechen die Datei nur: über AppKit abholen, die Datei landet in der Ablage
        let pb = NSPasteboard(name: .drag)
        let ersatz = info.itemProviders(for: Ablage.typen)
        if dateien.isEmpty, Ablage.nurVersprochen(pb), Ablage.versprocheneLaden(pb, fertig: { inhalt in
            // Kam nichts an, wenigstens den Inhalt versuchen, den SwiftUI anbietet
            if !inhalt.isEmpty { ablegen(inhalt); return }
            Task { @MainActor in ablegen(await Ablage.laden(ersatz)) }
        }) {
            return true
        }
        let p = dateien.isEmpty ? info.itemProviders(for: Ablage.typen) : dateien
        guard !p.isEmpty else { Ablage.shared.wahltasteBeimLoslassen = nil; return false }
        Task { @MainActor in
            let inhalt = await Ablage.laden(p)
            ablegen(inhalt)
        }
        return true
    }
}

// MARK: - Klein in der Notch

/// Nach dem Ablegen (und auf Wunsch, solange etwas drin ist): links die Vorschau des zuletzt Abgelegten, rechts
/// die Anzahl. Läuft eine Erweiterung (z. B. ein Download), links ihr Symbol und rechts ein Ring.
struct AblageCompactView: View {
    @ObservedObject var ablage = Ablage.shared
    @ObservedObject var plugins = PluginHost.shared
    let notch: CGSize
    let wing: CGFloat
    @AppStorage(Pref.ablageFarbe) private var farbe = "akzent"
    /// Zuletzt gelaufene Erweiterung: Ist sie fertig, geht die kleine Anzeige mit dem Haken zu. Ohne das sprang sie
    /// beim Zugehen noch auf Vorschau und Anzahl um (Richard 17.12.2026: „die Anzeige, wie viel es ist, muss raus“)
    @State private var nachlauf: (id: String, fortschritt: Ablage.Fortschritt)?

    /// Was gerade läuft, oder kurz nach dem Ende noch der fertige Stand (nicht, wenn man selbst etwas ablegt)
    private var lauf: (id: String, fortschritt: Ablage.Fortschritt)? {
        if let l = ablage.laufend { return l }
        guard !ablage.ziehen, !ablage.hinweis, var n = nachlauf else { return nil }
        n.fortschritt.fertig = true
        return n
    }

    var body: some View {
        HStack(spacing: 0) {
            links
                .padding(.leading, 9)
                .frame(width: wing, alignment: .leading)
            Spacer(minLength: 0)
            rechts
                .padding(.trailing, 9.5)
                .frame(width: wing, alignment: .trailing)
        }
        .frame(height: notch.height)
        .onReceive(ablage.$fortschritt) { _ in
            DispatchQueue.main.async {
                if let l = ablage.laufend {
                    nachlauf = l
                } else if nachlauf != nil {
                    // Nur so lange, bis die Anzeige zu ist; danach wieder normal (Vorschau und Anzahl)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { if ablage.laufend == nil { nachlauf = nil } }
                }
            }
        }
    }

    @ViewBuilder private var links: some View {
        if ablage.ziehen, lauf == nil {
            // Es wird gerade etwas gezogen: Hier hinein
            Image(systemName: "tray.and.arrow.down.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ablageBlau)
        } else if let l = lauf {
            let e = plugins.plugins.first { $0.id == l.id }
            Image(systemName: e?.manifest.symbol ?? "puzzlepiece.extension.fill")
                .font(.system(size: 15, weight: .semibold))
                // Lädt der Downloader von einer bekannten Website: Symbol in deren Farbe wie der Ring
                .foregroundStyle(l.fortschritt.quelle.map { downloadStil("", $0) } ?? AnyShapeStyle(e?.manifest.farbe ?? ablageBlau))
        } else if let o = ablage.objekte.last {
            ObjektBild(objekt: o, groesse: 19)
                .id(o.id)
                .transition(.scale.combined(with: .opacity))
        } else {
            Image(systemName: "tray.full.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ablageBlau)
        }
    }

    @ViewBuilder private var rechts: some View {
        if ablage.ziehen, lauf == nil {
            Image(systemName: "plus.circle.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(aufAblageFarbe, ablageBlau)
        } else if let l = lauf {
            DownloadRing(anteil: l.fortschritt.anteil ?? 0, fertig: l.fortschritt.fertig, unbestimmt: l.fortschritt.anteil == nil, strich: 2.2, quelle: l.fortschritt.quelle)
                .frame(width: 17, height: 17)
        } else {
            Text("\(ablage.anzahl)")
                .font(.system(size: 14, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .contentTransition(.numericText())
                .animation(.spring(duration: 0.3), value: ablage.anzahl)
        }
    }
}

/// ⌘ Ziehen einer Aktion aus der Reihe (Richard 17.12.2026): Ist sie draußen, folgt ihr Symbol dem Zeiger in einem
/// eigenen kleinen Fenster über allem, auch über und neben der Notch. Losgelassen verpufft es dort (größer,
/// unscharf, ausgeblendet), statt einfach zu verschwinden.
@MainActor final class SchwebeSymbol {
    static let shared = SchwebeSymbol()
    private var fenster: NSPanel?
    private var aktionID: UUID?
    private var griff: CGPoint = .zero
    private let modell = Modell()
    private static let seite: CGFloat = 90

    final class Modell: ObservableObject {
        @Published var weg = false
        @Published var da = false
        @Published var entfernt = false
    }

    /// `entfernt`: weit genug draußen, Loslassen entfernt (kurze Vibration beim Erreichen, Symbol etwas größer)
    func zeigen(_ aktion: AblageAktion, bunt: Bool, griff: CGPoint, entfernt: Bool) {
        self.griff = griff
        if entfernt != modell.entfernt {
            if entfernt { Haptics.tap() }
            withAnimation(.spring(duration: 0.22, bounce: 0.35)) { modell.entfernt = entfernt }
        }
        let f = fenster ?? neuesFenster()
        if aktionID != aktion.id || f.contentView == nil {
            aktionID = aktion.id
            f.contentView = NSHostingView(rootView: SchwebeAnsicht(aktion: aktion, modell: modell)
                .environment(\.colorfulIcons, bunt))
        }
        bewegen()
        if !f.isVisible {
            modell.weg = false
            modell.da = false
            f.orderFrontRegardless()
            // In den eigenen Raum der Notch (ganz oben, über allen Schreibtischen); dort eine Ebene über ihr. Im normalen
            // Schreibtisch lag es unter der Notch (Richard 17.12.2026, Video)
            FixedSpace.shared.hold(f)
            withAnimation(.spring(duration: 0.22, bounce: 0.3)) { modell.da = true }
        }
    }

    func verstecken() {
        // Verpufft gerade: zu Ende spielen lassen
        guard !modell.weg else { return }
        fenster?.orderOut(nil)
        modell.da = false
        modell.entfernt = false
    }

    func verpuffen() {
        guard let f = fenster, f.isVisible else { return }
        withAnimation(.easeOut(duration: 0.28)) { modell.weg = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { [weak self] in
            guard let self, self.modell.weg else { return }
            f.orderOut(nil)
            self.modell.weg = false
            self.modell.da = false
            self.modell.entfernt = false
        }
    }

    /// Symbolmitte dort, wo sie relativ zum Zeiger auch in der Kachel saß (Bildschirm: y nach oben)
    private func bewegen() {
        let m = NSEvent.mouseLocation, s = Self.seite
        fenster?.setFrameOrigin(NSPoint(x: m.x - griff.x - s / 2, y: m.y + griff.y - s / 2))
    }

    private func neuesFenster() -> NSPanel {
        let s = Self.seite
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: s, height: s), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.isReleasedWhenClosed = false
        // Über der Notch (ihr Fenster hat Ebene CGShieldingWindowLevel + 1)
        p.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + 2)
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        fenster = p
        return p
    }
}

private struct SchwebeAnsicht: View {
    let aktion: AblageAktion
    @ObservedObject var modell: SchwebeSymbol.Modell

    var body: some View {
        AblageAktionSymbol(aktion: aktion, size: 34)
            .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
            .scaleEffect(modell.weg ? 1.6 : !modell.da ? 0.92 : modell.entfernt ? 1.12 : 1)
            .opacity(modell.entfernt || modell.weg ? 1 : 0.85)
            .blur(radius: modell.weg ? 8 : 0)
            .opacity(modell.weg ? 0 : 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
