import CoreAudio
import Foundation

public enum CoreAudioProcessOutput {
  public static func deviceIDs(for processID: AudioObjectID) throws -> [AudioObjectID] {
    // Process devices are scoped by direction. The convenience property returns
    // an empty list on some macOS versions even while output is active.
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioProcessPropertyDevices,
      mScope: kAudioObjectPropertyScopeOutput,
      mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    var status = AudioObjectGetPropertyDataSize(processID, &address, 0, nil, &size)
    guard status == noErr else {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
    guard size > 0 else { return [] }
    guard Int(size) % MemoryLayout<AudioObjectID>.size == 0 else {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioHardwareBadPropertySizeError))
    }
    var ids = [AudioObjectID](
      repeating: kAudioObjectUnknown, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    status = ids.withUnsafeMutableBytes {
      AudioObjectGetPropertyData(processID, &address, 0, nil, &size, $0.baseAddress!)
    }
    guard status == noErr else {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
    return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
  }
}
