@preconcurrency import CoreGraphics
@preconcurrency import CoreImage
import Foundation
import LumaAudio
import LumaCore
import LumaRender
import LumaVideo
import Testing

@Suite("Production Engine v4.0 Tests")
struct ProEngineV4Tests {
    @Test("AVAssetReader sequential burst decoding and TimelineAudioMixer embedded MP4 audio mixing")
    func avAssetReaderBurstDecodeAndEmbeddedVideoAudioMixing() async throws {
        var project = LumaProject.makeStarterProject()
        var starterVideo = project.videoDocuments[0]
        starterVideo.width = 480
        starterVideo.height = 270
        starterVideo.fps = 15
        for tIdx in starterVideo.tracks.indices {
            for cIdx in starterVideo.tracks[tIdx].clips.indices {
                starterVideo.tracks[tIdx].clips[cIdx].duration = min(1.2, starterVideo.tracks[tIdx].clips[cIdx].duration)
                if starterVideo.tracks[tIdx].clips[cIdx].startTime > 1.0 {
                    starterVideo.tracks[tIdx].clips[cIdx].startTime = 0.2
                }
            }
        }

        let pkgURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("luma-v4-pkg-\(UUID().uuidString).luma", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: pkgURL) }
        try ProjectPackageStore().save(project: project, to: pkgURL)

        let mp4URL = pkgURL.appendingPathComponent("Assets/embedded.mp4")
        try await VideoExporter().exportVideo(
            document: starterVideo,
            project: project,
            packageURL: pkgURL,
            codec: .h264,
            to: mp4URL
        )

        // Verify AVAssetReader burst decode & sequential frame retrieval
        let burst = VideoMediaStore.shared.sequentialDecodeBurst(url: mp4URL, from: 0, maxFrames: 8)
        #expect(burst.count >= 6)
        #expect(Int(burst[0].extent.width) == 480)
        #expect(Int(burst[0].extent.height) == 270)

        let single = VideoMediaStore.shared.frameImage(url: mp4URL, atSeconds: 0.35)
        #expect(Int(single?.extent.width ?? 0) == 480)

        // Verify embedded video audio track mixing via TimelineAudioMixer (no separate audio clip)
        let entry = AssetEntry(relativePath: "Assets/embedded.mp4", mediaKind: .video, originalFilename: "embedded.mp4")
        project.assets.append(entry)
        let videoOnlyClip = VideoClip(
            name: "MP4 Clip",
            sourceKind: .videoAsset(entry.id),
            startTime: 0,
            duration: 1.0
        )
        let vidDoc = VideoDocument(
            name: "Embedded Audio Test",
            width: 480,
            height: 270,
            fps: 15,
            tracks: [TimelineTrack(name: "V1", kind: .video, clips: [videoOnlyClip])]
        )
        TimelineAudioMixer.shared.invalidateCache()
        let chunk = TimelineAudioMixer.shared.renderVideoTimelineChunk(
            document: vidDoc,
            project: project,
            packageURL: pkgURL,
            startTime: 0.1,
            chunkDuration: 0.4,
            sampleRate: 48000
        )
        #expect(chunk.left.count == 19200)
        #expect(chunk.right.count == 19200)
        let peak = chunk.left.map { abs($0) }.max() ?? 0
        #expect(peak > 0.01)
    }

    @Test("O(1) incremental Paint cache hits and non-destructive ImageMath.cropDocument")
    func incrementalPaintCacheAndCanvasCrop() throws {
        var stroke = PaintStroke(
            points: [BrushStrokePoint(x: 0.25, y: 0.25, radius: 18)],
            color: .white,
            size: 36,
            hardness: 1.0,
            opacity: 1.0,
            isEraser: false
        )
        let layer = ImageLayer(
            name: "Incremental Layer",
            kind: .shape,
            shapeSpec: ShapeSpec(kind: .rectangle, fillColor: ColorRGBA(r: 0.1, g: 0.1, b: 0.2, a: 1), width: 320, height: 240),
            paintStrokes: [stroke]
        )
        var doc = ImageDocument(
            name: "Paint Cache Doc",
            width: 320,
            height: 240,
            backgroundColor: .black,
            layers: [layer]
        )

        let hitsBefore = RenderEngine.shared.paintCacheHitCount
        _ = try #require(RenderEngine.shared.renderCGImage(document: doc))

        // Append points to the active stroke -> next render must hit incremental cache
        stroke.points.append(BrushStrokePoint(x: 0.45, y: 0.45, radius: 18))
        stroke.points.append(BrushStrokePoint(x: 0.65, y: 0.65, radius: 18))
        doc.layers[0].paintStrokes[0] = stroke
        _ = try #require(RenderEngine.shared.renderCGImage(document: doc))
        #expect(RenderEngine.shared.paintCacheHitCount > hitsBefore)

        // Verify ImageMath.cropDocument updates canvas dimensions and recenters layer transforms
        var cropDoc = ImageDocument(
            name: "Crop Doc",
            width: 1000,
            height: 800,
            layers: [
                ImageLayer(
                    name: "Top-Right Element",
                    kind: .shape,
                    transform: Transform3D(x: 250, y: 200)
                )
            ]
        )
        ImageMath.cropDocument(&cropDoc, toNormalizedRect: Rect2D(x: 0.5, y: 0.0, width: 0.5, height: 0.5))
        #expect(cropDoc.width == 500)
        #expect(cropDoc.height == 400)
        #expect(abs(cropDoc.layers[0].transform.x) < 0.001)
        #expect(abs(cropDoc.layers[0].transform.y) < 0.001)
    }

    @Test("Draggable keyframe relocation and per-property easing mutation")
    func keyframeDragMoveAndEasingMutation() {
        var kfs = ClipKeyframes(
            positionY: [
                Keyframe(time: 0.2, value: -80, easing: EasingCurve(preset: .linear)),
                Keyframe(time: 1.5, value: 0, easing: EasingCurve(preset: .linear))
            ],
            opacity: [
                Keyframe(time: 0.2, value: 0.0, easing: EasingCurve(preset: .easeIn)),
                Keyframe(time: 1.5, value: 1.0, easing: EasingCurve(preset: .linear))
            ]
        )

        let moved = kfs.moveAllKeyframes(near: 0.2, to: 0.75, maxDuration: 3.0)
        #expect(moved)
        #expect(KeyframeEvaluator.hasKeyframe(near: 0.75, in: kfs.positionY))
        #expect(KeyframeEvaluator.hasKeyframe(near: 0.75, in: kfs.opacity))
        #expect(!KeyframeEvaluator.hasKeyframe(near: 0.2, in: kfs.positionY))

        let updatedEasing = kfs.setEasing(EasingCurve(preset: .spring), near: 0.75, for: .positionY)
        #expect(updatedEasing)
        #expect(kfs.positionY.first(where: { abs($0.time - 0.75) < 0.01 })?.easing.preset == .spring)
    }

    @Test("VideoExporter supports clean Task cancellation without leaking output file")
    func videoExporterTaskCancellation() async {
        let project = LumaProject.makeStarterProject()
        var videoDoc = project.videoDocuments[0]
        videoDoc.width = 480
        videoDoc.height = 270
        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("luma-cancel-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: outURL) }

        let task = Task {
            try await VideoExporter().exportVideo(
                document: videoDoc,
                project: project,
                packageURL: nil,
                codec: .h264,
                to: outURL
            )
        }
        task.cancel()

        do {
            try await task.value
            Issue.record("Expected cancelled export task to throw CancellationError")
        } catch is CancellationError {
            #expect(!FileManager.default.fileExists(atPath: outURL.path))
        } catch {
            Issue.record("Unexpected error type on cancellation: \(error)")
        }
    }
}
