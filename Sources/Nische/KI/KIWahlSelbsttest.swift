import AppKit

/// Selbsttest für die Einstellungen je KI (Nische --ki-test). Nur außerhalb der App (eigene Einstellungen
/// „Nische“, nicht die echten); was er verstellt, setzt er am Ende zurück.
@MainActor
enum KIWahlSelbsttest {
    static func lauf() -> Bool {
        guard Bundle.main.bundleIdentifier == nil else { print("Nur außerhalb der App"); return false }
        Pref.registerDefaults()
        let d = UserDefaults.standard
        let kennungen = Anbieter.einstellbar.map(\.kennung) + [KIWahl.andere]
        let schluessel = kennungen.flatMap { k in ["modus", "links", "rechts", "farbe"].map { KIWahl.schluessel(k, $0) } }
            + [Pref.aiLinks, Pref.aiRechts, Pref.aiFarbe, Pref.aiEnabled, Pref.aiSound, Pref.aiKeepAwake]
        let alt = schluessel.map { d.object(forKey: $0) }
        defer { for (k, a) in zip(schluessel, alt) { if let a { d.set(a, forKey: k) } else { d.removeObject(forKey: k) } } }
        for k in schluessel { d.removeObject(forKey: k) }
        d.set(true, forKey: Pref.aiEnabled); d.set(false, forKey: Pref.aiSound); d.set(false, forKey: Pref.aiKeepAwake)
        d.set("symbol", forKey: Pref.aiLinks); d.set("punkte", forKey: Pref.aiRechts); d.set("standard", forKey: Pref.aiFarbe)

        var fehler = 0, anzahl = 0
        func pruefe(_ ok: Bool, _ was: String) {
            anzahl += 1
            if !ok { fehler += 1 }
            print((ok ? "OK     " : "FEHLER ") + was)
        }
        func setze(_ a: Anbieter, _ was: String, _ wert: String) { d.set(wert, forKey: KIWahl.schluessel(a.kennung, was)) }

        // Kennungen: jede einstellbare KI eine eigene, alles andere „andere“; Apps nach ihrem Namen
        pruefe(Set(kennungen).count == kennungen.count, "jede Zeile hat ihre eigene Kennung")
        pruefe(Anbieter.andere(name: "Muse Code").kennung == KIWahl.andere && Anbieter.andere(name: "fx").kennung == KIWahl.andere, "unbekannte KI zählt als „andere“")
        pruefe(Anbieter.andere(name: "Claude Desktop").kennung == "claude" && Anbieter.andere(name: "Grok").kennung == "grok", "Chat-App wird am Namen ihrer KI zugeordnet")
        pruefe(Anbieter.codex.kennung != Anbieter.chatgpt.kennung, "Codex und ChatGPT getrennt")

        // Vorgabe: alle an, Anzeige wie allgemein eingestellt
        pruefe(Anbieter.einstellbar.allSatisfy { KIWahl.modus($0) == .an } && KIWahl.modus(.andere(name: "x")) == .an, "Vorgabe: alle KIs an")
        pruefe(KIWahl.links(.gemini) == .symbol && KIWahl.rechts(.gemini) == .punkte && KIWahl.farbe(.gemini) == .standard, "an: die allgemeine Anzeige")

        // Eigene Anzeige nur für diese KI
        setze(.gemini, "modus", "eigen"); setze(.gemini, "links", "anbieter"); setze(.gemini, "rechts", "zeit"); setze(.gemini, "farbe", "ki")
        pruefe(KIWahl.links(.gemini) == .anbieter && KIWahl.rechts(.gemini) == .zeit && KIWahl.farbe(.gemini) == .ki, "eigen: Gemini mit eigener Anzeige")
        pruefe(KIWahl.links(.claude) == .symbol && KIWahl.rechts(.claude) == .punkte && KIWahl.farbe(.claude) == .standard, "eigen: Claude bleibt bei der allgemeinen")
        pruefe(KIWahl.partner(.gemini) == .anbieter, "eigen: als zweite Anzeige das eigene Zeichen")
        // Gespeicherte eigene Werte gelten nur bei „Eigene“
        setze(.gemini, "modus", "an")
        pruefe(KIWahl.links(.gemini) == .symbol && KIWahl.rechts(.gemini) == .punkte, "zurück auf An: wieder die allgemeine, die eigene bleibt gespeichert")
        setze(.gemini, "modus", "eigen")
        pruefe(KIWahl.links(.gemini) == .anbieter, "wieder Eigene: die gespeicherte eigene ist noch da")
        // Unsinn und Doppeltes
        setze(.gemini, "links", "zeit")
        pruefe(KIWahl.links(.gemini) == .symbol, "links nicht erlaubter Wert: die allgemeine")
        setze(.gemini, "links", "punkte"); setze(.gemini, "rechts", "punkte")
        pruefe(KIWahl.links(.gemini) == .punkte && KIWahl.rechts(.gemini) != .punkte, "nie dasselbe auf beiden Seiten")
        setze(.gemini, "links", "anbieter"); setze(.gemini, "rechts", "zeit")
        setze(.gemini, "modus", "quatsch")
        pruefe(KIWahl.modus(.gemini) == .an, "unbekannter Modus zählt als An")
        setze(.gemini, "modus", "eigen")

        // Der Monitor: ausgeblendete KIs gibt es nicht, die Anzeige richtet sich nach der KI, die vorn steht
        let m = AgentMonitor()
        func chat(_ id: String, _ a: Anbieter, _ z: Zustand, vor s: TimeInterval) -> Chat {
            Chat(id: id, titel: id, anbieter: a, zustand: z, seit: Date().addingTimeInterval(-s))
        }
        let alle = [chat("x:claude", .claude, .arbeitet, vor: 50), chat("x:gemini", .gemini, .arbeitet, vor: 10), chat("x:grok", .grok, .frage, vor: 5)]
        m.fuerTest(alle)
        pruefe(m.chats.count == 3 && m.lead?.anbieter == .grok && m.indicator == .waiting(count: 1), "alle an: drei Chats, die wartende KI vorn")
        setze(.grok, "modus", "aus")
        m.fuerTest(alle)
        pruefe(m.chats.count == 2 && !m.chats.contains { $0.anbieter == .grok } && m.waiting.isEmpty && m.alert == nil, "Grok aus: taucht nicht mehr auf, nichts wartet, keine Meldung")
        pruefe(m.lead?.anbieter == .gemini && m.links == .anbieter && m.rechts == .zeit && m.farbe == .ki, "Gemini vorn: seine eigene Anzeige")
        setze(.gemini, "modus", "aus")
        m.fuerTest(alle)
        pruefe(m.chats.count == 1 && m.lead?.anbieter == .claude && m.links == .symbol && m.rechts == .punkte && m.farbe == .standard, "Gemini aus: Claude vorn mit der allgemeinen Anzeige")
        setze(.claude, "modus", "aus")
        m.fuerTest(alle)
        pruefe(m.chats.isEmpty && m.indicator == nil && m.lead == nil, "alle drei aus: nichts zu zeigen")
        d.set("aus", forKey: KIWahl.schluessel(KIWahl.andere, "modus"))
        m.fuerTest([chat("x:muse", .andere(name: "Muse Code"), .arbeitet, vor: 3), chat("x:kiro", .kiro, .arbeitet, vor: 9)])
        pruefe(m.chats.map(\.anbieter) == [.kiro], "„Andere KIs“ aus: nur KIs ohne eigene Zeile verschwinden")
        // Wieder einblenden meldet nichts Altes, auch nicht die wartende Frage
        m.fuerTest(alle)
        setze(.grok, "modus", "an"); setze(.claude, "modus", "an"); setze(.gemini, "modus", "eigen")
        m.einstellungGeaendert(zeigen: nil)
        m.fuerTest(alle)
        pruefe(m.chats.count == 3 && m.alert == nil && m.waiting.count == 1, "wieder eingeblendet: Chats sind da, keine nachträgliche Meldung")
        // Eine echte neue Frage meldet sich weiter, auch direkt nach einer Änderung in den Einstellungen
        m.einstellungGeaendert(zeigen: nil)
        m.fuerTest(alle + [chat("x:neu", .claude, .frage, vor: 1)])
        pruefe(m.alert?.chatID == "x:neu", "neue Frage nach einer Änderung: wird gemeldet")
        m.dismissAlert()
        // Angesehen bleibt angesehen, auch über Aus und wieder An
        var fertig = chat("x:fertig", .claude, .fertig, vor: 30); fertig.ungelesen = true
        m.fuerTest(alle + [fertig])
        pruefe(m.unseen.contains(AgentMonitor.key(fertig)), "fertiger Chat steht als ungesehen da")
        m.markSeen(fertig)
        setze(.claude, "modus", "aus"); m.fuerTest(alle + [fertig])
        setze(.claude, "modus", "an"); m.fuerTest(alle + [fertig])
        pruefe(!m.unseen.contains(AgentMonitor.key(fertig)) && m.alert == nil, "angesehen, aus, wieder an: bleibt angesehen")
        // Vorschau: die KI, deren Zeile man verstellt
        m.vorschau = true
        m.einstellungGeaendert(zeigen: .gemini)
        pruefe(m.leadAnbieter == .gemini && m.links == .anbieter, "Vorschau zeigt die KI, die man gerade einstellt")
        pruefe(m.anzeigeLimits == nil && m.modellKurz == "Gemini", "Vorschau Gemini: kein fremdes Modell, keine fremden Limits")
        m.einstellungGeaendert(zeigen: .codex)
        pruefe(m.anzeigeLimits?.sitzung == 0.42 && m.modellKurz == "Codex", "Vorschau Codex: Beispiel-Limits")
        m.einstellungGeaendert(zeigen: nil)
        pruefe(m.vorschauAnbieter == nil && m.leadAnbieter == m.lead?.anbieter, "allgemeine Anzeige verstellt: Vorschau wieder ohne einzelne KI")
        m.einstellungGeaendert(zeigen: .gemini)
        m.vorschau = false
        pruefe(m.vorschauAnbieter == nil && m.leadAnbieter == m.lead?.anbieter, "Vorschau aus: wieder die echte KI vorn")

        print("\(anzahl) Prüfungen, " + (fehler == 0 ? "ALLES OK" : "\(fehler) FEHLER"))
        return fehler == 0
    }
}
