import Foundation

/// Alle Einstellungen an einer Stelle (UserDefaults-Schlüssel).
enum Pref {
    // Allgemein
    static let expandOnHover = "expandOnHover"
    static let hoverDuration = "hoverDuration"
    static let haptics = "haptics"
    static let hideInFullscreen = "hideInFullscreen"
    /// In Mission Control ausblenden (an, Vorgabe) oder sichtbar lassen (Richard 14.12.2026). Neuer Schlüssel:
    /// Ein früherer Schalter wurde am 09.12.2026 entfernt, seine gespeicherten Werte sollen nicht mehr gelten.
    static let missionControlAusblenden = "missionControlAusblenden"
    /// Heller Rand um die Form: auto (nur vor dunklem Hintergrund), off, on
    static let outlineMode = "outlineMode"
    static let hideFromCapture = "hideFromCapture"
    static let displayChoice = "displayChoice" // builtin, main
    static let hudHideLabel = "hudHideLabel"
    static let soundIcon = "soundIcon" // symbol, device
    static let idleDuration = "idleDuration"
    static let hideWhenSourceFront = "hideWhenSourceFront"
    static let extraControl = "extraControl" // none, shuffle, repeat, copy
    static let mediaSource = "mediaSource" // system (Jetzt läuft), music, spotify
    static let enableBattery = "enableBattery"
    static let lowBatteryThreshold = "lowBatteryThreshold"
    static let warnOnLowBattery = "warnOnLowBattery"
    static let playSoundOnLowBattery = "playSoundOnLowBattery"
    static let notifyOnLowPowerMode = "notifyOnLowPowerMode"
    static let hideBatteryPercentage = "hideBatteryPercentage"
    static let enableConnectivity = "enableConnectivity"
    static let connectivityDuration = "connectivityDuration"
    static let connectivityStyle = "connectivityStyle" // 3d, symbol
    static let connectivityWarn = "connectivityWarn"
    static let connectivityThreshold = "connectivityThreshold"
    static let connectivitySound = "connectivitySound"
    static let enableLockScreen = "enableLockScreen"
    static let enableFocus = "enableFocus"
    static let focusDuration = "focusDuration"
    static let focusShowName = "focusShowName"
    static let lockIcon = "lockIcon"
    /// Ton beim Sperren und beim Entsperren
    static let lockSound = "lockSound"
    static let unlockSound = "unlockSound"
    static let volumeDuration = "volumeDuration"
    static let brightnessDuration = "brightnessDuration"
    static let enableCalendar = "enableCalendar"
    static let timeBeforeEvent = "timeBeforeEvent"
    static let useCalendarColor = "useCalendarColor"
    static let hideBatteryLabel = "hideBatteryLabel"
    static let volumeStyle = "volumeStyle" // white, accent, decibel (statt „Leuchten“ seit 14.12.2026)
    static let brightnessStyle = "brightnessStyle" // white, accent, stylized
    static let showRemainingTime = "showRemainingTime"
    static let swipeToDismiss = "swipeToDismiss"
    static let calendarSound = "calendarSound"
    static let hourlyChime = "hourlyChime"
    // Kalender (Richard 10.12.2026)
    static let calendarDuringEventsOff = "calendarDuringEventsOff"
    static let calendarWeather = "calendarWeather"
    static let calendarIndicators = "calendarIndicators"
    static let calendarMonthAlways = "calendarMonthAlways"
    static let leaveNotify = "leaveNotify"
    static let leaveBuffer = "leaveBuffer"
    static let leaveDuration = "leaveDuration"
    static let leaveSound = "leaveSound"
    static let leaveTransport = "leaveTransport" // drive, walk, transit
    /// Ausgeschaltete Kalender (Kennungen) und je Kalender „both“, „live“ oder „expanded“
    static let calendarExcluded = "calendarExcluded"
    static let calendarModes = "calendarModes"
    /// Was die kleine Termin-Anzeige links und rechts zeigt (siehe KalenderSlot)
    static let calendarLinks = "calendarLinks"
    static let calendarRechts = "calendarRechts"

    // Now Playing
    static let enableNowPlaying = "enableNowPlaying"
    /// Mit zwei Fingern zur Seite wischen: zwischen den Funktionen der geöffneten Notch wechseln
    /// Seiten der offenen Notch wechseln (Richard 09.12.2026): „vertikal“ (nach unten = nächste,
    /// nach oben = vorige, Notch dehnt sich mit, Wechsel beim Loslassen), „horizontal“ (zur Seite) oder „aus“
    static let seitenWechsel = "seitenWechsel"
    /// Zwei aktive Funktionen teilen sich eine Seite der offenen Notch, jede in einer kleinen Ansicht (Richard 13.12.2026)
    static let zweiNebeneinander = "zweiNebeneinander"
    /// Laufen zwei Funktionen: Wo man die Notch öffnet, bestimmt, was kommt (Richard 14.12.2026).
    /// „beides“: links die linke groß, rechts die rechte groß, Mitte geteilt; „seiten“: nur links/rechts;
    /// „geteilt“: immer die geteilte Seite
    static let oeffnenDritteln = "oeffnenDritteln"
    /// Bei vertikalem Seitenwechsel: zur Seite wischen wechselt den Song
    static let swipeToSkip = "swipeToSkip"
    /// Eigener Timer in der Notch (Seite zum Stellen, Live-Aktivität beim Laufen)
    static let timerAn = "timerAn"
    /// Stoppuhr auf der Timer-Seite (Richard 17.12.2026), ausblendbar
    static let stoppuhrAn = "stoppuhrAn"
    /// Runden bei der Stoppuhr (Option, Standard aus)
    static let stoppuhrRunden = "stoppuhrRunden"
    /// Downloads aus dem Browser in der Notch (wie AirDrop beim iPhone, Downloads.swift)
    static let downloadsAn = "downloadsAn"
    /// Restzeit beim Download zeigen („noch 36 Min“), Vorgabe an (Richard 19.12.2026)
    static let downloadRestzeit = "downloadRestzeit"
    /// Restzeit auch in der kleinen Notch, sobald mehr als 2 Minuten übrig sind (Vorgabe aus)
    static let downloadRestKlein = "downloadRestKlein"
    /// Farbe von Download-Symbol und Ring: weiss (Vorgabe) oder akzent (Richard 14.12.2026)
    static let downloadFarbe = "downloadFarbe"
    /// Symbol und Ring in der Farbe der Website (TikTok, YouTube, Instagram, Spotify, Apple Music; Richard 17.12.2026)
    static let downloadQuelleFarbe = "downloadQuelleFarbe"
    /// Funktion beim Öffnen mit gedrückter ⌘ bzw. ⌥ (Kennung wie in Funktionen, leer = normal; Richard 17.12.2026)
    static let oeffnenMitBefehl = "oeffnenMitBefehl"
    static let oeffnenMitWahl = "oeffnenMitWahl"
    /// Ordner, deren Downloads die Notch zeigt (Liste von Pfaden); leer: der Ordner Downloads
    static let downloadOrdner = "downloadOrdner"
    /// Diagnoseprotokoll (Über Nische), standardmäßig aus
    static let diagnoseAn = "diagnoseAn"
    /// Nur bei Installation aus der DMG: neue Versionen von GitHub von selbst installieren (Über Nische)
    static let autoUpdate = "autoUpdate"
    static let timerLetzteDauer = "timerLetzteDauer"
    /// Klingeln, wenn der Timer abläuft (Richard 09.12.2026): Ton ("" = stumm), Lautstärke 0…1,
    /// wiederholen bis gestoppt und wie lange höchstens (Sekunden)
    static let timerTon = "timerTon" // Systemton, "" = stumm, "stopp" = Wiedergabe stoppen, "datei:<Pfad>" = eigener Ton
    static let timerLautstaerke = "timerLautstaerke"
    static let timerWiederholen = "timerWiederholen"
    static let timerKlingelDauer = "timerKlingelDauer"
    /// Pomodoro (Richard 11.12.2026): Unter dem Lineal stehen dann Pause und Sitzungen. Das Lineal stellt die
    /// Arbeitszeit, danach folgt die Pause (Sekunden), so viele Runden wie Sitzungen.
    static let pomodoroAn = "pomodoroAn"
    /// Pause und nächste Sitzung beginnen von selbst (Vorgabe aus: es klingelt, bis man weiter drückt)
    static let pomodoroAutomatisch = "pomodoroAutomatisch"
    /// Restzeit nur in Minuten (15m, 1h 12m) statt mit Sekunden (Richard 14.12.2026); je Plugin: `PluginHost.nurMinutenSchluessel`
    static let timerNurMinuten = "timerNurMinuten"
    static let pomodoroNurMinuten = "pomodoroNurMinuten"
    static let kalenderNurMinuten = "kalenderNurMinuten"
    static let pomodoroPause = "pomodoroPause"
    static let pomodoroSitzungen = "pomodoroSitzungen"
    /// Zuletzt gestartete Arbeitszeit des Pomodoro (Sekunden), so steht sein Lineal beim nächsten Mal
    static let pomodoroArbeit = "pomodoroArbeit"
    /// Farbe des Fortschrittsbalkens im Player: mono, artwork (eine Farbe des Covers), gradient (Verlauf aus zwei)
    static let nowPlayingColor = "nowPlayingColor"
    /// Farbe der Wellenform, gleiche Werte; einzeln wählbar (Richard 11.12.2026), vorher galt `nowPlayingColor` für beides
    static let waveformColor = "waveformColor"
    static let liveWaveform = "liveWaveform"
    /// Beim Titelwechsel kurz den neuen Titel unter der Notch zeigen
    static let trackPeek = "trackPeek"
    /// Schnellvorschau (Richard 11.12.2026): beim Titelwechsel zeigen und wie lange (s)
    static let trackPeekWechsel = "trackPeekWechsel"
    static let trackPeekDauer = "trackPeekDauer"
    /// Zeichen neben dem Titel in der geöffneten Notch (Richard 11.12.2026): "keins" oder "explicit" (das „E“)
    static let titelZeichen = "titelZeichen"
    /// Sprache der App (Richard 11.12.2026): "system" (wie macOS), "de" oder "en", siehe Sprache.swift
    static let sprache = "sprache"
    /// Ablage (Richard 12.12.2026): Dateien in die Notch ziehen, unten bis zu fünf Aktionen (Ablage/)
    static let ablageAn = "ablageAn"
    /// Kurz nach dem Ablegen klein in der Notch: links Vorschau, rechts Anzahl
    static let ablageHinweis = "ablageHinweis"
    /// Klein in der Notch, solange etwas in der Ablage liegt (und sonst nichts läuft)
    static let ablageDauerhaft = "ablageDauerhaft"
    /// Kopieren in der Notch anzeigen: links Zwischenablage, rechts Haken (Richard 12.12.2026, Zwischenablage.swift)
    static let zwischenablageAnzeige = "zwischenablageAnzeige"
    /// Ablage: Namen unter den Aktionen ("alle", "ordner" = nur Ordner und Apps, "keine"); die Größe bleibt fest
    static let ablageNamen = "ablageNamen"
    static let ablageFarbe = "ablageFarbe" // akzent, weiss: Rahmen, Hinweise und Auswahl in der Ablage
    /// Offene Ablage oben neben der Kamera: links Symbol mit Anzahl, rechts X zum Leeren. Ein Schalter für beide
    /// (Richard 17.12.2026: nicht einzeln, „einfach Buttons anzeigen oder nicht“)
    static let ablageKnoepfe = "ablageKnoepfe"
    /// Ablage wie im Vorbild BarDrop (Richard 16.12.2026): ab so vielen gemeinsam abgelegten Objekten ein Stapel (0 = nie)
    static let ablageStapel = "ablageStapel"
    /// Nach dem Verwenden aus der Ablage nehmen: behalten, rausziehen, aktion, beides
    static let ablageNachVerwenden = "ablageNachVerwenden"
    /// Nach so vielen Sekunden von selbst aus der Ablage nehmen (0 = nie)
    static let ablageAutoEntfernen = "ablageAutoEntfernen"
    /// Dateien aus dem Finder: "original" (Verweis) oder "kopie" (Kopie im eigenen Ordner)
    static let ablageFinder = "ablageFinder"
    /// Bilder aus dem Web als PNG (mit Transparenz) oder JPEG sichern statt WebP, AVIF …
    static let ablageWebBilder = "ablageWebBilder"
    /// Neue Bildschirmfotos von selbst in die Ablage legen
    static let ablageBildschirmfotos = "ablageBildschirmfotos"

    // HUDs
    static let enableVolume = "enableVolume"
    static let enableBrightness = "enableBrightness"
    /// ⌘ + Helligkeitstasten stellen die Tastaturbeleuchtung (Richard 17.12.2026)
    static let tastaturLichtMitBefehl = "tastaturLichtMitBefehl"
    /// Balken der Anzeige „Tastatur“: white, accent, stylized (Leuchten) wie bei Display und Ton
    static let tastaturStil = "tastaturStil"
    static let hudShowPercentage = "hudShowPercentage"
    /// Tempo der Animationen der Notch (Allgemein): "smooth" (weich, langsamer) oder "fast" (schnell); ein altes "instant" zählt als "fast"
    static let animationTempo = "animationTempo"

    // KI
    static let aiEnabled = "aiEnabled"
    static let aiNotifyDone = "aiNotifyDone"
    static let aiNotifyWaiting = "aiNotifyWaiting"
    static let aiNotifyError = "aiNotifyError"
    static let aiSound = "aiSound"
    static let aiAlertDuration = "aiAlertDuration"
    static let aiTonWartet = "aiTonWartet" // Name eines Systemtons, leer = aus
    static let aiTonFertig = "aiTonFertig"
    static let aiTonFehler = "aiTonFehler"
    static let aiLinks = "aiLinks" // Inhalt des linken Flügels, siehe KISlotArt
    static let aiRechts = "aiRechts"
    /// Farbe der KI-Anzeige, für beide Seiten zusammen: standard (heißt „Dynamisch“), ki, weiss, akzent (siehe KISlotFarbe).
    /// Der Schlüssel heißt noch wie früher die linke Seite, damit die bisherige Wahl bleibt.
    static let aiFarbe = "aiLinksFarbe"
    /// Bei „Dynamisch“: ab wie viel Prozent ein Limit gelb und ab wann rot ist (Richard 11.12.2026)
    static let aiLimitGelb = "aiLimitGelb"
    static let aiLimitRot = "aiLimitRot"
    static let aiKeepAwake = "aiKeepAwake"
    static let aiWachZugeklappt = "aiWachZugeklappt"
    static let aiChatApps = "aiChatApps"
    // Diktat
    static let diktatAn = "diktatAn"
    static let diktatTaste = "diktatTaste" // fn, m:<Sondertasten>, k:<Taste>:<Sondertasten> (siehe DiktatKuerzel)
    static let diktatModus = "diktatModus" // beides, halten, umschalten
    static let diktatSprache = "diktatSprache" // auto oder Kürzel wie de
    static let diktatAusgabe = "diktatAusgabe" // einfuegen, kopieren
    static let diktatLeerzeichen = "diktatLeerzeichen"
    static let diktatZwischenablage = "diktatZwischenablage"
    static let diktatModell = "diktatModell"
    static let diktatStumm = "diktatStumm" // Ton des Macs während der Aufnahme stumm
    static let diktatFarbe = "diktatFarbe" // weiss, akzent: Mikrofon und Striche in der Notch
    static let diktatAlleModelle = "diktatAlleModelle"
    static let diktatVerlaufGrenze = "diktatVerlaufGrenze"
    /// Kürzel für das Verlaufsfenster: „k:<Taste>:<Sondertasten>“ wie DiktatKuerzel, leer = aus
    static let diktatVerlaufTaste = "diktatVerlaufTaste"
    /// Mit der KI sprechen: eigenes Kürzel, der Text geht in den aktuellen Chat einer KI-App (siehe KIEingabe)
    static let kiSprechenAn = "kiSprechenAn"
    static let kiSprechenTaste = "kiSprechenTaste" // Form wie diktatTaste, Standard ⌃⌥
    static let kiSprechenZiel = "kiSprechenZiel" // t3, claude, chatgpt
    static let kiSprechenStil = "kiSprechenStil" // ki (Zeichen und Farbe der KI), bunt (Funkeln und bunte Striche)

    static func registerDefaults() {
        // Vor dem Anmelden der Voreinstellungen fragen: danach liefert `object(forKey:)` immer einen Wert
        let wellenfarbeFehlt = UserDefaults.standard.object(forKey: waveformColor) == nil
        // Zwei Schalter der Ablage (Anzahl, Leeren) wurden einer: War einer an, bleiben die Knöpfe an
        let alt = UserDefaults.standard
        if alt.object(forKey: "ablageZaehler") != nil || alt.object(forKey: "ablageLeerenKnopf") != nil {
            if alt.bool(forKey: "ablageZaehler") || alt.bool(forKey: "ablageLeerenKnopf") { alt.set(true, forKey: ablageKnoepfe) }
            alt.removeObject(forKey: "ablageZaehler"); alt.removeObject(forKey: "ablageLeerenKnopf")
        }
        UserDefaults.standard.register(defaults: [
            autoUpdate: true,
            expandOnHover: true,
            hoverDuration: 0.1,
            haptics: true,
            hideInFullscreen: true,
            missionControlAusblenden: true,
            outlineMode: "auto",
            hideFromCapture: false,
            displayChoice: "builtin",
            hudHideLabel: false,
            soundIcon: "device",
            idleDuration: 3.0,
            hideWhenSourceFront: false,
            extraControl: "none",
            mediaSource: "system",
            enableBattery: true,
            lowBatteryThreshold: 20.0,
            warnOnLowBattery: true,
            playSoundOnLowBattery: false,
            notifyOnLowPowerMode: true,
            hideBatteryPercentage: false,
            enableConnectivity: true,
            connectivityDuration: 5.0,
            connectivityStyle: "3d",
            connectivityWarn: true,
            connectivityThreshold: 20.0,
            connectivitySound: true,
            enableLockScreen: true,
            enableFocus: true,
            focusDuration: 5.0,
            focusShowName: false,
            lockIcon: true,
            lockSound: true,
            unlockSound: true,
            volumeDuration: 1.5,
            brightnessDuration: 1.5,
            enableCalendar: true,
            timeBeforeEvent: 15.0,
            useCalendarColor: true,
            hideBatteryLabel: false,
            volumeStyle: "white",
            brightnessStyle: "white",
            showRemainingTime: true,
            swipeToDismiss: true,
            calendarSound: false,
            hourlyChime: false,
            calendarDuringEventsOff: false,
            calendarWeather: false,
            calendarIndicators: false,
            calendarMonthAlways: false,
            leaveNotify: false,
            leaveBuffer: 10.0,
            leaveDuration: 8.0,
            leaveSound: true,
            leaveTransport: "drive",
            calendarLinks: "name",
            calendarRechts: "rest",
            enableNowPlaying: true,
            seitenWechsel: "vertikal",
            zweiNebeneinander: true,
            oeffnenDritteln: "beides",
            swipeToSkip: true,
            timerAn: true,
            stoppuhrAn: true,
            stoppuhrRunden: false,
            downloadsAn: true,
            downloadRestzeit: true,
            downloadRestKlein: false,
            timerTon: L("Glass"),
            timerLautstaerke: 1.0,
            timerWiederholen: true,
            timerKlingelDauer: 30.0,
            pomodoroAn: false,
            pomodoroAutomatisch: false,
            pomodoroPause: 300.0,
            pomodoroSitzungen: 4,
            nowPlayingColor: "artwork",
            waveformColor: "artwork",
            liveWaveform: true,
            trackPeek: true,
            trackPeekWechsel: true,
            trackPeekDauer: 2.0,
            titelZeichen: "explicit",
            ablageAn: true,
            ablageHinweis: true,
            ablageDauerhaft: false,
            zwischenablageAnzeige: true,
            ablageNamen: "alle",
            ablageFarbe: "akzent",
            ablageKnoepfe: false,
            ablageStapel: 2,
            ablageNachVerwenden: "rausziehen",
            ablageAutoEntfernen: 0.0,
            ablageFinder: "original",
            ablageWebBilder: true,
            ablageBildschirmfotos: false,
            enableVolume: true,
            enableBrightness: true,
            tastaturLichtMitBefehl: true,
            tastaturStil: "white",
            hudShowPercentage: false,
            animationTempo: "fast",
            aiEnabled: true,
            aiNotifyDone: true,
            aiNotifyWaiting: true,
            aiNotifyError: true,
            aiSound: false,
            aiAlertDuration: 6.0,
            aiTonWartet: L("Pop"),
            aiTonFertig: L("Glass"),
            aiTonFehler: L("Basso"),
            aiLinks: "symbol",
            aiRechts: "punkte",
            aiFarbe: "standard",
            aiLimitGelb: 75.0,
            aiLimitRot: 90.0,
            aiKeepAwake: false,
            aiWachZugeklappt: true,
            aiChatApps: true,
            diktatAn: true,
            diktatTaste: "fn",
            diktatModus: "beides",
            diktatSprache: "auto",
            diktatAusgabe: "einfuegen",
            diktatLeerzeichen: false,
            diktatZwischenablage: true,
            diktatModell: "",
            diktatVerlaufTaste: "k:9:786432",   // ⌃⌥V
            diktatStumm: true,
            diktatFarbe: "weiss",
            downloadFarbe: "weiss",
            downloadQuelleFarbe: true,
            oeffnenMitBefehl: "ablage",
            oeffnenMitWahl: "",
            diktatAlleModelle: false,
            diktatVerlaufGrenze: 50.0,
            kiSprechenAn: true,
            kiSprechenTaste: "m:786432",   // ⌃⌥
            kiSprechenZiel: "t3",
            kiSprechenStil: "ki",
        ])
        // Die kürzeste Dauer für Ton und Display ist jetzt 1 s (Richard 11.12.2026): ältere 0,5 s anheben
        let d = UserDefaults.standard
        for k in [volumeDuration, brightnessDuration] where d.double(forKey: k) < 1 { d.set(1.0, forKey: k) }
        // „Zeit vor Termin“: Der Bereich ist 5 bis 30 Minuten in Fünferschritten; ältere Werte (1 bis 60) runden
        let vor = d.double(forKey: timeBeforeEvent), gerundet = min(30, max(5, (vor / 5).rounded() * 5))
        if gerundet != vor { d.set(gerundet, forKey: timeBeforeEvent) }
        // Beim Ton ersetzt „Dezibel“ das „Leuchten“ (Richard 14.12.2026)
        if d.string(forKey: volumeStyle) == "stylized" { d.set("decibel", forKey: volumeStyle) }
        // Die Wellenform hat jetzt ihre eigene Farbe: beim ersten Start übernimmt sie die bisher gemeinsame Wahl
        if wellenfarbeFehlt, let alt = d.string(forKey: nowPlayingColor) { d.set(alt, forKey: waveformColor) }
    }

    static func bool(_ k: String) -> Bool { UserDefaults.standard.bool(forKey: k) }
    /// Nur endliche Werte: Ein von Hand verbogener Eintrag („nan“, „inf“) bräche sonst bei Int(…) die App ab
    // Begrenzt: Alle Zahlen hier sind Dauern und Schwellen. Ein von Hand verstellter Wert wie 1e300 brächte
    // Nische sonst beim Umrechnen in ganze Zahlen (Int(…)) zum Absturz.
    static func double(_ k: String) -> Double {
        let v = UserDefaults.standard.double(forKey: k)
        return v.isFinite ? min(max(v, -1e6), 1e6) : 0
    }
    static func string(_ k: String) -> String { UserDefaults.standard.string(forKey: k) ?? "" }
}
