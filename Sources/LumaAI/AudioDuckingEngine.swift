import Foundation
import LumaCore

public enum AudioDuckingEngine {
    /// Generates smooth music volume automation keyframes that duck beneath active speech segments.
    public static func computeDuckingKeyframes(
        voiceSamples: [Float],
        sampleRate: Double,
        duckLevel: Double = 0.25,
        normalLevel: Double = 0.90,
        attackReleaseSeconds: Double = 0.18
    ) -> [Keyframe<Double>] {
        let segments = SmartAudioAnalyzer.detectActiveSegments(
            samples: voiceSamples,
            sampleRate: sampleRate,
            thresholdDB: -32.0,
            minSilenceSeconds: 0.35,
            paddingSeconds: 0.08
        )
        guard !segments.isEmpty else { return [] }

        var merged: [SpeechSegment] = []
        for seg in segments {
            if let last = merged.last, seg.startTime - last.endTime <= 0.35 {
                merged[merged.count - 1] = SpeechSegment(startTime: last.startTime, endTime: max(last.endTime, seg.endTime))
            } else {
                merged.append(seg)
            }
        }

        var keyframes: [Keyframe<Double>] = []
        let ramp = max(0.04, attackReleaseSeconds)

        if let first = merged.first, first.startTime > ramp {
            KeyframeEvaluator.upsert(value: normalLevel, at: 0.0, easing: EasingCurve(preset: .easeInOut), in: &keyframes, tolerance: 0.02)
        }

        for seg in merged {
            let pre = max(0.0, seg.startTime - ramp)
            if pre > 0.02 {
                KeyframeEvaluator.upsert(value: normalLevel, at: pre, easing: EasingCurve(preset: .easeInOut), in: &keyframes, tolerance: 0.02)
            }
            KeyframeEvaluator.upsert(value: duckLevel, at: seg.startTime, easing: EasingCurve(preset: .linear), in: &keyframes, tolerance: 0.02)
            KeyframeEvaluator.upsert(value: duckLevel, at: seg.endTime, easing: EasingCurve(preset: .easeInOut), in: &keyframes, tolerance: 0.02)
            KeyframeEvaluator.upsert(value: normalLevel, at: seg.endTime + ramp, easing: EasingCurve(preset: .linear), in: &keyframes, tolerance: 0.02)
        }

        return keyframes.sorted { $0.time < $1.time }
    }
}
