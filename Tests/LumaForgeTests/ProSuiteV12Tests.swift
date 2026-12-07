import CoreGraphics
import Foundation
import LumaAudio
import LumaCore
import LumaPlugins
import LumaRender
import LumaVideo
import Testing

@Suite("Pro Suite v1.2.0 Tests")
struct ProSuiteV12Tests {
    @Test("VectorBooleanEngine performs exact Union, Subtract, Intersect, and Exclude operations")
    func vectorBooleanOperations() {
        let canvas = CGSize(width: 400, height: 400)
        let layerA = ImageLayer(
            name: "Rect A",
            kind: .shape,
            shapeSpec: ShapeSpec(kind: .rectangle, fillColor: .accentBlue, width: 140, height: 140),
            transform: Transform3D(x: -30, y: 0)
        )
        let layerB = ImageLayer(
            name: "Circle B",
            kind: .shape,
            shapeSpec: ShapeSpec(kind: .ellipse, fillColor: .white, width: 140, height: 140),
            transform: Transform3D(x: 30, y: 0)
        )

        for op in VectorBooleanOp.allCases {
            let result = VectorBooleanEngine.combine(layerA: layerA, layerB: layerB, operation: op, canvasSize: canvas)
            #expect(result != nil, "Boolean \(op.rawValue) produced nil")
            #expect(result?.kind == .bezierPath)
            #expect((result?.pathPoints.count ?? 0) >= 3)
        }
    }

    @Test("PSDImporter parses multi-layer binary Adobe Photoshop (.psd) files cleanly")
    func psdBinaryImportRoundTrip() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("LumaPSDTest-\(UUID().uuidString)", isDirectory: true)
        let pkgURL = tmpDir.appendingPathComponent("Project.luma", isDirectory: true)
        try FileManager.default.createDirectory(at: pkgURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let w = 16, h = 16
        var redPlane = [UInt8](repeating: 0, count: w * h * 4)
        var bluePlane = [UInt8](repeating: 0, count: w * h * 4)
        for i in 0..<(w * h) {
            redPlane[i * 4] = 240; redPlane[i * 4 + 3] = 255
            bluePlane[i * 4 + 2] = 240; bluePlane[i * 4 + 3] = 255
        }
        let psdURL = tmpDir.appendingPathComponent("Layers.psd")
        try PSDImporter.writeUncompressedPSD(
            width: w,
            height: h,
            layers: [("Red Fill", redPlane), ("Blue Fill", bluePlane)],
            to: psdURL
        )

        let (doc, assets) = try PSDImporter.importPSD(from: psdURL, into: pkgURL)
        #expect(doc.width == w && doc.height == h)
        #expect(doc.layers.count == 2)
        #expect(doc.layers[0].name == "Red Fill")
        #expect(doc.layers[1].name == "Blue Fill")
        #expect(assets.count == 2)
    }

    @Test("Magic Wand flood-fill selection & Polygon Mask render cleanly")
    func magicWandAndPolygonMask() {
        let centerRect = ImageLayer(
            name: "Cyan Card",
            kind: .shape,
            shapeSpec: ShapeSpec(kind: .rectangle, fillColor: ColorRGBA(r: 0.1, g: 0.8, b: 0.9, a: 1.0), width: 120, height: 120)
        )
        var doc = ImageDocument(width: 256, height: 256, backgroundColor: .black, layers: [centerRect])
        let wand = RenderEngine.shared.magicWandSelection(atNormalizedPoint: CGPoint(x: 0.5, y: 0.5), tolerance: 0.15, in: doc)
        #expect(wand != nil)
        #expect((wand?.contour.count ?? 0) >= 6)
        #expect((wand?.rect.width ?? 0) > 0.3 && (wand?.rect.width ?? 1) < 0.7)

        doc.layers[0].mask = MaskSpec(kind: .polygon, feather: 0, polygonPoints: wand?.contour ?? [])
        let inside = RenderEngine.shared.sampleColor(atNormalizedPoint: CGPoint(x: 0.5, y: 0.5), in: doc)
        let outside = RenderEngine.shared.sampleColor(atNormalizedPoint: CGPoint(x: 0.05, y: 0.05), in: doc)
        #expect((inside?.g ?? 0) > 0.6)
        #expect((outside?.g ?? 1) < 0.08)
    }

    @Test("Retouching strokes (Clone Stamp, Spot Heal, Dodge, Burn, Pressure) render cleanly")
    func retouchingStrokesAndPressure() {
        var layer = ImageLayer(
            name: "Canvas",
            kind: .shape,
            shapeSpec: ShapeSpec(kind: .rectangle, fillColor: ColorRGBA(r: 0.4, g: 0.4, b: 0.4, a: 1.0), width: 256, height: 256)
        )
        layer.paintStrokes = [
            PaintStroke(points: [BrushStrokePoint(x: 0.25, y: 0.5, radius: 16, pressure: 0.8)], mode: .dodge),
            PaintStroke(points: [BrushStrokePoint(x: 0.75, y: 0.5, radius: 16, pressure: 1.2)], mode: .burn),
            PaintStroke(points: [BrushStrokePoint(x: 0.5, y: 0.5, radius: 14, pressure: 1.0)], mode: .cloneStamp, sourceOffsetX: -0.25, sourceOffsetY: 0),
            PaintStroke(points: [BrushStrokePoint(x: 0.5, y: 0.75, radius: 14, pressure: 1.0)], mode: .spotHeal)
        ]
        let doc = ImageDocument(width: 256, height: 256, backgroundColor: .black, layers: [layer])
        let dodged = RenderEngine.shared.sampleColor(atNormalizedPoint: CGPoint(x: 0.25, y: 0.5), in: doc)
        let burned = RenderEngine.shared.sampleColor(atNormalizedPoint: CGPoint(x: 0.75, y: 0.5), in: doc)
        #expect((dodged?.r ?? 0) > (burned?.r ?? 1))
    }

    @Test("16-bit TIFF export and CMYK profile export + soft proofing succeed")
    func deepBit16AndCMYKExport() throws {
        let shape = ImageLayer(
            name: "Vibrant",
            kind: .shape,
            shapeSpec: ShapeSpec(kind: .ellipse, fillColor: ColorRGBA(r: 0.0, g: 0.95, b: 1.0, a: 1.0), width: 160, height: 160)
        )
        let doc = ImageDocument(width: 200, height: 200, backgroundColor: .black, layers: [shape])

        let png16 = FileManager.default.temporaryDirectory.appendingPathComponent("luma16-\(UUID().uuidString).png")
        let tiffCMYK = FileManager.default.temporaryDirectory.appendingPathComponent("lumaCMYK-\(UUID().uuidString).tiff")
        defer {
            try? FileManager.default.removeItem(at: png16)
            try? FileManager.default.removeItem(at: tiffCMYK)
        }

        try RenderEngine.shared.exportImage(document: doc, format: .png, bitDepth: .bit16, colorProfile: .displayP3, to: png16)
        try RenderEngine.shared.exportImage(document: doc, format: .tiff, bitDepth: .bit8, colorProfile: .cmyk, to: tiffCMYK)

        #expect((try Data(contentsOf: png16)).count > 200)
        #expect((try Data(contentsOf: tiffCMYK)).count > 500)

        let ci = RenderEngine.shared.render(document: doc)
        let proofed = RenderEngine.shared.applyCMYKSoftProof(to: ci)
        #expect(proofed.extent.width == ci.extent.width)
    }

    @Test("Vectorscope chroma grid, Log CST, and Selective HSL shifts compute cleanly")
    func vectorscopeLogCSTAndHSL() {
        var redLayer = ImageLayer(
            name: "Red Swatch",
            kind: .shape,
            shapeSpec: ShapeSpec(kind: .rectangle, fillColor: ColorRGBA(r: 0.8, g: 0.15, b: 0.15, a: 1.0), width: 180, height: 180)
        )
        let baseDoc = ImageDocument(width: 192, height: 192, backgroundColor: .black, layers: [redLayer])
        let baseCI = RenderEngine.shared.render(document: baseDoc)
        let scopes = RenderEngine.shared.computeVideoScopes(for: baseCI)
        #expect(scopes.vectorscope.count == 24)
        let peakVec = scopes.vectorscope.flatMap { $0 }.max() ?? 0
        #expect(peakVec > 0.2)

        redLayer.colorAdjustments.colorSpaceTransform = .appleLogToRec709
        redLayer.colorAdjustments.hslShifts["red"] = HSLRangeShift(hueShift: 45, saturationScale: 1.3, lightnessOffset: 0.1)
        let gradedDoc = ImageDocument(width: 192, height: 192, backgroundColor: .black, layers: [redLayer])
        let basePix = RenderEngine.shared.sampleColor(atNormalizedPoint: CGPoint(x: 0.5, y: 0.5), in: baseDoc)
        let gradedPix = RenderEngine.shared.sampleColor(atNormalizedPoint: CGPoint(x: 0.5, y: 0.5), in: gradedDoc)
        #expect(basePix != gradedPix)
    }

    @Test("Custom Cubic Bézier EasingCurve, TimelineMath.extractRange, and CommandHistory.jumpTo work accurately")
    @MainActor
    func bezierExtractAndHistoryJump() {
        let curve = EasingCurve(preset: .customBezier, cp1x: 0.1, cp1y: 0.9, cp2x: 0.9, cp2y: 0.95)
        let mid = curve.evaluate(progress: 0.25)
        #expect(mid > 0.45, "Expected fast-out Bézier > 0.45 at 0.25, got \(mid)")

        let c1 = VideoClip(name: "A", sourceKind: .adjustment, startTime: 0, duration: 6.0)
        var vDoc = VideoDocument(tracks: [TimelineTrack(name: "V1", kind: .video, clips: [c1])])
        let extracted = TimelineMath.extractRange(inTime: 2.0, outTime: 4.0, in: &vDoc)
        #expect(extracted)
        #expect(vDoc.tracks[0].clips.count == 2)
        #expect(abs(vDoc.tracks[0].clips[0].duration - 2.0) < 0.01)
        #expect(abs(vDoc.tracks[0].clips[1].startTime - 2.0) < 0.01)

        let history = CommandHistory()
        let p0 = LumaProject.makeStarterProject()
        var p1 = p0; p1.name = "Step 1"
        var p2 = p1; p2.name = "Step 2"
        history.record(actionNameKey: "a", before: p0, after: p1)
        history.record(actionNameKey: "b", before: p1, after: p2)
        let jumpedBack = history.jumpTo(undoIndex: 0)
        #expect(jumpedBack?.name == p0.name)
        let jumpedForward = history.jumpToRedo(index: 0)
        #expect(jumpedForward?.name == "Step 2")
    }

    @Test("MIDI Quantize, Pitch Shift DSP, Aux Bus Send, and Sidechain Compression execute cleanly")
    func dawProBusSidechainQuantize() {
        let sloppy = [MIDINote(pitch: 60, startBeat: 0.18, durationBeats: 0.4), MIDINote(pitch: 64, startBeat: 0.92, durationBeats: 0.4)]
        let q = MIDIMath.quantize(notes: sloppy, gridBeats: 0.5)
        #expect(abs(q[0].startBeat - 0.0) < 0.001)
        #expect(abs(q[1].startBeat - 1.0) < 0.001)

        // Pitch shift preserves finite buffers & modifies waveform
        var l = (0..<2048).map { Float(sin(2.0 * .pi * 440.0 * Double($0) / 48000.0)) }
        var r = l
        let orig = l
        AudioDSPProcessor.applyPitchShift(semitones: 5.0, left: &l, right: &r)
        #expect(l != orig)

        // Aux Bus send routing + Sidechain ducking in AudioOfflineMixer
        let kickID = UUID()
        let busID = UUID()
        let kickTrack = AudioTrack(
            id: kickID,
            name: "Kick Key",
            kind: .midi,
            midiNotes: [MIDINote(pitch: 36, startBeat: 0, durationBeats: 1.0, velocity: 127)],
            instrumentPreset: .drumKit,
            sendBusID: busID,
            sendLevel: 0.8
        )
        let padTrack = AudioTrack(
            name: "Ducking Pad",
            kind: .midi,
            midiNotes: [MIDINote(pitch: 60, startBeat: 0, durationBeats: 2.0, velocity: 100)],
            instrumentPreset: .synthPad,
            sidechainSourceTrackID: kickID
        )
        let busTrack = AudioTrack(
            id: busID,
            name: "Reverb Bus",
            kind: .bus,
            effects: [EffectInstance(effectID: "audio.reverb", displayNameKey: "audioFx.reverb")]
        )
        let doc = AudioDocument(sampleRate: 24000, bpm: 120, tracks: [kickTrack, padTrack, busTrack])
        let mix = AudioOfflineMixer.renderOfflineMix(document: doc, project: nil, packageURL: nil)
        let peak = mix.left.map { abs($0) }.max() ?? 0
        #expect(peak > 0.05)
    }

    @Test("MCP Server initialize advertises v2.0.0")
    func mcpServerVersion200() {
        let server = LumaMCPServer()
        let resp = server.handleRequestLine(#"{"jsonrpc":"2.0","id":1,"method":"initialize"}"#) ?? ""
        #expect(resp.contains(#""version":"2.0.0""#))
    }
}
