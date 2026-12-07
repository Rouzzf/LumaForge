import CoreMIDI
import Foundation
import Observation

@Observable
@MainActor
public final class CoreMIDIInputManager {
    public private(set) var connectedDeviceNames: [String] = []
    public private(set) var lastReceivedNote: Int?
    public var isListening: Bool = false

    public var onNoteOn: ((Int, Int) -> Void)?

    private var midiClient: MIDIClientRef = 0
    private var inputPort: MIDIPortRef = 0

    public init() {}

    public func refreshConnectedDevices() {
        let count = MIDIGetNumberOfSources()
        var names: [String] = []
        for idx in 0..<count {
            let src = MIDIGetSource(idx)
            var cfName: Unmanaged<CFString>?
            if MIDIObjectGetStringProperty(src, kMIDIPropertyDisplayName, &cfName) == noErr,
               let name = cfName?.takeRetainedValue() as String? {
                names.append(name)
            } else {
                names.append("MIDI Device \(idx + 1)")
            }
        }
        connectedDeviceNames = names
    }

    public func startListening() {
        refreshConnectedDevices()
        if isListening {
            connectAllSources()
            return
        }

        var client: MIDIClientRef = 0
        let status = MIDIClientCreateWithBlock("LumaForgeMIDI" as CFString, &client) { [weak self] _ in
            Task { @MainActor in
                self?.refreshConnectedDevices()
                self?.connectAllSources()
            }
        }
        guard status == noErr else { return }
        midiClient = client

        var port: MIDIPortRef = 0
        let portStatus = MIDIInputPortCreateWithProtocol(
            midiClient,
            "LumaForgeInput" as CFString,
            ._1_0,
            &port
        ) { [weak self] eventList, _ in
            let events = Self.parseMIDI1Notes(from: eventList)
            if events.isEmpty { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                for (pitch, vel) in events {
                    self.lastReceivedNote = pitch
                    self.onNoteOn?(pitch, vel)
                }
            }
        }
        guard portStatus == noErr else { return }
        inputPort = port
        isListening = true
        connectAllSources()
    }

    private func connectAllSources() {
        guard inputPort != 0 else { return }
        let count = MIDIGetNumberOfSources()
        for idx in 0..<count {
            let src = MIDIGetSource(idx)
            MIDIPortConnectSource(inputPort, src, nil)
        }
    }

    public func stopListening() {
        if inputPort != 0 {
            MIDIPortDispose(inputPort)
            inputPort = 0
        }
        if midiClient != 0 {
            MIDIClientDispose(midiClient)
            midiClient = 0
        }
        isListening = false
    }

    private nonisolated static func parseMIDI1Notes(from eventListPtr: UnsafePointer<MIDIEventList>) -> [(Int, Int)] {
        var result: [(Int, Int)] = []
        let numPackets = Int(eventListPtr.pointee.numPackets)
        var packetPtr = UnsafePointer<MIDIEventPacket>(withUnsafePointer(to: eventListPtr.pointee.packet) { $0 })
        for _ in 0..<numPackets {
            let wordsCount = Int(packetPtr.pointee.wordCount)
            if wordsCount >= 1 {
                let word = packetPtr.pointee.words.0
                let msgType = (word >> 28) & 0xF
                if msgType == 0x2 { // MIDI 1.0 channel voice
                    let status = (word >> 16) & 0xF0
                    let data1 = Int((word >> 8) & 0x7F)
                    let data2 = Int(word & 0x7F)
                    if status == 0x90 && data2 > 0 {
                        result.append((data1, data2))
                    }
                }
            }
            packetPtr = UnsafePointer(MIDIEventPacketNext(packetPtr))
        }
        return result
    }
}
