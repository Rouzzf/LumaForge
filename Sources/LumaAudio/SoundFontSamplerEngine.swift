import AVFoundation
import Foundation
import LumaCore

public enum SoundFontSamplerEngine {
    public static let systemGMPath = "/System/Library/Components/CoreAudio.component/Contents/Resources/gs_instruments.dls"
    private static let samplerLock = NSLock()

    public static func gmProgram(for preset: InstrumentPreset) -> (program: UInt8, bankMSB: UInt8, bankLSB: UInt8) {
        switch preset {
        case .piano:
            return (0, UInt8(kAUSampler_DefaultMelodicBankMSB), 0)
        case .bass:
            return (33, UInt8(kAUSampler_DefaultMelodicBankMSB), 0)
        case .synthPad:
            return (89, UInt8(kAUSampler_DefaultMelodicBankMSB), 0)
        case .drumKit:
            return (0, UInt8(kAUSampler_DefaultPercussionBankMSB), 0)
        }
    }

    /// Renders MIDI notes through Apple's hardware-accelerated `AVAudioUnitSampler` using a `.sf2`/`.dls` bank (offline manual rendering).
    /// Returns `nil` when no SoundBank is available or the sampler cannot initialize, allowing seamless synth fallback.
    public static func renderMIDINotesWithSampler(
        notes: [MIDINote],
        preset: InstrumentPreset,
        soundFontURL: URL?,
        bpm: Double,
        totalDurationSeconds: Double,
        sampleRate: Double
    ) -> (left: [Float], right: [Float])? {
        guard !notes.isEmpty, sampleRate >= 44100 else { return nil }
        samplerLock.lock()
        defer { samplerLock.unlock() }
        let resolvedURL: URL?
        if let sf = soundFontURL, FileManager.default.fileExists(atPath: sf.path) {
            resolvedURL = sf
        } else if FileManager.default.fileExists(atPath: systemGMPath) {
            resolvedURL = URL(fileURLWithPath: systemGMPath)
        } else {
            resolvedURL = nil
        }
        guard let bankURL = resolvedURL else { return nil }

        let totalFrames = max(1, Int(ceil(totalDurationSeconds * sampleRate)))
        let maxChunk: AVAudioFrameCount = 512
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 2, interleaved: false),
              let renderBuf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: maxChunk) else {
            return nil
        }

        let engine = AVAudioEngine()
        let sampler = AVAudioUnitSampler()
        engine.attach(sampler)
        engine.connect(sampler, to: engine.mainMixerNode, format: format)

        do {
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: maxChunk)
            let prog = gmProgram(for: preset)
            try sampler.loadSoundBankInstrument(
                at: bankURL,
                program: prog.program,
                bankMSB: prog.bankMSB,
                bankLSB: prog.bankLSB
            )
            try engine.start()
        } catch {
            engine.stop()
            return nil
        }

        struct NoteEvent {
            let sampleOffset: Int
            let isOn: Bool
            let pitch: UInt8
            let velocity: UInt8
        }

        let secPerBeat = 60.0 / max(20.0, bpm)
        var events: [NoteEvent] = []
        events.reserveCapacity(notes.count * 2)
        for n in notes {
            let onSample = max(0, Int((n.startBeat * secPerBeat) * sampleRate))
            let offSample = max(onSample + 64, Int(((n.startBeat + n.durationBeats) * secPerBeat) * sampleRate))
            let p = UInt8(clamping: n.pitch)
            let v = UInt8(clamping: n.velocity)
            events.append(NoteEvent(sampleOffset: onSample, isOn: true, pitch: p, velocity: v))
            events.append(NoteEvent(sampleOffset: offSample, isOn: false, pitch: p, velocity: 0))
        }
        events.sort { $0.sampleOffset < $1.sampleOffset }

        var outL = [Float](repeating: 0, count: totalFrames)
        var outR = [Float](repeating: 0, count: totalFrames)
        var cursor = 0
        var eventIdx = 0

        while cursor < totalFrames {
            let framesThisChunk = min(Int(maxChunk), totalFrames - cursor)
            while eventIdx < events.count && events[eventIdx].sampleOffset < cursor + framesThisChunk {
                let ev = events[eventIdx]
                if ev.isOn {
                    sampler.startNote(ev.pitch, withVelocity: ev.velocity, onChannel: 0)
                } else {
                    sampler.stopNote(ev.pitch, onChannel: 0)
                }
                eventIdx += 1
            }

            do {
                let status = try engine.renderOffline(AVAudioFrameCount(framesThisChunk), to: renderBuf)
                if status == .success, let ch = renderBuf.floatChannelData {
                    let count = min(framesThisChunk, Int(renderBuf.frameLength))
                    for i in 0..<count {
                        outL[cursor + i] = ch[0][i]
                        outR[cursor + i] = renderBuf.format.channelCount > 1 ? ch[1][i] : ch[0][i]
                    }
                }
            } catch {
                break
            }
            cursor += framesThisChunk
        }

        engine.stop()
        return (outL, outR)
    }
}
