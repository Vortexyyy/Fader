import Foundation
import ServiceManagement

/// Persists per-device mixes, pinned/excluded apps, profiles, schedules, and preferences.
final class SettingsStore {
    private let defaults = UserDefaults.standard

    private enum Keys {
        static let deviceMixes = "fader.deviceMixes.v2"
        static let pinnedApps = "fader.pinnedApps.v2"
        static let excludedApps = "fader.excludedApps.v2"
        static let profiles = "fader.profiles.v2"
        static let autoDucking = "fader.autoDucking.v2"
        static let nightSchedule = "fader.nightSchedule.v2"
        static let notchMode = "fader.notchMode.v2"
        static let proMode = "fader.proMode.v2"
        static let onboardingCompleted = "fader.onboardingCompleted.v2"
    }

    var autoDuckingEnabled: Bool {
        get { defaults.bool(forKey: Keys.autoDucking) }
        set { defaults.set(newValue, forKey: Keys.autoDucking) }
    }

    var nightScheduleEnabled: Bool {
        get { defaults.bool(forKey: Keys.nightSchedule) }
        set { defaults.set(newValue, forKey: Keys.nightSchedule) }
    }

    var notchModeEnabled: Bool {
        get { defaults.bool(forKey: Keys.notchMode) }
        set { defaults.set(newValue, forKey: Keys.notchMode) }
    }

    var proModeEnabled: Bool {
        get { defaults.object(forKey: Keys.proMode) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.proMode) }
    }

    var onboardingCompleted: Bool {
        get { defaults.bool(forKey: Keys.onboardingCompleted) }
        set { defaults.set(newValue, forKey: Keys.onboardingCompleted) }
    }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() }
                else { try SMAppService.mainApp.unregister() }
            } catch {}
        }
    }

    func loadDeviceMixes() -> [String: [String: SavedAppSettings]] {
        guard let data = defaults.data(forKey: Keys.deviceMixes),
              let decoded = try? JSONDecoder().decode([String: [String: SavedAppSettings]].self, from: data) else {
            return [:]
        }
        return decoded
    }

    func saveDeviceMixes(_ mixes: [String: [String: SavedAppSettings]]) {
        if let data = try? JSONEncoder().encode(mixes) {
            defaults.set(data, forKey: Keys.deviceMixes)
        }
    }

    func loadPinnedApps() -> Set<String> {
        Set(defaults.stringArray(forKey: Keys.pinnedApps) ?? [])
    }

    func savePinnedApps(_ pinned: Set<String>) {
        defaults.set(Array(pinned), forKey: Keys.pinnedApps)
    }

    func loadExcludedApps() -> Set<String> {
        Set(defaults.stringArray(forKey: Keys.excludedApps) ?? [])
    }

    func saveExcludedApps(_ excluded: Set<String>) {
        defaults.set(Array(excluded), forKey: Keys.excludedApps)
    }

    func loadProfiles() -> [MixerProfile] {
        if let data = defaults.data(forKey: Keys.profiles),
           let decoded = try? JSONDecoder().decode([MixerProfile].self, from: data),
           !decoded.isEmpty {
            return decoded
        }
        return Self.defaultProfiles
    }

    func saveProfiles(_ profiles: [MixerProfile]) {
        if let data = try? JSONEncoder().encode(profiles) {
            defaults.set(data, forKey: Keys.profiles)
        }
    }

    static let defaultProfiles: [MixerProfile] = [
        MixerProfile(
            id: "gaming",
            name: "Gaming",
            icon: "gamecontroller.fill",
            triggerBundleIDs: ["com.valvesoftware.steam", "net.java.openjdk.java"],
            appSettings: [
                "com.hnc.Discord": SavedAppSettings(volume: 1.2),
                "com.spotify.client": SavedAppSettings(volume: 0.25)
            ]
        ),
        MixerProfile(
            id: "focus",
            name: "Focus",
            icon: "brain.head.profile",
            triggerBundleIDs: [],
            appSettings: [
                "com.google.Chrome": SavedAppSettings(isMuted: true),
                "com.apple.Safari": SavedAppSettings(isMuted: true),
                "com.spotify.client": SavedAppSettings(volume: 0.6)
            ]
        ),
        MixerProfile(
            id: "night",
            name: "Night",
            icon: "moon.stars.fill",
            triggerBundleIDs: [],
            appSettings: [
                "com.google.Chrome": SavedAppSettings(volume: 0.7, nightMode: true),
                "com.apple.Safari": SavedAppSettings(volume: 0.7, nightMode: true),
                "com.spotify.client": SavedAppSettings(volume: 0.5, nightMode: true)
            ]
        )
    ]
}
