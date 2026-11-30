import AudioToolbox
import CoreAudio
import Foundation

private func propertyDataSize(
    _ objectID: AudioObjectID,
    selector: AudioObjectPropertySelector,
    scope: AudioObjectPropertyScope
) -> UInt32? {
    var address = AudioObjectPropertyAddress(
        mSelector: selector,
        mScope: scope,
        mElement: kAudioObjectPropertyElementMain
    )
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(objectID, &address, 0, nil, &size) == noErr else {
        return nil
    }
    return size
}

private func stringProperty(
    _ objectID: AudioObjectID,
    selector: AudioObjectPropertySelector
) -> String? {
    var address = AudioObjectPropertyAddress(
        mSelector: selector,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &value) == noErr,
          let value else { return nil }
    return value.takeUnretainedValue() as String
}

private func nominalRate(_ deviceID: AudioDeviceID) -> Float64? {
    var address = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyNominalSampleRate,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    var rate: Float64 = 0
    var size = UInt32(MemoryLayout<Float64>.size)
    guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &rate) == noErr else {
        return nil
    }
    return rate
}

private func availableRates(_ deviceID: AudioDeviceID) -> [AudioValueRange] {
    guard let size = propertyDataSize(
        deviceID,
        selector: kAudioDevicePropertyAvailableNominalSampleRates,
        scope: kAudioObjectPropertyScopeGlobal
    ), size > 0 else { return [] }
    var mutableSize = size
    var ranges = [AudioValueRange](
        repeating: AudioValueRange(mMinimum: 0, mMaximum: 0),
        count: Int(size) / MemoryLayout<AudioValueRange>.size
    )
    var address = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyAvailableNominalSampleRates,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &mutableSize, &ranges) == noErr else {
        return []
    }
    return ranges
}

private func channelCount(_ deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Int {
    guard let size = propertyDataSize(
        deviceID,
        selector: kAudioDevicePropertyStreamConfiguration,
        scope: scope
    ), size > 0 else { return 0 }

    let storage = UnsafeMutableRawPointer.allocate(
        byteCount: Int(size),
        alignment: MemoryLayout<AudioBufferList>.alignment
    )
    defer { storage.deallocate() }

    var mutableSize = size
    var address = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyStreamConfiguration,
        mScope: scope,
        mElement: kAudioObjectPropertyElementMain
    )
    let list = storage.bindMemory(to: AudioBufferList.self, capacity: 1)
    guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &mutableSize, list) == noErr else {
        return 0
    }
    return UnsafeMutableAudioBufferListPointer(list).reduce(0) {
        $0 + Int($1.mNumberChannels)
    }
}

var devicesAddress = AudioObjectPropertyAddress(
    mSelector: kAudioHardwarePropertyDevices,
    mScope: kAudioObjectPropertyScopeGlobal,
    mElement: kAudioObjectPropertyElementMain
)
var devicesSize: UInt32 = 0
guard AudioObjectGetPropertyDataSize(
    AudioObjectID(kAudioObjectSystemObject),
    &devicesAddress,
    0,
    nil,
    &devicesSize
) == noErr else {
    fatalError("Could not enumerate Core Audio devices")
}

var deviceIDs = [AudioDeviceID](
    repeating: 0,
    count: Int(devicesSize) / MemoryLayout<AudioDeviceID>.size
)
guard AudioObjectGetPropertyData(
    AudioObjectID(kAudioObjectSystemObject),
    &devicesAddress,
    0,
    nil,
    &devicesSize,
    &deviceIDs
) == noErr else {
    fatalError("Could not read Core Audio devices")
}

for deviceID in deviceIDs {
    let name = stringProperty(deviceID, selector: kAudioObjectPropertyName) ?? "Unknown"
    guard name == "Living Room" || name == "Siri Remote Mic" else { continue }
    let uid = stringProperty(deviceID, selector: kAudioDevicePropertyDeviceUID) ?? "unknown"
    let rates = availableRates(deviceID).map { range in
        range.mMinimum == range.mMaximum
            ? String(format: "%.0f", range.mMinimum)
            : String(format: "%.0f-%.0f", range.mMinimum, range.mMaximum)
    }.joined(separator: ", ")
    let currentRate = nominalRate(deviceID).map { String(format: "%.0f", $0) }
        ?? "unavailable"
    print("\(name) id=\(deviceID) uid=\(uid)")
    print("  channels input=\(channelCount(deviceID, scope: kAudioObjectPropertyScopeInput)) output=\(channelCount(deviceID, scope: kAudioObjectPropertyScopeOutput))")
    print("  nominal=\(currentRate) available=[\(rates)]")
}
