@preconcurrency import CoreImage
import Foundation
import LumaCore
import LumaRender
@preconcurrency import Vision

public struct MotionTrackSample: Sendable, Equatable {
    public let time: Double
    public let normalizedRect: CGRect
    public let confidence: Float

    public init(time: Double, normalizedRect: CGRect, confidence: Float) {
        self.time = time
        self.normalizedRect = normalizedRect
        self.confidence = confidence
    }
}

public enum MotionTrackerEngine {
    /// Tracks a normalized bounding box (`0...1`, bottom-left Vision coordinates) across ordered video frames using Apple Vision `VNTrackObjectRequest`,
    /// emitting position and scale keyframes ready to attach to any follow-along overlay or clip.
    public static func trackObject(
        frames: [(time: Double, image: CIImage)],
        initialNormalizedRect: CGRect,
        canvasSize: CGSize
    ) -> (samples: [MotionTrackSample], keyframes: ClipKeyframes) {
        var keyframes = ClipKeyframes()
        guard let firstFrame = frames.first else {
            return ([], keyframes)
        }

        let handler = VNSequenceRequestHandler()
        var currentObservation = VNDetectedObjectObservation(boundingBox: initialNormalizedRect)
        let initArea = max(0.0001, initialNormalizedRect.width * initialNormalizedRect.height)
        var samples: [MotionTrackSample] = []

        func appendSample(time: Double, rect: CGRect, confidence: Float) {
            samples.append(MotionTrackSample(time: time, normalizedRect: rect, confidence: confidence))
            let px = (rect.midX - 0.5) * canvasSize.width
            let py = (rect.midY - 0.5) * canvasSize.height
            let area = max(0.0001, rect.width * rect.height)
            let relScale = max(0.2, min(4.0, sqrt(area / initArea)))
            keyframes.positionX.append(Keyframe(time: time, value: px, easing: EasingCurve(preset: .linear)))
            keyframes.positionY.append(Keyframe(time: time, value: py, easing: EasingCurve(preset: .linear)))
            keyframes.scale.append(Keyframe(time: time, value: relScale, easing: EasingCurve(preset: .linear)))
        }

        appendSample(time: firstFrame.time, rect: initialNormalizedRect, confidence: 1.0)
        let ciCtx = RenderEngine.shared.ciContext

        for frame in frames.dropFirst() {
            let req = VNTrackObjectRequest(detectedObjectObservation: currentObservation)
            req.trackingLevel = .accurate
            let ext = frame.image.extent
            guard !ext.isEmpty else { continue }
            do {
                if let cg = ciCtx.createCGImage(frame.image, from: ext) {
                    try handler.perform([req], on: cg)
                } else {
                    try handler.perform([req], on: frame.image)
                }
                if let result = req.results?.first as? VNDetectedObjectObservation, result.confidence > 0.15 {
                    currentObservation = result
                    appendSample(time: frame.time, rect: result.boundingBox, confidence: result.confidence)
                }
            } catch {
                // Keep last valid observation when a single frame drops tracking lock
            }
        }

        return (samples, keyframes)
    }

    /// Samples frames from a clip in `VideoDocument` and runs `VNTrackObjectRequest` across its visible span.
    public static func trackClip(
        in document: VideoDocument,
        clipID: UUID,
        project: LumaProject?,
        packageURL: URL?,
        initialNormalizedRect: CGRect,
        sampleStepSeconds: Double = 0.25,
        maxSamples: Int = 24
    ) -> (samples: [MotionTrackSample], keyframes: ClipKeyframes) {
        guard let clip = document.tracks.flatMap(\.clips).first(where: { $0.id == clipID }) else {
            return ([], ClipKeyframes())
        }
        let compositor = TimelineCompositor()
        let canvasSize = CGSize(width: max(2, document.width), height: max(2, document.height))
        let step = max(0.05, sampleStepSeconds)
        let count = max(2, min(maxSamples, Int(ceil(clip.duration / step)) + 1))

        var frames: [(time: Double, image: CIImage)] = []
        frames.reserveCapacity(count)
        for i in 0..<count {
            let localT = min(clip.duration, Double(i) * step)
            let timelineT = clip.startTime + localT
            let img = compositor.renderFrame(
                document: document,
                project: project,
                packageURL: packageURL,
                at: timelineT,
                useProxyMedia: true
            )
            frames.append((localT, img))
        }
        return trackObject(frames: frames, initialNormalizedRect: initialNormalizedRect, canvasSize: canvasSize)
    }
}
