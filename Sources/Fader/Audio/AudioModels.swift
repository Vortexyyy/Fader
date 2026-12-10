import AppKit
import CoreAudio
import Foundation

struct AudioOutputDevice: Identifiable, Hashable, Sendable {
    let id: AudioDeviceID
    let uid: String
    let name: String
    let isDefault: Bool
    let batteryLevel: Int?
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

enum AutoEQPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case flat = "Flat"
    case airPodsPro = "AirPods Pro"
    case sonyXM5 = "Sony XM5"
    case hd600 = "Sennheiser HD600"
    case bassBoost = "Bass Boost"
    case vocalClarity = "Vocal Clarity"

    var id: String { rawValue }

    var eq: AppEQSettings {
        switch self {
        case .flat: return AppEQSettings(bass: 0, mid: 0, treble: 0)
        case .airPodsPro: return AppEQSettings(bass: 1.5, mid: 1.0, treble: 2.0)
        case .sonyXM5: return AppEQSettings(bass: -3.5, mid: 1.5, treble: 2.5)
        case .hd600: return AppEQSettings(bass: 3.0, mid: -0.5, treble: 1.0)
        case .bassBoost: return AppEQSettings(bass: 5.5, mid: 0.0, treble: 1.0)
        case .vocalClarity: return AppEQSettings(bass: -2.0, mid: 3.5, treble: 2.0)
        }
    }
}

struct SavedAppSettings: Codable, Equatable, Sendable {
    var volume: Float = 1.0
    var isMuted: Bool = false
    var outputDeviceUID: String? = nil
    var secondaryOutputDeviceUID: String? = nil
    var balance: Float = 0.0
    var isMono: Bool = false
    var nightMode: Bool = false
    var crossfeed: Bool = false
    var delayMs: Float = 0.0       // 0 ... 500 ms lip-sync offset
    var maxCeiling: Float = 2.0    // 0.2 ... 2.0 (200% boost cap)
    var eq: AppEQSettings = AppEQSettings()

    var isDefault: Bool {
        !isMuted &&
        abs(volume - 1.0) <= 0.005 &&
        outputDeviceUID == nil &&
        secondaryOutputDeviceUID == nil &&
        abs(balance) <= 0.01 &&
        !isMono &&
        !nightMode &&
        !crossfeed &&
        delayMs < 1.0 &&
        abs(maxCeiling - 2.0) <= 0.01 &&
        eq.isFlat
    }
}

struct MixerProfile: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var name: String
    var icon: String
    var triggerBundleIDs: [String] = [] // App-triggered auto-switch
    var appSettings: [String: SavedAppSettings]
}

struct NowPlayingInfo: Equatable, Sendable {
    var title: String
    var artist: String
    var appName: String
    var isPlaying: Bool
    var artworkURL: String? = nil
    var position: Double = 0
    var duration: Double = 0
}

struct FaderExportConfig: Codable, Sendable {
    var deviceMixes: [String: [String: SavedAppSettings]]
    var pinnedApps: [String]
    var excludedApps: [String]
    var profiles: [MixerProfile]
    var autoDuckingEnabled: Bool
    var nightScheduleEnabled: Bool
}

struct AudioApp: Identifiable, Equatable {
    let id: String
    let pid: pid_t
    let processObjectIDs: [AudioObjectID]
    let name: String
    let bundleID: String
    let icon: NSImage?
    var isPlaying: Bool
    var isPinned: Bool
    var isSoloed: Bool
    var level: Float
    var peakDB: Float = -60.0
    var isClipping: Bool = false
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
        lhs.isSoloed == rhs.isSoloed &&
        abs(lhs.level - rhs.level) < 0.01 &&
        lhs.settings == rhs.settings
    }
}
