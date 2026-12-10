import AppKit
import SwiftUI

/// Control-Center-style tactile pill volume slider with:
/// - Real-time VU meter glow behind the fill
/// - Dynamic app-icon accent tinting
/// - Trackpad haptic tick when magnetically snapping to 100%
/// - Integrated mute button and monospaced numeric transition readout
struct VolumeBarSlider: View {
    let value: Float
    let range: ClosedRange<Float>
    let isMuted: Bool
    let level: Float
    let tintColor: Color
    let height: CGFloat
    let onChange: (Float) -> Void
    let onToggleMute: (() -> Void)?

    @State private var isDragging = false
    @State private var isHovering = false
    @State private var didSnapToUnity = false

    private var normalizedValue: CGFloat {
        guard !isMuted else { return 0 }
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return CGFloat(max(0, min(1, (value - range.lowerBound) / span)))
    }

    private var isBoosted: Bool {
        !isMuted && value > 1.005
    }

    private var fillColor: Color {
        if isMuted { return .secondary.opacity(0.25) }
        if isBoosted { return .orange }
        return tintColor
    }

    private var iconName: String {
        if isMuted || value <= 0.005 { return "speaker.slash.fill" }
        if value < 0.33 { return "speaker.wave.1.fill" }
        if value < 0.75 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let fillWidth = max(height, width * normalizedValue)
            let vuWidth = width * CGFloat(max(0, min(1, level)))

            ZStack(alignment: .leading) {
                // Recessed glass track
                Capsule()
                    .fill(.primary.opacity(isHovering || isDragging ? 0.12 : 0.08))

                // Real-time VU meter glow layer
                if !isMuted && level > 0.02 {
                    Capsule()
                        .fill(fillColor.opacity(0.24))
                        .frame(width: max(height, vuWidth))
                        .animation(.linear(duration: 0.07), value: level)
                }

                // Active volume fill pill
                if normalizedValue > 0.005 {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [
                                    fillColor.opacity(0.82),
                                    fillColor
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: fillWidth)
                        .animation(isDragging ? nil : .spring(response: 0.22, dampingFraction: 0.85), value: normalizedValue)
                }

                // 100% unity tick mark when slider supports boost (> 1.0)
                if range.upperBound > 1.0 {
                    let unityFraction = CGFloat((1.0 - range.lowerBound) / (range.upperBound - range.lowerBound))
                    Rectangle()
                        .fill(.primary.opacity(0.28))
                        .frame(width: 1, height: height * 0.45)
                        .offset(x: width * unityFraction)
                }

                // Foreground icon + percentage
                HStack(spacing: 6) {
                    if let onToggleMute {
                        Button(action: onToggleMute) {
                            Image(systemName: iconName)
                                .font(.system(size: height * 0.48, weight: .semibold))
                                .foregroundStyle(
                                    isMuted ? Color.red : (normalizedValue > 0.12 ? Color.white : Color.secondary)
                                )
                                .frame(width: height, height: height)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                    } else {
                        Image(systemName: iconName)
                            .font(.system(size: height * 0.48, weight: .semibold))
                            .foregroundStyle(normalizedValue > 0.12 ? Color.white : Color.secondary)
                            .frame(width: height, height: height)
                    }

                    Spacer()

                    Text(isMuted ? "Muted" : "\(Int(round(value * 100)))%")
                        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText())
                        .foregroundStyle(
                            isMuted ? Color.secondary : (normalizedValue > 0.82 ? Color.white : Color.secondary)
                        )
                        .padding(.trailing, 9)
                }
            }
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(.primary.opacity(isHovering || isDragging ? 0.18 : 0.1), lineWidth: 0.75)
            )
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        isDragging = true
                        let fraction = Float(max(0, min(1, gesture.location.x / width)))
                        let newValue = range.lowerBound + fraction * (range.upperBound - range.lowerBound)
                        if range.upperBound > 1.0 && abs(newValue - 1.0) < 0.03 {
                            if !didSnapToUnity {
                                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                                didSnapToUnity = true
                            }
                            onChange(1.0)
                        } else {
                            didSnapToUnity = false
                            onChange(newValue)
                        }
                    }
                    .onEnded { _ in
                        isDragging = false
                        didSnapToUnity = false
                    }
            )
            .onHover { hovering in
                withAnimation(.easeInOut(duration: 0.15)) {
                    isHovering = hovering
                }
            }
        }
        .frame(height: height)
    }
}

/// Subtle animated 3-bar equalizer for apps actively playing audio.
struct AudioWaveIndicator: View {
    @State private var animate = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 1.5) {
            bar(minHeight: 3, maxHeight: 10, duration: 0.45, delay: 0.0)
            bar(minHeight: 4, maxHeight: 12, duration: 0.55, delay: 0.15)
            bar(minHeight: 3, maxHeight: 9, duration: 0.40, delay: 0.30)
        }
        .frame(width: 10, height: 12, alignment: .bottom)
        .onAppear {
            animate = true
        }
    }

    private func bar(minHeight: CGFloat, maxHeight: CGFloat, duration: Double, delay: Double) -> some View {
        Capsule()
            .fill(.green)
            .frame(width: 2, height: animate ? maxHeight : minHeight)
            .animation(
                .easeInOut(duration: duration)
                    .repeatForever(autoreverses: true)
                    .delay(delay),
                value: animate
            )
    }
}
