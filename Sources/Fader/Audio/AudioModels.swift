import AppKit
import CoreAudio
import Foundation

struct AudioOutputDevice: Identifiable, Hashable, Sendable {
    let id: AudioDeviceID
    let uid: String
    let name: String
    let isDefault: Bool
    let batteryLevel: Int? // 0...100 for Bluetooth/AirPods if available
}

struct AudioInputDevice: Identifiable, Hashable, Sendable {
    let id: AudioDeviceID
    let uid: String
    let name: String
    let isDefault: Bool
}

struct AppEQSettings: Codable, Equatable, Sendable {
    var bass: Float = 0.0   // -12 ... +12 dB
    var mid: Float = 0.0    // -12 ... +12 dB
    var treble: Float = 0.0 // -12 ... +12 dB

    var isFlat: Bool {
        abs(bass) < 0.1 && abs(mid) < 0.1 && abs(treble) < 0.1
    }
}

struct SavedAppSettings: Codable, Equatable, Sendable {
    var volume: Float = 1.0
    var isMuted: Bool = false
    var outputDeviceUID: String? = nil
    var secondaryOutputDeviceUID: String? = nil // Multi-output / dual headphones
    var balance: Float = 0.0 // -1.0 (L) ... +1.0 (R)
    var isMono: Bool = false
    var nightMode: Bool = false
    var eq: AppEQSettings = AppEQSettings()

    var isDefault: Bool {
        !isMuted &&
        abs(volume - 1.0) <= 0.005 &&
        outputDeviceUID == nil &&
        secondaryOutputDeviceUID == nil &&
        abs(balance) <= 0.01 &&
        !isMono &&
        !nightMode &&
        eq.isFlat
    }
}

struct MixerProfile: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var name: String
    var icon: String
    var appSettings: [String: SavedAppSettings]
}

struct AudioApp: Identifiable, Equatable {
    let id: String // bundleID or fallback pid key
    let pid: pid_t
    let processObjectIDs: [AudioObjectID]
    let name: String
    let bundleID: String
    let icon: NSImage?
    var isPlaying: Bool
    var isPinned: Bool
    var level: Float // 0.0 ... 1.0 live VU meter
    var settings: SavedAppSettings

    var volume: Float {
        get { settings.volume }
        set { settings.volume = newValue }
    }

    var isMuted: Bool {
        get { settings.isMuted }
        set { settings.isMuted = newValue }
    }

    var outputDeviceUID: String? {
        get { settings.outputDeviceUID }
        set { settings.outputDeviceUID = newValue }
    }

    static func == (lhs: AudioApp, rhs: AudioApp) -> Bool {
        lhs.id == rhs.id &&
        lhs.pid == rhs.pid &&
        lhs.processObjectIDs == rhs.processObjectIDs &&
        lhs.name == rhs.name &&
        lhs.isPlaying == rhs.isPlaying &&
        lhs.isPinned == rhs.isPinned &&
        abs(lhs.level - rhs.level) < 0.01 &&
        lhs.settings == rhs.settings
    }
}
