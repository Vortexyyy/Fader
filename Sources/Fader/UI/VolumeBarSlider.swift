import AppKit
import SwiftUI

/// Reusable spring-physics button style so every tap feels tactile and alive.
struct TactileButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.92

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .animation(.spring(response: 0.18, dampingFraction: 0.65), value: configuration.isPressed)
    }
}

/// Control-Center-style tactile pill volume slider with:
/// - Spring press-scale & ambient glow when clicked/dragged
/// - Real-time VU meter glow behind the fill
/// - Dynamic app-icon accent tinting
/// - Trackpad haptic tick when magnetically snapping to 100%
/// - Animated SF Symbol bounce on mute toggle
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

    private var iconForeground: Color {
        if isMuted { return .red }
        if normalizedValue > 0.12 {
            return tintColor == .white ? .black.opacity(0.82) : .white
        }
        return .secondary
    }

    private var textForeground: Color {
        if isMuted { return .secondary }
        if normalizedValue > 0.82 {
            return tintColor == .white ? .black.opacity(0.82) : .white
        }
        return .secondary
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let fillWidth = max(height, width * normalizedValue)
            let vuWidth = width * CGFloat(max(0, min(1, level)))

            ZStack(alignment: .leading) {
                // Recessed glass track
                Capsule()
                    .fill(.primary.opacity(isDragging ? 0.15 : (isHovering ? 0.11 : 0.08)))

                // Real-time VU meter glow layer
                if !isMuted && level > 0.02 {
                    Capsule()
                        .fill(fillColor.opacity(0.26))
                        .frame(width: max(height, vuWidth))
                        .animation(.linear(duration: 0.07), value: level)
                }

                // Active volume fill pill
                if normalizedValue > 0.005 {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [
                                    fillColor.opacity(0.80),
                                    fillColor
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: fillWidth)
                        .animation(isDragging ? .interactiveSpring(response: 0.12, dampingFraction: 0.9) : .spring(response: 0.28, dampingFraction: 0.8), value: normalizedValue)
                }

                // 100% unity tick mark when slider supports boost (> 1.0)
                if range.upperBound > 1.0 {
                    let unityFraction = CGFloat((1.0 - range.lowerBound) / (range.upperBound - range.lowerBound))
                    Rectangle()
                        .fill(.primary.opacity(isDragging ? 0.45 : 0.25))
                        .frame(width: 1.25, height: height * 0.48)
                        .offset(x: width * unityFraction)
                }

                // Foreground icon + percentage
                HStack(spacing: 6) {
                    if let onToggleMute {
                        Button(action: onToggleMute) {
                            Image(systemName: iconName)
                                .font(.system(size: height * 0.48, weight: .semibold))
                                .foregroundStyle(iconForeground)
                                .symbolEffect(.bounce, value: isMuted)
                                .contentTransition(.symbolEffect(.replace))
                                .frame(width: height, height: height)
                                .contentShape(Circle())
                        }
                        .buttonStyle(TactileButtonStyle(scale: 0.84))
                    } else {
                        Image(systemName: iconName)
                            .font(.system(size: height * 0.48, weight: .semibold))
                            .foregroundStyle(iconForeground)
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: height, height: height)
                    }

                    Spacer()

                    Text(isMuted ? "Muted" : "\(Int(round(value * 100)))%")
                        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText())
                        .foregroundStyle(textForeground)
                        .padding(.trailing, 9)
                }
            }
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(
                        isDragging ? fillColor.opacity(0.65) : Color.primary.opacity(isHovering ? 0.18 : 0.1),
                        lineWidth: isDragging ? 1.1 : 0.75
                    )
            )
            .shadow(
                color: isDragging && !isMuted ? fillColor.opacity(0.32) : .clear,
                radius: isDragging ? 7 : 0,
                y: 1
            )
            .scaleEffect(isDragging ? 1.022 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.7), value: isDragging)
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        if !isDragging {
                            isDragging = true
                            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
                        }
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
                withAnimation(.easeInOut(duration: 0.16)) {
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
