import AppKit
import SwiftUI

/// Funktionen der geöffneten Notch (Richard 09.12.2026): je Funktion „Immer“ (Seite ist immer da),
/// „Wenn aktiv“ (nur, wenn gerade etwas läuft) oder „Aus“, eigene Reihenfolge und eine Taste,
/// die (Zeiger über der Notch) genau diese Funktion öffnet, z. B. T für den Timer.
struct FunktionEintrag: Codable, Equatable, Identifiable {
    enum Modus: String, Codable, CaseIterable { case immer, aktiv, aus }
    /// „media“, „ai“, „kalender“, „timer“ oder „plugin:<id>“
    var id: String
    var modus: Modus
    var taste: String?
}

@MainActor
enum Funktionen {
    static let schluessel = "funktionen"

    /// Gespeicherte Liste, ergänzt um neue Funktionen (z. B. frisch installierte Plugins), ohne entfernte Plugins
    /// Zwischenspeicher: `seiten` fragt die Liste bei jedem Zeichnen ab
    private static var cache: (roh: String?, ids: [String], liste: [FunktionEintrag])?

    static func liste() -> [FunktionEintrag] {
        let roh = UserDefaults.standard.string(forKey: schluessel)
        let ids = verfuegbareIDs()
        if let c = cache, c.roh == roh, c.ids == ids { return c.liste }
        let l = neuLaden(roh)
        cache = (roh, ids, l)
        return l
    }

    private static func neuLaden(_ roh: String?) -> [FunktionEintrag] {
        var l: [FunktionEintrag] = []
        if let s = roh, let d = s.data(using: .utf8),
           let gespeichert = try? JSONDecoder().decode([FunktionEintrag].self, from: d) {
            l = gespeichert
        }
        let verfuegbar = verfuegbareIDs()
        l.removeAll { !verfuegbar.contains($0.id) }
        for id in verfuegbar where !l.contains(where: { $0.id == id }) {
            l.append(standard(id))
        }
        return l
    }

    // MARK: Reihenfolge: eigene oder zuletzt benutzt (Richard 09.12.2026)

    static let reihenfolgeSchluessel = "funktionenReihenfolge"  // eigene, zuletzt
    static let zuletztSchluessel = "funktionenZuletzt"           // Kennungen, zuletzt benutzte zuerst

    static var zuletztBenutzt: Bool { UserDefaults.standard.string(forKey: reihenfolgeSchluessel) == "zuletzt" }

    /// Liste in der gültigen Reihenfolge. „Zuletzt benutzt“: zuerst die zuletzt geöffneten, der Rest wie eingestellt.
    static func geordnet() -> [FunktionEintrag] {
        let l = liste()
        guard zuletztBenutzt else { return l }
        let zuletzt = UserDefaults.standard.stringArray(forKey: zuletztSchluessel) ?? []
        let bekannt = zuletzt.compactMap { id in l.first { $0.id == id } }
        return bekannt + l.filter { e in !zuletzt.contains(e.id) }
    }

    /// Beim Schließen der Notch: die zuletzt gezeigte Funktion rückt nach vorn (nur bei „Zuletzt benutzt“)
    static func benutzt(_ id: String) {
        guard zuletztBenutzt else { return }
        var z = geordnet().map(\.id)
        guard z.first != id else { return }
        z.removeAll { $0 == id }
        z.insert(id, at: 0)
        UserDefaults.standard.set(z, forKey: zuletztSchluessel)
    }

    /// Aus den Einstellungen: Modus und Tasten immer sichern, die Reihenfolge in die gerade gültige Liste
    static func sichernAusEinstellungen(_ angezeigt: [FunktionEintrag]) {
        if zuletztBenutzt {
            // Eigene Reihenfolge bleibt, nur Modus und Taste übernehmen; die gezeigte Reihenfolge ist die „zuletzt“-Liste
            let eigene = liste().map { e in angezeigt.first { $0.id == e.id } ?? e }
            speichern(eigene)
            UserDefaults.standard.set(angezeigt.map(\.id), forKey: zuletztSchluessel)
        } else {
            speichern(angezeigt)
        }
    }

    static func speichern(_ l: [FunktionEintrag]) {
        guard let d = try? JSONEncoder().encode(l), let s = String(data: d, encoding: .utf8) else { return }
        UserDefaults.standard.set(s, forKey: schluessel)
    }

    /// Eingebaute Funktionen und eingeschaltete Plugins
    static func verfuegbareIDs() -> [String] {
        let host = PluginHost.shared
        return ["media", "ai", "kalender", "timer"] + host.plugins.filter { host.istAn($0) }.map { "plugin:" + $0.id }
    }

    /// Wie Nische sich bisher verhielt: Musik, KI und Plugins nur wenn aktiv, Kalender und Timer immer
    static func standard(_ id: String) -> FunktionEintrag {
        switch id {
        case "kalender": FunktionEintrag(id: id, modus: .immer, taste: "k")
        case "timer": FunktionEintrag(id: id, modus: .immer, taste: "t")
        case "media": FunktionEintrag(id: id, modus: .aktiv, taste: "m")
        default: FunktionEintrag(id: id, modus: .aktiv, taste: nil)
        }
    }

    static func quelle(_ id: String) -> NotchModel.OpenSource? {
        switch id {
        case "media": return .media
        case "ai": return .ai
        case "kalender": return .kalender
        case "timer": return .timer
        default:
            guard id.hasPrefix("plugin:") else { return nil }
            return .plugin(String(id.dropFirst(7)))
        }
    }

    static func id(_ q: NotchModel.OpenSource) -> String? {
        switch q {
        case .media: "media"
        case .ai: "ai"
        case .kalender: "kalender"
        case .timer: "timer"
        case .plugin(let p): "plugin:" + p
        case .rest: nil
        }
    }

    static func name(_ id: String) -> String {
        switch id {
        case "media": return "Musik"
        case "ai": return "KI"
        case "kalender": return "Kalender"
        case "timer": return "Timer"
        default:
            let p = String(id.dropFirst(7))
            return PluginHost.shared.plugins.first { $0.id == p }?.manifest.name ?? p
        }
    }

    static func symbol(_ id: String) -> String {
        switch id {
        case "media": return "play.fill"
        case "ai": return "text.bubble.fill"
        case "kalender": return "calendar"
        case "timer": return "timer"
        default:
            let p = String(id.dropFirst(7))
            return PluginHost.shared.plugins.first { $0.id == p }?.manifest.symbol ?? "puzzlepiece.extension.fill"
        }
    }

    static func farbe(_ id: String) -> Color {
        switch id {
        case "media": return SettingsPane.nowPlaying.tint
        case "ai": return SettingsPane.ai.tint
        case "kalender": return SettingsPane.calendar.tint
        case "timer": return Color(red: 0.98, green: 0.62, blue: 0.2)
        default:
            let p = String(id.dropFirst(7))
            return PluginHost.shared.plugins.first { $0.id == p }?.manifest.farbe ?? SettingsPane.plugins.tint
        }
    }

    /// Funktion zur Taste (nur Buchstaben und Ziffern, ohne ⌘/⌥/⌃)
    static func zurTaste(_ zeichen: String) -> String? {
        let z = zeichen.lowercased()
        return liste().first { $0.modus != .aus && $0.taste == z }?.id
    }
}

// MARK: - Einstellungen

struct FunktionenPane: View {
    @State private var liste: [FunktionEintrag] = Funktionen.geordnet()
    @AppStorage(Funktionen.reihenfolgeSchluessel) private var reihenfolge = "eigene"
    @State private var aufnahme: String?
    @State private var gezogen: String?
    @ObservedObject private var plugins = PluginHost.shared

    var body: some View {
        SettingsPage {
            SettingsSection {
                HStack {
                    Text("Reihenfolge").font(.system(size: 13.5))
                    Spacer(minLength: 8)
                    Picker("", selection: $reihenfolge) {
                        Text("Eigene").tag("eigene")
                        Text("Zuletzt benutzt").tag("zuletzt")
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .labelsHidden()
                    .fixedSize()
                    .help("Eigene: so wie unten sortiert. Zuletzt benutzt: die zuletzt geöffnete Funktion kommt nach vorn. Verschieben geht in beiden Fällen.")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            SettingsSection {
                ForEach(liste) { e in
                    zeile(e)
                        .opacity(gezogen == e.id ? 0.4 : 1)
                        .draggable(e.id) {
                            Label(Funktionen.name(e.id), systemImage: Funktionen.symbol(e.id))
                                .padding(6).onAppear { gezogen = e.id }
                        }
                        .dropDestination(for: String.self) { ids, _ in
                            gezogen = nil
                            guard let von = ids.first, von != e.id,
                                  let a = liste.firstIndex(where: { $0.id == von }),
                                  let b = liste.firstIndex(where: { $0.id == e.id }) else { return false }
                            withAnimation(.easeOut(duration: 0.2)) {
                                liste.move(fromOffsets: IndexSet(integer: a), toOffset: b > a ? b + 1 : b)
                            }
                            return true
                        }
                }
            }
        }
        .onChange(of: liste) { _, l in Funktionen.sichernAusEinstellungen(l) }
        .onChange(of: reihenfolge) { _, _ in withAnimation(.easeOut(duration: 0.2)) { liste = Funktionen.geordnet() } }
        .onReceive(plugins.$plugins) { _ in liste = Funktionen.geordnet() }
    }

    private func zeile(_ e: FunktionEintrag) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.tertiary)
                .frame(width: 14)
            Image(systemName: Funktionen.symbol(e.id))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Funktionen.farbe(e.id)))
            Text(Funktionen.name(e.id)).font(.system(size: 13.5)).lineLimit(1).layoutPriority(1)
            Spacer(minLength: 8)
            Picker("", selection: binding(e.id, \.modus)) {
                Text("Immer").tag(FunktionEintrag.Modus.immer)
                Text("Aktiv").tag(FunktionEintrag.Modus.aktiv)
                Text("Aus").tag(FunktionEintrag.Modus.aus)
            }
            .pickerStyle(.segmented)
            .controlSize(.small)
            .help("Immer: Seite ist immer da. Aktiv: nur wenn gerade etwas läuft. Aus: nie.")
            .labelsHidden()
            .fixedSize()
            tasteKnopf(e)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private func tasteKnopf(_ e: FunktionEintrag) -> some View {
        let nimmtAuf = aufnahme == e.id
        return Button {
            aufnahme = nimmtAuf ? nil : e.id
        } label: {
            Text(nimmtAuf ? "…" : (e.taste?.uppercased() ?? "–"))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .frame(width: 26, height: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(nimmtAuf ? Color.accentColor : Color.secondary.opacity(0.4), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help("Taste, die diese Funktion öffnet (Zeiger über der Notch). Löschen mit ⌫.")
        .background(TastenAufnahme(aktiv: nimmtAuf) { zeichen in
            aufnahme = nil
            // nil = Esc (nichts ändern), "" = ⌫ (Taste entfernen)
            if let zeichen { setzeTaste(e.id, zeichen.isEmpty ? nil : zeichen) }
        })
    }

    private func setzeTaste(_ id: String, _ zeichen: String?) {
        // Eine Taste gehört nur einer Funktion
        if let z = zeichen { for i in liste.indices where liste[i].taste == z { liste[i].taste = nil } }
        if let i = liste.firstIndex(where: { $0.id == id }) { liste[i].taste = zeichen }
    }

    private func binding<T>(_ id: String, _ pfad: WritableKeyPath<FunktionEintrag, T>) -> Binding<T> {
        Binding {
            liste.first { $0.id == id }![keyPath: pfad]
        } set: { v in
            if let i = liste.firstIndex(where: { $0.id == id }) { liste[i][keyPath: pfad] = v }
        }
    }
}

/// Nimmt den nächsten Tastendruck auf (Buchstabe oder Ziffer). ⌫ löscht, Esc bricht ab.
private struct TastenAufnahme: NSViewRepresentable {
    let aktiv: Bool
    let fertig: (String?) -> Void

    final class Ansicht: NSView {
        var monitor: Any?
        var fertig: ((String?) -> Void)?
        func an(_ on: Bool) {
            if on, monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                    guard let self else { return e }
                    let mods = e.modifierFlags.intersection([.command, .control, .option])
                    if e.keyCode == 53 { self.fertig?(nil); return nil }           // Esc: abbrechen (leert nicht)
                    if e.keyCode == 51 || e.keyCode == 117 { self.fertig?(""); return nil } // ⌫: Taste entfernen
                    guard mods.isEmpty, let z = e.charactersIgnoringModifiers?.lowercased(), z.count == 1,
                          z.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) }) else { return nil }
                    self.fertig?(z)
                    return nil
                }
            } else if !on, let m = monitor {
                NSEvent.removeMonitor(m); monitor = nil
            }
        }
    }

    func makeNSView(context: Context) -> Ansicht { Ansicht() }
    func updateNSView(_ v: Ansicht, context: Context) {
        v.fertig = fertig
        v.an(aktiv)
    }
}
