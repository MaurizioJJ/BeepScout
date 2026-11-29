import Foundation

public enum BannerDurationSetting {
  public static let key = "bannerDurationSeconds"
  public static let defaultSeconds = 5
  public static let range = 1...10

  public static func normalized(_ seconds: Int) -> Int {
    min(max(seconds, range.lowerBound), range.upperBound)
  }

  public static func load(from defaults: UserDefaults = .standard) -> Int {
    guard defaults.object(forKey: key) != nil else { return defaultSeconds }
    return normalized(defaults.integer(forKey: key))
  }

  public static func save(_ seconds: Int, to defaults: UserDefaults = .standard) {
    defaults.set(normalized(seconds), forKey: key)
  }
}

public struct AudioProcessSnapshot: Equatable, Sendable {
  public let processID: Int32
  public let bundleID: String?
  public let name: String
  public let deviceNames: [String]
  public let isOutputActive: Bool

  public init(
    processID: Int32, bundleID: String?, name: String, deviceNames: [String], isOutputActive: Bool
  ) {
    self.processID = processID
    self.bundleID = bundleID
    self.name = name
    self.deviceNames = deviceNames
    self.isOutputActive = isOutputActive
  }
}

public struct AudioActivityEvent: Equatable, Identifiable, Sendable {
  public let id: UUID
  public let processID: Int32
  public let bundleID: String?
  public let name: String
  public let deviceNames: [String]
  public let startedAt: Date
  public var endedAt: Date?

  public init(
    id: UUID = UUID(), processID: Int32, bundleID: String?, name: String,
    deviceNames: [String], startedAt: Date, endedAt: Date? = nil
  ) {
    self.id = id
    self.processID = processID
    self.bundleID = bundleID
    self.name = name
    self.deviceNames = deviceNames
    self.startedAt = startedAt
    self.endedAt = endedAt
  }
}

public struct AudioActivityTracker: Sendable {
  public private(set) var events: [AudioActivityEvent] = []
  private var activeEventIndices: [Int32: Int] = [:]
  private let historyLimit: Int

  public init(historyLimit: Int = 200) {
    self.historyLimit = max(1, historyLimit)
  }

  public mutating func clearHistory() {
    events.removeAll { $0.endedAt != nil }
    activeEventIndices = Dictionary(
      events.enumerated().map { ($0.element.processID, $0.offset) }, uniquingKeysWith: { $1 })
  }

  @discardableResult
  public mutating func update(_ snapshots: [AudioProcessSnapshot], at date: Date)
    -> [AudioActivityEvent]
  {
    let active = Dictionary(
      snapshots
        .filter { $0.isOutputActive && !$0.deviceNames.isEmpty }
        .map { ($0.processID, $0) }, uniquingKeysWith: { first, _ in first })

    for (pid, index) in activeEventIndices where active[pid] == nil {
      events[index].endedAt = date
      activeEventIndices.removeValue(forKey: pid)
    }

    var started: [AudioActivityEvent] = []
    for snapshot in active.values.sorted(by: { $0.processID < $1.processID }) {
      if let index = activeEventIndices[snapshot.processID] {
        events[index] = AudioActivityEvent(
          id: events[index].id, processID: snapshot.processID, bundleID: snapshot.bundleID,
          name: snapshot.name, deviceNames: snapshot.deviceNames,
          startedAt: events[index].startedAt
        )
      } else {
        let event = AudioActivityEvent(
          processID: snapshot.processID, bundleID: snapshot.bundleID,
          name: snapshot.name, deviceNames: snapshot.deviceNames, startedAt: date)
        events.append(event)
        activeEventIndices[snapshot.processID] = events.count - 1
        started.append(event)
      }
    }

    if events.count > historyLimit {
      let removed = events.count - historyLimit
      events.removeFirst(removed)
      activeEventIndices = activeEventIndices.compactMapValues {
        $0 >= removed ? $0 - removed : nil
      }
    }
    return started
  }
}
