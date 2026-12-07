import CoreGraphics
import Foundation
import LumaAudio
import LumaCore
import LumaPlugins
import LumaRender
import LumaVideo
import Testing

@Suite("Pro Engine v1.1.0 Tests")
struct ProEngineV11Tests {
    @Test("3-Way Color Wheels (Lift / Gamma / Gain) shift rendered output chroma")
    func threeWayColorWheelsRender() throws {
        let baseShape = ImageLayer(
            name: "Neutral Card",
            kind: .shape,
            shapeSpec: ShapeSpec(
                kind: .rectangle,
                fillColor: ColorRGBA(r: 0.5, g: 0.5, b: 0.5, a: 1.0),
                width: 240,
                height: 240
            )
        )
        let neutralDoc = ImageDocument(width: 256, height: 256, backgroundColor: .black, layers: [baseShape])
        let neutralColor = RenderEngine.shared.sampleColor(atNormalizedPoint: CGPoint(x: 0.5, y: 0.5), in: neutralDoc)

        var warmLayer = baseShape
        warmLayer.colorAdjustments.colorBalanceShadowTint = ColorRGBA(r: 1.0, g: 0.2, b: 0.1, a: 0.8)
        warmLayer.colorAdjustments.colorBalanceMidtoneTint = ColorRGBA(r: 1.0, g: 0.3, b: 0.1, a: 0.8)
        warmLayer.colorAdjustments.colorBalanceHighlightTint = ColorRGBA(r: 1.0, g: 0.4, b: 0.1, a: 0.8)
        let gradedDoc = ImageDocument(width: 256, height: 256, backgroundColor: .black, layers: [warmLayer])
        let gradedColor = RenderEngine.shared.sampleColor(atNormalizedPoint: CGPoint(x: 0.5, y: 0.5), in: gradedDoc)

        #expect(neutralColor != nil && gradedColor != nil)
        if let n = neutralColor, let g = gradedColor {
            #expect(abs(n.r - n.b) < 0.08)
            #expect(g.r - g.b > 0.18, "Expected warm shift in 3-way wheels, got R=\(g.r), B=\(g.b)")
        }
    }

    @Test("Layer grouping preserves order & transforms and ungrouping restores layers cleanly")
    func layerGroupingAndUngrouping() {
        var bottom = ImageLayer(name: "Bottom", kind: .shape, shapeSpec: ShapeSpec(kind: .rectangle, fillColor: .accentBlue, width: 120, height: 120), transform: Transform3D(x: 10, y: 20))
        bottom.opacity = 1.0
        var top = ImageLayer(name: "Top", kind: .shape, shapeSpec: ShapeSpec(kind: .ellipse, fillColor: ColorRGBA(r: 1, g: 0.2, b: 0.2, a: 1), width: 90, height: 90), transform: Transform3D(x: -10, y: 0))
        top.opacity = 0.8

        var doc = ImageDocument(width: 400, height: 400, layers: [bottom, top])
        let groupID = ImageMath.groupLayers(ids: [bottom.id, top.id], groupName: "Hero Stack", in: &doc)
        #expect(groupID != nil)
        #expect(doc.layers.count == 1)
        #expect(doc.layers[0].kind == .group)
        #expect(doc.layers[0].children.map(\.id) == [bottom.id, top.id])

        // Render check: center of group has non-transparent output
        let centerPixel = RenderEngine.shared.sampleColor(atNormalizedPoint: CGPoint(x: 0.5, y: 0.5), in: doc)
        #expect((centerPixel?.a ?? 0) > 0.8)

        // Move group then ungroup
        doc.layers[0].transform.x = 25
        doc.layers[0].transform.y = -15
        doc.layers[0].opacity = 0.5
        let restored = ImageMath.ungroupLayer(id: groupID!, in: &doc)
        #expect(restored == [bottom.id, top.id])
        #expect(doc.layers.count == 2)
        #expect(abs(doc.layers[0].transform.x - 35) < 0.01)
        #expect(abs(doc.layers[0].transform.y - 5) < 0.01)
        #expect(abs(doc.layers[1].opacity - 0.4) < 0.01)
    }

    @Test("Video clip Fade In and Fade Out modulate compositor opacity envelope")
    func videoClipFadeInOut() {
        let cardDoc = ImageDocument(
            width: 128,
            height: 128,
            backgroundColor: .white,
            layers: []
        )
        let clip = VideoClip(
            name: "Fading Card",
            sourceKind: .imageDocument(cardDoc.id),
            startTime: 0,
            duration: 3.0,
            fadeIn: 1.0,
            fadeOut: 1.0
        )
        let videoDoc = VideoDocument(
            width: 128,
            height: 128,
            fps: 30,
            backgroundColor: .black,
            tracks: [TimelineTrack(name: "V1", kind: .video, clips: [clip])]
        )
        let project = LumaProject(imageDocuments: [cardDoc], videoDocuments: [videoDoc], activeImageDocID: cardDoc.id, activeVideoDocID: videoDoc.id)
        let compositor = TimelineCompositor()

        func centerLuma(at t: Double) -> Double {
            guard let cg = compositor.renderCGFrame(document: videoDoc, project: project, packageURL: nil, at: t),
                  let data = cg.dataProvider?.data,
                  let ptr = CFDataGetBytePtr(data) else { return -1 }
            let cx = cg.width / 2
            let cy = cg.height / 2
            let offset = cy * cg.bytesPerRow + cx * 4
            return Double(ptr[offset]) / 255.0
        }

        let startLuma = centerLuma(at: 0.05)
        let midLuma = centerLuma(at: 1.5)
        let endLuma = centerLuma(at: 2.95)
        #expect(midLuma > 0.9)
        #expect(startLuma < 0.25)
        #expect(endLuma < 0.25)
    }

    @Test("AudioOfflineMixer synthesizes metronome clicks when metronomeEnabled is true")
    func metronomeClickSynthesis() {
        let silentDoc = AudioDocument(sampleRate: 24000, bpm: 120, metronomeEnabled: false, tracks: [])
        let offMix = AudioOfflineMixer.renderOfflineMix(document: silentDoc, project: nil, packageURL: nil)
        let offPeak = offMix.left.map { abs($0) }.max() ?? 1
        #expect(offPeak < 0.0001)

        var clickDoc = silentDoc
        clickDoc.metronomeEnabled = true
        let onMix = AudioOfflineMixer.renderOfflineMix(document: clickDoc, project: nil, packageURL: nil)
        let onPeak = onMix.left.map { abs($0) }.max() ?? 0
        #expect(onPeak > 0.15, "Expected metronome click peak > 0.15, got \(onPeak)")
    }

    @Test("Backward-compatible JSON decoding for v1.0.0 ImageDocument, ColorAdjustments, and VideoClip")
    func backwardCompatibleCodable() throws {
        let legacyImageDocJSON = """
        {
          "id": "\(UUID().uuidString)",
          "name": "LegacyDoc",
          "width": 1920,
          "height": 1080,
          "layers": []
        }
        """
        let decodedDoc = try JSONDecoder().decode(ImageDocument.self, from: Data(legacyImageDocJSON.utf8))
        #expect(decodedDoc.guides.isEmpty)
        #expect(decodedDoc.colorSpace == .displayP3)

        let legacyColorJSON = """
        {
          "exposure": 0.4,
          "contrast": 1.1,
          "highlights": 0,
          "shadows": 0,
          "temperature": 0,
          "tint": 0,
          "saturation": 1,
          "vibrance": 0,
          "hslShifts": {},
          "levelsBlack": 0,
          "levelsGamma": 1,
          "levelsWhite": 1,
          "toneCurvePoints": [{"x":0,"y":0},{"x":0.5,"y":0.5},{"x":1,"y":1}],
          "colorBalanceShadowTint": {"r":0,"g":0,"b":0,"a":0},
          "colorBalanceHighlightTint": {"r":0,"g":0,"b":0,"a":0},
          "lutIntensity": 1
        }
        """
        let decodedAdj = try JSONDecoder().decode(ColorAdjustments.self, from: Data(legacyColorJSON.utf8))
        #expect(decodedAdj.colorBalanceMidtoneTint == .clear)
        #expect(abs(decodedAdj.exposure - 0.4) < 0.001)

        let legacyClipJSON = """
        {
          "id": "\(UUID().uuidString)",
          "name": "Legacy Clip",
          "sourceKind": {"adjustment":{}},
          "startTime": 0,
          "duration": 4
        }
        """
        let decodedClip = try JSONDecoder().decode(VideoClip.self, from: Data(legacyClipJSON.utf8))
        #expect(decodedClip.fadeIn == 0)
        #expect(decodedClip.fadeOut == 0)
    }

    @Test("MCP Server initialize advertises version")
    func mcpServerVersion() {
        let server = LumaMCPServer()
        let resp = server.handleRequestLine(#"{"jsonrpc":"2.0","id":1,"method":"initialize"}"#) ?? ""
        #expect(resp.contains(#""serverInfo""#) && resp.contains(#""version":""#))
    }
}
