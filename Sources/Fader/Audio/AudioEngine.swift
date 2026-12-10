import AppKit
import CoreAudio
import Foundation
import Observation

@Observable
@MainActor
final class AudioEngine {
    var apps: [AudioApp] = []
    var outputDevices: [AudioOutputDevice] = []
    var inputDevices: [AudioInputDevice] = []
    var masterVolume: Float = 1.0
    var isMicMuted: Bool = false
    var autoDuckingEnabled: Bool = false
    var proModeEnabled: Bool = true
    var launchAtLogin: Bool = false
    var onboardingCompleted: Bool = false
    var activeProfileID: String? = nil
    var profiles: [MixerProfile] = []
    var lastError: String?

    private let store = SettingsStore()
    private var controllers: [String: ProcessTapController] = [:]
    private var deviceMixes: [String: [String: SavedAppSettings]] = [:]
    private var pinnedApps: Set<String> = []
    private var currentDefaultDeviceUID: String = "default"
    private var batteryMap: [String: Int] = [:]
    private var pollTimer: Timer?
    private var vuTimer: Timer?
    private var batteryTick = 0
    private let ownPID = ProcessInfo.processInfo.processIdentifier

    private static let callBundleIDs: Set<String> = [
        "com.hnc.Discord",
        "us.zoom.xos",
        "com.apple.FaceTime",
        "com.microsoft.teams2",
        "com.tinyspeck.slackmacgap"
    ]

    var hasAnyMutedApp: Bool {
        apps.contains(where: \.isMuted)
    }

    var hasAnyBoostedApp: Bool {
        apps.contains(where: { !$0.isMuted && $0.volume > 1.005 })
    }

    init() {
        deviceMixes = store.loadDeviceMixes()
        pinnedApps = store.loadPinnedApps()
        profiles = store.loadProfiles()
        autoDuckingEnabled = store.autoDuckingEnabled
        proModeEnabled = store.proModeEnabled
        launchAtLogin = store.launchAtLogin
        onboardingCompleted = store.onboardingCompleted

        refresh()
        startTimers()
    }

    private func startTimers() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }

        vuTimer?.invalidate()
        vuTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.updateVULevels()
            }
        }
    }

    private func updateVULevels() {
        guard !controllers.isEmpty else { return }
        for i in apps.indices {
            if let controller = controllers[apps[i].id] {
                apps[i].level = controller.currentLevel()
            } else {
                apps[i].level = 0.0
            }
        }
    }

    private var currentMix: [String: SavedAppSettings] {
        get { deviceMixes[currentDefaultDeviceUID] ?? [:] }
        set {
            deviceMixes[currentDefaultDeviceUID] = newValue
            store.saveDeviceMixes(deviceMixes)
        }
    }

    func refresh() {
        // Refresh Bluetooth batteries periodically (~every 15s) on a background queue
        batteryTick += 1
        if batteryTick == 1 || batteryTick % 10 == 0 {
            Task.detached(priority: .utility) {
                let map = CoreAudioHelpers.fetchBluetoothBatteries()
                await MainActor.run { [weak self] in
                    self?.batteryMap = map
                }
            }
        }

        outputDevices = CoreAudioHelpers.getOutputDevices(batteryMap: batteryMap)
        inputDevices = CoreAudioHelpers.getInputDevices()
        isMicMuted = CoreAudioHelpers.isMicMuted()

        if let sysVol = CoreAudioHelpers.getSystemVolume() {
            masterVolume = sysVol
        }

        // Per-device volume memory: detect default output device switch
        let newDefaultUID = outputDevices.first(where: \.isDefault)?.uid ?? "default"
        if newDefaultUID != currentDefaultDeviceUID {
            currentDefaultDeviceUID = newDefaultUID
            // Rebuild active taps for the new default device's saved mix
            stopAll()
        }

        let validOutputUIDs = Set(outputDevices.map(\.uid))

        // 1. Map all running regular GUI apps
        var appMap: [String: (pid: pid_t, name: String, bundleID: String, icon: NSImage?, procIDs: [AudioObjectID], isPlaying: Bool)] = [:]
        let regularApps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != ownPID
        }
        for app in regularApps {
            let bundleID = app.bundleIdentifier ?? "pid.\(app.processIdentifier)"
            let name = app.localizedName ?? bundleID
            appMap[bundleID] = (
                pid: app.processIdentifier,
                name: name,
                bundleID: bundleID,
                icon: app.icon,
                procIDs: [],
                isPlaying: false
            )
        }

        // 2. Attach CoreAudio processes (grouping helper renderers under parent app)
        let processIDs = CoreAudioHelpers.getAllProcessObjectIDs()
        for procID in processIDs {
            guard let pid = CoreAudioHelpers.getProcessPID(procID),
                  pid != ownPID,
                  pid > 0 else { continue }

            let isPlaying = CoreAudioHelpers.isProcessRunningOutput(procID)
            let runningApp = NSRunningApplication(processIdentifier: pid)
            let rawBundleID = runningApp?.bundleIdentifier ?? "pid.\(pid)"

            let targetKey: String
            if appMap[rawBundleID] != nil {
                targetKey = rawBundleID
            } else if let parentKey = appMap.keys.first(where: { rawBundleID.hasPrefix($0 + ".") }) {
                targetKey = parentKey
            } else if isPlaying {
                let name = runningApp?.localizedName ?? rawBundleID
                appMap[rawBundleID] = (
                    pid: pid,
                    name: name,
                    bundleID: rawBundleID,
                    icon: runningApp?.icon,
                    procIDs: [],
                    isPlaying: false
                )
                targetKey = rawBundleID
            } else {
                continue
            }

            if var entry = appMap[targetKey] {
                entry.procIDs.append(procID)
                if isPlaying { entry.isPlaying = true }
                appMap[targetKey] = entry
            }
        }

        // Auto-ducking detection: is any call app currently playing audio?
        let isCallActive = autoDuckingEnabled && appMap.contains { key, entry in
            entry.isPlaying && Self.callBundleIDs.contains(key)
        }

        // 3. Build visible list: playing audio, pinned, or custom settings on a live audio process
        var discovered: [AudioApp] = []
        var activeKeys = Set<String>()

        for (key, entry) in appMap {
            var saved = currentMix[key] ?? SavedAppSettings()

            // Auto-fallback if a routed output device was disconnected
            if let routed = saved.outputDeviceUID, !validOutputUIDs.contains(routed) {
                saved.outputDeviceUID = nil
                var mix = currentMix
                mix[key] = saved
                currentMix = mix
            }
            if let secondary = saved.secondaryOutputDeviceUID, !validOutputUIDs.contains(secondary) {
                saved.secondaryOutputDeviceUID = nil
                var mix = currentMix
                mix[key] = saved
                currentMix = mix
            }

            let isPinned = pinnedApps.contains(key)
            let hasCustom = !saved.isDefault
            guard entry.isPlaying || isPinned || (hasCustom && !entry.procIDs.isEmpty) else {
                continue
            }

            activeKeys.insert(key)
            let existingLevel = controllers[key]?.currentLevel() ?? 0.0
            let audioApp = AudioApp(
                id: key,
                pid: entry.pid,
                processObjectIDs: entry.procIDs.sorted(),
                name: entry.name,
                bundleID: entry.bundleID,
                icon: entry.icon,
                isPlaying: entry.isPlaying,
                isPinned: isPinned,
                level: existingLevel,
                settings: saved
            )
            discovered.append(audioApp)

            let duckMultiplier: Float = (isCallActive && !Self.callBundleIDs.contains(key)) ? 0.25 : 1.0
            syncTap(for: audioApp, duckMultiplier: duckMultiplier)
        }

        for (key, controller) in controllers where !activeKeys.contains(key) {
            controller.stop()
            controllers.removeValue(forKey: key)
        }

        apps = discovered.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
            if lhs.isPlaying != rhs.isPlaying { return lhs.isPlaying && !rhs.isPlaying }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    // MARK: - Master & Mic Controls

    func setMasterVolume(_ value: Float) {
        masterVolume = max(0, min(1, value))
        CoreAudioHelpers.setSystemVolume(masterVolume)
    }

    func toggleMicMute() {
        isMicMuted.toggle()
        CoreAudioHelpers.setMicMuted(isMicMuted)
    }

    func selectInputDevice(_ deviceID: AudioDeviceID) {
        CoreAudioHelpers.setDefaultInputDevice(deviceID)
        refresh()
    }

    // MARK: - Per-App Controls

    func updateAppSettings(_ appID: String, mutate: (inout SavedAppSettings) -> Void) {
        guard let index = apps.firstIndex(where: { $0.id == appID }) else { return }
        var updated = apps[index].settings
        mutate(&updated)
        apps[index].settings = updated

        var mix = currentMix
        if updated.isDefault {
            mix.removeValue(forKey: appID)
        } else {
            mix[appID] = updated
        }
        currentMix = mix
        activeProfileID = nil
        syncTap(for: apps[index], duckMultiplier: 1.0)
    }

    func setVolume(for appID: String, volume: Float) {
        updateAppSettings(appID) { s in
            s.volume = max(0, min(1.5, volume))
            if s.volume > 0 && s.isMuted { s.isMuted = false }
        }
    }

    func toggleMute(for appID: String) {
        updateAppSettings(appID) { $0.isMuted.toggle() }
    }

    func setOutputDevice(for appID: String, deviceUID: String?) {
        if let existing = controllers.removeValue(forKey: appID) { existing.stop() }
        updateAppSettings(appID) { $0.outputDeviceUID = deviceUID }
    }

    func setSecondaryOutputDevice(for appID: String, deviceUID: String?) {
        if let existing = controllers.removeValue(forKey: appID) { existing.stop() }
        updateAppSettings(appID) { $0.secondaryOutputDeviceUID = deviceUID }
    }

    func togglePin(for appID: String) {
        if pinnedApps.contains(appID) {
            pinnedApps.remove(appID)
        } else {
            pinnedApps.insert(appID)
        }
        store.savePinnedApps(pinnedApps)
        refresh()
    }

    func resetApp(_ appID: String) {
        if let existing = controllers.removeValue(forKey: appID) { existing.stop() }
        updateAppSettings(appID) { $0 = SavedAppSettings() }
    }

    // MARK: - Preferences & Profiles

    func setAutoDucking(_ enabled: Bool) {
        autoDuckingEnabled = enabled
        store.autoDuckingEnabled = enabled
        refresh()
    }

    func setProMode(_ enabled: Bool) {
        proModeEnabled = enabled
        store.proModeEnabled = enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLogin = enabled
        store.launchAtLogin = enabled
    }

    func completeOnboarding() {
        onboardingCompleted = true
        store.onboardingCompleted = true
    }

    func applyProfile(_ profile: MixerProfile) {
        stopAll()
        var mix = currentMix
        for (bundleID, settings) in profile.appSettings {
            mix[bundleID] = settings
        }
        currentMix = mix
        activeProfileID = profile.id
        refresh()
    }

    // MARK: - Focused App Hotkey Actions

    func adjustFocusedAppVolume(delta: Float) -> AudioApp? {
        guard let front = NSWorkspace.shared.frontmostApplication,
              let bundleID = front.bundleIdentifier else { return nil }
        if !apps.contains(where: { $0.id == bundleID }) {
            pinnedApps.insert(bundleID)
            refresh()
        }
        guard let app = apps.first(where: { $0.id == bundleID }) else { return nil }
        let next = max(0, min(1.5, app.volume + delta))
        setVolume(for: bundleID, volume: next)
        return apps.first(where: { $0.id == bundleID })
    }

    func toggleFocusedAppMute() -> AudioApp? {
        guard let front = NSWorkspace.shared.frontmostApplication,
              let bundleID = front.bundleIdentifier else { return nil }
        if !apps.contains(where: { $0.id == bundleID }) {
            pinnedApps.insert(bundleID)
            refresh()
        }
        guard apps.contains(where: { $0.id == bundleID }) else { return nil }
        toggleMute(for: bundleID)
        return apps.first(where: { $0.id == bundleID })
    }

    // MARK: - URL Scheme (fader://set?app=Spotify&vol=50)

    func handleURL(_ url: URL) {
        guard url.scheme?.lowercased() == "fader",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        let action = url.host?.lowercased() ?? ""
        let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name.lowercased(), $0.value ?? "") })

        switch action {
        case "set":
            if let appName = query["app"],
               let target = apps.first(where: { $0.name.localizedCaseInsensitiveContains(appName) || $0.bundleID.localizedCaseInsensitiveContains(appName) }),
               let volStr = query["vol"], let volPct = Float(volStr) {
                setVolume(for: target.id, volume: volPct / 100.0)
            }
        case "mute":
            if let appName = query["app"],
               let target = apps.first(where: { $0.name.localizedCaseInsensitiveContains(appName) || $0.bundleID.localizedCaseInsensitiveContains(appName) }) {
                toggleMute(for: target.id)
            }
        case "profile":
            if let name = query["name"],
               let profile = profiles.first(where: { $0.name.localizedCaseInsensitiveContains(name) }) {
                applyProfile(profile)
            }
        default:
            break
        }
    }

    func stopAll() {
        for controller in controllers.values {
            controller.stop()
        }
        controllers.removeAll()
    }

    private func syncTap(for app: AudioApp, duckMultiplier: Float) {
        let needsTap = !app.settings.isDefault || duckMultiplier < 0.99
        if !needsTap || app.processObjectIDs.isEmpty {
            if let existing = controllers.removeValue(forKey: app.id) {
                existing.stop()
            }
            return
        }

        let targetUID = app.settings.outputDeviceUID ?? outputDevices.first(where: \.isDefault)?.uid
        guard let uid = targetUID else {
            lastError = "No active audio output device found."
            return
        }

        if let existing = controllers[app.id],
           existing.processObjectIDs == app.processObjectIDs,
           existing.outputDeviceUID == uid,
           existing.secondaryOutputDeviceUID == app.settings.secondaryOutputDeviceUID {
            existing.update(settings: app.settings, duckMultiplier: duckMultiplier)
            return
        }

        if let existing = controllers.removeValue(forKey: app.id) {
            existing.stop()
        }

        do {
            let controller = try ProcessTapController(
                processObjectIDs: app.processObjectIDs,
                outputDeviceUID: uid,
                secondaryOutputDeviceUID: app.settings.secondaryOutputDeviceUID,
                settings: app.settings,
                duckMultiplier: duckMultiplier
            )
            controllers[app.id] = controller
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }
}
