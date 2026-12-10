import AudioToolbox
import CoreAudio
import Foundation

enum CoreAudioError: Error, LocalizedError {
    case osStatus(OSStatus, String)

    var errorDescription: String? {
        switch self {
        case let .osStatus(status, context):
            return "\(context) failed (OSStatus \(status))"
        }
    }
}

enum CoreAudioHelpers {
    static let systemObjectID = AudioObjectID(kAudioObjectSystemObject)

    static func getPropertyDataSize(
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
    ) throws -> UInt32 {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: element
        )
        var size: UInt32 = 0
        let status = AudioObjectGetPropertyDataSize(objectID, &address, 0, nil, &size)
        guard status == noErr else {
            throw CoreAudioError.osStatus(status, "GetPropertyDataSize(\(selector))")
        }
        return size
    }

    static func getProperty<T>(
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain,
        defaultValue: T
    ) throws -> T {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: element
        )
        var value = defaultValue
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutablePointer(to: &value) { ptr in
            AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, ptr)
        }
        guard status == noErr else {
            throw CoreAudioError.osStatus(status, "GetProperty(\(selector))")
        }
        return value
    }

    static func getStringProperty(
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
    ) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: element
        )
        var cfStr: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &cfStr)
        guard status == noErr, let str = cfStr?.takeRetainedValue() else {
            return nil
        }
        return str as String
    }

    static func getArrayProperty<T>(
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
    ) throws -> [T] {
        let size = try getPropertyDataSize(
            objectID: objectID,
            selector: selector,
            scope: scope,
            element: element
        )
        let count = Int(size) / MemoryLayout<T>.stride
        guard count > 0 else { return [] }

        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: element
        )
        return try Array(unsafeUninitializedCapacity: count) { buffer, initializedCount in
            var actualSize = size
            let status = AudioObjectGetPropertyData(
                objectID,
                &address,
                0,
                nil,
                &actualSize,
                buffer.baseAddress!
            )
            guard status == noErr else {
                throw CoreAudioError.osStatus(status, "GetArrayProperty(\(selector))")
            }
            initializedCount = Int(actualSize) / MemoryLayout<T>.stride
        }
    }

    static func getAllProcessObjectIDs() -> [AudioObjectID] {
        (try? getArrayProperty(
            objectID: systemObjectID,
            selector: kAudioHardwarePropertyProcessObjectList
        )) ?? []
    }

    static func getProcessPID(_ processID: AudioObjectID) -> pid_t? {
        try? getProperty(
            objectID: processID,
            selector: kAudioProcessPropertyPID,
            defaultValue: pid_t(0)
        )
    }

    static func isProcessRunningOutput(_ processID: AudioObjectID) -> Bool {
        let running: UInt32 = (try? getProperty(
            objectID: processID,
            selector: kAudioProcessPropertyIsRunningOutput,
            defaultValue: 0
        )) ?? 0
        return running != 0
    }

    static func isProcessRunningInput(_ processID: AudioObjectID) -> Bool {
        let running: UInt32 = (try? getProperty(
            objectID: processID,
            selector: kAudioProcessPropertyIsRunningInput,
            defaultValue: 0
        )) ?? 0
        return running != 0
    }

    static func setDefaultOutputDevice(_ deviceID: AudioDeviceID) {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var id = deviceID
        AudioObjectSetPropertyData(
            systemObjectID,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<AudioDeviceID>.size),
            &id
        )
    }

    static func getMicGain() -> Float? {
        guard let deviceID = getDefaultInputDeviceID() else { return nil }
        for element: AudioObjectPropertyElement in [kAudioObjectPropertyElementMain, 1] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: element
            )
            if AudioObjectHasProperty(deviceID, &addr) {
                var vol: Float32 = 0
                var size = UInt32(MemoryLayout<Float32>.size)
                if AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &vol) == noErr {
                    return vol
                }
            }
        }
        return nil
    }

    static func setMicGain(_ gain: Float) {
        guard let deviceID = getDefaultInputDeviceID() else { return }
        var vol = Float32(max(0.0, min(1.0, gain)))
        let size = UInt32(MemoryLayout<Float32>.size)
        for element: AudioObjectPropertyElement in [kAudioObjectPropertyElementMain, 1, 2] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: element
            )
            var settable: DarwinBoolean = false
            if AudioObjectHasProperty(deviceID, &addr),
               AudioObjectIsPropertySettable(deviceID, &addr, &settable) == noErr,
               settable.boolValue {
                AudioObjectSetPropertyData(deviceID, &addr, 0, nil, size, &vol)
            }
        }
    }

    static func getDefaultOutputDeviceID() -> AudioDeviceID? {
        try? getProperty(
            objectID: systemObjectID,
            selector: kAudioHardwarePropertyDefaultOutputDevice,
            defaultValue: AudioDeviceID(kAudioObjectUnknown)
        )
    }

    static func getDefaultInputDeviceID() -> AudioDeviceID? {
        try? getProperty(
            objectID: systemObjectID,
            selector: kAudioHardwarePropertyDefaultInputDevice,
            defaultValue: AudioDeviceID(kAudioObjectUnknown)
        )
    }

    static func setDefaultInputDevice(_ deviceID: AudioDeviceID) {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var id = deviceID
        AudioObjectSetPropertyData(
            systemObjectID,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<AudioDeviceID>.size),
            &id
        )
    }

    static func getOutputDevices(batteryMap: [String: Int] = [:]) -> [AudioOutputDevice] {
        let allDevices: [AudioDeviceID] = (try? getArrayProperty(
            objectID: systemObjectID,
            selector: kAudioHardwarePropertyDevices
        )) ?? []
        let defaultID = getDefaultOutputDeviceID()

        return allDevices.compactMap { deviceID in
            if let uid = getStringProperty(objectID: deviceID, selector: kAudioDevicePropertyDeviceUID),
               uid.hasPrefix("com.fader.tap.") {
                return nil
            }
            let streamSize = (try? getPropertyDataSize(
                objectID: deviceID,
                selector: kAudioDevicePropertyStreams,
                scope: kAudioDevicePropertyScopeOutput
            )) ?? 0
            guard streamSize > 0 else { return nil }

            guard let uid = getStringProperty(objectID: deviceID, selector: kAudioDevicePropertyDeviceUID),
                  let name = getStringProperty(objectID: deviceID, selector: kAudioObjectPropertyName) else {
                return nil
            }
            let battery = batteryMap.first(where: { name.localizedCaseInsensitiveContains($0.key) })?.value
            return AudioOutputDevice(
                id: deviceID,
                uid: uid,
                name: name,
                isDefault: deviceID == defaultID,
                batteryLevel: battery
            )
        }
    }

    static func getInputDevices() -> [AudioInputDevice] {
        let allDevices: [AudioDeviceID] = (try? getArrayProperty(
            objectID: systemObjectID,
            selector: kAudioHardwarePropertyDevices
        )) ?? []
        let defaultID = getDefaultInputDeviceID()

        return allDevices.compactMap { deviceID in
            if let uid = getStringProperty(objectID: deviceID, selector: kAudioDevicePropertyDeviceUID),
               uid.hasPrefix("com.fader.tap.") {
                return nil
            }
            let streamSize = (try? getPropertyDataSize(
                objectID: deviceID,
                selector: kAudioDevicePropertyStreams,
                scope: kAudioDevicePropertyScopeInput
            )) ?? 0
            guard streamSize > 0 else { return nil }

            guard let uid = getStringProperty(objectID: deviceID, selector: kAudioDevicePropertyDeviceUID),
                  let name = getStringProperty(objectID: deviceID, selector: kAudioObjectPropertyName) else {
                return nil
            }
            return AudioInputDevice(
                id: deviceID,
                uid: uid,
                name: name,
                isDefault: deviceID == defaultID
            )
        }
    }

    static func isMicMuted() -> Bool {
        guard let deviceID = getDefaultInputDeviceID() else { return false }
        for element: AudioObjectPropertyElement in [kAudioObjectPropertyElementMain, 1] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: element
            )
            if AudioObjectHasProperty(deviceID, &addr) {
                var muted: UInt32 = 0
                var size = UInt32(MemoryLayout<UInt32>.size)
                if AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &muted) == noErr {
                    return muted != 0
                }
            }
        }
        return false
    }

    static func setMicMuted(_ muted: Bool) {
        guard let deviceID = getDefaultInputDeviceID() else { return }
        var val: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        for element: AudioObjectPropertyElement in [kAudioObjectPropertyElementMain, 1, 2] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: element
            )
            var settable: DarwinBoolean = false
            if AudioObjectHasProperty(deviceID, &addr),
               AudioObjectIsPropertySettable(deviceID, &addr, &settable) == noErr,
               settable.boolValue {
                AudioObjectSetPropertyData(deviceID, &addr, 0, nil, size, &val)
            }
        }
    }

    static func getSystemVolume() -> Float? {
        guard let deviceID = getDefaultOutputDeviceID() else { return nil }

        var virtualAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &virtualAddr) {
            var vol: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectGetPropertyData(deviceID, &virtualAddr, 0, nil, &size, &vol) == noErr {
                return vol
            }
        }

        for element: AudioObjectPropertyElement in [kAudioObjectPropertyElementMain, 1, 2] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: element
            )
            if AudioObjectHasProperty(deviceID, &addr) {
                var vol: Float32 = 0
                var size = UInt32(MemoryLayout<Float32>.size)
                if AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &vol) == noErr {
                    return vol
                }
            }
        }
        return nil
    }

    static func setSystemVolume(_ volume: Float) {
        guard let deviceID = getDefaultOutputDeviceID() else { return }
        var vol = Float32(max(0.0, min(1.0, volume)))
        let size = UInt32(MemoryLayout<Float32>.size)

        var virtualAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var isSettable: DarwinBoolean = false
        if AudioObjectHasProperty(deviceID, &virtualAddr),
           AudioObjectIsPropertySettable(deviceID, &virtualAddr, &isSettable) == noErr,
           isSettable.boolValue {
            if AudioObjectSetPropertyData(deviceID, &virtualAddr, 0, nil, size, &vol) == noErr {
                return
            }
        }

        var setAny = false
        for element: AudioObjectPropertyElement in [kAudioObjectPropertyElementMain, 1, 2] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: element
            )
            var canSet: DarwinBoolean = false
            if AudioObjectHasProperty(deviceID, &addr),
               AudioObjectIsPropertySettable(deviceID, &addr, &canSet) == noErr,
               canSet.boolValue {
                if AudioObjectSetPropertyData(deviceID, &addr, 0, nil, size, &vol) == noErr {
                    setAny = true
                }
            }
        }
        if !setAny {
            let pct = Int(round(vol * 100))
            let script = NSAppleScript(source: "set volume output volume \(pct)")
            var err: NSDictionary?
            script?.executeAndReturnError(&err)
        }
    }

    /// Reads Bluetooth device battery percentages via `ioreg` (non-blocking, best-effort).
    static func fetchBluetoothBatteries() -> [String: Int] {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/ioreg")
        task.arguments = ["-r", "-k", "BatteryPercent", "-a"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            guard let list = try PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]] else {
                return [:]
            }
            var result: [String: Int] = [:]
            for item in list {
                if let name = item["Product"] as? String ?? item["DeviceName"] as? String,
                   let pct = item["BatteryPercent"] as? Int {
                    result[name] = pct
                }
            }
            return result
        } catch {
            return [:]
        }
    }
}
