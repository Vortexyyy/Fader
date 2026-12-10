import AppKit
import SwiftUI

/// Extracts a vibrant dominant accent color from an app's NSImage icon, cached by bundle ID.
@MainActor
enum IconColorExtractor {
    private static var cache: [String: Color] = [:]

    static func accentColor(for bundleID: String, icon: NSImage?) -> Color {
        if let cached = cache[bundleID] { return cached }
        guard let icon,
              let cgImage = icon.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return .accentColor
        }

        let size = 16
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return .accentColor
        }

        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        var bestR: CGFloat = 0, bestG: CGFloat = 0, bestB: CGFloat = 0
        var bestScore: CGFloat = -1

        for i in stride(from: 0, to: pixels.count, by: 4) {
            let a = CGFloat(pixels[i + 3]) / 255.0
            guard a > 0.6 else { continue }
            let r = CGFloat(pixels[i]) / 255.0
            let g = CGFloat(pixels[i + 1]) / 255.0
            let b = CGFloat(pixels[i + 2]) / 255.0

            let maxC = max(r, g, b)
            let minC = min(r, g, b)
            let sat = maxC > 0 ? (maxC - minC) / maxC : 0
            // Prefer vibrant, mid-to-bright colors (avoid pure white/black/gray)
            let score = sat * maxC * (1.0 - abs(maxC - 0.72))
            if score > bestScore {
                bestScore = score
                bestR = r
                bestG = g
                bestB = b
            }
        }

        let color: Color = bestScore > 0.15
            ? Color(red: bestR, green: bestG, blue: bestB)
            : .accentColor

        cache[bundleID] = color
        return color
    }
}
