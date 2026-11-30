# BeepScout

BeepScout is an independent, local-only macOS utility for detecting system output
sound and identifying its source app when macOS makes that available. It is inspired by the general
problem of mystery notification sounds and does not use code or assets from
other apps.

> **Disclaimer:** BeepScout is a hobby project, written with a lot of help
> from AI ("vibe coded"). It is free and comes with no warranty.

## What you need

| | |
| --- | --- |
| Mac | Apple silicon or Intel |
| macOS | 15 Sequoia or later. Only macOS 27 is tested. |
| Disk space | About 2 MB |

## Install

1. Download [`BeepScout.dmg`](https://github.com/MaurizioJJ/BeepScout/releases/latest/download/BeepScout.dmg)
   (all versions: [Releases page](https://github.com/MaurizioJJ/BeepScout/releases)), open
   it, and drag **BeepScout** into **Applications**.
2. Open it from Applications. macOS says it cannot check the app, because the
   app is not notarized by Apple. Click **Done**, then open **System Settings ›
   Privacy & Security**, scroll down, and click **Open Anyway**.
3. When macOS asks for **System Audio Recording**, click **Allow**. Without
   it, BeepScout hears nothing.
4. To start it at login: **System Settings › General › Login Items**, click
   **+** and choose BeepScout.

## Simple use

1. Leave BeepScout running. Its icon (a magnifier with sound bars) stays in
   the menu bar.
2. When your Mac makes a sound, a banner shows the app that played it.
3. Click the banner to open that app. Click **×** to close it.
4. Choose **Open BeepScout** in the menu-bar menu to see the full list of
   recent sounds.

## What it puts on your Mac

| Where | What | Size |
| --- | --- | --- |
| `/Applications/BeepScout.app` | The app | About 2 MB |
| `~/Library/Preferences/beep-scout.plist` | Your settings (banner duration) | Tiny |

No sound is saved or sent anywhere. The list of recent sounds lives only in
memory and is gone when you quit.

## Uninstall

1. Choose **Quit** in the menu-bar menu.
2. Drag **BeepScout** from Applications to the Bin.
3. Optional, in Terminal: `defaults delete beep-scout` removes its settings,
   and `tccutil reset AudioCapture io.github.mauriziojj.beepscout` removes the
   audio permission.

## Build from source

You need:

- macOS 15 or newer (the typed Core Audio process API requires macOS 15)
- Xcode Command Line Tools with Swift 6

From this directory:

```sh
swift run beep-scout
```

To create a signed, standalone app bundle for local installation, run:

```sh
./Scripts/package-app.sh
```

This writes `$TMPDIR/BeepScout.app`; set `BEEPSCOUT_OUTPUT_DIR` to choose another
staging folder. Its signature is ad hoc.
`BEEPSCOUT_DMG=1` also makes a disk image. The app preserves settings in the
`beep-scout` defaults domain when moving from `swift run` to the app bundle.

The activity window opens at launch, except at login, when BeepScout starts in the
menu bar only. Opening the app again (Finder, Spotlight) also shows the window. BeepScout appears only in the menu bar,
with no Dock or app-switcher icon. Choose **Open BeepScout** in the menu bar to
bring the window back.
The sidebar includes **Activity**, **Settings**, and **About**. Settings control
how long the sound banner remains visible (one to ten seconds; five seconds by
default). Close the window to keep monitoring from the menu bar; choose Quit from
the menu bar menu to stop BeepScout.

Use **Clear log** in Activity to remove completed sessions. Active sessions stay
visible and continue tracking normally. Sound banners use a compact, single-line layout. Click × on a
banner to close it before its timer ends.

**Click a banner to open the app that made the sound.** For a helper process,
such as *Google Chrome Helper*, BeepScout opens the main app (Google Chrome).
Apple apps such as Mail or Music open too. macOS system sounds open nothing. BeepScout cannot show *why* an app made a
sound: macOS tells it which process plays audio, but not the notification or
event behind it.

Run the lightweight core checks with:

```sh
swift run beep-scout-checks
```

With the installed app running, verify its menu-bar-only activation policy with:

```sh
swift Scripts/check-menu-bar.swift
```

To verify the Core Audio output-device query against a real playing process, run:

```sh
swift run beep-scout-checks --audio-integration-check
```

This plays a quiet test chime for up to one second and checks that its process
produces a named event on an output device. An available output device is required.

## Updates

The app checks the GitHub releases once a day. When a new version is available, the menu shows **Install Update**. Click the menu-bar icon for these controls:

- **Check for Updates** checks now and asks before it installs.
- **Update Automatically** installs new versions without asking. The app then restarts. It is off by default.

An update downloads the release DMG, checks that it holds this app with a valid signature, replaces the app in its folder, and restarts it. Only the downloaded app checks for updates. An app built from source does not.

Versions before 1.0.8 cannot update themselves. Install 1.0.8 by hand once.

## Permissions after an update

BeepScout is not signed with an Apple Developer ID. macOS links each
permission to the exact build, so it asks again after **every update**.
At the first launch of a new version, macOS asks for System Audio Recording.
Click **Allow**. If you missed the prompt, turn BeepScout on again in
System Settings › Privacy & Security › Screen & System Audio Recording.
Until you allow it, BeepScout detects no sound.

## Privacy and current limits

BeepScout analyzes system output samples in memory using a Core Audio tap and
correlates sound with Core Audio process state. macOS requires System Audio
Recording permission. Audio samples are not saved or transmitted. App attribution
may be unavailable for system sounds or processes macOS does not expose. Browser
tab names, searchable persistent history, filtering, and app focus controls are
not implemented.

Background processes use their executable name when macOS supplies no app name.
Helpers inside an app bundle also show the owning app. The macOS system-sound
service is labeled “macOS System Sounds (systemsoundserverd)”; this does not
identify which app originally requested the sound. If process metadata is
unavailable, the process ID remains visible.

To inspect name resolution for specific running process IDs:

```sh
swift run beep-scout-checks --process-name-check 1234 5678
```

## Support

BeepScout is free. If it helps you, you can buy me a coffee:

<a href='https://ko-fi.com/W2T22BGQGD' target='_blank'><img height='36' style='border:0px;height:36px;' src='https://storage.ko-fi.com/cdn/kofi6.png?v=6' border='0' alt='Buy Me a Coffee at ko-fi.com' /></a>

## License

MIT, Copyright (c) 2026 MaurizioJJ. See [LICENSE](LICENSE).
