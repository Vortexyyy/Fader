import SwiftUI

/// Live 12-band frequency energy visualizer bar for the Master glass card.
struct SpectrumView: View {
    let bands: [Float]

    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(0..<bands.count, id: \.self) { idx in
                let val = CGFloat(max(0.08, min(1.0, bands[idx])))
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [.accentColor.opacity(0.6), .cyan, .mint],
                            startPoint: .bottom,
                            endPoint: .top
                        )
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: 18 * val)
                    .animation(.linear(duration: 0.07), value: val)
            }
        }
        .frame(height: 18, alignment: .bottom)
    }
}
