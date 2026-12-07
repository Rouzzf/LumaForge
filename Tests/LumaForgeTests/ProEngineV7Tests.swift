@preconcurrency import CoreGraphics
@preconcurrency import CoreImage
import Foundation
import ImageIO
import LumaAI
import LumaAudio
import LumaCore
import LumaRender
import LumaVideo
import Testing

@Suite("Production Engine v7.0 Tests")
struct ProEngineV7Tests {
    @Test("Vector bezierPath GPU rendering and ImageMath.distributeLayers 3+ layer spacing")
    func bezierPathAndFigmaDistribute() throws {
        let bezierLayer = ImageLayer(
            name: "Vector Shield",
            kind: .shape,
            shapeSpec: ShapeSpec(
                kind: .bezierPath,
                fillColor: ColorRGBA(r: 0.1, g: 0.9, b: 0.3, a: 1.0),
                strokeColor: .white,
                strokeWidth: 4,
                pathPoints: [
                    VectorPathPoint(anchorX: 0.5, anchorY: 0.85),
                    VectorPathPoint(anchorX: 0.85, anchorY: 0.15),
                    VectorPathPoint(anchorX: 0.15, anchorY: 0.15)
                ],
                isClosedPath: true
            )
        )
        var doc = ImageDocument(
            name: "Vector Doc",
            width: 300,
            height: 200,
            backgroundColor: .black,
            layers: [bezierLayer]
        )
        let centerColor = try #require(RenderEngine.shared.sampleColor(atNormalizedPoint: CGPoint(x: 0.5, y: 0.45), in: doc))
        let cornerColor = try #require(RenderEngine.shared.sampleColor(atNormalizedPoint: CGPoint(x: 0.05, y: 0.90), in: doc))
        #expect(centerColor.g > 0.70)
        #expect(cornerColor.g < 0.15)

        // Distribute 3 layers evenly horizontally & vertically
        let l1 = ImageLayer(name: "L1", kind: .shape, transform: Transform3D(x: -300, y: -200))
        let l2 = ImageLayer(name: "L2", kind: .shape, transform: Transform3D(x: -180, y: 120))
        let l3 = ImageLayer(name: "L3", kind: .shape, transform: Transform3D(x: 300, y: 200))
        doc.layers = [l1, l2, l3]
        ImageMath.distributeLayers(ids: [l1.id, l2.id, l3.id], horizontal: true, in: &doc)
        ImageMath.distributeLayers(ids: [l1.id, l2.id, l3.id], horizontal: false, in: &doc)
        #expect(abs(doc.layers[1].transform.x - 0.0) < 0.001)
        #expect(abs(doc.layers[1].transform.y - 0.0) < 0.001)
    }

    @Test("SVGExporter, @1x/@2x/@3x multi-scale PNG slice export, and DesignHandoffGenerator")
    func svgMultiScaleAndHandoff() throws {
        let shape = ImageLayer(
            name: "Primary Card",
            kind: .shape,
            shapeSpec: ShapeSpec(kind: .roundedRectangle, fillColor: .accentBlue, cornerRadius: 16, width: 120, height: 60)
        )
        let title = ImageLayer(
            name: "Card Title",
            kind: .text,
            textSpec: TextStyleSpec(text: "Pro UI", fontSize: 24, color: .white)
        )
        let bezier = ImageLayer(
            name: "Pen Curve",
            kind: .shape,
            shapeSpec: ShapeSpec(
                kind: .bezierPath,
                fillColor: .accentPurple,
                pathPoints: [
                    VectorPathPoint(anchorX: 0.1, anchorY: 0.2),
                    VectorPathPoint(anchorX: 0.9, anchorY: 0.8)
                ],
                isClosedPath: false
            )
        )
        let doc = ImageDocument(name: "UI Kit", width: 200, height: 100, layers: [shape, title, bezier])

        let svg = SVGExporter.generateSVG(document: doc)
        #expect(svg.contains("<svg"))
        #expect(svg.contains("<rect"))
        #expect(svg.contains("<path"))
        #expect(svg.contains("<text"))

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("luma-v7-slices-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let baseURL = tmpDir.appendingPathComponent("button.png")
        let urls = try RenderEngine.shared.exportMultiScaleAssets(document: doc, scales: [1, 2, 3], toBaseURL: baseURL)
        #expect(urls.count == 3)
        #expect(urls[0].lastPathComponent == "button.png")
        #expect(urls[1].lastPathComponent == "button@2x.png")
        #expect(urls[2].lastPathComponent == "button@3x.png")

        let src3x = try #require(CGImageSourceCreateWithURL(urls[2] as CFURL, nil))
        let cg3x = try #require(CGImageSourceCreateImageAtIndex(src3x, 0, nil))
        #expect(cg3x.width == 600)
        #expect(cg3x.height == 300)

        let swiftUI = DesignHandoffGenerator.swiftUISnippet(for: shape)
        let css = DesignHandoffGenerator.cssSnippet(for: shape)
        #expect(swiftUI.contains("RoundedRectangle"))
        #expect(css.contains("border-radius"))
    }

    @Test("RenderEngine.computeVideoScopes populates Luma Waveform and RGB Parade bins")
    func broadcastVideoScopes() {
        let img = CIImage(color: CIColor(red: 0.85, green: 0.45, blue: 0.20, alpha: 1.0))
            .cropped(to: CGRect(x: 0, y: 0, width: 120, height: 80))
        let scopes = RenderEngine.shared.computeVideoScopes(for: img, columns: 32, bins: 16)
        #expect(scopes.columns == 32)
        #expect(scopes.bins == 16)
        let lumaMax = scopes.luma.flatMap { $0 }.max() ?? 0
        let redMax = scopes.red.flatMap { $0 }.max() ?? 0
        #expect(lumaMax > 0.1)
        #expect(redMax > 0.1)
    }

    @Test("ClipSpeedMath speed ramping and AudioDuckingEngine speech ducking envelope")
    func variableSpeedRampAndAudioDucking() {
        #expect(abs(ClipSpeedMath.sourceTime(forLocalTime: 1.5, baseSpeed: 2.0, speedRamp: []) - 3.0) < 0.001)

        let ramp = ClipSpeedMath.presetRamp(kind: .slowMoDip, duration: 4.0)
        let t1 = ClipSpeedMath.sourceTime(forLocalTime: 1.0, baseSpeed: 1.0, speedRamp: ramp)
        let t3 = ClipSpeedMath.sourceTime(forLocalTime: 3.0, baseSpeed: 1.0, speedRamp: ramp)
        #expect(t1 > 0.5 && t3 > t1)

        // Build 3.0s 22050Hz voice signal: silence [0..1s], speech [1..2s], silence [2..3s]
        let sr = 22050.0
        var voice = [Float](repeating: 0, count: Int(3.0 * sr))
        let speechTone = SignalAndMIDISynthesizer.generateSignal(kind: .sine, frequencyHz: 440, durationSeconds: 1.0, sampleRate: sr)
        for i in 0..<speechTone.count {
            voice[Int(1.0 * sr) + i] = speechTone[i] * 0.8
        }

        let kfs = AudioDuckingEngine.computeDuckingKeyframes(voiceSamples: voice, sampleRate: sr, duckLevel: 0.25, normalLevel: 0.9)
        #expect(!kfs.isEmpty)
        let volStart = KeyframeEvaluator.evaluate(kfs, at: 0.2, fallback: 0.9)
        let volDuringSpeech = KeyframeEvaluator.evaluate(kfs, at: 1.5, fallback: 0.9)
        let volAfterSpeech = KeyframeEvaluator.evaluate(kfs, at: 2.8, fallback: 0.9)
        #expect(volStart > 0.85)
        #expect(volDuringSpeech < 0.30)
        #expect(volAfterSpeech > 0.85)
    }
}
