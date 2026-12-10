import AppKit
import SwiftUI

struct MixerView: View {
    @Bindable var engine: AudioEngine
    @State private var showingSettings = false

    private var defaultDevice: AudioOutputDevice? {
        engine.outputDevices.first(where: \.isDefault)
    }

    private var defaultInput: AudioInputDevice? {
        engine.inputDevices.first(where: \.isDefault)
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            VStack(spacing: 10) {
                if !engine.onboardingCompleted {
                    onboardingCard
                }

                masterCard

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

            Divider().opacity(0.5)
            footer
        }
        .frame(width: 376)
        .background(.ultraThinMaterial)
        .onAppear {
            engine.refresh()
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.accentColor.opacity(0.16))
                    .frame(width: 26, height: 26)
                Image(systemName: "slider.vertical.3")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("Fader")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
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
                }
            }

            Spacer()

            // Compact / Pro mode toggle
            Button {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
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
            .buttonStyle(.plain)
            .help("Toggle Pro / Compact mode")

            Button {
                showingSettings.toggle()
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(.primary.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showingSettings, arrowEdge: .bottom) {
                settingsPopover
            }
            .help("Settings & Hotkeys")

            Button {
                engine.refresh()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(.primary.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Refresh audio apps")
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
            Text("Grant System Audio Recording in Privacy Settings so Fader can adjust per-app volume and EQ.")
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
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.accentColor.opacity(0.1))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(0.25), lineWidth: 0.75)
        )
    }

    private var masterCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("MASTER")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(.tertiary)
                Spacer()
                if engine.autoDuckingEnabled {
                    Label("Auto-Duck", systemImage: "phone.arrow.down.left")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.green)
                }
            }

            VolumeBarSlider(
                value: engine.masterVolume,
                range: 0...1,
                isMuted: engine.masterVolume <= 0.005,
                level: 0,
                tintColor: .accentColor,
                height: 26,
                onChange: { engine.setMasterVolume($0) },
                onToggleMute: {
                    engine.setMasterVolume(engine.masterVolume > 0.005 ? 0.0 : 0.5)
                }
            )
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.primary.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.primary.opacity(0.08), lineWidth: 0.75)
        )
    }

    private var profileBar: some View {
        HStack(spacing: 6) {
            ForEach(engine.profiles) { profile in
                let isActive = engine.activeProfileID == profile.id
                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        engine.applyProfile(profile)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: profile.icon)
                            .font(.system(size: 10))
                        Text(profile.name)
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .foregroundStyle(isActive ? Color.white : Color.secondary)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isActive ? Color.accentColor : Color.primary.opacity(0.05))
                    )
                }
                .buttonStyle(.plain)
            }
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
                let playingCount = engine.apps.filter(\.isPlaying).count
                if playingCount > 0 {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(.green)
                            .frame(width: 6, height: 6)
                        Text("\(playingCount) playing")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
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
                                onSelectOutput: { engine.setOutputDevice(for: app.id, deviceUID: $0) },
                                onSelectSecondaryOutput: { engine.setSecondaryOutputDevice(for: app.id, deviceUID: $0) },
                                onUpdateSettings: { mutate in engine.updateAppSettings(app.id, mutate: mutate) },
                                onTogglePin: { engine.togglePin(for: app.id) },
                                onReset: { engine.resetApp(app.id) }
                            )
                            .transition(.opacity.combined(with: .scale(scale: 0.97)))
                        }
                    }
                    .padding(.vertical, 2)
                    .animation(.spring(response: 0.25, dampingFraction: 0.85), value: engine.apps.map(\.id))
                }
                .frame(height: min(CGFloat(engine.apps.count) * 86, 360))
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
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.yellow.opacity(0.12))
        )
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
        .padding(.vertical, 28)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.primary.opacity(0.03))
        )
    }

    private var footer: some View {
        HStack(spacing: 8) {
            // Quick Mic Mute + Input switcher
            Button {
                engine.toggleMicMute()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: engine.isMicMuted ? "mic.slash.fill" : "mic.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(engine.isMicMuted ? "Mic Muted" : (defaultInput?.name ?? "Mic"))
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                        .frame(maxWidth: 110, alignment: .leading)
                }
                .foregroundStyle(engine.isMicMuted ? Color.red : Color.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Capsule().fill(engine.isMicMuted ? Color.red.opacity(0.14) : Color.primary.opacity(0.06))
                )
            }
            .buttonStyle(.plain)
            .help("Toggle Mic Mute (⌘⇧K)")

            if engine.inputDevices.count > 1 {
                Menu {
                    ForEach(engine.inputDevices) { dev in
                        Button {
                            engine.selectInputDevice(dev.id)
                        } label: {
                            HStack {
                                Text(dev.name)
                                if dev.isDefault { Image(systemName: "checkmark") }
                            }
                        }
                    }
                } label: {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(5)
                        .background(.primary.opacity(0.06), in: Circle())
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Switch Microphone Input")
            }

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

    private var settingsPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Fader Settings")
                .font(.system(size: 13, weight: .semibold))

            Toggle("Auto-Duck during calls", isOn: Binding(
                get: { engine.autoDuckingEnabled },
                set: { engine.setAutoDucking($0) }
            ))
            .font(.system(size: 12))

            Toggle("Launch at Login", isOn: Binding(
                get: { engine.launchAtLogin },
                set: { engine.setLaunchAtLogin($0) }
            ))
            .font(.system(size: 12))

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text("GLOBAL SHORTCUTS")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.tertiary)
                shortcutRow("⌘ ⇧ M", "Mute focused app")
                shortcutRow("⌘ ⇧ ↑ / ↓", "Focused app ±10%")
                shortcutRow("⌘ ⇧ K", "Toggle Mic Mute")
                shortcutRow("Scroll top bar", "Master (⌥ = app)")
            }
        }
        .padding(14)
        .frame(width: 230)
    }

    private func shortcutRow(_ keys: String, _ desc: String) -> some View {
        HStack {
            Text(keys)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(.primary)
            Spacer()
            Text(desc)
                .font(.system(size: 10.5))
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
    let onSelectOutput: (String?) -> Void
    let onSelectSecondaryOutput: (String?) -> Void
    let onUpdateSettings: ((inout SavedAppSettings) -> Void) -> Void
    let onTogglePin: () -> Void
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
                        .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                } else {
                    Image(systemName: "app.fill")
                        .frame(width: 24, height: 24)
                }

                HStack(spacing: 6) {
                    Text(app.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                    if app.isPlaying {
                        AudioWaveIndicator()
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
                    Button(action: onTogglePin) {
                        Image(systemName: app.isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(app.isPinned ? Color.orange : Color.secondary)
                            .frame(width: 20, height: 20)
                            .background(.primary.opacity(0.06), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help(app.isPinned ? "Unpin app" : "Pin app")

                    Button {
                        withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                            isExpanded.toggle()
                        }
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(isExpanded || !app.settings.eq.isFlat || app.settings.nightMode ? tintColor : .secondary)
                            .frame(width: 20, height: 20)
                            .background(.primary.opacity(0.06), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("EQ, Balance, Night Mode & Multi-Output")
                }

                outputDeviceMenu
            }

            VolumeBarSlider(
                value: app.volume,
                range: 0...1.5,
                isMuted: app.isMuted,
                level: app.level,
                tintColor: tintColor,
                height: 22,
                onChange: onVolumeChange,
                onToggleMute: onToggleMute
            )

            if proMode && isExpanded {
                proDrawer
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.primary.opacity(isHovering ? 0.065 : 0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.primary.opacity(isHovering ? 0.14 : 0.08), lineWidth: 0.75)
        )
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
                        .frame(maxWidth: 66)
                }
            }
            .foregroundStyle(app.outputDeviceUID == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(tintColor))
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(
                Capsule().fill(app.outputDeviceUID == nil ? Color.primary.opacity(0.06) : tintColor.opacity(0.16))
            )
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Route app output device")
    }

    private var proDrawer: some View {
        VStack(spacing: 8) {
            Divider().opacity(0.4)

            // 3-band EQ
            HStack(spacing: 10) {
                eqSlider("Bass", value: app.settings.eq.bass) { v in
                    onUpdateSettings { $0.eq.bass = v }
                }
                eqSlider("Mid", value: app.settings.eq.mid) { v in
                    onUpdateSettings { $0.eq.mid = v }
                }
                eqSlider("Treble", value: app.settings.eq.treble) { v in
                    onUpdateSettings { $0.eq.treble = v }
                }
            }

            // Stereo Balance
            HStack(spacing: 6) {
                Text("L")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.tertiary)
                Slider(
                    value: Binding(
                        get: { Double(app.settings.balance) },
                        set: { v in onUpdateSettings { $0.balance = Float(v) } }
                    ),
                    in: -1...1
                )
                .controlSize(.mini)
                Text("R")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.tertiary)
            }

            // Toggles: Mono, Night Mode, Dual Output
            HStack(spacing: 6) {
                pillToggle("Mono", active: app.settings.isMono) {
                    onUpdateSettings { $0.isMono.toggle() }
                }
                pillToggle("Night", active: app.settings.nightMode) {
                    onUpdateSettings { $0.nightMode.toggle() }
                }
                Spacer()
                Menu {
                    Button("None (Single Output)") { onSelectSecondaryOutput(nil) }
                    Divider()
                    ForEach(outputDevices) { dev in
                        Button {
                            onSelectSecondaryOutput(dev.uid)
                        } label: {
                            HStack {
                                Text(dev.name)
                                if app.settings.secondaryOutputDeviceUID == dev.uid {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "hifispeaker.2.fill")
                            .font(.system(size: 9.5))
                        Text(app.settings.secondaryOutputDeviceUID == nil ? "Mirror" : "Dual On")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(app.settings.secondaryOutputDeviceUID == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(tintColor))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(Capsule().fill(.primary.opacity(0.07)))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Mirror audio to a second output device")
            }
        }
        .padding(.top, 2)
    }

    private func eqSlider(_ label: String, value: Float, onChange: @escaping (Float) -> Void) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(label)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "%+.0f", value))
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            Slider(
                value: Binding(get: { Double(value) }, set: { onChange(Float($0)) }),
                in: -12...12
            )
            .controlSize(.mini)
        }
    }

    private func pillToggle(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(active ? Color.white : Color.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Capsule().fill(active ? tintColor : Color.primary.opacity(0.07)))
        }
        .buttonStyle(.plain)
    }
}
