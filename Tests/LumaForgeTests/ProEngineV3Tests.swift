@preconcurrency import CoreGraphics
@preconcurrency import CoreImage
import Foundation
import LumaAudio
import LumaCore
import LumaRender
import LumaVideo
import Testing

@Suite("Production Engine v3.0 Tests")
struct ProEngineV3Tests {
    @Test("KeyframeEvaluator easing curves, CRUD, and starter Lower Third animation in TimelineCompositor")
    func keyframeAnimationAndVideoCompositor() throws {
        let linear = [
            Keyframe(time: 0.0, value: 0.0, easing: EasingCurve(preset: .linear)),
            Keyframe(time: 2.0, value: 100.0, easing: EasingCurve(preset: .linear))
        ]
        #expect(abs(KeyframeEvaluator.evaluate(linear, at: 1.0, fallback: -1) - 50.0) < 0.001)

        let hold = [
            Keyframe(time: 0.0, value: 10.0, easing: EasingCurve(preset: .hold)),
            Keyframe(time: 2.0, value: 90.0, easing: EasingCurve(preset: .linear))
        ]
        #expect(abs(KeyframeEvaluator.evaluate(hold, at: 1.5, fallback: -1) - 10.0) < 0.001)

        var kfs = [
            Keyframe(time: 0.0, value: 0.0, easing: EasingCurve(preset: .easeInOut)),
            Keyframe(time: 1.0, value: 1.0, easing: EasingCurve(preset: .linear))
        ]
        let midEase = KeyframeEvaluator.evaluate(kfs, at: 0.25, fallback: 0.0)
        #expect(midEase > 0.0 && midEase < 0.25)

        KeyframeEvaluator.upsert(value: 0.5, at: 0.5, in: &kfs)
        #expect(kfs.count == 3)
        #expect(KeyframeEvaluator.hasKeyframe(near: 0.5, in: kfs))
        KeyframeEvaluator.remove(near: 0.5, in: &kfs)
        #expect(kfs.count == 2)

        // Verify TimelineCompositor animates starter Lower Third Title at t=4.82 vs t=5.40
        let project = LumaProject.makeStarterProject()
        var videoDoc = project.videoDocuments[0]
        videoDoc.width = 480
        videoDoc.height = 270
        videoDoc.fps = 24

        let compositor = TimelineCompositor()
        let fEarly = try #require(compositor.renderCGFrame(document: videoDoc, project: project, packageURL: nil, at: 4.82))
        let fMid = try #require(compositor.renderCGFrame(document: videoDoc, project: project, packageURL: nil, at: 5.40))
        #expect(fEarly.width == 480 && fMid.height == 270)

        let bytesEarly = try bitmapRGBABytes(fEarly)
        let bytesMid = try bitmapRGBABytes(fMid)
        #expect(bytesEarly.count == bytesMid.count)
        let diffSum = zip(bytesEarly, bytesMid).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        #expect(diffSum > 5000)
    }

    @Test("Bounded NSCache limit, layer hit-testing, and Paint/Eraser brush strokes")
    func boundedCacheHitTestingAndPaintBrush() throws {
        #expect(RenderEngine.shared.cachedImageCountLimit == 48)

        let bottomLayer = ImageLayer(
            name: "Bottom Shape",
            kind: .shape,
            shapeSpec: ShapeSpec(kind: .rectangle, fillColor: ColorRGBA(r: 0.2, g: 0.3, b: 0.9, a: 1), width: 200, height: 150)
        )
        var topLockedLayer = ImageLayer(
            name: "Top Locked",
            kind: .shape,
            shapeSpec: ShapeSpec(kind: .rectangle, fillColor: ColorRGBA(r: 0.9, g: 0.2, b: 0.2, a: 1), width: 200, height: 150)
        )
        topLockedLayer.isLocked = true

        var doc = ImageDocument(
            name: "Hit & Paint",
            width: 300,
            height: 200,
            backgroundColor: ColorRGBA(r: 0, g: 0, b: 0, a: 1),
            layers: [bottomLayer, topLockedLayer]
        )

        let center = CGPoint(x: 150, y: 100)
        // Locked top layer must be skipped in favor of unlocked layer underneath
        #expect(RenderEngine.shared.hitTestLayer(at: center, in: doc) == bottomLayer.id)

        // Unlock top layer -> top layer now wins hit-test
        doc.layers[1].isLocked = false
        #expect(RenderEngine.shared.hitTestLayer(at: center, in: doc) == topLockedLayer.id)

        // Test Paint & Eraser strokes on a single black-backed dark shape layer
        var paintLayer = ImageLayer(
            name: "Canvas Layer",
            kind: .shape,
            shapeSpec: ShapeSpec(kind: .rectangle, fillColor: ColorRGBA(r: 0, g: 0, b: 0, a: 1), width: 300, height: 200),
            paintStrokes: [
                PaintStroke(
                    points: [BrushStrokePoint(x: 0.5, y: 0.5, radius: 40)],
                    color: .white,
                    size: 80,
                    hardness: 1.0,
                    opacity: 1.0,
                    isEraser: false
                )
            ]
        )
        let paintDoc = ImageDocument(
            name: "Painted",
            width: 300,
            height: 200,
            backgroundColor: ColorRGBA(r: 0, g: 0, b: 0, a: 1),
            layers: [paintLayer]
        )
        let paintedCG = try #require(RenderEngine.shared.renderCGImage(document: paintDoc))
        let paintedCenterLuma = try centerPixelLuminance(paintedCG)
        #expect(paintedCenterLuma > 200)

        // Overlapping eraser stroke clears back to black background
        paintLayer.paintStrokes.append(
            PaintStroke(
                points: [BrushStrokePoint(x: 0.5, y: 0.5, radius: 45)],
                color: .white,
                size: 90,
                hardness: 1.0,
                opacity: 1.0,
                isEraser: true
            )
        )
        let erasedDoc = ImageDocument(
            name: "Erased",
            width: 300,
            height: 200,
            backgroundColor: ColorRGBA(r: 0, g: 0, b: 0, a: 1),
            layers: [paintLayer]
        )
        let erasedCG = try #require(RenderEngine.shared.renderCGImage(document: erasedDoc))
        let erasedCenterLuma = try centerPixelLuminance(erasedCG)
        #expect(erasedCenterLuma < 30)
    }

    @Test("VideoPlaybackPipeline frame prefetch and cross-track clip drag")
    func videoPipelineAndCrossTrackDrag() async throws {
        let project = LumaProject.makeStarterProject()
        var videoDoc = project.videoDocuments[0]
        videoDoc.width = 480
        videoDoc.height = 270
        videoDoc.fps = 24

        let pipeline = VideoPlaybackPipeline()
        let frameCI = pipeline.frame(document: videoDoc, project: project, packageURL: nil, at: 1.0)
        #expect(Int(frameCI.extent.width) == 480)
        #expect(Int(frameCI.extent.height) == 270)

        pipeline.prefetchAhead(document: videoDoc, project: project, packageURL: nil, from: 1.0, frameCount: 4)
        try await Task.sleep(for: .milliseconds(80))
        pipeline.invalidateCache()

        // Move first clip from V1 to V2 cleanly
        let clipID = try #require(videoDoc.tracks[0].clips.first?.id)
        let targetTrackID = videoDoc.tracks[1].id
        let originalV1Count = videoDoc.tracks[0].clips.count
        let originalV2Count = videoDoc.tracks[1].clips.count

        let moved = TimelineMath.moveClipAcrossTracks(
            clipID: clipID,
            toTrackID: targetTrackID,
            newStartTime: 2.25,
            in: &videoDoc,
            snappingEnabled: false,
            playhead: 0
        )
        #expect(moved)
        #expect(videoDoc.tracks[0].clips.count == originalV1Count - 1)
        #expect(videoDoc.tracks[1].clips.count == originalV2Count + 1)
        let movedClip = try #require(videoDoc.tracks[1].clips.first(where: { $0.id == clipID }))
        #expect(abs(movedClip.startTime - 2.25) < 0.001)

        // Locked destination track refuses move
        videoDoc.tracks[0].isLocked = true
        let blocked = TimelineMath.moveClipAcrossTracks(
            clipID: clipID,
            toTrackID: videoDoc.tracks[0].id,
            newStartTime: 0.5,
            in: &videoDoc,
            snappingEnabled: false,
            playhead: 0
        )
        #expect(!blocked)
    }

    @Test("Chunked streaming AudioOfflineMixer and AutosaveManager recovery round-trip")
    @MainActor
    func streamingAudioChunkAndAutosaveRecovery() throws {
        let project = LumaProject.makeStarterProject()
        let audioDoc = project.audioDocuments[0]
        let manager = AudioEngineManager()

        let chunk = manager.renderChunk(
            document: audioDoc,
            project: project,
            packageURL: nil,
            startTime: 0.5,
            chunkDuration: 0.5
        )
        #expect(chunk.left.count == Int(audioDoc.sampleRate * 0.5))
        #expect(chunk.right.count == Int(audioDoc.sampleRate * 0.5))
        let maxPeak = chunk.left.map { abs($0) }.max() ?? 0
        #expect(maxPeak > 0.01)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("luma-autosave-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let autosave = AutosaveManager(directoryURL: tempDir)
        try autosave.saveRecoverySnapshot(project: project)
        let found = autosave.availableRecoveries()
        #expect(found.count == 1)

        let restored = try autosave.loadRecovery(at: try #require(found.first))
        #expect(restored.id == project.id)
        #expect(restored.name == project.name)

        autosave.clearRecovery(for: project.id)
        #expect(autosave.availableRecoveries().isEmpty)
    }

    // MARK: - Helpers

    private func bitmapRGBABytes(_ cg: CGImage) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let ctx = try #require(CGContext(
            data: &bytes,
            width: cg.width,
            height: cg.height,
            bitsPerComponent: 8,
            bytesPerRow: cg.width * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        return bytes
    }

    private func centerPixelLuminance(_ cg: CGImage) throws -> Int {
        let bytes = try bitmapRGBABytes(cg)
        let cx = cg.width / 2
        let cy = cg.height / 2
        let idx = (cy * cg.width + cx) * 4
        return (Int(bytes[idx]) + Int(bytes[idx + 1]) + Int(bytes[idx + 2])) / 3
    }
}
