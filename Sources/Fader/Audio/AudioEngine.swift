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
    var masterSpectrum: [Float] = [Float](repeating: 0, count: 12)
    var isMicMuted: Bool = false
    var micGain: Float = 1.0
    var micUsingApps: [String] = []
    var autoDuckingEnabled: Bool = false
    var nightScheduleEnabled: Bool = false
    var notchModeEnabled: Bool = false
    var proModeEnabled: Bool = true
    var launchAtLogin: Bool = false
    var onboardingCompleted: Bool = false
    var activeProfileID: String? = nil
    var selectedAutoEQ: AutoEQPreset = .flat
    var soloedAppID: String? = nil
    var profiles: [MixerProfile] = []
    var excludedApps: Set<String> = []
    var sleepTimerRemainingSeconds: Int = 0
    var nowPlaying: NowPlayingInfo? = nil
    var nowPlayingArtwork: NSImage? = nil
    private var lastArtworkURL: String? = nil
    var toastMessage: String? = nil
    var lastError: String? = nil

    private let store = SettingsStore()
    private var controllers: [String: ProcessTapController] = [:]
    private var deviceMixes: [String: [String: SavedAppSettings]] = [:]
    private var pinnedApps: Set<String> = []
    private var currentDefaultDeviceUID: String = "default"
    private var batteryMap: [String: Int] = [:]
    private var lastCoreAudioProcCount: Int = 0
    private var lastTriggeredProfileID: String? = nil
    private var pollTimer: Timer?
    private var vuTimer: Timer?
    private var sleepTimer: Timer?
    private var sleepInitialMaster: Float = 1.0
    private var sleepTotalSeconds: Int = 0
    private var tickCount = 0
    private let ownPID = ProcessInfo.processInfo.processIdentifier

    private static let callBundleIDs: Set<String> = [
        "com.hnc.Discord",
        "us.zoom.xos",
        "com.apple.FaceTime",
        "com.microsoft.teams2",
        "com.tinyspeck.slackmacgap"
    ]

    var hasAnyMutedApp: Bool { apps.contains(where: \.isMuted) }
    var hasAnyBoostedApp: Bool { apps.contains(where: { !$0.isMuted && $0.volume > 1.005 }) }

    init() {
        deviceMixes = store.loadDeviceMixes()
        pinnedApps = store.loadPinnedApps()
        excludedApps = store.loadExcludedApps()
        profiles = store.loadProfiles()
        autoDuckingEnabled = store.autoDuckingEnabled
        nightScheduleEnabled = store.nightScheduleEnabled
        notchModeEnabled = store.notchModeEnabled
        proModeEnabled = store.proModeEnabled
        launchAtLogin = store.launchAtLogin
        onboardingCompleted = store.onboardingCompleted

        refresh()
        startTimers()
        installWakeObserver()
    }

    private func installWakeObserver() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.stopAll()
                try? await Task.sleep(for: .seconds(1))
                self?.refresh()
            }
        }
    }

    private func startTimers() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }

        vuTimer?.invalidate()
        vuTimer = Timer.scheduledTimer(withTimeInterval: 0.075, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.updateMetrics()
            }
        }
    }

    private func updateMetrics() {
        guard !controllers.isEmpty else {
            if masterSpectrum.contains(where: { $0 > 0.01 }) {
                masterSpectrum = [Float](repeating: 0, count: 12)
            }
            return
        }
        var combined = [Float](repeating: 0, count: 12)
        for i in apps.indices {
            if let controller = controllers[apps[i].id] {
                let m = controller.currentMetrics()
                apps[i].level = m.vu
                apps[i].peakDB = m.db
                apps[i].isClipping = m.clipping
                let spec = controller.currentSpectrum()
                for b in 0..<min(12, spec.count) {
                    combined[b] = max(combined[b], spec[b])
                }
            } else {
                apps[i].level = 0.0
                apps[i].peakDB = -60.0
                apps[i].isClipping = false
            }
        }
        masterSpectrum = combined
    }

    private var currentMix: [String: SavedAppSettings] {
        get { deviceMixes[currentDefaultDeviceUID] ?? [:] }
        set {
            deviceMixes[currentDefaultDeviceUID] = newValue
            store.saveDeviceMixes(deviceMixes)
        }
    }

    func showToast(_ message: String) {
        toastMessage = message
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.2))
            if self.toastMessage == message {
                self.toastMessage = nil
            }
        }
    }

    func refresh() {
        tickCount += 1

        // Periodically refresh Bluetooth batteries & Now Playing (~every 6s / 15s)
        if tickCount == 1 || tickCount % 10 == 0 {
            Task.detached(priority: .utility) {
                let map = CoreAudioHelpers.fetchBluetoothBatteries()
                await MainActor.run { [weak self] in self?.batteryMap = map }
            }
        }
        // Refresh Now Playing every tick (~1.5s) off the main thread so it stays snappy
        refreshNowPlaying()

        outputDevices = CoreAudioHelpers.getOutputDevices(batteryMap: batteryMap)
        inputDevices = CoreAudioHelpers.getInputDevices()
        isMicMuted = CoreAudioHelpers.isMicMuted()
        if let gain = CoreAudioHelpers.getMicGain() {
            micGain = gain
        }

        if let sysVol = CoreAudioHelpers.getSystemVolume() {
            masterVolume = sysVol
        }

        // Time-of-day Night Schedule (23:00 - 07:00): cap Master at 60%
        let hour = Calendar.current.component(.hour, from: Date())
        let isNightHours = nightScheduleEnabled && (hour >= 23 || hour < 7)
        if isNightHours && masterVolume > 0.60 {
            setMasterVolume(0.60)
        }

        // Per-device volume memory
        let newDefaultUID = outputDevices.first(where: \.isDefault)?.uid ?? "default"
        if newDefaultUID != currentDefaultDeviceUID {
            currentDefaultDeviceUID = newDefaultUID
            stopAll()
        }

        let validOutputUIDs = Set(outputDevices.map(\.uid))

        // 1. Map all running regular GUI apps
        var appMap: [String: (pid: pid_t, name: String, bundleID: String, icon: NSImage?, procIDs: [AudioObjectID], isPlaying: Bool)] = [:]
        let regularApps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != ownPID
        }
        let runningBundleIDs = Set(regularApps.compactMap(\.bundleIdentifier))

        // App-triggered profile automation
        for profile in profiles where !profile.triggerBundleIDs.isEmpty {
            if !runningBundleIDs.isDisjoint(with: profile.triggerBundleIDs) {
                if lastTriggeredProfileID != profile.id {
                    lastTriggeredProfileID = profile.id
                    applyProfile(profile)
                    return
                }
            }
        }

        for app in regularApps {
            let bundleID = app.bundleIdentifier ?? "pid.\(app.processIdentifier)"
            guard !excludedApps.contains(bundleID) else { continue }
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

        // 2. Attach CoreAudio processes + coreaudiod watchdog
        let processIDs = CoreAudioHelpers.getAllProcessObjectIDs()
        if lastCoreAudioProcCount > 0 && processIDs.isEmpty && !controllers.isEmpty {
            // coreaudiod likely restarted — reset stale taps so they re-attach cleanly
            stopAll()
        }
        lastCoreAudioProcCount = processIDs.count

        var listeningApps: [String] = []
        for procID in processIDs {
            guard let pid = CoreAudioHelpers.getProcessPID(procID),
                  pid != ownPID,
                  pid > 0 else { continue }

            let isPlaying = CoreAudioHelpers.isProcessRunningOutput(procID)
            let isRecording = CoreAudioHelpers.isProcessRunningInput(procID)
            let runningApp = NSRunningApplication(processIdentifier: pid)
            let rawBundleID = runningApp?.bundleIdentifier ?? "pid.\(pid)"
            guard !excludedApps.contains(rawBundleID) else { continue }

            if isRecording, let recName = runningApp?.localizedName, !recName.isEmpty {
                if !listeningApps.contains(recName) {
                    listeningApps.append(recName)
                }
            }

            let targetKey: String
            if appMap[rawBundleID] != nil {
                targetKey = rawBundleID
            } else if let parentKey = appMap.keys.first(where: { rawBundleID.hasPrefix($0 + ".") }) {
                targetKey = parentKey
            } else if rawBundleID.contains("systemsoundserverd") || runningApp?.localizedName == "systemsoundserverd" {
                let sysKey = "com.apple.systemsoundserverd"
                if appMap[sysKey] == nil {
                    appMap[sysKey] = (
                        pid: pid,
                        name: "System Sounds",
                        bundleID: sysKey,
                        icon: NSImage(systemSymbolName: "bell.badge.fill", accessibilityDescription: "System Sounds"),
                        procIDs: [],
                        isPlaying: false
                    )
                }
                targetKey = sysKey
            } else if isPlaying, let name = runningApp?.localizedName, !name.isEmpty {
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
        micUsingApps = listeningApps

        let isCallActive = autoDuckingEnabled && appMap.contains { key, entry in
            entry.isPlaying && Self.callBundleIDs.contains(key)
        }

        // 3. Build visible list
        var discovered: [AudioApp] = []
        var activeKeys = Set<String>()

        for (key, entry) in appMap {
            var saved = currentMix[key] ?? SavedAppSettings()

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

            if isNightHours {
                saved.nightMode = true
            }

            let isPinned = pinnedApps.contains(key)
            let hasCustom = !saved.isDefault
            guard entry.isPlaying || isPinned || (hasCustom && !entry.procIDs.isEmpty) else {
                continue
            }

            activeKeys.insert(key)
            let existingLevel = controllers[key]?.currentLevel() ?? 0.0
            let isSoloed = (soloedAppID == key)
            let audioApp = AudioApp(
                id: key,
                pid: entry.pid,
                processObjectIDs: entry.procIDs.sorted(),
                name: entry.name,
                bundleID: entry.bundleID,
                icon: entry.icon,
                isPlaying: entry.isPlaying,
                isPinned: isPinned,
                isSoloed: isSoloed,
                level: existingLevel,
                settings: saved
            )
            discovered.append(audioApp)

            let effectiveDuck: Float
            if let soloID = soloedAppID, soloID != key {
                effectiveDuck = 0.0
            } else if isCallActive && !Self.callBundleIDs.contains(key) {
                effectiveDuck = 0.25
            } else {
                effectiveDuck = 1.0
            }
            syncTap(for: audioApp, duckMultiplier: effectiveDuck)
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

    func refreshNowPlaying() {
        Task.detached(priority: .utility) {
            let info = NowPlayingBridge.fetch()
            await MainActor.run { [weak self] in
                guard let self else { return }
                if self.nowPlaying != info {
                    self.nowPlaying = info
                }
                if let urlStr = info?.artworkURL, urlStr != self.lastArtworkURL, let url = URL(string: urlStr) {
                    self.lastArtworkURL = urlStr
                    Task.detached(priority: .utility) {
                        if let (data, _) = try? await URLSession.shared.data(from: url),
                           let img = NSImage(data: data) {
                            await MainActor.run { [weak self] in
                                self?.nowPlayingArtwork = img
                            }
                        }
                    }
                } else if info?.artworkURL == nil {
                    self.lastArtworkURL = nil
                    self.nowPlayingArtwork = nil
                }
            }
        }
    }

    // MARK: - Master, Mic & Sleep Timer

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

    func selectDefaultOutputDevice(_ deviceID: AudioDeviceID) {
        CoreAudioHelpers.setDefaultOutputDevice(deviceID)
        refresh()
        if let name = outputDevices.first(where: { $0.id == deviceID })?.name {
            showToast("Output: \(name)")
        }
    }

    func setMicGain(_ value: Float) {
        micGain = max(0, min(1, value))
        CoreAudioHelpers.setMicGain(micGain)
    }

    func startSleepTimer(minutes: Int) {
        cancelSleepTimer()
        sleepTotalSeconds = minutes * 60
        sleepTimerRemainingSeconds = sleepTotalSeconds
        sleepInitialMaster = masterVolume
        showToast("Sleep fade: \(minutes)m")

        sleepTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.sleepTimerRemainingSeconds -= 1
                let fraction = Float(max(0, self.sleepTimerRemainingSeconds)) / Float(max(1, self.sleepTotalSeconds))
                self.setMasterVolume(self.sleepInitialMaster * fraction)
                if self.sleepTimerRemainingSeconds <= 0 {
                    self.cancelSleepTimer()
                    NowPlayingBridge.pause()
                    self.showToast("Sleep timer finished")
                }
            }
        }
    }

    func cancelSleepTimer() {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepTimerRemainingSeconds = 0
    }

    // MARK: - Per-App Controls

    func updateAppSettings(_ appID: String, mutate: (inout SavedAppSettings) -> Void) {
        guard let index = apps.firstIndex(where: { $0.id == appID }) else { return }
        var updated = apps[index].settings
        mutate(&updated)
        updated.volume = min(updated.volume, updated.maxCeiling)
        apps[index].settings = updated

        var mix = currentMix
        if updated.isDefault {
            mix.removeValue(forKey: appID)
        } else {
            mix[appID] = updated
        }
        currentMix = mix
        activeProfileID = nil

        let duck: Float = (soloedAppID != nil && soloedAppID != appID) ? 0.0 : 1.0
        syncTap(for: apps[index], duckMultiplier: duck)
    }

    func setVolume(for appID: String, volume: Float) {
        updateAppSettings(appID) { s in
            s.volume = max(0, min(s.maxCeiling, volume))
            if s.volume > 0 && s.isMuted { s.isMuted = false }
        }
    }

    func toggleMute(for appID: String) {
        updateAppSettings(appID) { $0.isMuted.toggle() }
    }

    func toggleSolo(for appID: String) {
        if soloedAppID == appID {
            soloedAppID = nil
            showToast("Solo cleared")
        } else {
            soloedAppID = appID
            if let name = apps.first(where: { $0.id == appID })?.name {
                showToast("Solo: \(name)")
            }
        }
        refresh()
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
        if pinnedApps.contains(appID) { pinnedApps.remove(appID) }
        else { pinnedApps.insert(appID) }
        store.savePinnedApps(pinnedApps)
        refresh()
    }

    func excludeApp(_ appID: String) {
        excludedApps.insert(appID)
        store.saveExcludedApps(excludedApps)
        if let existing = controllers.removeValue(forKey: appID) { existing.stop() }
        refresh()
        showToast("App hidden")
    }

    func clearExcludedApps() {
        excludedApps.removeAll()
        store.saveExcludedApps(excludedApps)
        refresh()
        showToast("Restored hidden apps")
    }

    func resetApp(_ appID: String) {
        if let existing = controllers.removeValue(forKey: appID) { existing.stop() }
        updateAppSettings(appID) { $0 = SavedAppSettings() }
    }

    func resetAllApps() {
        stopAll()
        currentMix = [:]
        soloedAppID = nil
        activeProfileID = nil
        refresh()
        showToast("Reset all apps to 100%")
    }

    func deleteProfile(_ profileID: String) {
        profiles.removeAll { $0.id == profileID }
        store.saveProfiles(profiles)
        if activeProfileID == profileID { activeProfileID = nil }
        showToast("Profile deleted")
    }

    func copyDebugInfo() {
        let info = """
        Fader Debug Info (No personal data)
        macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)
        Output Devices: \(outputDevices.count) (Default: \(outputDevices.first(where: \.isDefault)?.name ?? "None"))
        Input Devices: \(inputDevices.count)
        Active Apps: \(apps.count) | Active Taps: \(controllers.count)
        Last Error: \(lastError ?? "None")
        """
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(info, forType: .string)
        showToast("Copied debug info")
    }

    func saveFocusedAppClip() {
        guard let front = NSWorkspace.shared.frontmostApplication,
              let bundleID = front.bundleIdentifier else { return }
        saveClip(for: bundleID)
    }

    func saveClip(for appID: String) {
        guard let app = apps.first(where: { $0.id == appID }) else { return }
        if controllers[appID] == nil && !app.processObjectIDs.isEmpty {
            syncTap(for: app, duckMultiplier: 1.0, forceStart: true)
        }
        guard let controller = controllers[appID] else {
            showToast("Play audio first to clip")
            return
        }
        do {
            let url = try controller.saveClip(appName: app.name)
            showToast("Saved clip: \(url.lastPathComponent)")
        } catch {
            showToast("Clip failed: \(error.localizedDescription)")
        }
    }

    // MARK: - AutoEQ, Profiles & Config Export/Import

    func applyAutoEQ(_ preset: AutoEQPreset) {
        selectedAutoEQ = preset
        for app in apps {
            updateAppSettings(app.id) { $0.eq = preset.eq }
        }
        showToast("AutoEQ: \(preset.rawValue)")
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
        showToast("Profile: \(profile.name)")
    }

    func snapshotCurrentAsProfile(name: String, icon: String = "slider.horizontal.below.rectangle") {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let profile = MixerProfile(
            id: UUID().uuidString,
            name: trimmed,
            icon: icon,
            appSettings: currentMix
        )
        profiles.append(profile)
        store.saveProfiles(profiles)
        activeProfileID = profile.id
        showToast("Saved profile: \(trimmed)")
    }

    func exportConfigJSON() {
        let config = FaderExportConfig(
            deviceMixes: deviceMixes,
            pinnedApps: Array(pinnedApps),
            excludedApps: Array(excludedApps),
            profiles: profiles,
            autoDuckingEnabled: autoDuckingEnabled,
            nightScheduleEnabled: nightScheduleEnabled
        )
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "fader-config.json"
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url,
           let data = try? JSONEncoder().encode(config) {
            try? data.write(to: url)
            showToast("Exported config")
        }
    }

    func importConfigJSON() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url,
           let data = try? Data(contentsOf: url),
           let config = try? JSONDecoder().decode(FaderExportConfig.self, from: data) {
            deviceMixes = config.deviceMixes
            pinnedApps = Set(config.pinnedApps)
            excludedApps = Set(config.excludedApps)
            profiles = config.profiles
            autoDuckingEnabled = config.autoDuckingEnabled
            nightScheduleEnabled = config.nightScheduleEnabled

            store.saveDeviceMixes(deviceMixes)
            store.savePinnedApps(pinnedApps)
            store.saveExcludedApps(excludedApps)
            store.saveProfiles(profiles)
            store.autoDuckingEnabled = autoDuckingEnabled
            store.nightScheduleEnabled = nightScheduleEnabled
            refresh()
            showToast("Imported config")
        }
    }

    // MARK: - Preferences

    func setAutoDucking(_ enabled: Bool) {
        autoDuckingEnabled = enabled
        store.autoDuckingEnabled = enabled
        refresh()
    }

    func setNightSchedule(_ enabled: Bool) {
        nightScheduleEnabled = enabled
        store.nightScheduleEnabled = enabled
        refresh()
    }

    func setNotchMode(_ enabled: Bool) {
        notchModeEnabled = enabled
        store.notchModeEnabled = enabled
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

    // MARK: - Hotkey & URL Scheme Helpers

    func adjustFocusedAppVolume(delta: Float) -> AudioApp? {
        guard let front = NSWorkspace.shared.frontmostApplication,
              let bundleID = front.bundleIdentifier else { return nil }
        if !apps.contains(where: { $0.id == bundleID }) {
            pinnedApps.insert(bundleID)
            refresh()
        }
        guard let app = apps.first(where: { $0.id == bundleID }) else { return nil }
        setVolume(for: bundleID, volume: app.volume + delta)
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
        case "solo":
            if let appName = query["app"],
               let target = apps.first(where: { $0.name.localizedCaseInsensitiveContains(appName) || $0.bundleID.localizedCaseInsensitiveContains(appName) }) {
                toggleSolo(for: target.id)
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

    private func syncTap(for app: AudioApp, duckMultiplier: Float, forceStart: Bool = false) {
        let needsTap = forceStart || app.isPlaying || !app.settings.isDefault || duckMultiplier < 0.99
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
