<p align="center">
  <img src="bilder/symbol.png" width="128" alt="Nische">
</p>

<h1 align="center">Nische</h1>

<p align="center">
  Turns the notch of your MacBook into a display.<br>
  Music, volume, events, dictation and more, right where you are already looking.
</p>

<p align="center">
  <a href="../README.md">Deutsch</a> · <b>English</b>
</p>

<p align="center">
  <a href="https://github.com/Richard2007-21/Nische/releases/latest/download/Nische.dmg"><b>Download</b></a>
  &nbsp;·&nbsp;
  <a href="https://github.com/Richard2007-21/Nische/releases/latest">What’s new</a>
  &nbsp;·&nbsp;
  <a href="../Plugins.md">Writing plugins</a>
</p>

<p align="center">
  <a href="https://github.com/Richard2007-21/Nische/releases/latest"><img src="https://img.shields.io/github/v/release/Richard2007-21/Nische?label=Version&labelColor=0A84FF&color=2E3543" alt="Version"></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-2E3543?labelColor=5E5CE6" alt="macOS 26 or later">
  <img src="https://img.shields.io/badge/Apple%20Silicon-D97706" alt="Apple Silicon">
</p>

<p align="center">
  <img src="animationen/musik.gif" width="720" alt="Music starts: the cover on the left, the waveform on the right, briefly the title below. Under the pointer the notch opens into the player">
</p>

---

> [!NOTE]
> The app itself is in German only for now.

## How it works

Nische puts a black window exactly over the notch. As long as nothing happens, you don’t see it. When music plays, the cover sits on the left and a small waveform on the right. Move the pointer onto the notch or swipe down with two fingers, and it opens into a player.

Press the volume or brightness keys and the notch grows wider for a moment and shows the level, instead of the large macOS display in the middle of the screen. Events, the battery level, headphones and Focus announce themselves the same way.

## What it does

Nische shows the playing track with a player, replaces the volume and brightness displays, announces events and shows your day when opened, runs a timer, reports battery, headphones, Focus and downloads, and turns speech into text (entirely on your Mac). On top of that come the status of your AI chats and plugins that let you extend the notch yourself. There is no account and no tracking.

## Installation

1. [**Download Nische.dmg**](https://github.com/Richard2007-21/Nische/releases/latest/download/Nische.dmg) and open it.
2. Drag Nische onto the **Applications** folder in the window.
3. Open Nische from Applications.

Nische needs macOS 26 or later and a Mac with Apple Silicon. If the display has no notch, Nische draws one at the menu bar.

> [!NOTE]
> **A warning on first launch?** macOS shows this for every app that isn’t notarized through Apple’s paid developer program. It doesn’t mean anything harmful was found. The DMG is built by [GitHub Actions](https://github.com/Richard2007-21/Nische/actions) straight from this source code.
>
> To allow it once: close the message, then go to **System Settings → Privacy & Security → Open Anyway**.

On first launch Nische asks for the permissions each feature needs (Accessibility for the keys, Calendar, Microphone for dictation). After that Nische keeps itself up to date: it looks for a new version every few hours and installs it while the Mac isn’t being used. You can turn this off in Settings → About Nische.

## Features

All animations are real screen recordings; only the wallpaper and Nische were recorded, without the menu bar.

### Calendar

Shortly before an event the notch lets you know, and while it runs it shows how much time is left. You choose what appears on the left and right: name, time, time left or a ring. Opened, you see your day with the next events, and the weather on free days. If you like, Nische also tells you when it's time to leave, with travel time and a buffer.

<p align="center">
  <img src="animationen/kalender.gif" width="720" alt="The notch shows an event with the time left and opens into the day overview">
</p>

### AI status

While your AI works in T3 Code or Claude Code, three dots in the notch show whether it is thinking, using a tool, waiting for you or done. Opened, you see all chats with model and state, plus your session and weekly limit. If music or a timer runs at the same time, the notch shows both.

<p align="center">
  <img src="animationen/ki.gif" width="720" alt="The notch shows that an AI is working and done, and opens into the list of chats with session and weekly limit">
</p>

### Timer

Set the duration on the ruler, then the notch counts down: on the left a clock that shows how far along the timer is, on the right the time left, in minutes only if you prefer. At the end it rings with a sound of your choice, or pauses your music instead. For longer work there is a Pomodoro timer with breaks and sessions.

<p align="center">
  <img src="animationen/timer.gif" width="720" alt="A timer is set on the ruler and started, the notch counts down and rings at the end">
</p>

### And much more

<p align="center">
  <img src="animationen/meldungen.gif" width="720" alt="The notch during dictation with microphone and level, then it shows the Focus and a download with ring and checkmark">
</p>

* **Dictation:** press a key, speak, and the text appears at the cursor. Recognition runs entirely on your Mac; if you like, the text goes straight to your AI.
* **Volume and brightness:** a slim display in the notch instead of the large one macOS puts in the middle of the screen.
* **Battery and headphones:** charging, low battery and Low Power Mode, connected AirPods with their battery level.
* **Focus:** icon and name whenever you turn a Focus on or off.
* **Downloads:** a ring that fills up, like AirDrop on the iPhone; one click shows the file in Finder.
* **Shelf:** drag files onto the notch, collect them there, share them, send them with AirDrop or move them into folders.
* **Two features side by side:** when two things run at once, the notch shows both, small and opened.
* **Lock screen and clipboard:** sounds when locking, a short note when copying.
* **Plugins:** extend the notch yourself, for example with live scores or a lesson timer. A guide for an AI is included.

Everything can be turned on, off and adjusted in Settings.

<p align="center">
  <img src="bilder/einstellungen.jpg" width="70%" alt="The Settings window on the General page">
</p>

## All features

<details>
<summary><b>Show every feature</b></summary>


**Notch**
* Opens on hover (with an adjustable delay) or with a swipe down; a swipe up hides the current activity
* Hides in full screen and in Mission Control, optionally also in screen recordings
* Light outline on dark backgrounds: automatic, always or never
* A light tap on the trackpad when it opens and at the ends of sliders
* On the built-in display or the main display; without a real notch Nische draws one at the menu bar

**Now Playing**
* Cover, title and waveform; opened, a player with progress, back, pause, next and a favorite star for Apple Music
* Choose the source: whatever macOS reports, Apple Music, Spotify or one specific app
* Color of waveform and progress bar separately: monochrome, colored or a gradient from the cover
* A new track appears briefly below the notch; swipe sideways to change tracks
* Optionally a waveform that moves with the sound

**Sound and display**
* Its own display for volume and brightness instead of the one from macOS, with a bar in white, accent color or glow, a percentage and a name
* For volume, optionally the icon of the device (AirPods, headphones, speakers)

**Calendar**
* Announces events ahead of time and shows them while they run; you choose what stands on the left and right (name, time, time left, ring)
* Opened: your day with the next events, a month view, the weather on empty days; a click opens the event in Calendar
* “Time to leave” with travel time, buffer and sound; an hourly chime
* Turn individual calendars on and off

**Timer**
* Set the duration on a ruler, the rest runs in the notch
* Choose the ringtone, also your own, or pause playback instead

**Notices**
* Battery: charging, low battery (threshold and sound of your choice), Low Power Mode
* Headphones: connecting, with a matching icon per device and the battery level
* Focus: icon and name when it turns on and off
* Downloads from the browser with a ring that fills; opened, a list with stop, a click shows the file in the Finder
* Sounds when locking and unlocking

**Dictation**
* Press the shortcut, speak, the text lands at the cursor (default: hold or tap Fn)
* Recognition runs entirely on the Mac; you download speech models in Settings, also your own by link
* Language automatic or fixed, a history of texts, the Mac’s sound muted while recording
* Talk to your AI: a shortcut of its own, the text goes into the open chat

**AI status**
* Shows whether your AI is thinking, using a tool, waiting or done, as three dots in the notch
* Reads the logs of T3 Code and Claude Code on your Mac for that
* Left and right side adjustable separately: icon, model, animation, limits, working time
* Sounds for waiting, done, error and limit

**Plugins**
* Small add-ons in JavaScript with fixed areas: left, right, a line below and an opened view
* Install with a double-click on a `.nische` file; permissions (network, programs, clipboard) are shown first
* Two examples are included (kitchen timer, system load). How to write your own: [Plugins.md](../Plugins.md) (German)

</details>

## Controls

<details>
<summary><b>Show gestures and keys</b></summary>


| Input | Effect |
|---|---|
| Pointer on the notch | Opens it (delay in Settings → General) |
| Swipe down with two fingers | Opens the notch |
| Swipe up with two fingers | Hides the current activity |
| Swipe sideways | Next or previous track; in the timer it changes the duration |
| Right-click the notch | Menu with Settings and Quit |
| Volume and brightness keys | Show the level in the notch |
| `Fn` | Start and stop dictation (change it in Settings → Dictation) |
| `⌃⌥` | Talk to your AI (change it in Settings → AI status) |
| `↩`, `esc` | While recording: transcribe, discard |
| `⌘,` | Settings |

</details>

## Privacy

Nische collects no data and sends nothing about you. Settings, dictation history, speech models and plugins live only on your Mac in `~/Library/Application Support/Nische`. Dictation turns your voice into text on the Mac; the audio never leaves it.

Nische goes online only for this: to GitHub for updates (you can turn this off), to Open-Meteo for the weather on empty days (with your approximate location, if you turn it on), to Apple Maps for the travel time to an event, to Hugging Face when you download a speech model, and wherever a plugin wants to go that you allowed network access.

<details>
<summary><b>Diagnostic log (off by default)</b></summary>

In Settings → About Nische you can turn on a diagnostic log, after a notice explaining what it records. It stays in `~/Library/Logs/Nische` on your Mac and is never sent anywhere. Only “Save Log” creates a text file, which you can pass on yourself. Turning it off deletes the log.

</details>

## For developers

<details>
<summary><b>Build it yourself and project layout</b></summary>

### Build it yourself

```bash
git clone https://github.com/Richard2007-21/Nische.git
cd Nische
./build.sh                       # builds ~/Applications/Nische.app
NISCHE_DMG=build ./build.sh      # builds build/Nische.app and build/Nische.dmg
```

Building requires Xcode 26 or later. Every push to `main` builds the app, launches it as a test and publishes the DMG in the release of the version in [`Resources/VERSION`](../Resources/VERSION). With the repository secrets `NISCHE_SIGNING_P12` and `NISCHE_SIGNING_PASSWORD`, releases are signed with a fixed certificate, so macOS keeps permissions such as Accessibility across updates; without them they are signed ad hoc ([`werkzeug/signieren.sh`](../werkzeug/signieren.sh)).

An app you built yourself updates from the project folder (git pull and rebuild); one from the DMG downloads the latest release. Both live in [`Aktualisieren.swift`](../Sources/Nische/Aktualisieren.swift).

### Layout

* `Sources/Nische`: the app (Swift, SwiftUI and AppKit), with the folders `Diktat`, `KI`, `Plugins` and `Timer`
* `Plugins`: example plugins that are copied into the app; the interface is described in [Plugins.md](../Plugins.md)
* `Vendor/mediaremote-adapter`: reads Now Playing from macOS
* `Vendor/transcribe`: speech engine for dictation as prebuilt libraries; rebuild with `Vendor/transcribe/bauen.sh` (needs uv)
* `dmg`: the DMG’s installer window
* Checking pictures without a screen recording: `Nische --render <folder>`

</details>

## Thanks

Nische uses these projects:

* [**transcribe.cpp**](https://github.com/handy-computer/transcribe.cpp) (MIT): engine for dictation.
* [**mediaremote-adapter**](https://github.com/ungive/mediaremote-adapter) (BSD-3): Now Playing from macOS.
* [**Open-Meteo**](https://open-meteo.com): weather data.

The licenses of the bundled third-party code are in [`Vendor/mediaremote-adapter/LICENSE`](../Vendor/mediaremote-adapter/LICENSE), [`Vendor/transcribe/LICENSE`](../Vendor/transcribe/LICENSE) and [`Vendor/transcribe/THIRD-PARTY-LICENSES.md`](../Vendor/transcribe/THIRD-PARTY-LICENSES.md). Nische is an independent project and not affiliated with any of these projects.
