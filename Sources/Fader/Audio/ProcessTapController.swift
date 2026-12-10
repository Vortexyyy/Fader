import AudioToolbox
import CoreAudio
import Foundation
import os

/// Rolling 30-second stereo Float32 ring buffer for instant "ShadowPlay for Audio" clipping.
final class ClipRingBuffer: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock()
    private let capacitySamples: Int
    private var buffer: [Float]
    private var writeIndex: Int = 0
    private var totalWritten: Int = 0
    let sampleRate: Int = 48000
    let channels: Int = 2

    init(seconds: Int = 30) {
        self.capacitySamples = seconds * 48000 * 2
        self.buffer = [Float](repeating: 0, count: self.capacitySamples)
    }

    func append(left: Float, right: Float) {
        // Lock-free-ish fast append (called per-buffer in batch below)
        buffer[writeIndex] = left
        writeIndex = (writeIndex + 1) % capacitySamples
        buffer[writeIndex] = right
        writeIndex = (writeIndex + 1) % capacitySamples
        totalWritten = min(capacitySamples, totalWritten + 2)
    }

    func appendBatch(_ ptr: UnsafePointer<Float>, count: Int) {
        guard count > 0 else { return }
        lock.withLockUnchecked {
            let cap = capacitySamples
            var idx = writeIndex
            var remaining = count
            var srcOffset = 0
            while remaining > 0 {
                let chunk = min(remaining, cap - idx)
                buffer.withUnsafeMutableBufferPointer { dst in
                    dst.baseAddress!.advanced(by: idx).update(from: ptr.advanced(by: srcOffset), count: chunk)
                }
                idx = (idx + chunk) % cap
                srcOffset += chunk
                remaining -= chunk
            }
            writeIndex = idx
            totalWritten = min(cap, totalWritten + count)
        }
    }

    /// Exports the last N seconds to a standard 16-bit PCM WAV file in ~/Desktop/Fader Clips/.
    func exportWAV(appName: String) throws -> URL {
        let snapshot: [Float] = lock.withLock {
            guard totalWritten > 0 else { return [] }
            if totalWritten < capacitySamples {
                return Array(buffer[0..<totalWritten])
            } else {
                return Array(buffer[writeIndex..<capacitySamples]) + Array(buffer[0..<writeIndex])
            }
        }

        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop/Fader Clips", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let safeName = appName.replacingOccurrences(of: "/", with: "-")
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let url = dir.appendingPathComponent("\(safeName)_\(df.string(from: Date())).wav")

        // Convert Float32 to Int16 PCM
        var pcm = Data(capacity: snapshot.count * 2)
        for s in snapshot {
            let clamped = max(-1.0, min(1.0, s))
            var i16 = Int16(clamped * 32767.0).littleEndian
            withUnsafeBytes(of: &i16) { pcm.append(contentsOf: $0) }
        }

        var header = Data()
        let dataSize = UInt32(pcm.count)
        let fileSize = UInt32(36 + dataSize)
        let byteRate = UInt32(sampleRate * channels * 2)
        let blockAlign = UInt16(channels * 2)

        header.append("RIFF".data(using: .ascii)!)
        header.append(contentsOf: withUnsafeBytes(of: fileSize.littleEndian) { Array($0) })
        header.append("WAVEfmt ".data(using: .ascii)!)
        header.append(contentsOf: withUnsafeBytes(of: UInt32(16).littleEndian) { Array($0) })
        header.append(contentsOf: withUnsafeBytes(of: UInt16(1).littleEndian) { Array($0) }) // PCM
        header.append(contentsOf: withUnsafeBytes(of: UInt16(channels).littleEndian) { Array($0) })
        header.append(contentsOf: withUnsafeBytes(of: UInt32(sampleRate).littleEndian) { Array($0) })
        header.append(contentsOf: withUnsafeBytes(of: byteRate.littleEndian) { Array($0) })
        header.append(contentsOf: withUnsafeBytes(of: blockAlign.littleEndian) { Array($0) })
        header.append(contentsOf: withUnsafeBytes(of: UInt16(16).littleEndian) { Array($0) })
        header.append("data".data(using: .ascii)!)
        header.append(contentsOf: withUnsafeBytes(of: dataSize.littleEndian) { Array($0) })
        header.append(pcm)

        try header.write(to: url)
        return url
    }
}

/// Real-time audio parameters, VU level, and 12-band spectrum shared between UI and HAL IO thread.
final class TapDSPState: @unchecked Sendable {
    struct State {
        var settings: SavedAppSettings
        var currentGain: Float = 1.0
        var duckMultiplier: Float = 1.0
        var vuLevel: Float = 0.0
        var spectrum: [Float] = [Float](repeating: 0, count: 12)
    }

    private let lock: OSAllocatedUnfairLock<State>

    init(settings: SavedAppSettings) {
        self.lock = OSAllocatedUnfairLock(
            initialState: State(settings: settings, currentGain: settings.isMuted ? 0.0 : min(settings.volume, settings.maxCeiling))
        )
    }

    func update(settings: SavedAppSettings, duckMultiplier: Float) {
        lock.withLock { state in
            state.settings = settings
            state.duckMultiplier = duckMultiplier
        }
    }

    func readForIO() -> (settings: SavedAppSettings, startGain: Float, targetGain: Float) {
        lock.withLock { state in
            let capped = min(state.settings.volume, state.settings.maxCeiling)
            let target = state.settings.isMuted ? 0.0 : max(0.0, min(2.0, capped * state.duckMultiplier))
            let start = state.currentGain
            state.currentGain = target
            return (state.settings, start, target)
        }
    }

    func writeMetrics(rms: Float, bands: [Float]) {
        lock.withLock { state in
            state.vuLevel = rms > state.vuLevel ? rms : (state.vuLevel * 0.72 + rms * 0.28)
            for i in 0..<min(state.spectrum.count, bands.count) {
                let v = bands[i]
                state.spectrum[i] = v > state.spectrum[i] ? v : (state.spectrum[i] * 0.68 + v * 0.32)
            }
        }
    }

    func readVU() -> Float {
        lock.withLock { $0.vuLevel }
    }

    func readSpectrum() -> [Float] {
        lock.withLock { $0.spectrum }
    }
}

/// Captures an app's processes using macOS's CoreAudio Process Tap API,
/// runs real-time DSP (gain, 3-band EQ, BS2B crossfeed, Night Mode, lip-sync delay, balance, mono,
/// VU + 12-band spectrum, 30s rolling clip buffer), and routes synchronously to one or two output devices.
final class ProcessTapController {
    let processObjectIDs: [AudioObjectID]
    let outputDeviceUID: String
    let secondaryOutputDeviceUID: String?

    private var tapID: AudioObjectID = kAudioObjectUnknown
    private var aggregateDeviceID: AudioDeviceID = kAudioObjectUnknown
    private var ioProcID: AudioDeviceIOProcID?
    private let dspState: TapDSPState
    private let clipBuffer = ClipRingBuffer(seconds: 30)

    init(
        processObjectIDs: [AudioObjectID],
        outputDeviceUID: String,
        secondaryOutputDeviceUID: String?,
        settings: SavedAppSettings,
        duckMultiplier: Float = 1.0
    ) throws {
        self.processObjectIDs = processObjectIDs
        self.outputDeviceUID = outputDeviceUID
        self.secondaryOutputDeviceUID = secondaryOutputDeviceUID
        self.dspState = TapDSPState(settings: settings)
        self.dspState.update(settings: settings, duckMultiplier: duckMultiplier)
        try start()
    }

    deinit {
        stop()
    }

    func update(settings: SavedAppSettings, duckMultiplier: Float) {
        dspState.update(settings: settings, duckMultiplier: duckMultiplier)
    }

    func currentLevel() -> Float {
        dspState.readVU()
    }

    func currentSpectrum() -> [Float] {
        dspState.readSpectrum()
    }

    func saveClip(appName: String) throws -> URL {
        try clipBuffer.exportWAV(appName: appName)
    }

    private func start() throws {
        let tapDescription = CATapDescription(stereoMixdownOfProcesses: processObjectIDs)
        tapDescription.uuid = UUID()
        tapDescription.isPrivate = true
        tapDescription.muteBehavior = .mutedWhenTapped

        var newTapID: AudioObjectID = kAudioObjectUnknown
        let tapStatus = AudioHardwareCreateProcessTap(tapDescription, &newTapID)
        guard tapStatus == noErr else {
            throw CoreAudioError.osStatus(tapStatus, "AudioHardwareCreateProcessTap")
        }
        self.tapID = newTapID

        var subDevices: [[String: Any]] = [
            [kAudioSubDeviceUIDKey: outputDeviceUID]
        ]
        if let secondary = secondaryOutputDeviceUID, secondary != outputDeviceUID {
            subDevices.append([
                kAudioSubDeviceUIDKey: secondary,
                kAudioSubDeviceDriftCompensationKey: true
            ])
        }

        let aggregateUID = "com.fader.tap.\(tapDescription.uuid.uuidString)"
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Fader Tap (\(processObjectIDs.first ?? 0))",
            kAudioAggregateDeviceUIDKey: aggregateUID,
            kAudioAggregateDeviceMainSubDeviceKey: outputDeviceUID,
            kAudioAggregateDeviceClockDeviceKey: outputDeviceUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: secondaryOutputDeviceUID != nil,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: subDevices,
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapDriftCompensationKey: true,
                    kAudioSubTapUIDKey: tapDescription.uuid.uuidString
                ]
            ]
        ]

        var newAggID: AudioDeviceID = kAudioObjectUnknown
        let aggStatus = AudioHardwareCreateAggregateDevice(description as CFDictionary, &newAggID)
        guard aggStatus == noErr else {
            AudioHardwareDestroyProcessTap(newTapID)
            self.tapID = kAudioObjectUnknown
            throw CoreAudioError.osStatus(aggStatus, "AudioHardwareCreateAggregateDevice")
        }
        self.aggregateDeviceID = newAggID

        let state = self.dspState
        let clipBuf = self.clipBuffer
        var dsp = RealTimeDSP()
        var newIOProcID: AudioDeviceIOProcID?

        let procStatus = AudioDeviceCreateIOProcIDWithBlock(&newIOProcID, newAggID, nil) { _, inInputData, _, outOutputData, _ in
            let inBuffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inInputData))
            let outBuffers = UnsafeMutableAudioBufferListPointer(outOutputData)

            let (settings, startGain, targetGain) = state.readForIO()

            if targetGain == 0.0 && startGain == 0.0 {
                for i in 0..<outBuffers.count {
                    if let outData = outBuffers[i].mData {
                        memset(outData, 0, Int(outBuffers[i].mDataByteSize))
                    }
                }
                state.writeMetrics(rms: 0.0, bands: [Float](repeating: 0, count: 12))
                return
            }

            let eqActive = !settings.eq.isFlat
            if eqActive {
                dsp.updateEQIfNeeded(settings.eq)
            }

            guard let firstIn = inBuffers.first,
                  let inData = firstIn.mData else { return }

            let inChannels = Int(max(1, firstIn.mNumberChannels))
            let inSampleCount = Int(firstIn.mDataByteSize) / MemoryLayout<Float32>.size
            let inPtr = inData.assumingMemoryBound(to: Float32.self)

            var sumSquares: Float = 0.0
            var totalSamples = 0
            var bands = [Float](repeating: 0, count: 12)

            for outIdx in 0..<outBuffers.count {
                guard let outData = outBuffers[outIdx].mData else { continue }
                let outByteCount = Int(min(firstIn.mDataByteSize, outBuffers[outIdx].mDataByteSize))
                let sampleCount = outByteCount / MemoryLayout<Float32>.size
                guard sampleCount > 0 else { continue }

                let outPtr = outData.assumingMemoryBound(to: Float32.self)

                if inChannels == 2 && sampleCount >= 2 {
                    let frameCount = sampleCount / 2
                    let step = (targetGain - startGain) / Float(max(1, frameCount))
                    var g = startGain

                    for f in 0..<frameCount {
                        let idx = f * 2
                        let (l, r) = dsp.processStereo(
                            left: inPtr[idx],
                            right: inPtr[idx + 1],
                            gain: g,
                            balance: settings.balance,
                            isMono: settings.isMono,
                            nightMode: settings.nightMode,
                            crossfeed: settings.crossfeed,
                            delayMs: settings.delayMs,
                            eqActive: eqActive
                        )
                        outPtr[idx] = l
                        outPtr[idx + 1] = r
                        if outIdx == 0 {
                            sumSquares += l * l + r * r
                            totalSamples += 2
                            let bandIdx = (f * 12) / max(1, frameCount)
                            bands[min(11, bandIdx)] += abs(l) + abs(r)
                        }
                        g += step
                    }

                    if outIdx == 0 {
                        clipBuf.appendBatch(outPtr, count: sampleCount)
                    }
                } else {
                    let step = (targetGain - startGain) / Float(max(1, sampleCount))
                    var g = startGain
                    for s in 0..<min(sampleCount, inSampleCount) {
                        let v = g > 1.0 ? tanhf(inPtr[s] * g) : (inPtr[s] * g)
                        outPtr[s] = v
                        if outIdx == 0 {
                            sumSquares += v * v
                            totalSamples += 1
                        }
                        g += step
                    }
                }
            }

            if totalSamples > 0 {
                let rms = sqrtf(sumSquares / Float(totalSamples))
                let norm = Float(max(1, totalSamples / 12))
                for i in 0..<12 {
                    bands[i] = min(1.0, (bands[i] / norm) * 2.6)
                }
                state.writeMetrics(rms: min(1.0, rms * 2.4), bands: bands)
            }
        }

        guard procStatus == noErr, let validProcID = newIOProcID else {
            stop()
            throw CoreAudioError.osStatus(procStatus, "AudioDeviceCreateIOProcIDWithBlock")
        }
        self.ioProcID = validProcID

        let startStatus = AudioDeviceStart(newAggID, validProcID)
        guard startStatus == noErr else {
            stop()
            throw CoreAudioError.osStatus(startStatus, "AudioDeviceStart")
        }
    }

    func stop() {
        if let procID = ioProcID, aggregateDeviceID != kAudioObjectUnknown {
            AudioDeviceStop(aggregateDeviceID, procID)
            AudioDeviceDestroyIOProcID(aggregateDeviceID, procID)
            ioProcID = nil
        }
        if aggregateDeviceID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
            aggregateDeviceID = kAudioObjectUnknown
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = kAudioObjectUnknown
        }
    }
}
