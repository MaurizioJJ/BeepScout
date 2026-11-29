import AVFoundation
import BeepScoutCore
import CoreAudio
import Foundation

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
  guard condition() else {
    fputs("FAIL: \(message)\n", stderr)
    exit(1)
  }
}

let start = Date(timeIntervalSince1970: 100)
let stop = Date(timeIntervalSince1970: 102)
let app = AudioProcessSnapshot(
  processID: 21, bundleID: "test.audio", name: "Test Audio",
  deviceNames: ["Speakers"], isOutputActive: true)
var tracker = AudioActivityTracker(historyLimit: 2)
expect(tracker.update([], at: start).isEmpty, "silence creates no event")
expect(tracker.update([app], at: start).count == 1, "an output transition starts one event")
var idleTracker = AudioActivityTracker()
expect(
  idleTracker.update(
    [
      AudioProcessSnapshot(
        processID: 22, bundleID: "test.idle", name: "Idle Audio Session",
        deviceNames: [], isOutputActive: true)
    ], at: start
  ).isEmpty && idleTracker.events.isEmpty,
  "an output session without a routed device is not reported as playing")
expect(
  tracker.update([app], at: start.addingTimeInterval(1)).isEmpty,
  "continued output does not duplicate an event")
expect(tracker.update([], at: stop).isEmpty, "stopping output does not create a new event")
expect(
  tracker.events.count == 1 && tracker.events[0].endedAt == stop,
  "the event closes at the observed stop")
_ = tracker.update([app], at: stop)
_ = tracker.update([], at: stop.addingTimeInterval(1))
_ = tracker.update(
  [
    AudioProcessSnapshot(
      processID: 22, bundleID: nil, name: "Other", deviceNames: [], isOutputActive: true)
  ], at: stop.addingTimeInterval(2))
expect(tracker.events.count == 2, "history is capped at its configured limit")

let suiteName = "BeepScoutChecks.\(UUID().uuidString)"
let defaults = UserDefaults(suiteName: suiteName)!
defer { defaults.removePersistentDomain(forName: suiteName) }
expect(BannerDurationSetting.load(from: defaults) == 5, "banner duration defaults to five seconds")
BannerDurationSetting.save(8, to: defaults)
expect(BannerDurationSetting.load(from: defaults) == 8, "banner duration persists")
BannerDurationSetting.save(0, to: defaults)
expect(BannerDurationSetting.load(from: defaults) == 1, "banner duration clamps to one second")
BannerDurationSetting.save(11, to: defaults)
expect(BannerDurationSetting.load(from: defaults) == 10, "banner duration clamps to ten seconds")
print("PASS: tracker transitions, history limit, and banner duration settings")

var logTracker = AudioActivityTracker()
logTracker.clearHistory()
expect(logTracker.events.isEmpty, "clearing an empty log is safe")
_ = logTracker.update([app], at: start)
_ = logTracker.update([], at: stop)
let otherApp = AudioProcessSnapshot(
  processID: 22, bundleID: "test.other", name: "Other App",
  deviceNames: ["Speakers"], isOutputActive: true)
_ = logTracker.update([otherApp], at: stop)
let activeID = logTracker.events.last!.id
logTracker.clearHistory()
expect(logTracker.events.count == 1, "clear log removes completed sessions")
expect(logTracker.events[0].id == activeID, "clear log preserves the active session")
expect(
  logTracker.update([otherApp], at: stop.addingTimeInterval(1)).isEmpty,
  "clearing the log does not duplicate active sessions or notifications")
_ = logTracker.update([], at: stop.addingTimeInterval(2))
expect(
  logTracker.events[0].endedAt == stop.addingTimeInterval(2),
  "an active session still closes correctly after clearing the log")
logTracker.clearHistory()
expect(logTracker.events.isEmpty, "clear log removes all entries when no sound is active")
print("PASS: clear log removes finished sessions and preserves ongoing monitoring")

let helperPath =
  "/Applications/Visual Studio Code.app/Contents/Frameworks/Code Helper.app/Contents/MacOS/Code Helper"
expect(
  AudioProcessName.owningApp(executablePath: helperPath)?.path == "/Applications/Visual Studio Code.app",
  "clicking a helper's banner opens the outer app")
expect(
  AudioProcessName.owningApp(
    executablePath: "/System/Library/CoreServices/NotificationCenter.app/Contents/MacOS/NotificationCenter")
    == nil && AudioProcessName.owningApp(executablePath: "/usr/bin/afplay") == nil,
  "system sounds and bare tools open nothing")
expect(
  AudioProcessName.owningApp(executablePath: "/System/Applications/Mail.app/Contents/MacOS/Mail")?.path
    == "/System/Applications/Mail.app"
    && AudioProcessName.owningApp(
      executablePath: "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/Contents/MacOS/Safari")?
      .lastPathComponent == "Safari.app",
  "Apple's own apps open")
expect(
  AudioProcessName.owningApp(
    executablePath: "/Applications/Xcode.app/Contents/Developer/Applications/Simulator.app/Contents/MacOS/Simulator")?
    .lastPathComponent == "Simulator.app",
  "an app nested in another app's Applications folder opens itself")
expect(
  AudioProcessName.displayName(processID: 74342, applicationName: nil, executablePath: helperPath)
    == "Visual Studio Code — Code Helper",
  "a background helper identifies its enclosing application")
expect(
  AudioProcessName.displayName(
    processID: 10360, applicationName: nil, executablePath: "/usr/sbin/systemsoundserverd")
    == "macOS System Sounds (systemsoundserverd)",
  "the system sound service has a readable name")
expect(
  AudioProcessName.displayName(processID: 7, applicationName: "Windows App", executablePath: nil)
    == "Windows App", "normal application names are preserved")
expect(
  AudioProcessName.displayName(
    processID: 8, applicationName: nil, executablePath: "/usr/bin/afplay")
    == "afplay", "a standalone process uses its executable name")
expect(
  AudioProcessName.displayName(processID: 9, applicationName: nil, executablePath: nil)
    == "Process 9", "an unavailable process retains its PID fallback")
expect(
  AudioProcessName.displayName(processID: 10, applicationName: "", executablePath: "")
    == "Process 10", "empty metadata retains its PID fallback")
expect(
  AudioProcessName.displayName(
    processID: 11, applicationName: "Code Helper", executablePath: helperPath)
    == "Visual Studio Code — Code Helper", "a helper name still includes the enclosing app")
expect(
  AudioProcessName.displayName(
    processID: 12, applicationName: nil,
    executablePath: "/Applications/My Player.app/Contents/MacOS/player") == "My Player",
  "a main executable falls back to its application folder name")
expect(
  AudioProcessName.displayName(
    processID: 13, applicationName: "Player",
    executablePath: "/Applications/My Player.app/Contents/MacOS/player") == "Player",
  "a main application preserves its localized name")
expect(
  AudioProcessName.displayName(processID: 14, applicationName: "  ", executablePath: "/")
    == "Process 14", "blank names and root paths do not produce an empty label")
expect(
  AudioProcessName.displayName(processID: 15, applicationName: nil, executablePath: "relative")
    == "Process 15", "a nonabsolute path retains the safe fallback")
expect(
  AudioProcessName.displayName(
    processID: 16, applicationName: "Tool",
    executablePath: "/Applications/Tool.app/Contents/Helpers/worker") == "Tool",
  "an identical owner and helper name is not repeated")
print("PASS: readable process names, helper ownership, and missing metadata")
expect(AudioProcessName.resolve(processID: -1) == "Process -1", "an invalid PID falls back safely")
print("PASS: unavailable process falls back to its PID")

if let index = CommandLine.arguments.firstIndex(of: "--process-name-check") {
  for argument in CommandLine.arguments.dropFirst(index + 1) {
    guard let pid = Int32(argument) else {
      expect(false, "process-name check requires numeric PIDs")
      continue
    }
    print("PROCESS \(pid): \(AudioProcessName.resolve(processID: pid))")
  }
}

do {
  _ = try CoreAudioProcessOutput.deviceIDs(for: kAudioObjectUnknown)
  expect(false, "an invalid process must report a query error")
} catch {
  print("PASS: invalid audio process reports an error: \(error.localizedDescription)")
}

if CommandLine.arguments.contains("--audio-integration-check") {
  let player = try AVAudioPlayer(
    contentsOf: URL(fileURLWithPath: "/System/Library/Sounds/Glass.aiff"))
  player.numberOfLoops = -1
  player.volume = 0.1
  expect(player.play(), "test sound starts")
  defer { player.stop() }
  var attributed = false
  for _ in 0..<20 {
    Thread.sleep(forTimeInterval: 0.05)
    for process in try AudioHardwareSystem.shared.processes {
      guard try process.pid == ProcessInfo.processInfo.processIdentifier,
        try process.isRunningOutput
      else { continue }
      let devices = try CoreAudioProcessOutput.deviceIDs(for: process.id)
      let names = try devices.map { try AudioHardwareDevice(id: $0).name }
      var integrationTracker = AudioActivityTracker()
      let snapshot = AudioProcessSnapshot(
        processID: try process.pid, bundleID: try process.bundleID,
        name: "BeepScout audio integration check", deviceNames: names, isOutputActive: true)
      attributed = integrationTracker.update([snapshot], at: Date()).count == 1
      if attributed {
        print("PASS: live output attributed to test process on \(names.joined(separator: ", "))")
        break
      }
    }
    if attributed { break }
  }
  expect(attributed, "a playing process produces a named event through the output-device query")
}
