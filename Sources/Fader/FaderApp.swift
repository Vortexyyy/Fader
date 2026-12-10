import AppKit
import SwiftUI

@main
struct FaderApp: App {
    @State private var engine = AudioEngine()
    @State private var hotkeys = HotkeyManager()
    @State private var didStartHotkeys = false

    private var menuBarIcon: String {
        if engine.isMicMuted { return "mic.slash.fill" }
        if engine.hasAnyMutedApp { return "speaker.slash.fill" }
        if engine.hasAnyBoostedApp { return "speaker.wave.3.fill" }
        return "slider.vertical.3"
    }

    var body: some Scene {
        MenuBarExtra("Fader", systemImage: menuBarIcon) {
            MixerView(engine: engine)
                .onAppear {
                    if !didStartHotkeys {
                        hotkeys.start(engine: engine)
                        didStartHotkeys = true
                    }
                }
                .onOpenURL { url in
                    engine.handleURL(url)
                }
        }
        .menuBarExtraStyle(.window)
    }
}
