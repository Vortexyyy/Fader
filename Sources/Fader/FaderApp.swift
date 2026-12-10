import AppKit
import SwiftUI

@main
struct FaderApp: App {
    @State private var engine = AudioEngine()
    @State private var hotkeys = HotkeyManager()
    @State private var midi = MIDIController()
    @State private var remote = RemoteServer()
    @State private var notchPill = NotchPillController()
    @State private var didBootstrap = false

    private var menuBarIcon: String {
        if engine.isMicMuted { return "mic.slash.fill" }
        if engine.soloedAppID != nil { return "headphones" }
        if engine.hasAnyMutedApp { return "speaker.slash.fill" }
        if engine.hasAnyBoostedApp { return "speaker.wave.3.fill" }
        return "slider.vertical.3"
    }

    var body: some Scene {
        MenuBarExtra("Fader", systemImage: menuBarIcon) {
            MixerView(engine: engine, remote: remote)
                .onAppear {
                    if !didBootstrap {
                        hotkeys.start(engine: engine)
                        midi.start(engine: engine)
                        remote.start(engine: engine)
                        didBootstrap = true
                    }
                    notchPill.update(visible: engine.notchModeEnabled, engine: engine)
                }
                .onChange(of: engine.notchModeEnabled) { _, enabled in
                    notchPill.update(visible: enabled, engine: engine)
                }
                .onOpenURL { url in
                    engine.handleURL(url)
                }
        }
        .menuBarExtraStyle(.window)
    }
}
