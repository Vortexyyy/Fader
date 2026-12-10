import AudioToolbox
import CoreAudio
import Foundation
import os

/// Real-time audio parameters & live VU level shared between UI and CoreAudio's HAL IO thread.
final class TapDSPState: @unchecked Sendable {
    struct State {
        var settings: SavedAppSettings
        var currentGain: Float = 1.0
        var duckMultiplier: Float = 1.0
        var vuLevel: Float = 0.0
    }

    private let lock: OSAllocatedUnfairLock<State>

    init(settings: SavedAppSettings) {
        self.lock = OSAllocatedUnfairLock(initialState: State(settings: settings, currentGain: settings.isMuted ? 0.0 : settings.volume))
    }

    func update(settings: SavedAppSettings, duckMultiplier: Float) {
        lock.withLock { state in
            state.settings = settings
            state.duckMultiplier = duckMultiplier
        }
    }

    func readForIO() -> (settings: SavedAppSettings, startGain: Float, targetGain: Float) {
        lock.withLock { state in
            let target = state.settings.isMuted ? 0.0 : max(0.0, min(1.5, state.settings.volume * state.duckMultiplier))
            let start = state.currentGain
            state.currentGain = target
            return (state.settings, start, target)
        }
    }

    func writeVU(_ rms: Float) {
        lock.withLock { state in
            // Smooth decay for crisp visual metering
            state.vuLevel = rms > state.vuLevel ? rms : (state.vuLevel * 0.72 + rms * 0.28)
        }
    }

    func readVU() -> Float {
        lock.withLock { $0.vuLevel }
    }
}

/// Captures an app's processes using macOS's CoreAudio Process Tap API,
/// runs real-time DSP (gain, 3-band EQ, Night Mode compressor, balance, mono, VU metering),
/// and routes synchronously to one or two output devices.
final class ProcessTapController {
    let processObjectIDs: [AudioObjectID]
    let outputDeviceUID: String
    let secondaryOutputDeviceUID: String?

    private var tapID: AudioObjectID = kAudioObjectUnknown
    private var aggregateDeviceID: AudioDeviceID = kAudioObjectUnknown
    private var ioProcID: AudioDeviceIOProcID?
    private let dspState: TapDSPState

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
        var dsp = RealTimeDSP()
        var newIOProcID: AudioDeviceIOProcID?

        // Pass nil for the dispatch queue so the IOProc runs synchronously on the HAL real-time IO thread.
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
                state.writeVU(0.0)
                return
            }

            let eqActive = !settings.eq.isFlat
            if eqActive {
                dsp.updateEQIfNeeded(settings.eq)
            }

            var sumSquares: Float = 0.0
            var totalSamples = 0

            guard let firstIn = inBuffers.first,
                  let inData = firstIn.mData else { return }

            let inChannels = Int(max(1, firstIn.mNumberChannels))
            let inSampleCount = Int(firstIn.mDataByteSize) / MemoryLayout<Float32>.size
            let inPtr = inData.assumingMemoryBound(to: Float32.self)

            // Write processed audio to every output buffer (supports single & multi-output stacked devices)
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
                            eqActive: eqActive
                        )
                        outPtr[idx] = l
                        outPtr[idx + 1] = r
                        if outIdx == 0 {
                            sumSquares += l * l + r * r
                            totalSamples += 2
                        }
                        g += step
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
                // Boost visual sensitivity slightly so typical listening levels animate nicely
                state.writeVU(min(1.0, rms * 2.4))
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
