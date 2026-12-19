import AppKit
import SwiftUI

/// Rendert die Zustände als PNG, um das Aussehen ohne Bildschirmaufnahme zu prüfen.
@MainActor
enum RenderCheck {
    static func run(outDir: String) {
        Pref.registerDefaults()
        NotchRootView.offline = true
        let media = NowPlayingService()
        let agents = AgentMonitor()
        let model = NotchModel(media: media, agents: agents)
        model.notchSize = CGSize(width: 185, height: 32)

        let art = NSImage(size: NSSize(width: 200, height: 200), flipped: false) { r in
            NSGradient(colors: [.systemPink, .systemOrange, .systemPurple])!.draw(in: r, angle: 45)
            return true
        }
        let png = art.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }!
        media.apply([
            "title": L("Midnight City"), "artist": "M83", "album": "Hurry Up, We're Dreaming",
            "bundleIdentifier": "com.apple.Music", "duration": 243.0, "elapsedTime": 71.0,
            "timestamp": ISO8601DateFormatter().string(from: Date()), "playbackRate": 1.0, "playing": true,
            "artworkData": png.base64EncodedString(),
        ])

        func shot(_ name: String) {
            let view = NotchRootView(model: model, media: media)
                .frame(width: NotchController.windowSize.width, height: NotchController.windowSize.height)
                .background(Color(white: 0.82))
            let r = ImageRenderer(content: view)
            r.scale = 2
            if let img = r.nsImage, let tiff = img.tiffRepresentation,
               let data = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? data.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name + ".png"))
            }
        }

        model.forceShown(.media); shot("1-kompakt-musik")
        model.hud = HUDState(kind: .volume, level: 0.6, muted: false); model.forceShown(.hud); shot("2-hud-lautstaerke")
        // Lauter (orange) und voll (rot), sichtbar bei „Dezibel“
        model.hud = HUDState(kind: .volume, level: 0.8, muted: false); model.forceShown(.hud); shot("2b-hud-laut")
        model.hud = HUDState(kind: .volume, level: 1.0, muted: false); model.forceShown(.hud); shot("2c-hud-voll")
        model.hud = HUDState(kind: .brightness, level: 0.3, muted: false); model.forceShown(.hud); shot("3-hud-helligkeit")
        model.hud = HUDState(kind: .tastatur, level: 0.3, muted: false); model.forceShown(.hud); shot("3b-hud-tastatur-dunkel")
        model.hud = HUDState(kind: .tastatur, level: 0.8, muted: false); model.forceShown(.hud); shot("3c-hud-tastatur-hell")
        model.hud = nil
        model.forceShown(.expanded); shot("4-offen-musik")
        // Zur Seite wischen: Zielknopf rückt mit, die anderen grau (Vorbild)
        media.wischZug = 1; shot("4a-offen-wischen-weiter")
        media.wischZug = -0.5; shot("4a-offen-wischen-zurueck-halb")
        media.wischZug = 0
        // Nach oben wischen zum Schließen: halb und ganz (Vergleich mit Alcove)
        model.schliessZug = 0.5; shot("4b-offen-hochwischen-halb")
        model.schliessZug = 1; shot("4b-offen-hochwischen-ganz")
        model.schliessZug = 0
        // Apple Podcasts bei Quelle Apple Music: Tempo, 15 zurück, 30 vor
        media.apply([
            "title": "#274 Utopien gesucht", "artist": "Lanz + Precht", "bundleIdentifier": MediaApp.podcastsBundleID,
            "duration": 3800.0, "elapsedTime": 2077.0, "timestamp": ISO8601DateFormatter().string(from: Date()),
            "playbackRate": 0.0, "playing": false, "artworkData": png.base64EncodedString(),
            "supportedCommands": [
                ["id": 17, "enabled": true, "options": ["kMRMediaRemoteCommandInfoPreferredIntervalsKey": [30.0]]],
                ["id": 18, "enabled": true, "options": ["kMRMediaRemoteCommandInfoPreferredIntervalsKey": [15.0]]],
                ["id": 19, "enabled": true, "options": ["kMRMediaRemoteCommandInfoPreferredPlaybackRate": 1.0]],
            ],
        ])
        media.probePodcast(); shot("4b-offen-podcast")
        media.apply([
            "title": L("Midnight City"), "artist": "M83", "album": "Hurry Up, We're Dreaming",
            "bundleIdentifier": "com.apple.Music", "duration": 243.0, "elapsedTime": 71.0,
            "timestamp": ISO8601DateFormatter().string(from: Date()), "playbackRate": 1.0, "playing": true,
            "artworkData": png.base64EncodedString(),
        ])
        media.apply([:]); shot("5-offen-leer")
        model.forceShown(.closed); shot(L("6-zu"))
        model.notice = Notice(symbol: "bolt.fill", label: L("Laden"), tint: NotchFarbe.charging, trailing: .battery(level: 64, charging: true))
        model.forceShown(.notice); shot("n1-laden")
        model.notice = Notice(symbol: "airpodspro", label: "AirPods Pro", trailing: .text(L("Verbunden")))
        model.forceShown(.notice); shot("n2-airpods")
        model.notice = Notice(symbol: "paperplane.fill", label: "", trailing: .symbol("paperplane.fill"), app: "com.t3tools.t3code")
        model.forceShown(.notice); shot("n3-an-ki-gesendet")
        model.notice = nil

        // KI
        let now = Date()
        let a = Chat(id: "t1", titel: L("Notch-App bauen"), anbieter: .claude, zustand: .arbeitet, seit: now, werkzeug: true, taetigkeit: "file_change")
        let b = Chat(id: "t2", titel: L("Referat Insektenschwund"), anbieter: .codex, zustand: .fertig, seit: now.addingTimeInterval(-60))
        let c = Chat(id: "t3", titel: L("Server einrichten"), anbieter: .claude, zustand: .frage, seit: now.addingTimeInterval(-30))
        agents.setForRender(chats: [a], unseen: [], alert: nil); model.forceShown(.ai); shot("7-ki-arbeitet")
        // Geöffnet: Chats, oben links „Töne“, oben rechts „Wach halten“
        model.forceShown(.expanded); shot("7b-ki-offen")
        media.apply([
            "title": L("Midnight City"), "artist": "M83", "album": L("Hurry Up"),
            "bundleIdentifier": "com.apple.Music", "duration": 243.0, "elapsedTime": 71.0,
            "timestamp": ISO8601DateFormatter().string(from: Date()), "playbackRate": 1.0, "playing": true,
            "artworkData": png.base64EncodedString(),
        ])
        model.forceShown(.media); shot(L("8-ki-und-musik"))
        agents.setForRender(chats: [a, b, c], unseen: [AgentMonitor.key(b)],
                            alert: AgentAlert(id: AgentMonitor.key(c), chatID: "t3", state: .frage, app: "com.t3tools.t3code"))
        model.forceShown(.peek); shot("9-ki-meldung")
        model.forceShown(.expanded); shot("10-offen-duo")
        agents.setForRender(chats: [], unseen: [], alert: nil)
        // Diktat und „Mit der KI sprechen“ (farbiger Rand)
        Diktat.shared.fuerRender(.text); model.forceShown(.dictation); shot("11-diktat")
        Diktat.shared.fuerRender(.ki); shot("12-ki-sprechen")
        Diktat.shared.fuerRender(nil)

        // Plugin mit Spielstand (Fußball): zu, offen, Tor
        media.apply([:])
        let logo = { (id: Int) in "https://a.espncdn.com/i/teamlogos/soccer/500/\(id).png" }
        let liga = "https://a.espncdn.com/i/leaguelogos/soccer/500/10.png"
        let fussball: [String: Any] = [
            "leading": [["image": logo(132)], ["text": "2", "size": "large"]],
            "trailing": [["text": "1", "size": "large"], ["image": logo(124)]],
            "expanded": [
                "scoreboard": ["home": ["image": logo(132), "name": L("Bayern"), "score": "2"],
                               "away": ["image": logo(124), "name": L("Dortmund"), "score": "1", "marks": 1],
                               "center": ["image": liga, "text": "67'", "dot": "#30D158"]],
                "buttons": [["id": "web", "symbol": "safari", "title": L("Auf der Webseite"), "url": "https://www.kicker.de"],
                            ["id": "aus", "symbol": "eye.slash", "title": "Ausblenden"]],
            ],
        ]
        PluginHost.shared.fuerRender("render.fussball", PluginActivity(fussball, ordner: nil, netz: true))
        for u in [logo(132), logo(124), liga] { _ = PluginBilder.shared.bild(URL(string: u)!) }
        RunLoop.main.run(until: Date().addingTimeInterval(4))
        model.forceShown(.plugin); shot("13-plugin-spielstand")
        model.forceShown(.expanded); shot("14-plugin-spielstand-offen")
        model.forceShown(.plugin)
        PluginHost.shared.peekFuerRender("render.fussball", symbol: "soccerball.inverse", farbe: "#30D158", text: "Tor · Harry Kane")
        model.forceShown(.pluginPeek); shot("15-plugin-tor")
        PluginHost.shared.fuerRender("render.fussball", nil)

        // Plugins einlesen, damit die Liste unter „Plugins“ und die Plugin-Fenster Inhalt haben
        PluginHost.shared.neuLaden()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        for pane in SettingsPane.allCases {
            SettingsNavigation.shared.plugin = nil
            SettingsNavigation.shared.pane = pane
            let host = NSHostingView(rootView: SettingsRoot().background(Color(white: 0.16)))
            host.appearance = NSAppearance(named: .darkAqua)
            // Höher zeichnen, um lange Seiten ganz zu sehen: Nische --render <Ordner> -renderHoehe 1400
            // Breite wie das echte Fenster, sonst fehlen hier Umbrüche, die es dort gibt
            host.frame = NSRect(x: 0, y: 0, width: SettingsWindowFactory.size.width, height: max(560, UserDefaults.standard.double(forKey: "renderHoehe")))
            let win = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            win.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: outDir).appendingPathComponent("s-\(pane.rawValue).png"))
            }
        }

        // Seite je Plugin im Einstellungsfenster (Einstellungen → Plugins → Plugin anklicken)
        for e in PluginHost.shared.plugins {
            SettingsNavigation.shared.zeigePlugin(e.id)
            let host = NSHostingView(rootView: SettingsRoot().background(Color(white: 0.16)))
            host.appearance = NSAppearance(named: .darkAqua)
            host.frame = NSRect(origin: .zero, size: SettingsWindowFactory.size)
            let win = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            win.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: outDir).appendingPathComponent("p-\(e.id).png"))
            }
        }
        SettingsNavigation.shared.plugin = nil

        // Auswahl mit Sternchen (Plus bei „favorites“), so wie sie im Popover steht
        for e in PluginHost.shared.plugins {
            for s in e.manifest.einstellungen where s.art == .favorites {
                let host = NSHostingView(rootView: PluginFavoritenAuswahl(eintrag: e, einstellung: s, host: PluginHost.shared)
                    .background(Color(white: 0.2)))
                host.appearance = NSAppearance(named: .darkAqua)
                host.frame = NSRect(x: 0, y: 0, width: 300, height: 420)
                let win = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                win.contentView = host
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(1.5))
                if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?
                        .write(to: URL(fileURLWithPath: outDir).appendingPathComponent("f-\(e.id)-\(s.key).png"))
                }
            }
        }
    }

    /// Kalender-Ansicht: Monat mit Markierungen und Wetter am leeren Tag (ohne echten Kalender)
    static func kalender(outDir: String) {
        Pref.registerDefaults()
        let farben: [Color] = [.green, .orange, .blue, .purple, .red, .teal]
        var m: [Int: [Color]] = [:]
        for t in 1...31 where t % 3 != 0 { m[t] = Array(farben[(t % 4)..<min(farben.count, t % 4 + 1 + t % 3)]) }
        let view = CalendarIdleView(calendar: CalendarService(), notch: CGSize(width: 185, height: 32), probeMonat: m,
                                    probeWetter: KalenderWetter.lage(0, tag: false))
            .frame(width: 345, height: 175)
            .background(Color.black)
            .environment(\.colorScheme, .dark)
        let r = ImageRenderer(content: view)
        r.scale = 2
        if let img = r.nsImage, let tiff = img.tiffRepresentation,
           let data = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: outDir).appendingPathComponent("kalender-monat.png"))
        }
    }

    /// Ablage als PNG (Nische --render-ablage <Ordner> [Plugin-Ordner des Downloaders] [Beispieldateien …]).
    /// Speichert nichts: Objekte und Fortschritt stehen nur im Speicher.
    static func ablage(outDir: String, plugin: String?, dateien: [String]) {
        Pref.registerDefaults()
        let notch = CGSize(width: 185, height: 32)
        func shot<V: View>(_ name: String, _ v: V, _ w: CGFloat, _ h: CGFloat) {
            let r = ImageRenderer(content: v.frame(width: w, height: h).background(Color.black).environment(\.colorScheme, .dark))
            r.scale = 2
            if let img = r.nsImage, let tiff = img.tiffRepresentation,
               let data = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? data.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name + ".png"))
            }
        }
        let a = Ablage.shared
        AblageWisch.render = true
        var aktionen = [AblageAktion(art: .airdrop), AblageAktion(art: .teilen),
                        AblageAktion(art: .ordner, pfad: FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path)]
        if let plugin, let m = try? PluginPaket.manifest(in: URL(fileURLWithPath: plugin)) {
            PluginHost.shared.fuerRender(eintrag: PluginHost.Eintrag(manifest: m, ordner: URL(fileURLWithPath: plugin), eingebaut: true))
            aktionen.append(AblageAktion(art: .erweiterung, pfad: m.id))
        }
        aktionen.append(AblageAktion(art: .papierkorb))
        let standard = AblageAktion.standard
        let urls = dateien.map { URL(fileURLWithPath: $0) } + [URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ")!]
        let seite = { (l: [AblageAktion]) in AblageSeite(notch: notch, aktionenFest: l) }
        a.fuerRender([])
        shot("a1-leer", seite(standard), 345, notch.height + 143)
        a.ziehen = true
        shot("a1b-leer-ziehen", seite(standard), 345, notch.height + 143)
        a.ziehen = false
        a.fuerRender(urls, gewaehlt: [1])
        IconAppearance.shared.fuerRender(dunkel: false)
        shot("a2-objekte-hell", seite(aktionen), 345, notch.height + 143)
        IconAppearance.shared.fuerRender(dunkel: true)
        shot("a3-objekte-dunkel", seite(aktionen), 345, notch.height + 143)
        if let id = aktionen.first(where: { $0.art == .erweiterung })?.pfad {
            a.fortschrittBeginn(id, inhalt: ["https://www.youtube.com/watch?v=1"], objekte: a.objekte.filter(\.istLink).map(\.url))
            a.fortschrittSetzen(id, anteil: 0.42, text: "42 %")
            shot("a4-erweiterung-laeuft", seite(aktionen), 345, notch.height + 143)
            shot("a5-kompakt-laeuft", AblageCompactView(notch: notch, wing: 37), notch.width + 74, notch.height)
            // Fertig: weißer Ring mit Haken, bevor die Datei kommt
            a.fuerRenderFertig(id)
            shot("a4b-erweiterung-fertig", seite(aktionen), 345, notch.height + 143)
            shot("a5b-kompakt-fertig", AblageCompactView(notch: notch, wing: 37), notch.width + 74, notch.height)
            a.fortschrittEnde(id)
        }
        a.fuerRender(Array((urls + urls + urls).prefix(9)))
        shot("a6-viele", seite(aktionen), 345, notch.height + 143)
        // Stapel: die letzten Objekte gemeinsam abgelegt
        a.fuerRender(urls + urls, stapelAb: 1)
        shot("a7-stapel", seite(aktionen), 345, notch.height + 143)
        shot("a7-kompakt-anzahl", AblageCompactView(notch: notch, wing: 37), notch.width + 74, notch.height)
        a.fuerRender(urls)
        shot("a8-ohne-aktionen", seite([]), 345, notch.height + 143)
        IconAppearance.shared.fuerRender(dunkel: false)
        shot("a9-symbole-hell", HStack(spacing: 14) {
            ForEach(aktionen + [AblageAktion(art: .mail), AblageAktion(art: .nachrichten), AblageAktion(art: .zwischenablage)]) { x in
                AblageAktionSymbol(aktion: x, size: 64)
            }
        }.padding(20), 760, 110)
        IconAppearance.shared.fuerRender(dunkel: true)
        shot("a10-symbole-dunkel", HStack(spacing: 14) {
            ForEach(aktionen + [AblageAktion(art: .mail), AblageAktion(art: .nachrichten), AblageAktion(art: .zwischenablage)]) { x in
                AblageAktionSymbol(aktion: x, size: 64)
            }
        }.padding(20), 760, 110)
        a.fuerRender([])
    }

    /// Timer und Pomodoro als PNG (Nische --render-timer <Ordner>). Startet den Timer kurz und bricht ihn wieder ab;
    /// die zuletzt gestellte Dauer bleibt, wie sie war.
    static func timer(outDir: String) {
        Pref.registerDefaults()
        let d = UserDefaults.standard
        let alt = (d.object(forKey: Pref.timerLetzteDauer), d.object(forKey: Pref.pomodoroAn))
        let media = NowPlayingService()
        let model = NotchModel(media: media, agents: AgentMonitor())
        let notch = CGSize(width: 185, height: 32)
        func shot<V: View>(_ name: String, _ v: V, _ w: CGFloat, _ h: CGFloat) {
            let r = ImageRenderer(content: v.frame(width: w, height: h).background(Color.black).environment(\.colorScheme, .dark))
            r.scale = 2
            if let img = r.nsImage, let tiff = img.tiffRepresentation,
               let data = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? data.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name + ".png"))
            }
        }
        d.set(true, forKey: Pref.pomodoroAn)
        shot("t1-stellen-pomodoro", TimerStellenView(model: model, notch: notch, pomodoro: true), 345, notch.height + 143)
        let t = NischeTimer.shared
        t.starten(25 * 60, pomodoro: true)
        shot("t2-lauf-sitzung", TimerLaufView(notch: notch), 345, notch.height + 143)
        shot("t3-kompakt-sitzung", TimerCompactView(notch: notch, wing: 52), notch.width + 104, notch.height)
        t.probePhase(pause: true)
        shot("t4-lauf-pause", TimerLaufView(notch: notch), 345, notch.height + 143)
        shot("t5-kompakt-pause", TimerCompactView(notch: notch, wing: 52), notch.width + 104, notch.height)
        t.abbrechen()
        // Genau eine Stunde (Richard 17.12.2026: die 1 von „1h 00m“ war abgeschnitten), mit und ohne „Nur Minuten“;
        // klein nur Minuten, geöffnet immer mit Sekunden
        d.set(false, forKey: Pref.pomodoroAn)
        let nurMin = d.object(forKey: Pref.timerNurMinuten)
        for minuten in [true, false] {
            d.set(minuten, forKey: Pref.timerNurMinuten)
            t.starten(60 * 60, pomodoro: false)
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
            let w = model.timerWing, k = minuten ? "minuten" : "sekunden"
            shot("t6-stunde-kompakt-\(k)", TimerCompactView(notch: notch, wing: w), notch.width + 2 * w, notch.height)
            shot("t7-stunde-offen-\(k)", TimerLaufView(notch: notch), 345, notch.height + 143)
            t.abbrechen()
        }
        if let a = nurMin { d.set(a, forKey: Pref.timerNurMinuten) } else { d.removeObject(forKey: Pref.timerNurMinuten) }
        // Stoppuhr (Richard 17.12.2026): neu, läuft mit Runden, angehalten, klein
        d.set(true, forKey: Pref.pomodoroAn)
        let uhr = Stoppuhr.shared
        shot("s1-stoppuhr-neu", StoppuhrSeite(model: model, notch: notch), 345, notch.height + 143)
        d.set(true, forKey: Pref.stoppuhrRunden)
        uhr.fuerRender(zeit: 83.47, laeuft: true, runden: [31.2, 28.95])
        shot("s2-stoppuhr-laeuft", StoppuhrSeite(model: model, notch: notch), 345, notch.height + 143)
        shot("s3-stoppuhr-klein", TimerCompactView(notch: notch, wing: 52), notch.width + 104, notch.height)
        d.removeObject(forKey: Pref.stoppuhrRunden)
        uhr.fuerRender(zeit: 3725.5, laeuft: false)
        shot("s4-stoppuhr-angehalten", StoppuhrSeite(model: model, notch: notch), 345, notch.height + 143)
        shot("s5-stoppuhr-halb", HalbStoppuhr(aussen: .leading, ecke: 30).padding(14), 172, notch.height + 143)
        uhr.zuruecksetzen()
        // Knöpfe in allen Einstellungen (Richard 19.12.2026: Abstände überall gleich): Pomodoro und Stoppuhr an/aus
        let stoppAlt = d.object(forKey: Pref.stoppuhrAn)
        let h = notch.height + 143
        for (pomo, stopp) in [(true, true), (true, false), (false, true), (false, false)] {
            d.set(pomo, forKey: Pref.pomodoroAn); d.set(stopp, forKey: Pref.stoppuhrAn)
            let k = "m-\(pomo ? "p" : "o")\(stopp ? "s" : "o")"
            if model.stoppuhrModus { model.stoppuhrWechseln() }
            if model.pomodoroModus { model.timerModusWechseln() }
            shot("\(k)-1-stellen-timer", TimerStellenView(model: model, notch: notch), 345, h)
            if pomo {
                model.timerModusWechseln()
                shot("\(k)-2-stellen-pomodoro", TimerStellenView(model: model, notch: notch, pomodoro: true), 345, h)
                model.timerModusWechseln()
            }
            t.starten(25 * 60)
            shot("\(k)-3-lauf", TimerLaufView(notch: notch, model: model), 345, h)
            t.starten(60 * 60)
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            shot("\(k)-4-lauf-stunde", TimerLaufView(notch: notch, model: model), 345, h)
            t.abbrechen()
            if stopp {
                model.stoppuhrWechseln()
                shot("\(k)-5-stoppuhr", StoppuhrSeite(model: model, notch: notch), 345, h)
                model.stoppuhrWechseln()
            }
        }
        // Pomodoro wartet auf „weiter“ (Richard 19.12.2026): offen und klein
        d.set(true, forKey: Pref.pomodoroAn); d.set(true, forKey: Pref.stoppuhrAn)
        t.starten(25 * 60, pomodoro: true)
        t.probePhase(pause: true, wartet: true)
        shot("w1-wartet-pause-offen", TimerLaufView(notch: notch, model: model), 345, h)
        shot("w2-wartet-pause-klein", TimerAlarmView(notch: notch, wing: NotchModel.timerAlarmWing), notch.width + 2 * NotchModel.timerAlarmWing, notch.height)
        t.probePhase(pause: false, wartet: true)
        shot("w3-wartet-sitzung-klein", TimerAlarmView(notch: notch, wing: NotchModel.timerAlarmWing), notch.width + 2 * NotchModel.timerAlarmWing, notch.height)
        t.abbrechen()
        if let a = stoppAlt { d.set(a, forKey: Pref.stoppuhrAn) } else { d.removeObject(forKey: Pref.stoppuhrAn) }
        if let a = alt.0 { d.set(a, forKey: Pref.timerLetzteDauer) } else { d.removeObject(forKey: Pref.timerLetzteDauer) }
        if let a = alt.1 { d.set(a, forKey: Pref.pomodoroAn) } else { d.removeObject(forKey: Pref.pomodoroAn) }
    }

    /// Download-Farben je Website als PNG (Nische --render-downloads <Ordner>): je Zeile Symbol, kleiner Ring,
    /// großer Ring mit Stopp und Abzeichen; oben ohne erkannte Website
    static func downloads(outDir: String) {
        Pref.registerDefaults()
        // Restzeit (Richard 19.12.2026): ein Download groß, zwei als Liste, klein mit und ohne Minuten
        do {
            let notch = CGSize(width: 185, height: 32)
            func shot<V: View>(_ name: String, _ v: V, _ w: CGFloat, _ h: CGFloat) {
                let r = ImageRenderer(content: v.frame(width: w, height: h).background(Color.black).environment(\.colorScheme, .dark))
                r.scale = 2
                if let img = r.nsImage, let tiff = img.tiffRepresentation,
                   let data = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? data.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name + ".png"))
                }
            }
            func eintrag(_ name: String, _ geladen: Int64, _ gesamt: Int64, _ tempo: Double, _ rest: String, _ kurz: String = "") -> DownloadWaechter.Eintrag {
                var e = DownloadWaechter.Eintrag(id: UUID(), name: name)
                e.geladen = geladen; e.gesamt = gesamt; e.anteil = Double(geladen) / Double(max(1, gesamt)); e.tempo = tempo
                e.restText = rest; e.restKurz = kurz; e.abbrechbar = true
                return e
            }
            let dl = DownloadWaechter.shared
            let a = eintrag("Unconfirmed 189769", 1_160_000_000, 6_830_000_000, 2_600_000, L("noch %@ Min", 36), L("%@ Min", 36))
            let b = eintrag("Unconfirmed 250243", 67_000_000, 6_890_000_000, 900_000, L("noch %@ Std %@ Min", 2, 5), L("%@ Std %@ Min", 2, 5))
            let c = eintrag("Film.mkv", 300_000_000, 6_890_000_000, 0, "")
            dl.fuerRender([a])
            shot("r1-einer", DownloadSeite(notch: notch), 345, notch.height + 143)
            dl.fuerRender([b])
            shot("r1b-einer-stunden", DownloadSeite(notch: notch), 345, notch.height + 143)
            dl.fuerRender([a, b, c])
            shot("r2-liste", DownloadSeite(notch: notch), 345, notch.height + 143)
            dl.fuerRender([a], klein: "36m")
            shot("r3-klein-minuten", DownloadCompactView(notch: notch, wing: 44), notch.width + 88, notch.height)
            dl.fuerRender([b], klein: "2h 05m")
            shot("r4-klein-stunden", DownloadCompactView(notch: notch, wing: 60), notch.width + 120, notch.height)
            dl.fuerRender([a])
            shot("r5-klein-ohne", DownloadCompactView(notch: notch, wing: 37), notch.width + 74, notch.height)
            dl.fuerRender([])
        }
        let quellen: [DownloadQuelle?] = [nil] + DownloadQuelle.allCases
        let wahl = Pref.string(Pref.downloadFarbe)
        let bild = VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(quellen.enumerated()), id: \.offset) { _, q in
                HStack(spacing: 16) {
                    Image(systemName: "arrow.down.circle.fill").font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(downloadStil(wahl, q))
                    DownloadRing(anteil: 0.6, strich: 2.2, quelle: q).frame(width: 17, height: 17)
                    DownloadRing(anteil: 0.6, strich: 3.4, stopp: true, quelle: q).frame(width: 40, height: 40)
                    Image(systemName: "arrow.down.circle.fill").font(.system(size: 15, weight: .semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(downloadPfeilSchwarz(wahl, q) ? Color.black : .white, downloadStil(wahl, q))
                    Text(q?.name ?? "–").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                }
            }
        }
        .padding(14).background(Color.black).environment(\.colorScheme, .dark)
        let r = ImageRenderer(content: bild)
        r.scale = 2
        if let img = r.nsImage, let tiff = img.tiffRepresentation,
           let data = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: outDir).appendingPathComponent("downloads-farben.png"))
        }
    }

    /// Geteilte Seiten als PNG (Nische --render-geteilt <Ordner>): je zwei Funktionen nebeneinander
    static func geteilt(outDir: String) {
        Pref.registerDefaults()
        NotchRootView.offline = true
        let media = NowPlayingService()
        let agents = AgentMonitor()
        let model = NotchModel(media: media, agents: agents)
        model.notchSize = CGSize(width: 185, height: 32)
        let art = NSImage(size: NSSize(width: 200, height: 200), flipped: false) { r in
            NSGradient(colors: [.systemPink, .systemOrange, .systemPurple])!.draw(in: r, angle: 45)
            return true
        }
        let png = art.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }!
        media.apply([
            "title": "Barry Bonds (feat. Lil Wayne)", "artist": "Kanye West", "album": "Graduation",
            "bundleIdentifier": "com.apple.Music", "duration": 204.0, "elapsedTime": 26.0,
            "timestamp": ISO8601DateFormatter().string(from: Date()), "playbackRate": 1.0, "playing": true,
            "artworkData": png.base64EncodedString(),
        ])
        agents.fuerRender([
            Chat(id: "a", titel: "Nische Notch-App", anbieter: .claude, zustand: .arbeitet, seit: Date().addingTimeInterval(-90)),
            Chat(id: "b", titel: "Abi-Coach Mathe", anbieter: .codex, zustand: .fertig, seit: Date().addingTimeInterval(-30)),
        ], limits: KILimits(sitzung: 0.42, woche: 0.81, sitzungNeu: Date().addingTimeInterval(7800)))
        let logo = { (id: Int) in "https://a.espncdn.com/i/teamlogos/soccer/500/\(id).png" }
        let liga = "https://a.espncdn.com/i/leaguelogos/soccer/500/10.png"
        PluginHost.shared.fuerRender("render.fussball", PluginActivity([
            "leading": [["image": logo(132)], ["text": "1", "size": "large"]],
            "trailing": [["text": "1", "size": "large"], ["image": logo(124)]],
            "expanded": ["scoreboard": ["home": ["image": logo(132), "name": "Hoffenheim", "score": "1"],
                                        "away": ["image": logo(124), "name": "Bayern", "score": "1"],
                                        "center": ["image": liga, "text": "HZ", "dot": "#FFD60A"]]],
        ], ordner: nil, netz: true))
        PluginHost.shared.fuerRender("render.last", PluginActivity([
            "trailing": ["text": "37 %"],
            "expanded": ["title": "Systemlast"],
            "half": ["corner": ["ring": 0.37, "color": "#30D158"], "title": "37 %", "subtitle": "Prozessor",
                     "items": [["label": "Am meisten", "value": "Safari"]],
                     "buttons": [["id": "a", "symbol": "arrow.clockwise"]]],
        ], ordner: nil, netz: false))
        for u in [logo(132), logo(124), liga] { _ = PluginBilder.shared.bild(URL(string: u)!) }
        let d = UserDefaults.standard
        let alt = d.object(forKey: Pref.timerLetzteDauer)
        NischeTimer.shared.starten(12 * 60 + 34)
        RunLoop.main.run(until: Date().addingTimeInterval(4))
        func shot(_ name: String, _ l: NotchModel.OpenSource, _ r: NotchModel.OpenSource) {
            let v = GeteilteSeite(model: model, links: l, rechts: r)
                .frame(width: 345, height: model.notchSize.height + 143)
                .background(Color.black)
                .environment(\.colorScheme, .dark)
            let rr = ImageRenderer(content: v)
            rr.scale = 2
            if let img = rr.nsImage, let tiff = img.tiffRepresentation,
               let data = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? data.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name + ".png"))
            }
        }
        shot("g1-musik-kalender", .media, .kalender)
        shot("g2-ki-timer", .ai, .timer)
        shot("g3-plugin-musik", .plugin("render.fussball"), .media)
        shot("g4-kalender-ki", .kalender, .ai)
        shot("g5-timer-plugin", .timer, .plugin("render.fussball"))
        shot("g6-plugin-half-musik", .plugin("render.last"), .media)
        // Klein: Timer und KI zugleich (links die Uhr, rechts die Punkte)
        let klein = TimerCompactView(notch: model.notchSize, wing: model.kiPartnerWing, punkte: agents.punkte, agents: agents)
            .frame(width: model.notchSize.width + model.kiPartnerWing * 2, height: model.notchSize.height)
            .background(Color.black)
            .environment(\.colorScheme, .dark)
        let kr = ImageRenderer(content: klein)
        kr.scale = 2
        if let img = kr.nsImage, let tiff = img.tiffRepresentation,
           let data = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: outDir).appendingPathComponent("k1-timer-ki.png"))
        }
        let klein2 = TimerCompactView(notch: model.notchSize, wing: model.mediaWing, media: media)
            .frame(width: model.notchSize.width + model.mediaWing * 2, height: model.notchSize.height)
            .background(Color.black)
            .environment(\.colorScheme, .dark)
        let kr2 = ImageRenderer(content: klein2)
        kr2.scale = 2
        if let img = kr2.nsImage, let tiff = img.tiffRepresentation,
           let data = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: outDir).appendingPathComponent("k2-timer-musik.png"))
        }
        // Klein: Plugin und KI zugleich (links der Baustein des Plugins, rechts die Punkte)
        let pw = max(model.mediaWing, min(110, (PluginHost.shared.aktivitaeten["render.fussball"]?.leading?.breite ?? 0) + 13))
        let klein3 = PluginCompactView(notch: model.notchSize, wing: pw, punkte: agents.punkte, agents: agents, plugin: "render.fussball")
            .frame(width: model.notchSize.width + pw * 2, height: model.notchSize.height)
            .background(Color.black)
            .environment(\.colorScheme, .dark)
        let kr3 = ImageRenderer(content: klein3)
        kr3.scale = 2
        if let img = kr3.nsImage, let tiff = img.tiffRepresentation,
           let data = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: outDir).appendingPathComponent("k3-plugin-ki.png"))
        }
        let proben: [TimeInterval] = [0, 30, 59, 60, 61, 899.5, 3599, 3600, 4300]
        print("minuten:", proben.map { NischeTimer.minutenText($0) }, "vorwaerts:", NischeTimer.minutenText(4300, aufrunden: false))
        NischeTimer.shared.abbrechen()
        if let alt { d.set(alt, forKey: Pref.timerLetzteDauer) } else { d.removeObject(forKey: Pref.timerLetzteDauer) }
        PluginHost.shared.fuerRender("render.fussball", nil)
        PluginHost.shared.fuerRender("render.last", nil)
    }
}
