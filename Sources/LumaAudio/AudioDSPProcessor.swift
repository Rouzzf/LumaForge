import Foundation
import LumaCore

public enum AudioDSPProcessor {
    /// Applies a track's enabled DSP effects chain in-place to stereo float buffers.
    public static func process(
        effects: [EffectInstance],
        left: inout [Float],
        right: inout [Float],
        sampleRate: Double
    ) {
        for fx in effects where fx.isEnabled {
            switch fx.effectID {
            case "audio.eq10":
                let lowDB = Float(fx.parameters["lowGainDB"]?.doubleValue ?? 0)
                let highDB = Float(fx.parameters["highGainDB"]?.doubleValue ?? 0)
                applyTiltEQ(lowDB: lowDB, highDB: highDB, left: &left, right: &right, sampleRate: sampleRate)

            case "audio.compressor":
                let threshDB = Float(fx.parameters["threshold"]?.doubleValue ?? -16)
                let ratio = Float(max(1.0, fx.parameters["ratio"]?.doubleValue ?? 3.5))
                applyCompressor(thresholdDB: threshDB, ratio: ratio, left: &left, right: &right)

            case "audio.noiseGate":
                let threshDB = Float(fx.parameters["threshold"]?.doubleValue ?? -42)
                applyNoiseGate(thresholdDB: threshDB, left: &left, right: &right)

            case "audio.limiter":
                let ceilingDB = Float(fx.parameters["ceilingDB"]?.doubleValue ?? -1.0)
                applyLimiter(ceilingDB: ceilingDB, left: &left, right: &right)

            case "audio.voiceDenoise":
                let strength = Float(fx.parameters["strength"]?.doubleValue ?? 0.45)
                applyNoiseGate(thresholdDB: -50.0 + strength * 16.0, left: &left, right: &right)

            case "audio.deEsser":
                let amount = Float(fx.parameters["amount"]?.doubleValue ?? 0.4)
                applyTiltEQ(lowDB: 0, highDB: -amount * 4.5, left: &left, right: &right, sampleRate: sampleRate)

            case "audio.reverb":
                let mix = Float(fx.parameters["mix"]?.doubleValue ?? 0.25)
                let decay = Float(fx.parameters["decay"]?.doubleValue ?? 0.65)
                applySimpleReverb(mix: mix, decay: decay, left: &left, right: &right, sampleRate: sampleRate)

            case "audio.delay":
                let timeMs = fx.parameters["timeMs"]?.doubleValue ?? 280
                let mix = Float(fx.parameters["mix"]?.doubleValue ?? 0.25)
                applySimpleDelay(timeMs: timeMs, mix: mix, left: &left, right: &right, sampleRate: sampleRate)

            case "audio.pitchShift":
                let semitones = fx.parameters["semitones"]?.doubleValue ?? 0
                applyPitchShift(semitones: semitones, left: &left, right: &right)

            case "audio.chorus":
                let depth = Float(fx.parameters["depth"]?.doubleValue ?? 0.35)
                applySimpleDelay(timeMs: 18, mix: depth * 0.4, left: &left, right: &right, sampleRate: sampleRate)

            case "audio.distortion":
                let drive = Float(fx.parameters["drive"]?.doubleValue ?? 0.3)
                let gain = 1.0 + drive * 6.0
                for i in 0..<left.count {
                    left[i] = tanh(left[i] * gain) / max(1.0, gain * 0.45)
                    right[i] = tanh(right[i] * gain) / max(1.0, gain * 0.45)
                }

            case "audio.loudnessNorm":
                let targetLUFS = Float(fx.parameters["targetLUFS"]?.doubleValue ?? -14)
                normalizeLoudness(targetLUFS: targetLUFS, left: &left, right: &right)

            default:
                break
            }
        }
    }

    public static func normalizeLoudness(targetLUFS: Float, left: inout [Float], right: inout [Float]) {
        guard !left.isEmpty else { return }
        var sumSq: Double = 0
        for i in 0..<left.count {
            let mono = 0.5 * Double(left[i] + right[i])
            sumSq += mono * mono
        }
        let rms = sqrt(sumSq / Double(left.count))
        guard rms > 1e-6 else { return }
        let currentLUFS = Float(20.0 * log10(rms) - 0.691)
        let gainDB = max(-18.0, min(18.0, targetLUFS - currentLUFS))
        let gain = pow(10.0, gainDB / 20.0)
        for i in 0..<left.count {
            left[i] = max(-0.98, min(0.98, left[i] * gain))
            right[i] = max(-0.98, min(0.98, right[i] * gain))
        }
    }

    private static func applyTiltEQ(lowDB: Float, highDB: Float, left: inout [Float], right: inout [Float], sampleRate: Double) {
        guard abs(lowDB) > 0.05 || abs(highDB) > 0.05 else { return }
        let lowGain = pow(10.0, lowDB / 20.0) - 1.0
        let highGain = pow(10.0, highDB / 20.0) - 1.0
        let alpha = Float(2.0 * .pi * 240.0 / sampleRate)
        let clampedAlpha = max(0.001, min(0.5, alpha))
        var lpL: Float = 0, lpR: Float = 0
        for i in 0..<left.count {
            lpL += clampedAlpha * (left[i] - lpL)
            lpR += clampedAlpha * (right[i] - lpR)
            let hpL = left[i] - lpL
            let hpR = right[i] - lpR
            left[i] += lpL * lowGain + hpL * highGain
            right[i] += lpR * lowGain + hpR * highGain
        }
    }

    private static func applyCompressor(thresholdDB: Float, ratio: Float, left: inout [Float], right: inout [Float]) {
        let thresh = pow(10.0, thresholdDB / 20.0)
        var env: Float = 0
        for i in 0..<left.count {
            let level = max(abs(left[i]), abs(right[i]))
            env = level > env ? (0.9 * env + 0.1 * level) : (0.999 * env + 0.001 * level)
            var gain: Float = 1.0
            if env > thresh {
                let overDB = 20.0 * log10(env / max(1e-6, thresh))
                let reducedDB = overDB * (1.0 - 1.0 / ratio)
                gain = pow(10.0, -reducedDB / 20.0)
            }
            left[i] *= gain
            right[i] *= gain
        }
    }

    private static func applyNoiseGate(thresholdDB: Float, left: inout [Float], right: inout [Float]) {
        let thresh = pow(10.0, thresholdDB / 20.0)
        var gate: Float = 1.0
        for i in 0..<left.count {
            let level = max(abs(left[i]), abs(right[i]))
            let target: Float = level < thresh ? 0.05 : 1.0
            gate = 0.995 * gate + 0.005 * target
            left[i] *= gate
            right[i] *= gate
        }
    }

    private static func applyLimiter(ceilingDB: Float, left: inout [Float], right: inout [Float]) {
        let ceiling = pow(10.0, ceilingDB / 20.0)
        for i in 0..<left.count {
            left[i] = max(-ceiling, min(ceiling, left[i]))
            right[i] = max(-ceiling, min(ceiling, right[i]))
        }
    }

    private static func applySimpleDelay(timeMs: Double, mix: Float, left: inout [Float], right: inout [Float], sampleRate: Double) {
        let delaySamples = max(1, min(left.count / 2, Int(timeMs * 0.001 * sampleRate)))
        let feedback: Float = 0.32
        var bufL = left
        var bufR = right
        for i in delaySamples..<left.count {
            let echoL = bufL[i - delaySamples] * feedback
            let echoR = bufR[i - delaySamples] * feedback
            bufL[i] += echoL
            bufR[i] += echoR
            left[i] = left[i] * (1.0 - mix) + bufL[i] * mix
            right[i] = right[i] * (1.0 - mix) + bufR[i] * mix
        }
    }

    private static func applySimpleReverb(mix: Float, decay: Float, left: inout [Float], right: inout [Float], sampleRate: Double) {
        let d1 = max(1, Int(0.0297 * sampleRate))
        let d2 = max(1, Int(0.0431 * sampleRate))
        let fb = max(0.1, min(0.85, decay * 0.6))
        var wetL = left
        var wetR = right
        for i in max(d1, d2)..<left.count {
            wetL[i] += wetL[i - d1] * fb * 0.5 + wetR[i - d2] * fb * 0.35
            wetR[i] += wetR[i - d1] * fb * 0.5 + wetL[i - d2] * fb * 0.35
        }
        for i in 0..<left.count {
            left[i] = left[i] * (1.0 - mix) + wetL[i] * mix
            right[i] = right[i] * (1.0 - mix) + wetR[i] * mix
        }
    }

    /// Time-preserving granular Hann-window overlap-add pitch shifter (`semitones` in `-12...12`).
    public static func applyPitchShift(semitones: Double, left: inout [Float], right: inout [Float]) {
        guard abs(semitones) > 0.05, left.count > 512 else { return }
        let ratio = pow(2.0, semitones / 12.0)
        let winSize = 1024
        let hop = 256
        let srcL = left
        let srcR = right
        var outL = [Float](repeating: 0, count: srcL.count)
        var outR = [Float](repeating: 0, count: srcR.count)
        var norm = [Float](repeating: 0, count: srcL.count)

        var win = [Float](repeating: 0, count: winSize)
        for k in 0..<winSize {
            win[k] = 0.5 * (1.0 - cos(2.0 * Float.pi * Float(k) / Float(winSize - 1)))
        }

        var pos = 0
        while pos + winSize <= srcL.count {
            for k in 0..<winSize {
                let srcOffset = Double(k) * ratio
                let srcIdx = pos + Int(srcOffset) % winSize
                if srcIdx < srcL.count {
                    let w = win[k]
                    outL[pos + k] += srcL[srcIdx] * w
                    outR[pos + k] += srcR[srcIdx] * w
                    norm[pos + k] += w
                }
            }
            pos += hop
        }

        for i in 0..<srcL.count {
            if norm[i] > 0.01 {
                left[i] = outL[i] / norm[i]
                right[i] = outR[i] / norm[i]
            }
        }
    }

    /// Keyed sidechain compressor ducking `left`/`right` dynamically whenever `sidechain` exceeds `thresholdDB`.
    public static func applySidechainCompression(
        sidechain: [Float],
        thresholdDB: Float = -22,
        ratio: Float = 5.0,
        left: inout [Float],
        right: inout [Float]
    ) {
        let count = min(sidechain.count, min(left.count, right.count))
        guard count > 0 else { return }
        let thresh = pow(10.0, thresholdDB / 20.0)
        var env: Float = 0
        for i in 0..<count {
            let key = abs(sidechain[i])
            env = key > env ? (0.88 * env + 0.12 * key) : (0.9985 * env + 0.0015 * key)
            if env > thresh {
                let overDB = 20.0 * log10(env / max(1e-6, thresh))
                let gainReduction = overDB * (1.0 - 1.0 / max(1.1, ratio))
                let gain = pow(10.0, -gainReduction / 20.0)
                left[i] *= gain
                right[i] *= gain
            }
        }
    }
}
