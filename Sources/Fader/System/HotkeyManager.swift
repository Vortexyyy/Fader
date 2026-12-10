import AppKit
import Carbon.HIToolbox
import Foundation

/// Registers global keyboard shortcuts (Cmd+Shift+M / Up / Down / K) and
/// top-bar scroll-wheel volume control without requiring Accessibility permissions for hotkeys.
@MainActor
final class HotkeyManager {
    private var hotKeyRefs: [EventHotKeyRef?] = []
    private var eventHandlerRef: EventHandlerRef?
    private var scrollMonitor: Any?

    private weak var engine: AudioEngine?
    private let hud = HUDController()

    private static var sharedInstance: HotkeyManager?

    func start(engine: AudioEngine) {
        self.engine = engine
        Self.sharedInstance = self
        registerHotKeys()
        installMenuBarScrollMonitor()
    }

    func stop() {
        for ref in hotKeyRefs {
            if let ref { UnregisterEventHotKey(ref) }
        }
        hotKeyRefs.removeAll()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
        if let monitor = scrollMonitor {
            NSEvent.removeMonitor(monitor)
            scrollMonitor = nil
        }
    }

    private func registerHotKeys() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ -> OSStatus in
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr else { return status }
                let id = hotKeyID.id
                Task { @MainActor in
                    HotkeyManager.sharedInstance?.handleHotKey(id: id)
                }
                return noErr
            },
            1,
            &eventType,
            nil,
            &eventHandlerRef
        )

        let modifiers = UInt32(cmdKey | shiftKey)
        let signature = OSType(0x46414452) // 'FADR'

        let bindings: [(UInt32, UInt32)] = [
            (1, UInt32(kVK_ANSI_M)),     // Cmd+Shift+M: Mute focused app
            (2, UInt32(kVK_UpArrow)),    // Cmd+Shift+Up: Focused app +10%
            (3, UInt32(kVK_DownArrow)),  // Cmd+Shift+Down: Focused app -10%
            (4, UInt32(kVK_ANSI_K)),     // Cmd+Shift+K: Toggle Mic Mute
            (5, UInt32(kVK_ANSI_R))      // Cmd+Shift+R: Save 30s audio clip of focused app
        ]

        for (id, keyCode) in bindings {
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: signature, id: id)
            RegisterEventHotKey(keyCode, modifiers, hkID, GetApplicationEventTarget(), 0, &ref)
            hotKeyRefs.append(ref)
        }
    }

    private func handleHotKey(id: UInt32) {
        guard let engine else { return }
        switch id {
        case 1:
            if let app = engine.toggleFocusedAppMute() {
                hud.show(
                    icon: app.icon,
                    title: app.name,
                    subtitle: app.isMuted ? "Muted" : "\(Int(round(app.volume * 100)))%",
                    progress: app.isMuted ? 0 : app.volume / 1.5,
                    isMuted: app.isMuted,
                    isBoosted: !app.isMuted && app.volume > 1.005
                )
            }
        case 2:
            if let app = engine.adjustFocusedAppVolume(delta: 0.1) {
                hud.show(
                    icon: app.icon,
                    title: app.name,
                    subtitle: "\(Int(round(app.volume * 100)))%",
                    progress: app.volume / 1.5,
                    isMuted: app.isMuted,
                    isBoosted: app.volume > 1.005
                )
            }
        case 3:
            if let app = engine.adjustFocusedAppVolume(delta: -0.1) {
                hud.show(
                    icon: app.icon,
                    title: app.name,
                    subtitle: "\(Int(round(app.volume * 100)))%",
                    progress: app.volume / 1.5,
                    isMuted: app.isMuted,
                    isBoosted: app.volume > 1.005
                )
            }
        case 4:
            engine.toggleMicMute()
            hud.show(
                icon: nil,
                title: "Microphone",
                subtitle: engine.isMicMuted ? "Muted" : "Live",
                progress: engine.isMicMuted ? 0 : 1,
                isMuted: engine.isMicMuted
            )
        case 5:
            engine.saveFocusedAppClip()
            hud.show(
                icon: NSWorkspace.shared.frontmostApplication?.icon,
                title: "30s Clip Saved",
                subtitle: "Desktop/Fader Clips",
                progress: 1.0,
                isMuted: false
            )
        default:
            break
        }
    }

    private func installMenuBarScrollMonitor() {
        scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            // Only respond when cursor is in the menu bar area (top 32pt of screen)
            guard let screen = NSScreen.main else { return }
            let mouseY = NSEvent.mouseLocation.y
            guard mouseY >= screen.frame.maxY - 32 else { return }

            let delta = Float(event.scrollingDeltaY) * 0.008
            guard abs(delta) > 0.001 else { return }

            let optionHeld = event.modifierFlags.contains(.option)
            Task { @MainActor in
                guard let engine = self?.engine else { return }
                if optionHeld {
                    _ = engine.adjustFocusedAppVolume(delta: delta)
                } else {
                    engine.setMasterVolume(engine.masterVolume + delta)
                }
            }
        }
    }
}
