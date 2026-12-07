import Foundation
import LumaCore

public enum SignalWaveformKind: String, CaseIterable, Sendable, Identifiable {
    case sine
    case square
    case triangle
    case whiteNoise
    case pinkNoise
    case silence

    public var id: String { rawValue }
}

public enum SignalAndMIDISynthesizer {
    /// Generates mono Float PCM samples for built-in Signal Generator clips.
    public static func generateSignal(
        kind: SignalWaveformKind,
        frequencyHz: Double = 440.0,
        durationSeconds: Double = 2.0,
        sampleRate: Double = 48000.0,
        amplitude: Float = 0.35
    ) -> [Float] {
        let count = max(1, Int(durationSeconds * sampleRate))
        var out = [Float](repeating: 0, count: count)
        var b0: Float = 0, b1: Float = 0, b2: Float = 0
        var seed: UInt64 = 0x123456789ABCDEF

        func nextWhite() -> Float {
            seed = seed &* 6364136223846793005 &+ 1
            let val = Float((seed >> 32) & 0xFFFF) / 32768.0 - 1.0
            return val
        }

        let fadeSamples = min(count / 10, Int(0.015 * sampleRate))

        for i in 0..<count {
            let t = Double(i) / sampleRate
            let phase = (t * frequencyHz).truncatingRemainder(dividingBy: 1.0)
            var s: Float = 0
            switch kind {
            case .sine:
                s = Float(sin(2.0 * .pi * phase))
            case .square:
                s = phase < 0.5 ? 1.0 : -1.0
            case .triangle:
                s = Float(4.0 * abs(phase - 0.5) - 1.0)
            case .whiteNoise:
                s = nextWhite()
            case .pinkNoise:
                let white = nextWhite()
                b0 = 0.99765 * b0 + white * 0.0990460
                b1 = 0.96300 * b1 + white * 0.2965164
                b2 = 0.57000 * b2 + white * 1.0526913
                s = (b0 + b1 + b2 + white * 0.1848) * 0.2
            case .silence:
                s = 0
            }

            var env: Float = 1.0
            if fadeSamples > 0 {
                if i < fadeSamples {
                    env = Float(i) / Float(fadeSamples)
                } else if i >= count - fadeSamples {
                    env = Float(count - 1 - i) / Float(fadeSamples)
                }
            }
            out[i] = s * amplitude * env
        }
        return out
    }

    /// Renders a MIDI track's notes into a stereo interleaved buffer (L, R).
    public static func renderMIDITrack(
        notes: [MIDINote],
        preset: InstrumentPreset,
        bpm: Double,
        totalDurationSeconds: Double,
        sampleRate: Double
    ) -> (left: [Float], right: [Float]) {
        let totalFrames = max(1, Int(ceil(totalDurationSeconds * sampleRate)))
        var left = [Float](repeating: 0, count: totalFrames)
        var right = [Float](repeating: 0, count: totalFrames)
        let secPerBeat = 60.0 / max(20.0, bpm)

        var noiseSeed: UInt64 = 0xCAFEBABE1337
        func nextNoise() -> Float {
            noiseSeed = noiseSeed &* 2862933555777941757 &+ 3037000493
            return Float((noiseSeed >> 32) & 0xFFFF) / 32768.0 - 1.0
        }

        for note in notes {
            let startSec = note.startBeat * secPerBeat
            let durSec = max(0.05, note.durationBeats * secPerBeat)
            let releaseSec = preset == .synthPad ? 0.35 : (preset == .drumKit ? 0.18 : 0.14)
            let startIdx = max(0, Int(startSec * sampleRate))
            let noteFrames = Int((durSec + releaseSec) * sampleRate)
            let endIdx = min(totalFrames, startIdx + noteFrames)
            guard endIdx > startIdx else { continue }

            let vel = Float(note.velocity) / 127.0 * 0.36
            let freq = 440.0 * pow(2.0, Double(note.pitch - 69) / 12.0)

            for idx in startIdx..<endIdx {
                let localSec = Double(idx - startIdx) / sampleRate
                let sample: Float

                if preset == .drumKit {
                    sample = renderDrumSample(pitch: note.pitch, t: localSec, noise: nextNoise()) * vel * 1.45
                } else {
                    let attack: Double = preset == .synthPad ? 0.08 : 0.008
                    var env: Double = 1.0
                    if localSec < attack {
                        env = localSec / attack
                    } else if localSec > durSec {
                        env = max(0, 1.0 - (localSec - durSec) / releaseSec)
                    } else {
                        let decayRate = preset == .piano ? 2.4 : (preset == .bass ? 1.8 : 0.35)
                        env = exp(-decayRate * (localSec - attack))
                    }

                    let wave: Double
                    switch preset {
                    case .piano:
                        wave = 0.65 * sin(2 * .pi * freq * localSec)
                            + 0.25 * sin(2 * .pi * freq * 2.0 * localSec) * exp(-2.0 * localSec)
                            + 0.10 * sin(2 * .pi * freq * 3.0 * localSec) * exp(-4.0 * localSec)
                    case .synthPad:
                        let detuned = sin(2 * .pi * (freq * 1.004) * localSec) + sin(2 * .pi * (freq * 0.996) * localSec)
                        wave = 0.5 * detuned
                    case .bass:
                        let sub = sin(2 * .pi * freq * localSec)
                        let overtone = tanh(2.2 * sin(2 * .pi * freq * 2.0 * localSec)) * 0.3
                        wave = 0.75 * sub + overtone
                    case .drumKit:
                        wave = 0
                    }
                    sample = Float(wave * env) * vel
                }

                // Subtle stereo spread by pitch
                let pan = Float((note.pitch - 60)) * 0.012
                let lGain = max(0.3, min(1.0, 0.707 - pan * 0.3))
                let rGain = max(0.3, min(1.0, 0.707 + pan * 0.3))
                left[idx] += sample * lGain
                right[idx] += sample * rGain
            }
        }

        return (left, right)
    }

    private static func renderDrumSample(pitch: Int, t: Double, noise: Float) -> Float {
        switch pitch {
        case 35, 36: // Kick
            let pitchDrop = 140.0 * exp(-32.0 * t) + 48.0
            let env = Float(exp(-11.0 * t))
            return Float(sin(2.0 * .pi * pitchDrop * t)) * env
        case 38, 40: // Snare
            let body = Float(sin(2.0 * .pi * 185.0 * t) * exp(-18.0 * t)) * 0.5
            let snap = noise * Float(exp(-14.0 * t)) * 0.65
            return body + snap
        default: // Hi-hat / Percussion
            let env = Float(exp(-34.0 * t))
            return noise * env * 0.45
        }
    }
}
