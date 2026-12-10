import AppKit
import SwiftUI

/// Optional Atoll-style floating Notch Pill anchored at the top-center of the MacBook screen.
@MainActor
final class NotchPillController {
    private var panel: NSPanel?

    func update(visible: Bool, engine: AudioEngine) {
        if !visible {
            panel?.orderOut(nil)
            return
        }

        if panel == nil {
            let p = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 220, height: 34),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.level = .statusBar
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = true
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            p.contentView = NSHostingView(rootView: NotchPillView(engine: engine))
            self.panel = p
        }

        guard let panel, let screen = NSScreen.main else { return }
        let x = screen.frame.midX - 110
        let y = screen.frame.maxY - 36
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        panel.orderFrontRegardless()
    }
}

private struct NotchPillView: View {
    @Bindable var engine: AudioEngine

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "slider.vertical.3")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white.opacity(0.9))

            if let playing = engine.apps.first(where: \.isPlaying) {
                Text(playing.name)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                AudioWaveIndicator()
            } else {
                Text("Fader")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
            }

            Spacer()

            Text("\(Int(round(engine.masterVolume * 100)))%")
                .font(.system(size: 10.5, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white.opacity(0.85))
        }
        .padding(.horizontal, 12)
        .frame(width: 220, height: 32)
        .background(.black.opacity(0.92), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.75))
    }
}
