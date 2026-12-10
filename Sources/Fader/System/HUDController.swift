import AppKit
import SwiftUI

/// Native translucent floating HUD shown when adjusting volume/mute via global hotkeys.
@MainActor
final class HUDController {
    private var panel: NSPanel?
    private var dismissWorkItem: DispatchWorkItem?

    func show(icon: NSImage?, title: String, subtitle: String, progress: Float, isMuted: Bool, isBoosted: Bool = false) {
        dismissWorkItem?.cancel()

        let hudView = HUDContentView(
            icon: icon,
            title: title,
            subtitle: subtitle,
            progress: progress,
            isMuted: isMuted,
            isBoosted: isBoosted
        )

        if panel == nil {
            let p = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 250, height: 68),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.level = .floating
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = true
            p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
            self.panel = p
        }

        guard let panel else { return }
        panel.contentView = NSHostingView(rootView: hudView)

        if let screen = NSScreen.main {
            let screenFrame = screen.visibleFrame
            let x = screenFrame.midX - 125
            let y = screenFrame.minY + 72
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }

        panel.alphaValue = 1.0
        panel.orderFrontRegardless()

        let item = DispatchWorkItem { [weak self] in
            guard let panel = self?.panel else { return }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.25
                panel.animator().alphaValue = 0.0
            } completionHandler: {
                Task { @MainActor in
                    panel.orderOut(nil)
                }
            }
        }
        dismissWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.35, execute: item)
    }
}

private struct HUDContentView: View {
    let icon: NSImage?
    let title: String
    let subtitle: String
    let progress: Float
    let isMuted: Bool
    let isBoosted: Bool

    var body: some View {
        HStack(spacing: 12) {
            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 34, height: 34)
            } else {
                Image(systemName: isMuted ? "mic.slash.fill" : "mic.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(isMuted ? .red : .accentColor)
                    .frame(width: 34, height: 34)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                    Spacer()
                    Text(subtitle)
                        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(isMuted ? .red : (isBoosted ? .orange : .secondary))
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(.primary.opacity(0.12))
                        Capsule()
                            .fill(isMuted ? Color.red : (isBoosted ? Color.orange : Color.accentColor))
                            .frame(width: max(6, geo.size.width * CGFloat(max(0, min(1, progress)))))
                    }
                }
                .frame(height: 6)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: 250, height: 68)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.primary.opacity(0.14), lineWidth: 0.75)
        )
    }
}
