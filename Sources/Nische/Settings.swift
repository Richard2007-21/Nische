import AppKit
import SwiftUI
import ServiceManagement

/// Alle Einstellungen an einer Stelle (UserDefaults-Schlüssel).
enum Pref {
    // Allgemein
    static let expandOnHover = "expandOnHover"
    static let hoverDuration = "hoverDuration"
    static let haptics = "haptics"
    static let swipeToToggle = "swipeToToggle"
    static let hideInFullscreen = "hideInFullscreen"
    static let showMenuBarIcon = "showMenuBarIcon"
    static let forceSimulatedNotch = "forceSimulatedNotch"
    /// Heller Rand um die Form: auto (nur vor dunklem Hintergrund, wie Alcove), off, on
    static let outlineMode = "outlineMode"
    static let hideFromCapture = "hideFromCapture"
    static let displayChoice = "displayChoice" // builtin, main
    static let hudHideLabel = "hudHideLabel"
    static let soundIcon = "soundIcon" // symbol, device
    static let idleDuration = "idleDuration"
    static let hideWhenSourceFront = "hideWhenSourceFront"
    static let hideTitleExtras = "hideTitleExtras"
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
    static let focusSleepSound = "focusSleepSound"
    static let focusReplaceWaveform = "focusReplaceWaveform"
    static let focusShowName = "focusShowName"
    static let lockIcon = "lockIcon"
    /// Ton beim Sperren und beim Entsperren (wie Alcoves „playSoundOnLock“ / „playSoundOnUnlock“)
    static let lockSound = "lockSound"
    static let unlockSound = "unlockSound"
    static let volumeDuration = "volumeDuration"
    static let brightnessDuration = "brightnessDuration"
    static let enableCalendar = "enableCalendar"
    static let calendarPeek = "calendarPeek"
    static let timeBeforeEvent = "timeBeforeEvent"
    static let useCalendarColor = "useCalendarColor"
    static let idleActivity = "idleActivity" // calendar, none
    static let hideInMissionControl = "hideInMissionControl"
    static let hideWhileGaming = "hideWhileGaming"
    static let hideBatteryLabel = "hideBatteryLabel"
    static let volumeStyle = "volumeStyle" // white, accent, decibel
    static let brightnessStyle = "brightnessStyle" // white, accent, stylized
    static let showRemainingTime = "showRemainingTime"
    static let swipeToDismiss = "swipeToDismiss"
    static let calendarSound = "calendarSound"
    static let hourlyChime = "hourlyChime"
    // Kalender wie Alcove (Richard 10.12.2026)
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
    static let peekBefore = "calendarPeekBefore"
    static let peekStarting = "calendarPeekStarting"
    static let calendarPeekDuration = "calendarPeekDuration"
    static let peekColoredIndicator = "calendarPeekColored"

    // Now Playing
    static let enableNowPlaying = "enableNowPlaying"
    /// Mit zwei Fingern zur Seite wischen: zwischen den Funktionen der geöffneten Notch wechseln
    static let swipeToPage = "swipeToPage"
    /// Seiten der offenen Notch wechseln (Richard 09.12.2026): „vertikal“ wie Alcove (nach unten = nächste,
    /// nach oben = vorige, Notch dehnt sich mit, Wechsel beim Loslassen), „horizontal“ (zur Seite) oder „aus“
    static let seitenWechsel = "seitenWechsel"
    /// Bei vertikalem Seitenwechsel: zur Seite wischen wechselt den Song
    static let swipeToSkip = "swipeToSkip"
    /// Eigener Timer in der Notch (Seite zum Stellen, Live-Aktivität beim Laufen)
    static let timerAn = "timerAn"
    /// Downloads aus dem Browser in der Notch (wie AirDrop beim iPhone, Downloads.swift)
    static let downloadsAn = "downloadsAn"
    /// Ordner, deren Downloads die Notch zeigt (Liste von Pfaden); leer: der Ordner Downloads
    static let downloadOrdner = "downloadOrdner"
    /// Diagnoseprotokoll (Über Nische), standardmäßig aus
    static let diagnoseAn = "diagnoseAn"
    static let timerLetzteDauer = "timerLetzteDauer"
    /// Klingeln, wenn der Timer abläuft (Richard 09.12.2026): Ton ("" = stumm), Lautstärke 0…1,
    /// wiederholen bis gestoppt und wie lange höchstens (Sekunden)
    static let timerTon = "timerTon"
    static let timerLautstaerke = "timerLautstaerke"
    static let timerWiederholen = "timerWiederholen"
    static let timerKlingelDauer = "timerKlingelDauer"
    /// Aussehen des Einstellungsfensters: "system", "hell" oder "dunkel"
    static let artworkFlip = "artworkFlip"
    static let nowPlayingColor = "nowPlayingColor" // artwork, mono
    static let compactWaveform = "compactWaveform"
    static let liveWaveform = "liveWaveform"
    /// Beim Titelwechsel kurz den neuen Titel unter der Notch zeigen
    static let trackPeek = "trackPeek"

    // HUDs
    static let enableVolume = "enableVolume"
    static let enableBrightness = "enableBrightness"
    static let hudDuration = "hudDuration"
    static let hudShowPercentage = "hudShowPercentage"
    static let hudProgressStyle = "hudProgressStyle" // stylized, white, accent
    static let brightnessSpeed = "brightnessSpeed" // alt, wird nicht mehr gelesen
    /// Tempo der Animationen der Notch (Allgemein): "smooth" (weich, langsamer), "fast" (wie Alcove), "instant" (sehr flott, aber weich)
    static let animationTempo = "animationTempo"

    // KI
    static let aiEnabled = "aiEnabled"
    static let aiNotifyDone = "aiNotifyDone"
    static let aiNotifyWaiting = "aiNotifyWaiting"
    static let aiNotifyError = "aiNotifyError"
    static let aiNotifyWhenFront = "aiNotifyWhenFront"
    static let aiSound = "aiSound"
    static let aiAlertDuration = "aiAlertDuration"
    static let aiTonWartet = "aiTonWartet" // Name eines Systemtons, leer = aus (wie Threepoint)
    static let aiTonFertig = "aiTonFertig"
    static let aiTonFehler = "aiTonFehler"
    static let aiLinks = "aiLinks" // Inhalt des linken Flügels, siehe KISlotArt
    static let aiRechts = "aiRechts"
    static let aiLinksFarbe = "aiLinksFarbe" // standard, ki, weiss (siehe KISlotFarbe)
    static let aiRechtsFarbe = "aiRechtsFarbe"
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
    static let diktatAlleModelle = "diktatAlleModelle"
    static let diktatVerlaufGrenze = "diktatVerlaufGrenze"
    /// Kürzel für das Verlaufsfenster: „k:<Taste>:<Sondertasten>“ wie DiktatKuerzel, leer = aus
    static let diktatVerlaufTaste = "diktatVerlaufTaste"
    /// Mit der KI sprechen: eigenes Kürzel, der Text geht in den aktuellen Chat einer KI-App (siehe KIEingabe)
    static let kiSprechenAn = "kiSprechenAn"
    static let kiSprechenTaste = "kiSprechenTaste" // Form wie diktatTaste, Standard ⌃⌥
    static let kiSprechenZiel = "kiSprechenZiel" // t3, claude, chatgpt

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            expandOnHover: true,
            hoverDuration: 0.1,
            haptics: true,
            swipeToToggle: true,
            hideInFullscreen: true,
            showMenuBarIcon: true,
            forceSimulatedNotch: false,
            outlineMode: "auto",
            hideFromCapture: false,
            displayChoice: "builtin",
            hudHideLabel: false,
            soundIcon: "device",
            idleDuration: 3.0,
            hideWhenSourceFront: false,
            hideTitleExtras: false,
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
            focusSleepSound: false,
            focusReplaceWaveform: false,
            focusShowName: false,
            lockIcon: true,
            lockSound: false,
            unlockSound: true,
            volumeDuration: 1.5,
            brightnessDuration: 1.5,
            enableCalendar: true,
            calendarPeek: true,
            timeBeforeEvent: 15.0,
            useCalendarColor: true,
            idleActivity: "calendar",
            hideInMissionControl: true,
            hideWhileGaming: false,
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
            peekBefore: false,
            peekStarting: true,
            calendarPeekDuration: 4.0,
            peekColoredIndicator: true,
            enableNowPlaying: true,
            swipeToPage: true,
            seitenWechsel: "vertikal",
            swipeToSkip: true,
            timerAn: true,
            downloadsAn: true,
            timerTon: "Glass",
            timerLautstaerke: 1.0,
            timerWiederholen: true,
            timerKlingelDauer: 30.0,
            artworkFlip: true,
            nowPlayingColor: "artwork",
            compactWaveform: true,
            liveWaveform: true,
            trackPeek: true,
            enableVolume: true,
            enableBrightness: true,
            hudDuration: 1.5,
            hudShowPercentage: false,
            hudProgressStyle: "stylized",
            brightnessSpeed: "fast",
            animationTempo: "fast",
            aiEnabled: true,
            aiNotifyDone: true,
            aiNotifyWaiting: true,
            aiNotifyError: true,
            aiNotifyWhenFront: false,
            aiSound: false,
            aiAlertDuration: 6.0,
            aiTonWartet: "Pop",
            aiTonFertig: "Glass",
            aiTonFehler: "Basso",
            aiLinks: "symbol",
            aiRechts: "punkte",
            aiLinksFarbe: "standard",
            aiRechtsFarbe: "standard",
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
            diktatAlleModelle: false,
            diktatVerlaufGrenze: 50.0,
            kiSprechenAn: true,
            kiSprechenTaste: "m:786432",   // ⌃⌥
            kiSprechenZiel: "t3",
        ])
    }

    static func bool(_ k: String) -> Bool { UserDefaults.standard.bool(forKey: k) }
    static func double(_ k: String) -> Double { UserDefaults.standard.double(forKey: k) }
    static func string(_ k: String) -> String { UserDefaults.standard.string(forKey: k) ?? "" }
}
