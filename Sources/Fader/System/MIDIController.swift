import CoreMIDI
import Foundation

/// Listens to connected hardware MIDI controllers and maps CC 0 to Master volume
/// and CC 1...7 to the first 7 active apps in Fader.
@MainActor
final class MIDIController {
    private var clientRef = MIDIClientRef()
    private var inputPortRef = MIDIPortRef()
    private weak var engine: AudioEngine?
    private var isStarted = false

    func start(engine: AudioEngine) {
        guard !isStarted else { return }
        self.engine = engine

        let status = MIDIClientCreateWithBlock("FaderMIDI" as CFString, &clientRef) { _ in }
        guard status == noErr else { return }

        let portStatus = MIDIInputPortCreateWithProtocol(
            clientRef,
            "FaderInput" as CFString,
            ._1_0,
            &inputPortRef
        ) { [weak self] eventList, _ in
            let packets = eventList.pointee
            var packet = packets.packet
            for _ in 0..<packets.numPackets {
                let word = packet.words.0
                let statusByte = UInt8((word >> 16) & 0xFF)
                let ccNumber = UInt8((word >> 8) & 0xFF)
                let ccValue = UInt8(word & 0xFF)
                // Control Change (0xB0...0xBF)
                if (statusByte & 0xF0) == 0xB0 {
                    let normalized = Float(ccValue) / 127.0
                    Task { @MainActor in
                        self?.handleCC(number: ccNumber, value: normalized)
                    }
                }
                packet = MIDIEventPacketNext(&packet).pointee
            }
        }
        guard portStatus == noErr else { return }

        let sourceCount = MIDIGetNumberOfSources()
        for i in 0..<sourceCount {
            let src = MIDIGetSource(i)
            MIDIPortConnectSource(inputPortRef, src, nil)
        }
        isStarted = true
    }

    private func handleCC(number: UInt8, value: Float) {
        guard let engine else { return }
        if number == 0 || number == 7 {
            engine.setMasterVolume(value)
        } else if number >= 1 && number <= 6 {
            let idx = Int(number) - 1
            if idx < engine.apps.count {
                engine.setVolume(for: engine.apps[idx].id, volume: value * 1.5)
            }
        }
    }
}
