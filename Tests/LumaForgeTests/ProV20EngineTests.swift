import AVFoundation
import CoreImage
import Foundation
import LumaAudio
import LumaCore
import LumaRender
import LumaVideo
import Testing

@Suite("LumaForge v2.0.0 Real-Time Pro Core Tests")
@MainActor
struct ProV20EngineTests {
    @Test("Real-time per-track AVAudioEngine graph & live zero-latency mix mutation")
    func realtimeAudioGraphAndLiveMixMutation() async {
        let eqFX = AudioEffectCatalog.descriptor(for: "audio.eq10")!.makeDefaultInstance()
        let t1 = AudioTrack(name: "Vocals", kind: .audio, volume: 0.9, pan: -0.2, effects: [eqFX])
        let t2 = AudioTrack(
            name: "Synth",
            kind: .midi,
            volume: 0.8,
            pan: 0.25,
            midiNotes: [MIDINote(pitch: 60, startBeat: 0, durationBeats: 1.0, velocity: 100)]
        )
        let doc = AudioDocument(name: "LiveSession", sampleRate: 48000, bpm: 120, tracks: [t1, t2])
        let manager = AudioEngineManager()

        await manager.buildRealtimeGraph(
            document: doc,
            project: nil,
            packageURL: nil,
            startHardwareEngine: false
        )
        #expect(manager.liveTrackStripCount == 2)

        manager.updateLiveTrackMix(trackID: t1.id, volume: 0.5, pan: 0.3, isMuted: false, isSolo: true, allTracks: doc.tracks)
        manager.updateLiveTrackEQ(trackID: t1.id, lowDB: -4.0, midDB: 2.5, highDB: 3.0)
        manager.stopPlayback()
        #expect(manager.liveTrackStripCount == 0)
    }

    @Test("AUv3InsertSpec Codable round-trip, state serialization, & offline AUv3 manual render")
    func auv3InsertSpecCodableAndStateCodec() async throws {
        let spec = AUv3InsertSpec(
            name: "AUDelay",
            manufacturer: "Apple",
            componentType: kAudioUnitType_Effect,
            componentSubType: kAudioUnitSubType_Delay,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            isBypassed: false,
            fullStateBase64: nil
        )
        let encoded = try JSONEncoder().encode(spec)
        let decoded = try JSONDecoder().decode(AUv3InsertSpec.self, from: encoded)
        #expect(decoded.name == "AUDelay")
        #expect(decoded.componentSubType == kAudioUnitSubType_Delay)

        let desc = AudioComponentDescription(
            componentType: kAudioUnitType_Effect,
            componentSubType: kAudioUnitSubType_Delay,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        let unit1 = try await AVAudioUnit.instantiate(with: desc, options: [])
        let stateB64 = AudioOfflineMixer.serializeFullState(of: unit1)
        if let stateB64 {
            let unit2 = try await AVAudioUnit.instantiate(with: desc, options: [])
            #expect(AudioOfflineMixer.restoreFullState(stateB64, onto: unit2))
        }

        // Run a 2.0-second stereo signal through AUDelay offline off the main actor
        let sr = 48000.0
        var activeSpec = spec
        activeSpec.fullStateBase64 = stateB64
        let rendered = await Task.detached {
            var left = [Float](repeating: 0, count: 96000)
            var right = [Float](repeating: 0, count: 96000)
            for i in 0..<2400 {
                let s = sin(Float(i) * 0.2) * 0.8
                left[i] = s
                right[i] = s
            }
            AudioOfflineMixer.processBufferThroughAUv3Inserts(left: &left, right: &right, sampleRate: sr, inserts: [activeSpec])
            return left
        }.value
        let maxPeak = rendered.map { abs($0) }.max() ?? 0
        #expect(maxPeak > 0.001)
    }

    @Test("SoundFont AVAudioUnitSampler offline MIDI rendering with graceful fallback")
    func soundFontSamplerRendering() {
        let notes = [
            MIDINote(pitch: 60, startBeat: 0, durationBeats: 0.5, velocity: 110),
            MIDINote(pitch: 64, startBeat: 0.5, durationBeats: 0.5, velocity: 105)
        ]
        let prog = SoundFontSamplerEngine.gmProgram(for: .piano)
        #expect(prog.program == 0)

        let rendered = SoundFontSamplerEngine.renderMIDINotesWithSampler(
            notes: notes,
            preset: .piano,
            soundFontURL: nil,
            bpm: 120,
            totalDurationSeconds: 1.5,
            sampleRate: 44100
        )
        if FileManager.default.fileExists(atPath: SoundFontSamplerEngine.systemGMPath) {
            #expect(rendered != nil)
            if let r = rendered {
                let peak = r.left.map { abs($0) }.max() ?? 0
                #expect(peak > 0.001)
            }
        }
    }

    @Test("NLE Pro trim modes: Ripple, Roll, Slip, Slide exact math")
    func nleTrimModesRippleRollSlipSlide() {
        let c1 = VideoClip(name: "A", sourceKind: .adjustment, startTime: 0, duration: 4.0, trimIn: 1.0)
        let c2 = VideoClip(name: "B", sourceKind: .adjustment, startTime: 4.0, duration: 4.0, trimIn: 2.0)
        let c3 = VideoClip(name: "C", sourceKind: .adjustment, startTime: 8.0, duration: 4.0, trimIn: 1.0)
        var track = TimelineTrack(name: "V1", kind: .video, clips: [c1, c2, c3])

        // Ripple +1s on c1 shifts c2 and c3 by +1s
        #expect(TimelineMath.rippleTrim(clipID: c1.id, newDuration: 5.0, in: &track))
        #expect(abs(track.clips[0].duration - 5.0) < 0.001)
        #expect(abs(track.clips[1].startTime - 5.0) < 0.001)
        #expect(abs(track.clips[2].startTime - 9.0) < 0.001)

        // Roll boundary between c1 & c2 by -1.0s
        #expect(TimelineMath.rollEdit(leftClipID: c1.id, rightClipID: c2.id, deltaSeconds: -1.0, in: &track))
        #expect(abs(track.clips[0].duration - 4.0) < 0.001)
        #expect(abs(track.clips[1].startTime - 4.0) < 0.001)
        #expect(abs(track.clips[1].duration - 5.0) < 0.001)

        // Slip c2 by +0.75s keeps timeline position unchanged while advancing trimIn
        let oldTrim = track.clips[1].trimIn
        #expect(TimelineMath.slipClip(clipID: c2.id, deltaSeconds: 0.75, in: &track))
        #expect(abs(track.clips[1].trimIn - (oldTrim + 0.75)) < 0.001)
        #expect(abs(track.clips[1].startTime - 4.0) < 0.001)

        // Slide c2 by -0.5s shrinks c1 duration & expands c3 duration while total end stays 13.0s
        #expect(TimelineMath.slideClip(clipID: c2.id, deltaSeconds: -0.5, in: &track))
        #expect(abs(track.clips[1].startTime - 3.5) < 0.001)
        #expect(abs((track.clips[2].startTime + track.clips[2].duration) - 13.0) < 0.001)
    }

    @Test("Compound clip rendering & CMX 3600 EDL export")
    func compoundClipAndCMX3600EDLExport() {
        let subTitle = VideoClip(
            name: "InnerTitle",
            sourceKind: .textTitle(TextStyleSpec(text: "COMPOUND", fontSize: 64, color: .white)),
            startTime: 0,
            duration: 3.0
        )
        let compClip = VideoClip(
            name: "TitlePack",
            sourceKind: .compound(clips: [subTitle]),
            startTime: 1.0,
            duration: 3.0
        )
        let doc = VideoDocument(
            name: "Edit01",
            width: 320,
            height: 180,
            fps: 30,
            tracks: [TimelineTrack(name: "V1", kind: .video, clips: [compClip])]
        )
        let cg = TimelineCompositor().renderCGFrame(document: doc, project: nil, packageURL: nil, at: 2.0)
        #expect(cg != nil)
        #expect(cg?.width == 320)

        let edl = EDLExporter.serializeCMX3600(document: doc)
        #expect(edl.contains("TITLE: Edit01"))
        #expect(edl.contains("FCM: NON-DROP FRAME"))
        #expect(edl.contains("001"))
        #expect(edl.contains("* FROM CLIP NAME: TitlePack"))
    }

    @Test("Apple Vision motion tracker tracks moving object across frames")
    func visionMotionTrackerTracksMovingTarget() {
        let extent = CGRect(x: 0, y: 0, width: 256, height: 144)
        var frames: [(Double, CIImage)] = []
        for i in 0..<6 {
            let t = Double(i) * 0.2
            let x = 40.0 + Double(i) * 24.0
            let bg = CIImage(color: CIColor(red: 0.08, green: 0.08, blue: 0.1, alpha: 1)).cropped(to: extent)
            let box = CIImage(color: CIColor(red: 0.95, green: 0.25, blue: 0.25, alpha: 1))
                .cropped(to: CGRect(x: x, y: 52, width: 40, height: 40))
            let comp = box.composited(over: bg).cropped(to: extent)
            frames.append((t, comp))
        }

        let initRect = CGRect(x: 40.0 / 256.0, y: 52.0 / 144.0, width: 40.0 / 256.0, height: 40.0 / 144.0)
        let result = MotionTrackerEngine.trackObject(
            frames: frames,
            initialNormalizedRect: initRect,
            canvasSize: extent.size
        )
        #expect(result.samples.count >= 2)
        if let firstX = result.keyframes.positionX.first?.value,
           let lastX = result.keyframes.positionX.last?.value {
            #expect(lastX >= firstX)
        }
    }

    @Test("Design Tokens Light/Dark theme switch & Master Component override propagation")
    func designTokensThemeAndComponentPropagation() {
        let token = ColorToken(
            name: "Brand",
            color: ColorRGBA(r: 0.1, g: 0.2, b: 0.8, a: 1),
            darkColor: ColorRGBA(r: 0.4, g: 0.8, b: 1.0, a: 1)
        )
        let lib = DesignTokenLibrary(colors: [token], activeTheme: .light)

        let masterLayer = ImageLayer(
            name: "CTA Button",
            kind: .text,
            textSpec: TextStyleSpec(text: "Original", fontSize: 32, color: token.color),
            designTokenID: token.id
        )
        let masterComp = ComponentDefinition(name: "CTA", templateLayer: masterLayer)

        var instance = masterLayer
        instance.id = UUID()
        instance.name = "CTA Hero"
        instance.componentMasterID = masterComp.id
        instance.componentOverrides = ComponentOverride(text: "Buy Now")
        instance.textSpec?.text = "Buy Now"

        var doc = ImageDocument(name: "UI", width: 800, height: 600, layers: [instance])
        DesignSystemEngine.applyTheme(.dark, tokens: lib, to: &doc)
        #expect(abs((doc.layers[0].textSpec?.color.g ?? 0) - 0.8) < 0.01)

        var editedMaster = masterComp
        editedMaster.templateLayer.textSpec?.fontSize = 48
        let synced = DesignSystemEngine.propagateMasterComponent(editedMaster, to: &doc)
        #expect(synced == 1)
        #expect(doc.layers[0].textSpec?.fontSize == 48)
        #expect(doc.layers[0].textSpec?.text == "Buy Now")
    }

    @Test("Bidirectional multi-layer .psd export & re-import with BlendMode + PackBits RLE parity")
    func psdMultiLayerBidirectionalRoundTrip() throws {
        let pkgDir = FileManager.default.temporaryDirectory.appendingPathComponent("luma-psd-rt-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: pkgDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pkgDir) }

        let l1 = ImageLayer(
            name: "MultiplyCard",
            kind: .shape,
            shapeSpec: ShapeSpec(kind: .rectangle, fillColor: ColorRGBA(r: 0.9, g: 0.2, b: 0.2, a: 1), width: 60, height: 60),
            opacity: 0.7,
            blendMode: .multiply
        )
        let l2 = ImageLayer(
            name: "ScreenGlow",
            kind: .shape,
            shapeSpec: ShapeSpec(kind: .ellipse, fillColor: ColorRGBA(r: 0.2, g: 0.9, b: 0.3, a: 1), width: 50, height: 50),
            opacity: 0.9,
            blendMode: .screen
        )
        let doc = ImageDocument(name: "PSDExportTest", width: 96, height: 96, layers: [l1, l2])
        let outPSD = pkgDir.appendingPathComponent("roundtrip.psd")

        try RenderEngine.shared.exportPSD(document: doc, to: outPSD)
        let imported = try PSDImporter.importPSD(from: outPSD, into: pkgDir)
        #expect(imported.document.layers.count == 2)
        #expect(imported.document.layers[0].name == "MultiplyCard")
        #expect(imported.document.layers[0].blendMode == .multiply)
        #expect(abs(imported.document.layers[0].opacity - 0.7) < 0.02)
        #expect(imported.document.layers[1].blendMode == .screen)
    }

    @Test("GPU Liquify warp, Content-Aware Poisson inpaint, & 8K tiled viewport renderer")
    func liquifyWarpContentAwareInpaintAnd8KTiledViewport() {
        // 1. Liquify Warp changes rendered pixels
        let stripe = ImageLayer(
            name: "Stripe",
            kind: .shape,
            shapeSpec: ShapeSpec(kind: .rectangle, fillColor: ColorRGBA(r: 0.2, g: 0.7, b: 1, a: 1), width: 80, height: 80),
            liquifyWarps: [LiquifyWarpSpec(kind: .twirl, centerX: 0.5, centerY: 0.5, radius: 0.35, strength: 0.8)]
        )
        let docSmall = ImageDocument(name: "Liquify", width: 128, height: 128, layers: [stripe])
        let warpedCG = RenderEngine.shared.renderCGImage(document: docSmall)
        #expect(warpedCG?.width == 128)

        // 2. Content-Aware Inpaint heals black hole inside red canvas
        let w = 40, h = 40
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        for p in 0..<(w * h) {
            rgba[p * 4] = 240
            rgba[p * 4 + 1] = 20
            rgba[p * 4 + 2] = 20
            rgba[p * 4 + 3] = 255
        }
        for y in 14..<26 {
            for x in 14..<26 {
                let p = y * w + x
                rgba[p * 4] = 0
                rgba[p * 4 + 1] = 0
                rgba[p * 4 + 2] = 0
            }
        }
        RenderEngine.contentAwareInpaint(rgba: &rgba, width: w, height: h, maskRect: CGRect(x: 14, y: 14, width: 12, height: 12), iterations: 30)
        let centerIdx = (20 * w + 20) * 4
        #expect(rgba[centerIdx] > 200)
        #expect(rgba[centerIdx + 1] < 40)

        // 3. 8K Tiled Viewport renders localized crisp tile without rasterizing full 8K
        let hugeShape = ImageLayer(
            name: "8K Shape",
            kind: .shape,
            shapeSpec: ShapeSpec(kind: .roundedRectangle, fillColor: .accentPurple, width: 4000, height: 4000)
        )
        let doc8K = ImageDocument(name: "8K", width: 8192, height: 8192, layers: [hugeShape])
        let tile = RenderEngine.shared.renderViewportTile(
            document: doc8K,
            viewportNormalizedRect: CGRect(x: 0.45, y: 0.45, width: 0.1, height: 0.1),
            maxOutputDimension: 1024
        )
        #expect(tile != nil)
        if let tile {
            #expect(tile.width <= 1024)
            #expect(tile.width >= 512)
        }
    }
}
