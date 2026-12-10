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

/// Real-time 3-band EQ + Night Mode dynamics processor (allocation-free).
struct RealTimeDSP: Sendable {
    var lowShelf = BiquadFilter()
    var midPeak = BiquadFilter()
    var highShelf = BiquadFilter()
    var lastEQ = AppEQSettings()
    var envelope: Float = 0.0
    var sampleRate: Float = 48000.0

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
        eqActive: Bool
    ) -> (Float, Float) {
        var l = left
        var r = right

        if isMono {
            let m = 0.5 * (l + r)
            l = m
            r = m
        }

        if eqActive {
            l = highShelf.processLeft(midPeak.processLeft(lowShelf.processLeft(l)))
            r = highShelf.processRight(midPeak.processRight(lowShelf.processRight(r)))
        }

        if nightMode {
            // Smooth RMS-style dynamic range compressor for late-night listening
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

        // Balance (-1 = full left, +1 = full right)
        let leftPan = balance > 0 ? (1.0 - balance) : 1.0
        let rightPan = balance < 0 ? (1.0 + balance) : 1.0

        l *= gain * leftPan
        r *= gain * rightPan

        if gain > 1.0 || nightMode || eqActive {
            l = tanhf(l)
            r = tanhf(r)
        }
        return (l, r)
    }
}
