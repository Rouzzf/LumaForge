import Foundation
import LumaCore

/// Standard MIDI File (SMF Type 1) writer and parser supporting multi-track MIDI export/import.
public enum MIDIFileCodec {
    public static func exportSMF(document: AudioDocument, to url: URL) throws {
        let ppq: UInt16 = 480
        let midiTracks = document.tracks.filter { $0.kind == .midi }
        var data = Data()

        // MThd Header (format 1)
        data.append(contentsOf: [0x4D, 0x54, 0x68, 0x64]) // "MThd"
        appendUInt32(6, to: &data)
        appendUInt16(1, to: &data)
        appendUInt16(UInt16(max(1, midiTracks.count)), to: &data)
        appendUInt16(ppq, to: &data)

        let tracksToWrite = midiTracks.isEmpty ? [AudioTrack(name: "Empty", kind: .midi)] : midiTracks

        for (trackIdx, track) in tracksToWrite.enumerated() {
            var events: [(tick: UInt32, bytes: [UInt8])] = []
            if trackIdx == 0 {
                // Tempo meta-event (microseconds per quarter note)
                let usPerBeat = UInt32(60_000_000.0 / max(20.0, document.bpm))
                events.append((0, [
                    0xFF, 0x51, 0x03,
                    UInt8((usPerBeat >> 16) & 0xFF),
                    UInt8((usPerBeat >> 8) & 0xFF),
                    UInt8(usPerBeat & 0xFF)
                ]))
            }
            let channel: UInt8 = track.instrumentPreset == .drumKit ? 9 : UInt8(trackIdx % 9)
            for note in track.midiNotes {
                let startTick = UInt32(max(0, (note.startBeat * Double(ppq)).rounded()))
                let durTicks = UInt32(max(20, (note.durationBeats * Double(ppq)).rounded()))
                let pitch = UInt8(max(0, min(127, note.pitch)))
                let vel = UInt8(max(1, min(127, note.velocity)))
                events.append((startTick, [0x90 | channel, pitch, vel]))
                events.append((startTick + durTicks, [0x80 | channel, pitch, 0]))
            }
            events.sort { $0.tick < $1.tick }

            var trackBytes = Data()
            var lastTick: UInt32 = 0
            for ev in events {
                let delta = ev.tick >= lastTick ? (ev.tick - lastTick) : 0
                lastTick = ev.tick
                appendVLQ(delta, to: &trackBytes)
                trackBytes.append(contentsOf: ev.bytes)
            }
            // End of Track meta-event
            appendVLQ(0, to: &trackBytes)
            trackBytes.append(contentsOf: [0xFF, 0x2F, 0x00])

            data.append(contentsOf: [0x4D, 0x54, 0x72, 0x6B]) // "MTrk"
            appendUInt32(UInt32(trackBytes.count), to: &data)
            data.append(trackBytes)
        }

        try data.write(to: url, options: .atomic)
    }

    public static func importSMF(from url: URL) throws -> [MIDINote] {
        let data = try Data(contentsOf: url)
        guard data.count >= 14 else { return [] }
        let bytes = [UInt8](data)
        let ppq = Double(UInt16(bytes[12]) << 8 | UInt16(bytes[13]))
        guard ppq > 0 else { return [] }

        var notes: [MIDINote] = []
        var offset = 14

        while offset + 8 <= bytes.count {
            let chunkID = String(bytes: bytes[offset..<(offset + 4)], encoding: .ascii) ?? ""
            let len = Int(readUInt32(bytes, at: offset + 4))
            offset += 8
            let chunkEnd = min(bytes.count, offset + len)
            if chunkID == "MTrk" {
                var pos = offset
                var curTick: UInt32 = 0
                var runningStatus: UInt8 = 0
                var activeStarts: [UInt8: (tick: UInt32, vel: Int)] = [:]

                while pos < chunkEnd {
                    let delta = readVLQ(bytes, pos: &pos, limit: chunkEnd)
                    curTick += delta
                    guard pos < chunkEnd else { break }

                    var status = bytes[pos]
                    if status & 0x80 != 0 {
                        pos += 1
                        if status < 0xF0 { runningStatus = status }
                    } else {
                        status = runningStatus
                    }

                    let cmd = status & 0xF0
                    if status == 0xFF {
                        guard pos + 1 < chunkEnd else { break }
                        pos += 1 // meta type
                        let metaLen = Int(readVLQ(bytes, pos: &pos, limit: chunkEnd))
                        pos = min(chunkEnd, pos + metaLen)
                    } else if status == 0xF0 || status == 0xF7 {
                        let sysLen = Int(readVLQ(bytes, pos: &pos, limit: chunkEnd))
                        pos = min(chunkEnd, pos + sysLen)
                    } else if cmd == 0x90 || cmd == 0x80 {
                        guard pos + 1 < chunkEnd else { break }
                        let pitch = bytes[pos]
                        let vel = Int(bytes[pos + 1])
                        pos += 2
                        if cmd == 0x90 && vel > 0 {
                            activeStarts[pitch] = (curTick, vel)
                        } else if let start = activeStarts.removeValue(forKey: pitch) {
                            let startBeat = Double(start.tick) / ppq
                            let durBeats = max(0.125, Double(curTick - start.tick) / ppq)
                            notes.append(MIDINote(pitch: Int(pitch), startBeat: startBeat, durationBeats: durBeats, velocity: start.vel))
                        }
                    } else if cmd == 0xC0 || cmd == 0xD0 {
                        pos = min(chunkEnd, pos + 1)
                    } else {
                        pos = min(chunkEnd, pos + 2)
                    }
                }
            }
            offset = chunkEnd
        }
        return notes
    }

    private static func appendUInt16(_ v: UInt16, to data: inout Data) {
        data.append(UInt8((v >> 8) & 0xFF))
        data.append(UInt8(v & 0xFF))
    }

    private static func appendUInt32(_ v: UInt32, to data: inout Data) {
        data.append(UInt8((v >> 24) & 0xFF))
        data.append(UInt8((v >> 16) & 0xFF))
        data.append(UInt8((v >> 8) & 0xFF))
        data.append(UInt8(v & 0xFF))
    }

    private static func appendVLQ(_ value: UInt32, to data: inout Data) {
        var buffer: [UInt8] = [UInt8(value & 0x7F)]
        var v = value >> 7
        while v > 0 {
            buffer.append(UInt8((v & 0x7F) | 0x80))
            v >>= 7
        }
        for b in buffer.reversed() {
            data.append(b)
        }
    }

    private static func readUInt32(_ bytes: [UInt8], at idx: Int) -> UInt32 {
        (UInt32(bytes[idx]) << 24) | (UInt32(bytes[idx + 1]) << 16) | (UInt32(bytes[idx + 2]) << 8) | UInt32(bytes[idx + 3])
    }

    private static func readVLQ(_ bytes: [UInt8], pos: inout Int, limit: Int) -> UInt32 {
        var result: UInt32 = 0
        while pos < limit {
            let b = bytes[pos]
            pos += 1
            result = (result << 7) | UInt32(b & 0x7F)
            if b & 0x80 == 0 { break }
        }
        return result
    }
}
