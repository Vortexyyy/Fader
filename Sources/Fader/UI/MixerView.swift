import AppKit
import SwiftUI

struct MixerView: View {
    @Bindable var engine: AudioEngine
    let remote: RemoteServer

    @State private var showingSettings = false
    @State private var showingRemote = false
    @State private var showingNewProfile = false
    @State private var newProfileName = ""

    private var defaultDevice: AudioOutputDevice? {
        engine.outputDevices.first(where: \.isDefault)
    }

    private var defaultInput: AudioInputDevice? {
        engine.inputDevices.first(where: \.isDefault)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                header

                VStack(spacing: 10) {
                    if !engine.onboardingCompleted {
                        onboardingCard
                    }

                    masterCard

                    if let np = engine.nowPlaying, engine.proModeEnabled {
                        nowPlayingCard(np)
                    }

                    if engine.proModeEnabled {
                        profileBar
                    }

                    if let error = engine.lastError {
                        errorBanner(error)
                    }

                    appsSection
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 10)

                Divider().opacity(0.45)
                footer
            }

            if let toast = engine.toastMessage {
                Text(toast)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.82), in: Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.15), lineWidth: 0.75))
                    .padding(.bottom, 44)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: engine.toastMessage)
        .frame(width: 386)
        .background(.ultraThinMaterial)
        .onAppear {
            engine.refresh()
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.accentColor, Color.cyan],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 28, height: 28)
                    .shadow(color: Color.accentColor.opacity(0.35), radius: 4, y: 2)
                Image(systemName: "slider.vertical.3")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text("Fader")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                    if engine.sleepTimerRemainingSeconds > 0 {
                        Text("☾ \(engine.sleepTimerRemainingSeconds / 60)m")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.purple)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(.purple.opacity(0.15), in: Capsule())
                    }
                }
                Menu {
                    ForEach(engine.outputDevices) { dev in
                        Button {
                            engine.selectDefaultOutputDevice(dev.id)
                        } label: {
                            HStack {
                                Text(dev.batteryLevel != nil ? "\(dev.name) (\(dev.batteryLevel!)%)" : dev.name)
                                if dev.isDefault { Image(systemName: "checkmark") }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(defaultDevice?.name ?? "System Output")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if let batt = defaultDevice?.batteryLevel {
                            Text("· \(batt)%")
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .foregroundStyle(batt < 20 ? .red : .green)
                        }
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("One-click switch system audio output")
            }

            Spacer()

            // Wi-Fi Remote QR
            Button {
                showingRemote.toggle()
            } label: {
                Image(systemName: "iphone.radiowaves.left.and.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(.primary.opacity(0.06), in: Circle())
            }
            .buttonStyle(TactileButtonStyle())
            .popover(isPresented: $showingRemote, arrowEdge: .bottom) {
                remotePopover
            }
            .help("iPhone Wi-Fi Remote")

            // Pro / Mini toggle
            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                    engine.setProMode(!engine.proModeEnabled)
                }
            } label: {
                Text(engine.proModeEnabled ? "Pro" : "Mini")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(engine.proModeEnabled ? Color.accentColor : Color.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(
                        Capsule().fill(engine.proModeEnabled ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.06))
                    )
            }
            .buttonStyle(TactileButtonStyle())

            // Settings
            Button {
                showingSettings.toggle()
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(showingSettings ? 60 : 0))
                    .animation(.spring(response: 0.3, dampingFraction: 0.7), value: showingSettings)
                    .frame(width: 24, height: 24)
                    .background(.primary.opacity(0.06), in: Circle())
            }
            .buttonStyle(TactileButtonStyle())
            .popover(isPresented: $showingSettings, arrowEdge: .bottom) {
                settingsPopover
            }
            .help("Settings, Schedules & Hotkeys")
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    private var onboardingCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "waveform.badge.magnifyingglass")
                    .foregroundStyle(Color.accentColor)
                Text("Enable Per-App Audio")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Button("Done") {
                    withAnimation { engine.completeOnboarding() }
                }
                .font(.system(size: 10.5, weight: .semibold))
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)
            }
            Text("Grant System Audio Recording in Privacy Settings so Fader can adjust per-app volume, EQ, and audio clips.")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            Button("Open Privacy Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                    NSWorkspace.shared.open(url)
                }
            }
            .font(.system(size: 10.5, weight: .medium))
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.accentColor.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.accentColor.opacity(0.25), lineWidth: 0.75))
    }

    private var masterCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("MASTER")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(.tertiary)
                Spacer()
                if engine.proModeEnabled {
                    SpectrumView(bands: engine.masterSpectrum)
                        .frame(width: 96)
                }
            }

            VolumeBarSlider(
                value: engine.masterVolume,
                range: 0...1,
                isMuted: engine.masterVolume <= 0.005,
                level: 0,
                tintColor: .white,
                height: 26,
                onChange: { engine.setMasterVolume($0) },
                onToggleMute: {
                    engine.setMasterVolume(engine.masterVolume > 0.005 ? 0.0 : 0.5)
                }
            )
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(.primary.opacity(0.1), lineWidth: 0.75)
        )
    }

    private func nowPlayingCard(_ np: NowPlayingInfo) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Group {
                    if let urlStr = np.artworkURL, let url = URL(string: urlStr) {
                        AsyncImage(url: url) { phase in
                            if let image = phase.image {
                                image
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .transition(.opacity)
                            } else {
                                artworkPlaceholder
                            }
                        }
                        .id(urlStr)
                    } else {
                        artworkPlaceholder
                    }
                }
                .frame(width: 34, height: 34)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(.primary.opacity(0.14), lineWidth: 0.75)
                )
                .shadow(color: .black.opacity(np.isPlaying ? 0.28 : 0.1), radius: np.isPlaying ? 4 : 1, y: 1)
                .scaleEffect(np.isPlaying ? 1.0 : 0.88)
                .opacity(np.isPlaying ? 1.0 : 0.75)
                .animation(.spring(response: 0.3, dampingFraction: 0.72), value: np.isPlaying)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(np.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                        .id("title-\(np.title)")
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                    Text("\(np.artist) · \(np.appName)")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .id("artist-\(np.artist)")
                        .transition(.opacity)
                }
                .animation(.spring(response: 0.28, dampingFraction: 0.82), value: np.title)

                Spacer()

                HStack(spacing: 6) {
                    Button {
                        NowPlayingBridge.previousTrack(appName: np.appName)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { engine.refreshNowPlaying() }
                    } label: {
                        Image(systemName: "backward.fill").font(.system(size: 10))
                    }.buttonStyle(TactileButtonStyle(scale: 0.82))

                    Button {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) {
                            engine.nowPlaying?.isPlaying.toggle()
                        }
                        NowPlayingBridge.togglePlayPause(appName: np.appName)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { engine.refreshNowPlaying() }
                    } label: {
                        Image(systemName: np.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 11))
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 24, height: 24)
                            .background(.primary.opacity(0.09), in: Circle())
                    }.buttonStyle(TactileButtonStyle(scale: 0.82))

                    Button {
                        NowPlayingBridge.nextTrack(appName: np.appName)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { engine.refreshNowPlaying() }
                    } label: {
                        Image(systemName: "forward.fill").font(.system(size: 10))
                    }.buttonStyle(TactileButtonStyle(scale: 0.82))
                }
                .foregroundStyle(.primary)
            }

            // Interactive scrubbing bar when duration is known
            if np.duration > 1 {
                GeometryReader { geo in
                    let pct = CGFloat(max(0, min(1, np.position / np.duration)))
                    ZStack(alignment: .leading) {
                        Capsule().fill(.primary.opacity(0.1))
                        Capsule().fill(Color.green.opacity(0.85))
                            .frame(width: max(4, geo.size.width * pct))
                            .animation(.linear(duration: 0.25), value: pct)
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onEnded { g in
                                let frac = max(0, min(1, Double(g.location.x / max(1, geo.size.width))))
                                let target = frac * np.duration
                                engine.nowPlaying?.position = target
                                NowPlayingBridge.seek(appName: np.appName, seconds: target)
                            }
                    )
                }
                .frame(height: 3.5)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.primary.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.primary.opacity(0.09), lineWidth: 0.75))
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }

    private var artworkPlaceholder: some View {
        ZStack {
            Color.green.opacity(0.14)
            Image(systemName: "music.note")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.green)
        }
    }

    private var profileBar: some View {
        HStack(spacing: 6) {
            ForEach(engine.profiles.prefix(4)) { profile in
                let isActive = engine.activeProfileID == profile.id
                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) {
                        engine.applyProfile(profile)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: profile.icon)
                            .font(.system(size: 10))
                            .symbolEffect(.bounce, value: isActive)
                        Text(profile.name)
                            .font(.system(size: 10.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .foregroundStyle(isActive ? Color.white : Color.secondary)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isActive ? Color.accentColor : Color.primary.opacity(0.05))
                    )
                }
                .buttonStyle(TactileButtonStyle())
            }

            Button {
                showingNewProfile.toggle()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showingNewProfile, arrowEdge: .bottom) {
                VStack(spacing: 8) {
                    Text("Save Current Mix").font(.system(size: 12, weight: .semibold))
                    TextField("Profile name", text: $newProfileName)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 160)
                    Button("Save") {
                        engine.snapshotCurrentAsProfile(name: newProfileName)
                        newProfileName = ""
                        showingNewProfile = false
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(12)
            }
            .help("Save current mix as a new profile")
        }
    }

    private var appsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("APPLICATIONS")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(.tertiary)
                Spacer()
                if engine.soloedAppID != nil {
                    Button("Clear Solo") { engine.toggleSolo(for: engine.soloedAppID!) }
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.yellow)
                        .buttonStyle(.plain)
                } else {
                    let playingCount = engine.apps.filter(\.isPlaying).count
                    if playingCount > 0 {
                        HStack(spacing: 4) {
                            Circle().fill(.green).frame(width: 6, height: 6)
                            Text("\(playingCount) playing")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(.horizontal, 2)

            if engine.apps.isEmpty {
                emptyState
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 8) {
                        ForEach(engine.apps) { app in
                            AppVolumeCard(
                                app: app,
                                proMode: engine.proModeEnabled,
                                outputDevices: engine.outputDevices,
                                onVolumeChange: { engine.setVolume(for: app.id, volume: $0) },
                                onToggleMute: { engine.toggleMute(for: app.id) },
                                onToggleSolo: { engine.toggleSolo(for: app.id) },
                                onSelectOutput: { engine.setOutputDevice(for: app.id, deviceUID: $0) },
                                onSelectSecondaryOutput: { engine.setSecondaryOutputDevice(for: app.id, deviceUID: $0) },
                                onUpdateSettings: { mutate in engine.updateAppSettings(app.id, mutate: mutate) },
                                onTogglePin: { engine.togglePin(for: app.id) },
                                onSaveClip: { engine.saveClip(for: app.id) },
                                onExclude: { engine.excludeApp(app.id) },
                                onReset: { engine.resetApp(app.id) }
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(height: min(CGFloat(engine.apps.count) * 78 + 4, 340))
            }
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.yellow)
            Text(message)
                .font(.system(size: 11))
                .lineLimit(2)
            Spacer()
            Button("Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                    NSWorkspace.shared.open(url)
                }
            }
            .font(.system(size: 11, weight: .medium))
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.yellow.opacity(0.12)))
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "waveform.slash")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(.tertiary)
            Text("No audio playing")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text("Play audio in any app to mix it here.")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.primary.opacity(0.03)))
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button {
                engine.toggleMicMute()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: engine.isMicMuted ? "mic.slash.fill" : "mic.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(engine.isMicMuted ? "Mic Muted" : (defaultInput?.name ?? "Mic"))
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                        .frame(maxWidth: 100, alignment: .leading)
                }
                .foregroundStyle(engine.isMicMuted ? Color.red : Color.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(engine.isMicMuted ? Color.red.opacity(0.14) : Color.primary.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .help("Toggle Mic Mute (⌘⇧K)")

            // Live Mic Gain + Active Mic Listeners indicator
            if !engine.micUsingApps.isEmpty {
                HStack(spacing: 4) {
                    Circle().fill(.orange).frame(width: 6, height: 6)
                    Text(engine.micUsingApps.joined(separator: ", "))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                        .frame(maxWidth: 70)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(.orange.opacity(0.14), in: Capsule())
                .help("Apps currently using your microphone")
            } else {
                Slider(
                    value: Binding(get: { Double(engine.micGain) }, set: { engine.setMicGain(Float($0)) }),
                    in: 0...1
                )
                .controlSize(.mini)
                .frame(width: 58)
                .help("Microphone input gain (\(Int(round(engine.micGain * 100)))%)")
            }

            // Sleep Timer menu
            Menu {
                Button("Fade out in 15 min") { engine.startSleepTimer(minutes: 15) }
                Button("Fade out in 30 min") { engine.startSleepTimer(minutes: 30) }
                Button("Fade out in 60 min") { engine.startSleepTimer(minutes: 60) }
                if engine.sleepTimerRemainingSeconds > 0 {
                    Divider()
                    Button("Cancel Sleep Timer") { engine.cancelSleepTimer() }
                }
            } label: {
                Image(systemName: "moon.zzz.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(engine.sleepTimerRemainingSeconds > 0 ? Color.purple : Color.secondary)
                    .padding(5)
                    .background(.primary.opacity(0.06), in: Circle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Sleep Fade-out Timer")

            Spacer()

            Button {
                engine.stopAll()
                NSApplication.shared.terminate(nil)
            } label: {
                Text("Quit")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(.primary.opacity(0.06), in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private var remotePopover: some View {
        VStack(spacing: 10) {
            Text("iPhone Wi-Fi Remote")
                .font(.system(size: 13, weight: .semibold))
            if let qr = RemoteServer.generateQRCode(from: remote.localURLString) {
                Image(nsImage: qr)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 130, height: 130)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            Text(remote.localURLString)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .padding(14)
    }

    private var settingsPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Fader Settings")
                .font(.system(size: 13, weight: .semibold))

            Toggle("Auto-Duck during calls", isOn: Binding(get: { engine.autoDuckingEnabled }, set: { engine.setAutoDucking($0) }))
                .font(.system(size: 12))
            Toggle("Night Schedule (11pm–7am)", isOn: Binding(get: { engine.nightScheduleEnabled }, set: { engine.setNightSchedule($0) }))
                .font(.system(size: 12))
            Toggle("Notch Floating Pill", isOn: Binding(get: { engine.notchModeEnabled }, set: { engine.setNotchMode($0) }))
                .font(.system(size: 12))
            Toggle("Launch at Login", isOn: Binding(get: { engine.launchAtLogin }, set: { engine.setLaunchAtLogin($0) }))
                .font(.system(size: 12))

            Divider()

            HStack {
                Text("AutoEQ")
                    .font(.system(size: 11.5, weight: .medium))
                Spacer()
                Picker("", selection: Binding(get: { engine.selectedAutoEQ }, set: { engine.applyAutoEQ($0) })) {
                    ForEach(AutoEQPreset.allCases) { preset in
                        Text(preset.rawValue).tag(preset)
                    }
                }
                .labelsHidden()
                .frame(width: 130)
            }

            HStack(spacing: 8) {
                Button("Export JSON") { engine.exportConfigJSON() }
                    .font(.system(size: 11))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button("Import JSON") { engine.importConfigJSON() }
                    .font(.system(size: 11))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }

            HStack(spacing: 8) {
                Button("Reset All Mix") { engine.resetAllApps() }
                    .font(.system(size: 11))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button("Copy Debug Info") { engine.copyDebugInfo() }
                    .font(.system(size: 11))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }

            if !engine.excludedApps.isEmpty {
                Button("Restore \(engine.excludedApps.count) Hidden Apps") {
                    engine.clearExcludedApps()
                }
                .font(.system(size: 11))
                .buttonStyle(.link)
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text("SHORTCUTS & MIDI")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.tertiary)
                shortcutRow("⌘ ⇧ M / ↑ / ↓", "Focused app mute / ±10%")
                shortcutRow("⌘ ⇧ K", "Toggle Mic Mute")
                shortcutRow("⌘ ⇧ R", "Save 30s audio clip")
                shortcutRow("⌥ + Click Mute", "Solo app (DAW mode)")
                shortcutRow("MIDI CC 0–6", "Master & active apps")
            }
        }
        .padding(14)
        .frame(width: 255)
    }

    private func shortcutRow(_ keys: String, _ desc: String) -> some View {
        HStack {
            Text(keys)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
            Spacer()
            Text(desc)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
    }
}

private struct AppVolumeCard: View {
    let app: AudioApp
    let proMode: Bool
    let outputDevices: [AudioOutputDevice]
    let onVolumeChange: (Float) -> Void
    let onToggleMute: () -> Void
    let onToggleSolo: () -> Void
    let onSelectOutput: (String?) -> Void
    let onSelectSecondaryOutput: (String?) -> Void
    let onUpdateSettings: ((inout SavedAppSettings) -> Void) -> Void
    let onTogglePin: () -> Void
    let onSaveClip: () -> Void
    let onExclude: () -> Void
    let onReset: () -> Void

    @State private var isHovering = false
    @State private var isExpanded = false

    private var tintColor: Color {
        IconColorExtractor.accentColor(for: app.bundleID, icon: app.icon)
    }

    private var selectedDeviceName: String? {
        guard let uid = app.outputDeviceUID else { return nil }
        return outputDevices.first(where: { $0.uid == uid })?.name
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                if let icon = app.icon {
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 24, height: 24)
                        .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                } else {
                    Image(systemName: "app.fill").frame(width: 24, height: 24)
                }

                HStack(spacing: 5) {
                    Text(app.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                    if app.isSoloed {
                        Text("SOLO")
                            .font(.system(size: 8.5, weight: .black, design: .rounded))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(.yellow, in: Capsule())
                    }
                    if app.isPlaying {
                        AudioWaveIndicator()
                        if proMode && app.peakDB > -55 {
                            Text(app.isClipping ? "CLIP" : String(format: "%.0f dB", app.peakDB))
                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(app.isClipping ? .red : .secondary)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background((app.isClipping ? Color.red : Color.primary).opacity(0.1), in: Capsule())
                        }
                    }
                }

                Spacer()

                if !app.settings.isDefault {
                    Button(action: onReset) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 20, height: 20)
                            .background(.primary.opacity(0.07), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Reset app")
                }

                if proMode {
                    Button(action: onSaveClip) {
                        Image(systemName: "record.circle")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.red.opacity(0.85))
                            .frame(width: 20, height: 20)
                            .background(.red.opacity(0.1), in: Circle())
                    }
                    .buttonStyle(TactileButtonStyle(scale: 0.85))
                    .help("Save last 30s audio clip to Desktop")

                    Button(action: onTogglePin) {
                        Image(systemName: app.isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(app.isPinned ? Color.orange : Color.secondary)
                            .symbolEffect(.bounce, value: app.isPinned)
                            .frame(width: 20, height: 20)
                            .background(.primary.opacity(0.06), in: Circle())
                    }
                    .buttonStyle(TactileButtonStyle(scale: 0.85))
                    .help(app.isPinned ? "Unpin app" : "Pin app")

                    Button {
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.78)) {
                            isExpanded.toggle()
                        }
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(isExpanded || !app.settings.eq.isFlat || app.settings.nightMode || app.settings.crossfeed ? tintColor : .secondary)
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                            .animation(.spring(response: 0.25, dampingFraction: 0.75), value: isExpanded)
                            .frame(width: 20, height: 20)
                            .background(.primary.opacity(0.06), in: Circle())
                    }
                    .buttonStyle(TactileButtonStyle(scale: 0.85))
                    .help("EQ, Crossfeed, Delay, Ceiling & Dual Output")
                }

                outputDeviceMenu
            }

            VolumeBarSlider(
                value: app.volume,
                range: 0...app.settings.maxCeiling,
                isMuted: app.isMuted,
                level: app.level,
                tintColor: tintColor,
                height: 22,
                onChange: onVolumeChange,
                onToggleMute: {
                    if NSEvent.modifierFlags.contains(.option) {
                        onToggleSolo()
                    } else {
                        onToggleMute()
                    }
                }
            )

            if proMode && isExpanded {
                proDrawer
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(.primary.opacity(isHovering ? 0.065 : 0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(app.isSoloed ? Color.yellow.opacity(0.55) : Color.primary.opacity(isHovering ? 0.14 : 0.08), lineWidth: 0.75)
        )
        .contextMenu {
            Button("Solo \(app.name)") { onToggleSolo() }
            Button("Save Last 30s Clip") { onSaveClip() }
            Button(app.isPinned ? "Unpin" : "Pin") { onTogglePin() }
            Divider()
            Button("Reset App") { onReset() }
            Button("Hide from Fader", role: .destructive) { onExclude() }
        }
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovering = hovering
            }
        }
    }

    private var outputDeviceMenu: some View {
        Menu {
            Button { onSelectOutput(nil) } label: {
                HStack {
                    Text("System Default")
                    if app.outputDeviceUID == nil { Image(systemName: "checkmark") }
                }
            }
            Divider()
            ForEach(outputDevices) { device in
                Button { onSelectOutput(device.uid) } label: {
                    HStack {
                        Text(device.batteryLevel != nil ? "\(device.name) (\(device.batteryLevel!)%)" : device.name)
                        if app.outputDeviceUID == device.uid { Image(systemName: "checkmark") }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: app.outputDeviceUID == nil ? "hifispeaker" : "hifispeaker.fill")
                    .font(.system(size: 10, weight: .semibold))
                if let name = selectedDeviceName {
                    Text(name)
                        .font(.system(size: 10, weight: .medium))
                        .lineLimit(1)
                        .frame(maxWidth: 64)
                }
            }
            .foregroundStyle(app.outputDeviceUID == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(tintColor))
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(Capsule().fill(app.outputDeviceUID == nil ? Color.primary.opacity(0.06) : tintColor.opacity(0.16)))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private var proDrawer: some View {
        VStack(spacing: 8) {
            Divider().opacity(0.4)

            HStack(spacing: 10) {
                eqSlider("Bass", value: app.settings.eq.bass) { v in onUpdateSettings { $0.eq.bass = v } }
                eqSlider("Mid", value: app.settings.eq.mid) { v in onUpdateSettings { $0.eq.mid = v } }
                eqSlider("Treble", value: app.settings.eq.treble) { v in onUpdateSettings { $0.eq.treble = v } }
            }

            HStack(spacing: 10) {
                // Delay
                VStack(spacing: 2) {
                    HStack {
                        Text("Delay").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int(app.settings.delayMs))ms").font(.system(size: 9, design: .monospaced)).foregroundStyle(.tertiary)
                    }
                    Slider(value: Binding(get: { Double(app.settings.delayMs) }, set: { v in onUpdateSettings { $0.delayMs = Float(v) } }), in: 0...500)
                        .controlSize(.mini)
                }

                // Ceiling
                VStack(spacing: 2) {
                    HStack {
                        Text("Max Cap").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int(round(app.settings.maxCeiling * 100)))%").font(.system(size: 9, design: .monospaced)).foregroundStyle(.tertiary)
                    }
                    Slider(value: Binding(get: { Double(app.settings.maxCeiling) }, set: { v in onUpdateSettings { $0.maxCeiling = Float(v) } }), in: 0.2...2.0)
                        .controlSize(.mini)
                }
            }

            // Stereo Balance
            HStack(spacing: 6) {
                Text("L").font(.system(size: 9.5, weight: .bold)).foregroundStyle(.tertiary)
                Slider(value: Binding(get: { Double(app.settings.balance) }, set: { v in onUpdateSettings { $0.balance = Float(v) } }), in: -1...1)
                    .controlSize(.mini)
                Text("R").font(.system(size: 9.5, weight: .bold)).foregroundStyle(.tertiary)
            }

            HStack(spacing: 5) {
                pillToggle("Mono", active: app.settings.isMono) { onUpdateSettings { $0.isMono.toggle() } }
                pillToggle("Night", active: app.settings.nightMode) { onUpdateSettings { $0.nightMode.toggle() } }
                pillToggle("Crossfeed", active: app.settings.crossfeed) { onUpdateSettings { $0.crossfeed.toggle() } }
                Spacer()
                Menu {
                    Button("None (Single Output)") { onSelectSecondaryOutput(nil) }
                    Divider()
                    ForEach(outputDevices) { dev in
                        Button { onSelectSecondaryOutput(dev.uid) } label: {
                            HStack {
                                Text(dev.name)
                                if app.settings.secondaryOutputDeviceUID == dev.uid { Image(systemName: "checkmark") }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "hifispeaker.2.fill").font(.system(size: 9.5))
                        Text(app.settings.secondaryOutputDeviceUID == nil ? "Mirror" : "Dual").font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(app.settings.secondaryOutputDeviceUID == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(tintColor))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(Capsule().fill(.primary.opacity(0.07)))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
        }
        .padding(.top, 2)
    }

    private func eqSlider(_ label: String, value: Float, onChange: @escaping (Float) -> Void) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(label).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "%+.0f", value)).font(.system(size: 9, weight: .medium, design: .monospaced)).foregroundStyle(.tertiary)
            }
            Slider(value: Binding(get: { Double(value) }, set: { onChange(Float($0)) }), in: -12...12)
                .controlSize(.mini)
        }
    }

    private func pillToggle(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(active ? Color.white : Color.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3.5)
                .background(Capsule().fill(active ? tintColor : Color.primary.opacity(0.07)))
        }
        .buttonStyle(.plain)
    }
}
