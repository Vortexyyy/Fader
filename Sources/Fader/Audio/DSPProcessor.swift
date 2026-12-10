import Foundation

/// Lightweight, allocation-free biquad filter for real-time CoreAudio IOProc use.
struct BiquadFilter: Sendable {
    private var b0: Float = 1, b1: Float = 0, b2: Float = 0
    private var a1: Float = 0, a2: Float = 0
    private var z1L: Float = 0, z2L: Float = 0
    private var z1R: Float = 0, z2R: Float = 0

    mutating func configureLowShelf(sampleRate: Float, freq: Float, gainDB: Float) {
        let a = powf(10, gainDB / 40.0)
        let w0 = 2.0 * Float.pi * freq / sampleRate
        let cosW0 = cosf(w0)
        let sinW0 = sinf(w0)
        let alpha = sinW0 / 2.0 * sqrtf((a + 1.0 / a) * (1.0 / 0.707 - 1.0) + 2.0)
        let twoSqrtAAlpha = 2.0 * sqrtf(a) * alpha

        let a0 = (a + 1) + (a - 1) * cosW0 + twoSqrtAAlpha
        b0 = (a * ((a + 1) - (a - 1) * cosW0 + twoSqrtAAlpha)) / a0
        b1 = (2 * a * ((a - 1) - (a + 1) * cosW0)) / a0
        b2 = (a * ((a + 1) - (a - 1) * cosW0 - twoSqrtAAlpha)) / a0
        a1 = (-2 * ((a - 1) + (a + 1) * cosW0)) / a0
        a2 = ((a + 1) + (a - 1) * cosW0 - twoSqrtAAlpha) / a0
    }

    mutating func configurePeaking(sampleRate: Float, freq: Float, q: Float, gainDB: Float) {
        let a = powf(10, gainDB / 40.0)
        let w0 = 2.0 * Float.pi * freq / sampleRate
        let cosW0 = cosf(w0)
        let sinW0 = sinf(w0)
        let alpha = sinW0 / (2.0 * q)

        let a0 = 1.0 + alpha / a
        b0 = (1.0 + alpha * a) / a0
        b1 = (-2.0 * cosW0) / a0
        b2 = (1.0 - alpha * a) / a0
        a1 = (-2.0 * cosW0) / a0
        a2 = (1.0 - alpha / a) / a0
    }

    mutating func configureHighShelf(sampleRate: Float, freq: Float, gainDB: Float) {
        let a = powf(10, gainDB / 40.0)
        let w0 = 2.0 * Float.pi * freq / sampleRate
        let cosW0 = cosf(w0)
        let sinW0 = sinf(w0)
        let alpha = sinW0 / 2.0 * sqrtf((a + 1.0 / a) * (1.0 / 0.707 - 1.0) + 2.0)
        let twoSqrtAAlpha = 2.0 * sqrtf(a) * alpha

        let a0 = (a + 1) - (a - 1) * cosW0 + twoSqrtAAlpha
        b0 = (a * ((a + 1) + (a - 1) * cosW0 + twoSqrtAAlpha)) / a0
        b1 = (-2 * a * ((a - 1) + (a + 1) * cosW0)) / a0
        b2 = (a * ((a + 1) + (a - 1) * cosW0 - twoSqrtAAlpha)) / a0
        a1 = (2 * ((a - 1) - (a + 1) * cosW0)) / a0
        a2 = ((a + 1) - (a - 1) * cosW0 - twoSqrtAAlpha) / a0
    }

    @inline(__always)
    mutating func processLeft(_ x: Float) -> Float {
        let y = b0 * x + z1L
        z1L = b1 * x - a1 * y + z2L
        z2L = b2 * x - a2 * y
        return y
    }

    @inline(__always)
    mutating func processRight(_ x: Float) -> Float {
        let y = b0 * x + z1R
        z1R = b1 * x - a1 * y + z2R
        z2R = b2 * x - a2 * y
        return y
    }
}

/// Real-time 3-band EQ, BS2B Headphone Crossfeed, Night Mode compressor, and Lip-Sync Delay.
struct RealTimeDSP: Sendable {
    var lowShelf = BiquadFilter()
    var midPeak = BiquadFilter()
    var highShelf = BiquadFilter()
    var lastEQ = AppEQSettings()
    var envelope: Float = 0.0
    var crossfeedLP_L: Float = 0.0
    var crossfeedLP_R: Float = 0.0
    var sampleRate: Float = 48000.0

    // Pre-allocated 500ms stereo delay line (48000 * 0.5 = 24000 frames)
    private var delayL: [Float]
    private var delayR: [Float]
    private var delayWriteIdx: Int = 0
    private let maxDelayFrames: Int = 24000

    init() {
        self.delayL = [Float](repeating: 0, count: 24000)
        self.delayR = [Float](repeating: 0, count: 24000)
    }

    mutating func updateEQIfNeeded(_ eq: AppEQSettings) {
        guard eq != lastEQ else { return }
        lastEQ = eq
        lowShelf.configureLowShelf(sampleRate: sampleRate, freq: 120.0, gainDB: eq.bass)
        midPeak.configurePeaking(sampleRate: sampleRate, freq: 1000.0, q: 0.9, gainDB: eq.mid)
        highShelf.configureHighShelf(sampleRate: sampleRate, freq: 6500.0, gainDB: eq.treble)
    }

    @inline(__always)
    mutating func processStereo(
        left: Float,
        right: Float,
        gain: Float,
        balance: Float,
        isMono: Bool,
        nightMode: Bool,
        crossfeed: Bool,
        delayMs: Float,
        eqActive: Bool
    ) -> (Float, Float) {
        var l = left
        var r = right

        // 1. Optional Lip-Sync Audio Delay (0...500ms)
        if delayMs >= 1.0 {
            delayL[delayWriteIdx] = l
            delayR[delayWriteIdx] = r
            let delayFrames = min(maxDelayFrames - 1, max(1, Int(delayMs * sampleRate / 1000.0)))
            var readIdx = delayWriteIdx - delayFrames
            if readIdx < 0 { readIdx += maxDelayFrames }
            l = delayL[readIdx]
            r = delayR[readIdx]
            delayWriteIdx += 1
            if delayWriteIdx >= maxDelayFrames { delayWriteIdx = 0 }
        }

        // 2. Mono downmix
        if isMono {
            let m = 0.5 * (l + r)
            l = m
            r = m
        }

        // 3. BS2B-style Headphone Crossfeed (low-passed opposite channel bleed)
        if crossfeed && !isMono {
            let lpAlpha: Float = 0.09 // ~700Hz low-pass
            crossfeedLP_L += lpAlpha * (l - crossfeedLP_L)
            crossfeedLP_R += lpAlpha * (r - crossfeedLP_R)
            let newL = l * 0.85 + crossfeedLP_R * 0.28
            let newR = r * 0.85 + crossfeedLP_L * 0.28
            l = newL
            r = newR
        }

        // 4. 3-Band EQ
        if eqActive {
            l = highShelf.processLeft(midPeak.processLeft(lowShelf.processLeft(l)))
            r = highShelf.processRight(midPeak.processRight(lowShelf.processRight(r)))
        }

        // 5. Night Mode dynamic range compressor
        if nightMode {
            let peak = max(abs(l), abs(r))
            let coeff: Float = peak > envelope ? 0.05 : 0.0008
            envelope += coeff * (peak - envelope)
            let threshold: Float = 0.18
            let compGain: Float
            if envelope > threshold {
                let over = envelope / threshold
                compGain = powf(over, -0.65) * 1.45
            } else {
                compGain = 1.45
            }
            l *= compGain
            r *= compGain
        }

        // 6. Stereo Balance + Gain + Soft Limiter
        let leftPan = balance > 0 ? (1.0 - balance) : 1.0
        let rightPan = balance < 0 ? (1.0 + balance) : 1.0

        l *= gain * leftPan
        r *= gain * rightPan

        if gain > 1.0 || nightMode || eqActive {
            l = Self.softLimit(l)
            r = Self.softLimit(r)
        }
        return (l, r)
    }

    /// Transparent soft-knee limiter: 100% linear up to 0.85, then smoothly saturates toward 1.0.
    /// Unlike raw tanhf(x), this never attenuates boosted audio below unity.
    @inline(__always)
    private static func softLimit(_ x: Float) -> Float {
        let a = abs(x)
        if a <= 0.85 { return x }
        let excess = a - 0.85
        let limited = 0.85 + 0.15 * tanhf(excess / 0.15)
        return x >= 0 ? limited : -limited
    }
}
