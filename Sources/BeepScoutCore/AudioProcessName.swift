import AppKit
import Darwin
import Foundation

public enum AudioProcessName {
  public static func resolve(processID: Int32) -> String {
    let applicationName = NSRunningApplication(processIdentifier: processID)?.localizedName
    return displayName(
      processID: processID, applicationName: applicationName,
      executablePath: executablePath(processID: processID))
  }

  /// The app to open for a sound: the outermost .app around the process, so a
  /// helper such as "Google Chrome Helper" opens Google Chrome. An app inside an
  /// "Applications" folder wins, so Simulator (inside Xcode.app) opens Simulator.
  /// /System/Library is left out: its services play sounds for other apps.
  /// Apple's apps in /System/Applications (Mail, Music) are kept.
  public static func owningApp(executablePath: String?) -> URL? {
    guard let executablePath, !executablePath.hasPrefix("/System/Library/") else { return nil }
    let components = URL(fileURLWithPath: executablePath).pathComponents
    let apps = components.indices.filter { components[$0].hasSuffix(".app") }
    guard let outer = apps.first else { return nil }
    let appIndex = apps.last { $0 > 0 && components[$0 - 1] == "Applications" } ?? outer
    return URL(fileURLWithPath: NSString.path(withComponents: Array(components[...appIndex])))
  }

  public static func executablePath(processID: Int32) -> String? {
    var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
    let count = proc_pidpath(processID, &buffer, UInt32(buffer.count))
    return count > 0
      ? String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
      : nil
  }

  public static func displayName(
    processID: Int32, applicationName: String?, executablePath: String?
  ) -> String {
    let applicationName = applicationName?.trimmingCharacters(in: .whitespacesAndNewlines)
    let knownName = applicationName.flatMap { $0.isEmpty ? nil : $0 }
    let fallback = knownName ?? "Process \(processID)"
    guard let executablePath, executablePath.hasPrefix("/"), executablePath != "/" else {
      return fallback
    }
    if executablePath == "/usr/sbin/systemsoundserverd" {
      return "macOS System Sounds (systemsoundserverd)"
    }
    let executableURL = URL(fileURLWithPath: executablePath)
    let components = executableURL.pathComponents
    if let appIndex = components.firstIndex(where: { $0.hasSuffix(".app") }) {
      let ownerName = String(components[appIndex].dropLast(4))
      let relativePath = Array(components.dropFirst(appIndex + 1))
      if relativePath.count == 3 && relativePath[0] == "Contents" && relativePath[1] == "MacOS" {
        return knownName ?? ownerName
      }
      let helperName = knownName ?? executableURL.lastPathComponent
      return helperName == ownerName ? ownerName : "\(ownerName) — \(helperName)"
    }
    return knownName ?? executableURL.lastPathComponent
  }
}
