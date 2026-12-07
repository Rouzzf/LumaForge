import Foundation
import LumaAudio
import LumaCore

public final class TimelineAudioMixer: @unchecked Sendable {
    public static let shared = TimelineAudioMixer()

    private final class CachedStereoSamples: NSObject {
        let left: [Float]
        let right: [Float]
        let sampleRate: Double
        init(left: [Float], right: [Float], sampleRate: Double) {
            self.left = left
            self.right = right
            self.sampleRate = sampleRate
        }
    }

    private let sampleCache = NSCache<NSString, CachedStereoSamples>()
    private let packageStore = ProjectPackageStore()

    public init() {
        sampleCache.countLimit = 24
    }

    public func invalidateCache() {
        sampleCache.removeAllObjects()
    }

    /// Renders a stereo PCM audio chunk for the Video Timeline window `[startTime, startTime + chunkDuration)`.
    /// Mixes unmuted AudioDocument clips, AudioAsset clips, and embedded audio tracks from `.videoAsset` clips.
    public func renderVideoTimelineChunk(
        document: VideoDocument,
        project: LumaProject?,
        packageURL: URL?,
        startTime: Double,
        chunkDuration: Double,
        sampleRate: Double = 48000
    ) -> (left: [Float], right: [Float]) {
        let sr = max(22050, sampleRate)
        let totalFrames = max(1, Int((max(0.01, chunkDuration) * sr).rounded()))
        let chunkEnd = startTime + Double(totalFrames) / sr

        var outL = [Float](repeating: 0, count: totalFrames)
        var outR = [Float](repeating: 0, count: totalFrames)

        for track in document.tracks where !track.isMuted {
            for clip in track.clips {
                let clipEnd = clip.startTime + clip.duration
                if clipEnd <= startTime || clip.startTime >= chunkEnd { continue }

                let gain = Float(pow(10.0, clip.audioGainDB / 20.0))
                let speed = max(0.1, clip.speed)

                switch clip.sourceKind {
                case .audioDocument(let docID):
                    guard let audioDoc = project?.audioDocument(id: docID) else { continue }
                    let winStart = max(startTime, clip.startTime)
                    let winEnd = min(chunkEnd, clipEnd)
                    let winDur = winEnd - winStart
                    if winDur <= 0.001 { continue }

                    let localStart = max(0, (winStart - clip.startTime) * speed + clip.trimIn)
                    let rendered = AudioOfflineMixer.renderChunk(
                        document: audioDoc,
                        project: project,
                        packageURL: packageURL,
                        startTime: localStart,
                        chunkDuration: winDur
                    )
                    let dstOffset = max(0, Int(((winStart - startTime) * sr).rounded()))
                    let copyCount = min(rendered.left.count, max(0, totalFrames - dstOffset))
                    for i in 0..<copyCount {
                        outL[dstOffset + i] += rendered.left[i] * gain
                        outR[dstOffset + i] += rendered.right[i] * gain
                    }

                case .audioAsset(let assetID), .videoAsset(let assetID):
                    guard let project, let pkgURL = packageURL, let entry = project.asset(id: assetID) else { continue }
                    let url = packageStore.resolveAssetURL(entry, in: pkgURL)
                    guard let samples = cachedSamples(for: url, sampleRate: sr) else { continue }

                    for f in 0..<totalFrames {
                        let t = startTime + Double(f) / sr
                        if t < clip.startTime || t >= clipEnd { continue }
                        let srcSec = clip.trimIn + (t - clip.startTime) * speed
                        let srcIdx = Int((srcSec * sr).rounded())
                        guard srcIdx >= 0 && srcIdx < samples.left.count else { continue }
                        outL[f] += samples.left[srcIdx] * gain
                        outR[f] += samples.right[srcIdx] * gain
                    }

                default:
                    break
                }
            }
        }

        for i in 0..<totalFrames {
            outL[i] = max(-0.98, min(0.98, outL[i]))
            outR[i] = max(-0.98, min(0.98, outR[i]))
        }
        return (outL, outR)
    }

    private func cachedSamples(for url: URL, sampleRate: Double) -> CachedStereoSamples? {
        let key = "\(url.path)#\(Int(sampleRate.rounded()))" as NSString
        if let hit = sampleCache.object(forKey: key) {
            return hit
        }
        guard let raw = AudioOfflineMixer.readStereoSamples(from: url, targetSampleRate: sampleRate) else {
            return nil
        }
        let cached = CachedStereoSamples(left: raw.left, right: raw.right, sampleRate: sampleRate)
        sampleCache.setObject(cached, forKey: key)
        return cached
    }
}
