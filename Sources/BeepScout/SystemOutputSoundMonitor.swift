import CoreAudio
import Foundation

final class SystemOutputSoundMonitor: @unchecked Sendable {
  private let onSoundStarted: @Sendable () -> Void
  private let onSoundEnded: @Sendable () -> Void
  private var tapID = AudioObjectID(kAudioObjectUnknown)
  private var aggregateDeviceID = AudioObjectID(kAudioObjectUnknown)
  private var ioProcID: AudioDeviceIOProcID?
  private var soundIsActive = false
  private var quietBeganAt: TimeInterval?

  init(
    onSoundStarted: @escaping @Sendable () -> Void,
    onSoundEnded: @escaping @Sendable () -> Void
  ) {
    self.onSoundStarted = onSoundStarted
    self.onSoundEnded = onSoundEnded
  }

  func start() throws {
    let tapDescription = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
    tapDescription.name = "BeepScout output activity"
    tapDescription.isPrivate = true

    try checkStatus(AudioHardwareCreateProcessTap(tapDescription, &tapID))

    do {
      let tapUID = try readTapUID()
      let aggregateDescription: [String: Any] = [
        kAudioAggregateDeviceNameKey: "BeepScout output activity",
        kAudioAggregateDeviceUIDKey: "io.github.mauriziojj.beepscout.tap.\(UUID().uuidString)",
        kAudioAggregateDeviceIsPrivateKey: true,
        kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: tapUID]],
      ]
      try checkStatus(
        AudioHardwareCreateAggregateDevice(aggregateDescription as CFDictionary, &aggregateDeviceID)
      )

      try createIOProc()
      try checkStatus(AudioDeviceStart(aggregateDeviceID, ioProcID))
    } catch {
      stop()
      throw error
    }
  }

  func stop() {
    if aggregateDeviceID != kAudioObjectUnknown {
      if let ioProcID {
        AudioDeviceStop(aggregateDeviceID, ioProcID)
        AudioDeviceDestroyIOProcID(aggregateDeviceID, ioProcID)
      }
      AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
      aggregateDeviceID = AudioObjectID(kAudioObjectUnknown)
      ioProcID = nil
    }

    if tapID != kAudioObjectUnknown {
      AudioHardwareDestroyProcessTap(tapID)
      tapID = AudioObjectID(kAudioObjectUnknown)
    }
  }

  private func readTapUID() throws -> String {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioTapPropertyUID,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var propertySize = UInt32(MemoryLayout<CFString>.size)
    var tapUID: CFString = "" as CFString
    let status = withUnsafeMutablePointer(to: &tapUID) { pointer in
      AudioObjectGetPropertyData(tapID, &address, 0, nil, &propertySize, pointer)
    }
    try checkStatus(status)
    return tapUID as String
  }

  private func createIOProc() throws {
    try checkStatus(
      AudioDeviceCreateIOProcIDWithBlock(&ioProcID, aggregateDeviceID, nil) {
        [weak self] _, inputData, _, _, _ in
        self?.consume(inputData)
      })
  }

  private func consume(_ inputData: UnsafePointer<AudioBufferList>?) {
    guard let inputData else { return }
    let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inputData))
    var peak: Float = 0

    for buffer in buffers {
      guard let data = buffer.mData, buffer.mDataByteSize >= MemoryLayout<Float>.size else {
        continue
      }
      let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
      let samples = UnsafeBufferPointer<Float>(
        start: data.assumingMemoryBound(to: Float.self), count: count)
      for sample in samples where sample.isFinite {
        peak = max(peak, abs(sample))
      }
    }

    let now = ProcessInfo.processInfo.systemUptime
    if peak >= 0.003 {
      quietBeganAt = nil
      guard !soundIsActive else { return }
      soundIsActive = true
      onSoundStarted()
    } else if soundIsActive {
      quietBeganAt = quietBeganAt ?? now
      if now - (quietBeganAt ?? now) >= 0.25 {
        soundIsActive = false
        quietBeganAt = nil
        onSoundEnded()
      }
    }
  }

  private func checkStatus(_ status: OSStatus) throws {
    guard status == noErr else {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
  }
}
