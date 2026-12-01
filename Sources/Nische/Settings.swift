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
    static let contrastOutline = "contrastOutline"
    static let hideFromCapture = "hideFromCapture"
    static let displayChoice = "displayChoice" // builtin, main
    static let hudHideLabel = "hudHideLabel"
    static let soundIcon = "soundIcon" // symbol, device
    static let idleDuration = "idleDuration"
    static let hideWhenSourceFront = "hideWhenSourceFront"
    static let hideTitleExtras = "hideTitleExtras"
    static let extraControl = "extraControl" // none, shuffle, repeat, copy
    static let notchWidthAdjust = "notchWidthAdjust"
    static let notchHeightAdjust = "notchHeightAdjust"

    // Now Playing
    static let enableNowPlaying = "enableNowPlaying"
    static let swipeToSkip = "swipeToSkip"
    static let artworkFlip = "artworkFlip"
    static let nowPlayingColor = "nowPlayingColor" // artwork, mono
    static let compactWaveform = "compactWaveform"

    // HUDs
    static let enableVolume = "enableVolume"
    static let enableBrightness = "enableBrightness"
    static let hudDuration = "hudDuration"
    static let hudShowPercentage = "hudShowPercentage"
    static let hudProgressStyle = "hudProgressStyle" // stylized, white, accent
    static let brightnessSpeed = "brightnessSpeed" // instant, fast, smooth

    // KI
    static let aiEnabled = "aiEnabled"
    static let aiNotifyDone = "aiNotifyDone"
    static let aiNotifyWaiting = "aiNotifyWaiting"
    static let aiNotifyError = "aiNotifyError"
    static let aiNotifyWhenFront = "aiNotifyWhenFront"
    static let aiSound = "aiSound"
    static let aiAlertDuration = "aiAlertDuration"
    static let aiKeepAwake = "aiKeepAwake"
    static let aiChatApps = "aiChatApps"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            expandOnHover: true,
            hoverDuration: 0.3,
            haptics: true,
            swipeToToggle: true,
            hideInFullscreen: true,
            showMenuBarIcon: true,
            forceSimulatedNotch: false,
            contrastOutline: true,
            hideFromCapture: false,
            displayChoice: "builtin",
            hudHideLabel: false,
            soundIcon: "device",
            idleDuration: 3.0,
            hideWhenSourceFront: false,
            hideTitleExtras: false,
            extraControl: "none",
            notchWidthAdjust: 0.0,
            notchHeightAdjust: 0.0,
            enableNowPlaying: true,
            swipeToSkip: true,
            artworkFlip: true,
            nowPlayingColor: "mono",
            compactWaveform: true,
            enableVolume: true,
            enableBrightness: true,
            hudDuration: 1.5,
            hudShowPercentage: false,
            hudProgressStyle: "stylized",
            brightnessSpeed: "fast",
            aiEnabled: true,
            aiNotifyDone: true,
            aiNotifyWaiting: true,
            aiNotifyError: true,
            aiNotifyWhenFront: false,
            aiSound: false,
            aiAlertDuration: 6.0,
            aiKeepAwake: false,
            aiChatApps: true,
        ])
    }

    static func bool(_ k: String) -> Bool { UserDefaults.standard.bool(forKey: k) }
    static func double(_ k: String) -> Double { UserDefaults.standard.double(forKey: k) }
    static func string(_ k: String) -> String { UserDefaults.standard.string(forKey: k) ?? "" }
}
