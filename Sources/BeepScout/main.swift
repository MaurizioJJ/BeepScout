import AppKit
import BeepScoutCore
import Combine
import CoreAudio
import OSLog
import SwiftUI

@MainActor
final class BeepScoutApp: NSObject, NSApplicationDelegate, ObservableObject {
  @Published private(set) var events: [AudioActivityEvent] = []
  @Published private(set) var error: String?
  @Published private(set) var captureError: String?
  @Published private(set) var isCapturingOutput = false
  @Published var bannerDurationSeconds = BannerDurationSetting.defaultSeconds {
    didSet { BannerDurationSetting.save(bannerDurationSeconds, to: Self.preferences) }
  }

  private static let preferences = UserDefaults(suiteName: "beep-scout") ?? .standard
  private let lifecycleLogger = Logger(
    subsystem: "io.github.mauriziojj.beepscout", category: "lifecycle")
  private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  private var timer: Timer?
  private var window: NSWindow?
  private var tracker = AudioActivityTracker()
  private var soundMonitor: SystemOutputSoundMonitor?
  private var tapEvents: [AudioActivityEvent] = []
  private var activeTapEventID: UUID?
  /// Display names of the processes with active output, by PID.
  private var names: [Int32: String] = [:]
  /// Set when the tap has delivered sound at least once since launch.
  private var tapHeardSound = false
  /// When apps started to show active output while the tap stayed silent.
  private var silentSince: Date?
  static let repository = URL(string: "https://github.com/MaurizioJJ/BeepScout")!

  override init() {
    super.init()
    bannerDurationSeconds = BannerDurationSetting.load(from: Self.preferences)
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    ProcessInfo.processInfo.automaticTerminationSupportEnabled = true
    ProcessInfo.processInfo.disableAutomaticTermination(
      "BeepScout must keep monitoring audio while its window is closed")
    NSApp.setActivationPolicy(.accessory)
    // A fixed name lets menu-bar managers remember the item's place.
    statusItem.autosaveName = "BeepScoutStatusItem"
    statusItem.button?.image = MenuBarGlyph.image()
    statusItem.button?.toolTip = "BeepScout — find which app is making sound"

    let menu = NSMenu()
    let openItem = menu.addItem(
      withTitle: "Open BeepScout", action: #selector(showWindow), keyEquivalent: "")
    openItem.target = self
    let helpItem = menu.addItem(
      withTitle: "BeepScout Help", action: #selector(openHelp), keyEquivalent: "")
    helpItem.target = self
    menu.addItem(.separator())
    Updater.shared.addMenuItems(to: menu)
    if Updater.shared.isEnabled { menu.addItem(.separator()) }
    let quitItem = menu.addItem(
      withTitle: "Quit BeepScout", action: #selector(quit), keyEquivalent: "q")
    quitItem.target = self
    statusItem.menu = menu
    Updater.shared.start()

    let soundMonitor = SystemOutputSoundMonitor(
      onSoundStarted: { [weak self] in
        Task { @MainActor in self?.outputSoundStarted() }
      },
      onSoundEnded: { [weak self] in
        Task { @MainActor in self?.outputSoundEnded() }
      })
    do {
      try soundMonitor.start()
      self.soundMonitor = soundMonitor
      isCapturingOutput = true
    } catch {
      captureError =
        "System audio capture is unavailable. Allow BeepScout under System Settings → Privacy & Security → Screen & System Audio Recording. (\(error.localizedDescription))"
      lifecycleLogger.error(
        "System audio tap failed: \(error.localizedDescription, privacy: .public)")
    }

    timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.refresh() }
    }
    refresh()
    // At login, start in the menu bar only.
    if !launchedAtLogin { showWindow() }
  }

  private var launchedAtLogin = false

  func applicationWillFinishLaunching(_ notification: Notification) {
    // macOS does not always send the login-item Apple event, so a launch
    // within two minutes of the console login also counts.
    let event = NSAppleEventManager.shared().currentAppleEvent
    launchedAtLogin =
      (event?.eventID == kAEOpenApplication
        && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue
          == keyAELaunchedAsLogInItem)
      || Self.secondsSinceConsoleLogin().map { $0 < 120 } == true
  }

  /// Seconds since this user's latest console login, from the utmpx log.
  private static func secondsSinceConsoleLogin() -> TimeInterval? {
    setutxent()
    defer { endutxent() }
    var login: TimeInterval?
    while let entry = getutxent()?.pointee {
      guard entry.ut_type == USER_PROCESS else { continue }
      let line = withUnsafeBytes(of: entry.ut_line) {
        String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
      }
      let user = withUnsafeBytes(of: entry.ut_user) {
        String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
      }
      guard line == "console", user == NSUserName() else { continue }
      login = max(login ?? 0, TimeInterval(entry.ut_tv.tv_sec))
    }
    return login.map { Date().timeIntervalSince1970 - $0 }
  }

  /// Opening the app again (Finder, Spotlight) shows the window.
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if !flag { showWindow() }
    return true
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    lifecycleLogger.info("Keeping menu bar app running after its window closes")
    return false
  }

  func applicationWillTerminate(_ notification: Notification) {
    lifecycleLogger.info("Application is terminating")
    timer?.invalidate()
    soundMonitor?.stop()
  }

  func refresh() {
    do {
      let processes = try AudioHardwareSystem.shared.processes
      // Only processes with active output matter, so names and devices are
      // read for those only. A process that exits during the scan is skipped.
      let snapshots = processes.compactMap { process -> AudioProcessSnapshot? in
        guard (try? process.isRunningOutput) == true, let pid = try? process.pid, pid > 0,
          let devices = try? CoreAudioProcessOutput.deviceIDs(for: process.id).map({
            try AudioHardwareDevice(id: $0).name
          })
        else { return nil }
        let name = names[pid] ?? AudioProcessName.resolve(processID: pid)
        names[pid] = name
        return AudioProcessSnapshot(
          processID: pid, bundleID: try? process.bundleID, name: name, deviceNames: devices,
          isOutputActive: true)
      }
      names = names.filter { pid, _ in snapshots.contains { $0.processID == pid } }
      checkCapturePermission(outputActive: !snapshots.isEmpty)
      let started = tracker.update(snapshots, at: Date())
      updateVisibleEvents()
      error = nil
      for event in started { showToast(for: event) }
    } catch {
      self.error = "Core Audio could not be queried: \(error.localizedDescription)"
    }
  }

  /// macOS does not report a refused audio permission: the tap then
  /// delivers silence. If apps play for 10 s and the tap hears nothing,
  /// tell the user how to allow it.
  private func checkCapturePermission(outputActive: Bool) {
    guard isCapturingOutput, !tapHeardSound, outputActive else {
      silentSince = nil
      return
    }
    let since = silentSince ?? Date()
    silentSince = since
    if Date().timeIntervalSince(since) >= 10, captureError == nil {
      captureError =
        "Apps are playing sound, but BeepScout receives none. If the system volume is not muted, allow BeepScout under System Settings → Privacy & Security → Screen & System Audio Recording (System Audio Recording Only), then quit and reopen BeepScout."
    }
  }

  private func outputSoundStarted() {
    tapHeardSound = true
    captureError = nil
    refresh()
    guard !tracker.events.contains(where: { $0.endedAt == nil }) else { return }

    let event = AudioActivityEvent(
      processID: -1, bundleID: nil, name: "Unattributed output sound",
      deviceNames: [], startedAt: Date())
    tapEvents.insert(event, at: 0)
    if tapEvents.count > 200 { tapEvents.removeLast(tapEvents.count - 200) }
    activeTapEventID = event.id
    updateVisibleEvents()
    showToast(for: event)
  }

  func clearLog() {
    tracker.clearHistory()
    tapEvents.removeAll { $0.endedAt != nil }
    updateVisibleEvents()
  }

  private func outputSoundEnded() {
    guard let activeTapEventID,
      let index = tapEvents.firstIndex(where: { $0.id == activeTapEventID })
    else { return }
    tapEvents[index].endedAt = Date()
    self.activeTapEventID = nil
    updateVisibleEvents()
  }

  private func updateVisibleEvents() {
    let sorted = (tracker.events + tapEvents).sorted { $0.startedAt > $1.startedAt }
    if sorted != events { events = sorted }
  }

  @objc private func showWindow() {
    if window == nil {
      let host = NSHostingController(rootView: BeepScoutWindow(app: self))
      let window = NSWindow(contentViewController: host)
      window.title = "BeepScout"
      window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
      window.setContentSize(NSSize(width: 980, height: 680))
      window.minSize = NSSize(width: 820, height: 560)
      window.center()
      window.isReleasedWhenClosed = false
      self.window = window
    }
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
    refresh()
  }

  @objc func openHelp() { NSWorkspace.shared.open(Self.repository) }

  @objc private func quit() {
    lifecycleLogger.info("Quit requested from the menu bar menu")
    NSApp.terminate(nil)
  }

  private func showToast(for event: AudioActivityEvent) {
    let panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 420, height: 48),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = .floating
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
    panel.isReleasedWhenClosed = false
    let icon = NSRunningApplication(processIdentifier: pid_t(event.processID))?.icon
    // Resolved now: a short sound's process may be gone by the time of the click.
    let source = AudioProcessName.owningApp(
      executablePath: AudioProcessName.executablePath(processID: event.processID))
    panel.contentView = NSHostingView(
      rootView: ToastView(
        name: event.name, icon: icon, device: event.deviceNames.first,
        // Weak: the panel owns this view. The timer below keeps the panel
        // alive until it closes, then the panel is freed.
        onOpen: source.map { url in
          { [weak panel] in
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            panel?.close()
          }
        },
        onClose: { [weak panel] in panel?.close() }))
    let visible = NSScreen.main?.visibleFrame ?? .zero
    panel.setFrameOrigin(NSPoint(x: visible.maxX - 440, y: visible.maxY - 64))
    panel.orderFrontRegardless()
    let displaySeconds = TimeInterval(bannerDurationSeconds)
    DispatchQueue.main.asyncAfter(deadline: .now() + displaySeconds) { panel.close() }
  }
}

private enum WindowSection: String, CaseIterable, Identifiable {
  case activity
  case settings
  case about

  var id: Self { self }
  var title: String {
    switch self {
    case .activity: "Activity"
    case .settings: "Settings"
    case .about: "About"
    }
  }

  var symbol: String {
    switch self {
    case .activity: "waveform"
    case .settings: "gearshape"
    case .about: "info.circle"
    }
  }
}

private struct BeepScoutWindow: View {
  @ObservedObject var app: BeepScoutApp
  @State private var selection: WindowSection? = .activity

  var body: some View {
    NavigationSplitView {
      List(selection: $selection) {
        ForEach(WindowSection.allCases) { section in
          Label(section.title, systemImage: section.symbol)
            .tag(section)
        }
      }
      .listStyle(.sidebar)
      .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 240)
    } detail: {
      Group {
        switch selection ?? .activity {
        case .activity:
          ActivityPage(app: app)
        case .settings:
          SettingsPage(app: app)
        case .about:
          AboutPage()
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Color(nsColor: .windowBackgroundColor))
      .navigationTitle((selection ?? .activity).title)
    }
    .navigationSplitViewStyle(.balanced)
    .tint(.accentColor)
    .frame(minWidth: 820, minHeight: 560)
  }
}

private struct ActivityPage: View {
  @ObservedObject var app: BeepScoutApp

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .center) {
        VStack(alignment: .leading, spacing: 6) {
          Text("Audio activity")
            .font(.largeTitle.weight(.semibold))
          Text("See which apps are sending audio to your devices.")
            .foregroundStyle(.secondary)
        }
        Spacer()
        HStack(spacing: 10) {
          MonitoringBadge(isCapturingOutput: app.isCapturingOutput)
          Button(action: app.clearLog) {
            Label("Clear log", systemImage: "trash")
          }
          .buttonStyle(.bordered)
          .disabled(!app.events.contains { $0.endedAt != nil })
          .help("Clear completed sessions. Active sessions remain visible.")
          .accessibilityIdentifier("clear-log")
          Button(action: app.refresh) {
            Image(systemName: "arrow.clockwise")
          }
          .buttonStyle(.bordered)
          .help("Refresh audio activity")
        }
      }
      .padding(.horizontal, 30)
      .padding(.top, 28)
      .padding(.bottom, 22)

      HStack(spacing: 12) {
        ActivitySummaryCard(
          title: "Active now",
          value: "\(app.events.filter { $0.endedAt == nil }.count)",
          symbol: "waveform",
          tint: .green)
        ActivitySummaryCard(
          title: "Recent sessions",
          value: "\(app.events.count)",
          symbol: "clock.arrow.circlepath",
          tint: .blue)
      }
      .padding(.horizontal, 30)
      .padding(.bottom, 20)

      if let error = app.error {
        HStack(alignment: .top, spacing: 10) {
          Image(systemName: "exclamationmark.triangle.fill")
            .foregroundStyle(.orange)
          Text(error)
            .font(.callout)
            .foregroundStyle(.primary)
          Spacer(minLength: 0)
          Button(action: app.refresh) {
            Image(systemName: "arrow.clockwise")
          }
          .buttonStyle(.borderless)
          .help("Try again")
        }
        .padding(14)
        .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 30)
        .padding(.bottom, 14)
      }

      if let captureError = app.captureError {
        HStack(alignment: .top, spacing: 10) {
          Image(systemName: "waveform.slash").foregroundStyle(.orange)
          Text(captureError).font(.callout).foregroundStyle(.primary)
          Spacer(minLength: 0)
        }
        .padding(14)
        .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 30)
        .padding(.bottom, 14)
      }

      if app.events.isEmpty {
        ContentUnavailableView(
          "Nothing playing right now", systemImage: "waveform",
          description: Text(
            "When BeepScout detects sound on system output, you’ll see it here. App and device details appear when macOS can identify them."
          )
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        List(app.events) { event in
          AudioEventRow(event: event)
        }
        .listStyle(.inset(alternatesRowBackgrounds: true))
        .scrollContentBackground(.hidden)
      }

      Label(
        "Analyzed in memory on this Mac · Never saved or sent",
        systemImage: "lock.shield"
      )
      .font(.callout)
      .foregroundStyle(.secondary)
      .padding(.horizontal, 30)
      .padding(.vertical, 18)
    }
    .background(Color(nsColor: .windowBackgroundColor))
  }
}

private struct MonitoringBadge: View {
  let isCapturingOutput: Bool

  var body: some View {
    Label(
      isCapturingOutput ? "Monitoring output" : "Capture unavailable",
      systemImage: isCapturingOutput ? "waveform.circle.fill" : "waveform.slash"
    )
    .font(.subheadline.weight(.medium))
    .foregroundStyle(isCapturingOutput ? .green : .orange)
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
    .background((isCapturingOutput ? Color.green : Color.orange).opacity(0.1), in: Capsule())
  }
}

private struct ActivitySummaryCard: View {
  let title: String
  let value: String
  let symbol: String
  let tint: Color

  var body: some View {
    HStack(spacing: 14) {
      Image(systemName: symbol)
        .font(.title3.weight(.semibold))
        .foregroundStyle(tint)
        .frame(width: 42, height: 42)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
      VStack(alignment: .leading, spacing: 3) {
        Text(title)
          .font(.subheadline)
          .foregroundStyle(.secondary)
        Text(value)
          .font(.title2.weight(.semibold).monospacedDigit())
      }
      Spacer(minLength: 0)
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    .overlay {
      RoundedRectangle(cornerRadius: 16)
        .strokeBorder(.quaternary, lineWidth: 1)
    }
  }
}

private struct AudioEventRow: View {
  let event: AudioActivityEvent

  var body: some View {
    HStack(spacing: 12) {
      if let icon = NSRunningApplication(processIdentifier: pid_t(event.processID))?.icon {
        Image(nsImage: icon)
          .resizable()
          .aspectRatio(contentMode: .fit)
          .frame(width: 38, height: 38)
          .clipShape(RoundedRectangle(cornerRadius: 9))
      } else {
        Image(systemName: "app.fill")
          .font(.title2)
          .foregroundStyle(.secondary)
          .frame(width: 38, height: 38)
      }
      VStack(alignment: .leading, spacing: 4) {
        Text(event.name).font(.headline)
        Text(event.deviceNames.isEmpty ? "Audio output" : event.deviceNames.joined(separator: ", "))
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }
      Spacer()
      VStack(alignment: .trailing, spacing: 4) {
        Text(event.startedAt, style: .time)
          .foregroundStyle(.secondary)
        if event.endedAt == nil {
          Label("Active", systemImage: "waveform")
            .font(.caption.weight(.medium))
            .foregroundStyle(.green)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(.green.opacity(0.1), in: Capsule())
        }
      }
    }
    .padding(.vertical, 7)
  }
}

private struct SettingsPage: View {
  @ObservedObject var app: BeepScoutApp

  private var duration: Binding<Double> {
    Binding(
      get: { Double(app.bannerDurationSeconds) },
      set: { app.bannerDurationSeconds = Int($0.rounded()) })
  }

  var body: some View {
    Form {
      Section {
        VStack(alignment: .leading, spacing: 12) {
          HStack(alignment: .firstTextBaseline) {
            Text("Banner duration")
            Spacer()
            Text("\(app.bannerDurationSeconds) seconds")
              .foregroundStyle(.secondary)
              .monospacedDigit()
          }
          Slider(value: duration, in: 1...10, step: 1)
            .accessibilityLabel("Banner duration in seconds")
          HStack {
            Text("1 second")
            Spacer()
            Text("10 seconds")
          }
          .font(.caption)
          .foregroundStyle(.tertiary)
          Text("Choose how long the app name banner stays visible after sound starts.")
            .font(.callout)
            .foregroundStyle(.secondary)
        }
      } header: {
        Label("Sound alerts", systemImage: "bell.badge")
      }

      Section {
        Label(
          "Output samples are analyzed in memory and never saved or sent.",
          systemImage: "lock.shield")
        Label("macOS System Audio Recording access is required.", systemImage: "waveform")
      } header: {
        Label("Privacy", systemImage: "hand.raised")
      }

      Section {
        Text(
          "A system audio tap detects brief sounds. BeepScout matches sounds to active apps when possible; macOS may not provide an app source for system sounds."
        )
        .foregroundStyle(.secondary)
      } header: {
        Label("Detection", systemImage: "waveform.path")
      }
    }
    .formStyle(.grouped)
    .scrollContentBackground(.hidden)
    .padding(.horizontal, 28)
    .padding(.top, 18)
    .frame(maxWidth: 760, maxHeight: .infinity, alignment: .topLeading)
    .background(Color(nsColor: .windowBackgroundColor))
  }
}

private struct AboutPage: View {
  private var version: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
  }

  var body: some View {
    ScrollView {
      VStack(spacing: 26) {
        VStack(spacing: 18) {
          AboutArtwork()
            .frame(width: 112, height: 112)
          VStack(spacing: 6) {
            Text("BeepScout")
              .font(.system(size: 30, weight: .bold, design: .rounded))
            Text("Know which app just made a sound.")
              .font(.title3)
              .foregroundStyle(.secondary)
          }
          Text("Version \(version)")
            .font(.callout.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 24)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .overlay {
          RoundedRectangle(cornerRadius: 24)
            .strokeBorder(.quaternary, lineWidth: 1)
        }

        HStack(alignment: .top, spacing: 14) {
          AboutFeatureCard(
            title: "Local to your Mac",
            detail: "System output is analyzed in memory and never saved or transmitted.",
            symbol: "lock.shield",
            tint: .green)
          AboutFeatureCard(
            title: "Always on hand",
            detail: "Close this window and keep monitoring from the menu bar.",
            symbol: "menubar.rectangle",
            tint: .blue)
          AboutFeatureCard(
            title: "Clear attribution",
            detail: "See the source app when macOS can identify it.",
            symbol: "waveform",
            tint: .purple)
        }

        VStack(spacing: 8) {
          Text("A small utility for the mystery sounds.")
            .font(.headline)
          Text(
            "BeepScout checks local Core Audio process state. An active output session doesn’t always mean audible sound is playing."
          )
          .font(.callout)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 600)
        .padding(.top, 2)

        VStack(spacing: 6) {
          Text("© 2026 MaurizioJJ · MIT License · Provided as is, without warranty.")
            .font(.caption)
            .foregroundStyle(.secondary)
          Link("? Help and source code", destination: BeepScoutApp.repository)
            .font(.callout)
        }
      }
      .frame(maxWidth: 820)
      .padding(30)
      .frame(maxWidth: .infinity)
    }
    .scrollContentBackground(.hidden)
    .background(Color(nsColor: .windowBackgroundColor))
  }
}

private struct AboutArtwork: View {
  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 28, style: .continuous)
        .fill(
          LinearGradient(
            colors: [Color.blue, Color.indigo, Color.purple],
            startPoint: .topLeading,
            endPoint: .bottomTrailing))
      Circle()
        .fill(.white.opacity(0.12))
        .frame(width: 74, height: 74)
        .offset(x: 34, y: -34)
      Image(systemName: "waveform")
        .font(.system(size: 52, weight: .medium))
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
    }
    .overlay {
      RoundedRectangle(cornerRadius: 28, style: .continuous)
        .strokeBorder(.white.opacity(0.35), lineWidth: 1)
    }
    .shadow(color: .indigo.opacity(0.22), radius: 18, y: 8)
    .accessibilityLabel("BeepScout waveform icon")
  }
}

private struct AboutFeatureCard: View {
  let title: String
  let detail: String
  let symbol: String
  let tint: Color

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Image(systemName: symbol)
        .font(.title2)
        .foregroundStyle(tint)
        .frame(width: 42, height: 42)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
      Text(title)
        .font(.headline)
      Text(detail)
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
    }
    .padding(16)
    .frame(maxWidth: .infinity, minHeight: 154, alignment: .topLeading)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    .overlay {
      RoundedRectangle(cornerRadius: 16)
        .strokeBorder(.quaternary, lineWidth: 1)
    }
  }
}

private struct ToastView: View {
  let name: String
  let icon: NSImage?
  let device: String?
  /// Nil when there is no app to open, such as a macOS system sound.
  let onOpen: (() -> Void)?
  let onClose: () -> Void

  var body: some View {
    HStack(spacing: 10) {
      if let icon {
        Image(nsImage: icon)
          .resizable()
          .frame(width: 24, height: 24)
      } else {
        Image(systemName: "speaker.wave.2.fill")
          .font(.system(size: 17, weight: .medium))
          .foregroundStyle(.tint)
          .frame(width: 24, height: 24)
      }
      Text(name)
        .font(.system(size: 13, weight: .semibold))
        .lineLimit(1)
        .truncationMode(.middle)
        .layoutPriority(1)
      Spacer(minLength: 4)
      Text(device ?? "Audio output")
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .truncationMode(.middle)
        .frame(maxWidth: 125)
      Button(action: onClose) {
        Image(systemName: "xmark")
          .font(.system(size: 10, weight: .bold))
          .foregroundStyle(.secondary)
          .frame(width: 18, height: 18)
          .contentShape(Circle())
      }
      .buttonStyle(.plain)
      .help("Close")
      .accessibilityLabel("Close banner")
    }
    .padding(.horizontal, 12)
    .frame(width: 420, height: 48)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 14, style: .continuous)
        .strokeBorder(.white.opacity(0.18), lineWidth: 1)
    }
    .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    .onTapGesture { onOpen?() }
    .help(onOpen == nil ? "" : "Click to open \(name)")
  }
}

let app = NSApplication.shared
let delegate = BeepScoutApp()
app.delegate = delegate
withExtendedLifetime(delegate) { app.run() }
