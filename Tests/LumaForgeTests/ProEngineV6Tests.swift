@preconcurrency import CoreGraphics
import Foundation
import LumaCore
import LumaRender
import LumaVideo
import Testing

@Suite("Production Engine v6.0 Tests")
struct ProEngineV6Tests {
    @Test("RenderEngine.sampleColor accurately samples rendered RGBA canvas pixel (Eyedropper)")
    func eyedropperColorSampling() throws {
        let targetColor = ColorRGBA(r: 0.2, g: 0.8, b: 0.4, a: 1.0)
        let shape = ImageLayer(
            name: "Sample Target",
            kind: .shape,
            shapeSpec: ShapeSpec(kind: .rectangle, fillColor: targetColor, width: 300, height: 200)
        )
        let doc = ImageDocument(
            name: "Eyedropper Doc",
            width: 300,
            height: 200,
            backgroundColor: .black,
            layers: [shape]
        )

        let sampled = try #require(RenderEngine.shared.sampleColor(atNormalizedPoint: CGPoint(x: 0.5, y: 0.5), in: doc))
        #expect(abs(sampled.r - 0.2) < 0.09)
        #expect(abs(sampled.g - 0.8) < 0.09)
        #expect(abs(sampled.b - 0.4) < 0.09)
        #expect(sampled.a > 0.95)
    }

    @Test("TimelineMath.formatSMPTE produces accurate HH:MM:SS:FF broadcast timecodes")
    func smpteTimecodeFormatting() {
        #expect(TimelineMath.formatSMPTE(seconds: 0.0, fps: 30.0) == "00:00:00:00")
        #expect(TimelineMath.formatSMPTE(seconds: 4.5, fps: 30.0) == "00:00:04:15")
        #expect(TimelineMath.formatSMPTE(seconds: 3661.0, fps: 24.0) == "01:01:01:00")
    }

    @Test("AudioClipMath move, trim, and split maintain trimIn, duration, and chronological order")
    func audioClipEditingMath() throws {
        let assetID = UUID()
        let clip = AudioClip(name: "Take 1", assetID: assetID, startTime: 2.0, duration: 4.0, trimIn: 0.5, speed: 1.0)
        var track = AudioTrack(name: "Vocals", kind: .audio, clips: [clip])

        AudioClipMath.moveAudioClip(id: clip.id, toStartTime: 1.0, in: &track)
        #expect(abs(track.clips[0].startTime - 1.0) < 0.001)

        // Trim leading edge +0.5s -> startTime moves to 1.5, duration 3.5, trimIn 1.0
        AudioClipMath.trimAudioClip(id: clip.id, leadingDelta: 0.5, trailingDelta: 0.0, in: &track)
        #expect(abs(track.clips[0].startTime - 1.5) < 0.001)
        #expect(abs(track.clips[0].duration - 3.5) < 0.001)
        #expect(abs(track.clips[0].trimIn - 1.0) < 0.001)

        // Split at 3.0s -> left [1.5, dur 1.5], right [3.0, dur 2.0, trimIn 2.5]
        let splitOK = AudioClipMath.splitAudioClip(id: clip.id, at: 3.0, in: &track)
        #expect(splitOK)
        #expect(track.clips.count == 2)
        #expect(abs(track.clips[0].duration - 1.5) < 0.001)
        #expect(abs(track.clips[1].startTime - 3.0) < 0.001)
        #expect(abs(track.clips[1].duration - 2.0) < 0.001)
        #expect(abs(track.clips[1].trimIn - 2.5) < 0.001)
    }

    @Test("Flipped layers keep positive bounds/hit-testing and MaskBrush alpha compositing works")
    func flippedLayerHitTestAndMaskBrush() throws {
        let flipped = ImageLayer(
            name: "Flipped Shape",
            kind: .shape,
            shapeSpec: ShapeSpec(kind: .rectangle, fillColor: .white, width: 200, height: 120),
            transform: Transform3D(scaleX: -1.0, scaleY: -1.0),
            mask: MaskSpec(kind: .brush, feather: 4, brushPoints: [BrushStrokePoint(x: 0.5, y: 0.5, radius: 32)])
        )
        let doc = ImageDocument(
            name: "Flipped + Mask",
            width: 300,
            height: 200,
            backgroundColor: .black,
            layers: [flipped]
        )

        let bounds = RenderEngine.shared.layerBounds(for: flipped, in: doc)
        #expect(bounds.width > 190 && bounds.height > 110)
        #expect(RenderEngine.shared.hitTestLayer(at: CGPoint(x: 150, y: 100), in: doc) == flipped.id)

        // MaskBrush reveals white inside center stroke and preserves black outside mask stroke
        let centerSample = try #require(RenderEngine.shared.sampleColor(atNormalizedPoint: CGPoint(x: 0.5, y: 0.5), in: doc))
        let cornerSample = try #require(RenderEngine.shared.sampleColor(atNormalizedPoint: CGPoint(x: 0.05, y: 0.05), in: doc))
        #expect(centerSample.r > 0.85)
        #expect(cornerSample.r < 0.15)
    }
}
