# Changelog

## 1.0.7

- Click a sound banner to open the app that made the sound. A helper opens its main app; macOS system sounds open nothing.
- Keep BeepScout in the menu bar without a Dock or app-switcher icon. The Activity
  window remains available through Open BeepScout in the menu bar.
- Add a close button (×) to the sound banner to dismiss it before its timer ends.
- Start in the menu bar only at login; the window opens on a manual launch.

## 1.0.6

- Add Clear log to remove completed sessions while keeping active sessions and monitoring intact.
- Make sound notifications slimmer, with a smaller icon and a single-line layout.
- Show readable names for background audio helpers and services instead of only
  process IDs. Nested helpers include their owning app, such as
  “Visual Studio Code — Code Helper”.
- Label the macOS system-sound service explicitly. This identifies the service,
  not the original app that requested a system sound.
- Keep the process ID fallback when a process has exited or its metadata is unavailable.

## 1.0.5

- Fix missing app attribution when the Core Audio convenience API returns no
  devices: query process devices explicitly in the output scope.
- Add a live audio regression check that verifies a playing process produces a
  named event, and an error check for invalid process IDs.

## 1.0.4

- Detect system output directly with a private Core Audio tap, including brief
  sounds that process polling can miss. Samples are analyzed in memory; macOS
  System Audio Recording permission is required, and app attribution may be unavailable.
- Add an About page and refresh the activity and settings screens with a native macOS look.

## 1.0.3

- Keep audio monitoring alive after the last window closes.

## 1.0.2

- Keep BeepScout running in the menu bar when its window closes, and log
  lifecycle termination decisions.

## 1.0.1

- Add the BeepScout waveform app icon to the macOS bundle and refresh its
  Spotlight registration.
- Ignore output sessions without a routed device and describe detected sessions
  as active output rather than claiming sound is audible.
