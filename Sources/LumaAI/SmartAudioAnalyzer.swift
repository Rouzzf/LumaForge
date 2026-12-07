@preconcurrency import Accelerate
import Foundation
import LumaAudio
import LumaCore

public struct SpeechSegment: Equatable, Sendable {
    public let startTime: Double
    public let endTime: Double

    public var duration: Double { max(0, endTime - startTime) }

    public init(startTime: Double, endTime: Double) {
        self.startTime = startTime
        self.endTime = endTime
    }
}

public enum SmartAudioAnalyzer {
    /// Detects active (non-silent) segments using windowed RMS energy in dB.
    public static func detectActiveSegments(
        samples: [Float],
        sampleRate: Double,
        thresholdDB: Double = -34.0,
        minSilenceSeconds: Double = 0.25,
        paddingSeconds: Double = 0.06
    ) -> [SpeechSegment] {
        guard !samples.isEmpty, sampleRate > 0 else { return [] }
        let windowSize = max(64, Int(0.02 * sampleRate)) // 20ms analysis window
        let totalDuration = Double(samples.count) / sampleRate
        var windowActive: [Bool] = []
        let thresholdLinear = Float(pow(10.0, thresholdDB / 20.0))

        var idx = 0
        while idx < samples.count {
            let end = min(samples.count, idx + windowSize)
            let count = end - idx
            var rms: Float = 0
            samples[idx..<end].withUnsafeBufferPointer { buf in
                vDSP_rmsqv(buf.baseAddress!, 1, &rms, vDSP_Length(count))
            }
            windowActive.append(rms >= thresholdLinear)
            idx = end
        }

        // Fill short silent gaps below minSilenceSeconds
        let minSilentWindows = max(1, Int(minSilenceSeconds / 0.02))
        var smoothed = windowActive
        var i = 0
        while i < smoothed.count {
            if !smoothed[i] {
                var j = i
                while j < smoothed.count && !smoothed[j] { j += 1 }
                let hasActiveBefore = i > 0
                let hasActiveAfter = j < smoothed.count
                if hasActiveBefore && hasActiveAfter && (j - i) < minSilentWindows {
                    for k in i..<j { smoothed[k] = true }
                }
                i = j
            } else {
                i += 1
            }
        }

        // Convert runs of active windows into SpeechSegments
        var segments: [SpeechSegment] = []
        var runStart: Int?
        for (wIdx, active) in smoothed.enumerated() {
            if active && runStart == nil {
                runStart = wIdx
            } else if !active, let startIdx = runStart {
                let s = max(0, Double(startIdx) * 0.02 - paddingSeconds)
                let e = min(totalDuration, Double(wIdx) * 0.02 + paddingSeconds)
                if e - s >= 0.08 {
                    segments.append(SpeechSegment(startTime: s, endTime: e))
                }
                runStart = nil
            }
        }
        if let startIdx = runStart {
            let s = max(0, Double(startIdx) * 0.02 - paddingSeconds)
            if totalDuration - s >= 0.08 {
                segments.append(SpeechSegment(startTime: s, endTime: totalDuration))
            }
        }
        return segments
    }

    /// Rebuilds an AudioTrack's clips by cutting out silent gaps and rippling remaining speech segments tightly.
    public static func removeSilence(
        from track: AudioTrack,
        project: LumaProject,
        packageURL: URL?,
        sampleRate: Double = 48000,
        thresholdDB: Double = -34.0
    ) -> AudioTrack {
        var updated = track
        guard !track.clips.isEmpty else { return updated }
        let store = ProjectPackageStore()
        var newClips: [AudioClip] = []
        var cursor: Double = 0

        for clip in track.clips {
            guard let asset = project.asset(id: clip.assetID), let pkgURL = packageURL else {
                var copy = clip
                copy.startTime = cursor
                newClips.append(copy)
                cursor += copy.duration
                continue
            }
            let url = store.resolveAssetURL(asset, in: pkgURL)
            guard let stereo = AudioOfflineMixer.readStereoSamples(from: url, targetSampleRate: sampleRate) else {
                newClips.append(clip)
                cursor += clip.duration
                continue
            }
            let trimStart = max(0, Int(clip.trimIn * sampleRate))
            let trimEnd = min(stereo.left.count, trimStart + Int(clip.duration * sampleRate))
            guard trimEnd > trimStart else { continue }
            let slice = Array(stereo.left[trimStart..<trimEnd])
            let segs = detectActiveSegments(samples: slice, sampleRate: sampleRate, thresholdDB: thresholdDB)
            if segs.isEmpty { continue }

            for seg in segs {
                var sub = clip
                sub.id = UUID()
                sub.startTime = cursor
                sub.trimIn = clip.trimIn + seg.startTime
                sub.duration = seg.duration
                newClips.append(sub)
                cursor += seg.duration
            }
        }

        updated.clips = newClips
        return updated
    }

    /// Detects rhythmic beat/onset timestamps using local energy flux.
    public static func detectBeats(
        samples: [Float],
        sampleRate: Double,
        minSpacingSeconds: Double = 0.28
    ) -> (beats: [Double], estimatedBPM: Double) {
        guard !samples.isEmpty, sampleRate > 0 else { return ([], 120) }
        let hop = max(128, Int(0.02 * sampleRate)) // 20ms hop
        var energies: [Float] = []
        var idx = 0
        while idx < samples.count {
            let end = min(samples.count, idx + hop)
            var rms: Float = 0
            samples[idx..<end].withUnsafeBufferPointer { buf in
                vDSP_rmsqv(buf.baseAddress!, 1, &rms, vDSP_Length(end - idx))
            }
            energies.append(rms)
            idx = end
        }
        guard energies.count > 4 else { return ([], 120) }

        var meanEnergy: Float = 0
        vDSP_meanv(energies, 1, &meanEnergy, vDSP_Length(energies.count))
        let threshold = max(0.03, meanEnergy * 1.45)

        var beats: [Double] = []
        var lastBeatTime = -minSpacingSeconds
        for i in 1..<(energies.count - 1) {
            let e = energies[i]
            let prev = energies[i - 1]
            let next = energies[i + 1]
            let t = Double(i) * 0.02
            if e >= threshold && e >= prev && e > next && (t - lastBeatTime) >= minSpacingSeconds {
                beats.append(t)
                lastBeatTime = t
            }
        }

        var estimatedBPM = 120.0
        if beats.count >= 2 {
            var intervals: [Double] = []
            for k in 1..<beats.count {
                let dt = beats[k] - beats[k - 1]
                if dt >= 0.25 && dt <= 1.5 { intervals.append(dt) }
            }
            if !intervals.isEmpty {
                let avg = intervals.reduce(0, +) / Double(intervals.count)
                estimatedBPM = max(60, min(180, (60.0 / avg).rounded()))
            }
        }
        return (beats, estimatedBPM)
    }

    public static func markers(fromBeats beats: [Double]) -> [TimelineMarker] {
        beats.enumerated().map { idx, t in
            TimelineMarker(time: t, label: "Beat \(idx + 1)", colorHex: "#AF52DE", kind: .beat)
        }
    }
}
