import CoreGraphics
import Foundation
import LumaCore
import LumaLocalization
import LumaRender
import LumaVideo
import Testing

@Suite("Full-Stack Audit Regression Tests")
@MainActor
struct AuditRegressionTests {
    @Test("Every ActionCatalog titleKey and categoryKey has a real translation in all 10 locales")
    func allCommandBusActionsLocalized() {
        let manager = LocalizationManager(initialLanguage: .en)
        for lang in AppLanguage.allCases {
            for action in ActionCatalog.standardActions {
                let title = manager.t(action.titleKey, language: lang)
                let cat = manager.t(action.categoryKey, language: lang)
                #expect(title != action.titleKey, "Missing translation for \(action.titleKey) in \(lang.rawValue)")
                #expect(cat != action.categoryKey, "Missing translation for \(action.categoryKey) in \(lang.rawValue)")
            }
        }
    }

    @Test("All ImageStudioView & Casual mode UI keys exist in English locale")
    func casualAndStudioKeysExist() {
        let manager = LocalizationManager(initialLanguage: .en)
        let requiredKeys = [
            "transform.opacity", "text.section", "text.content", "text.size",
            "shape.width", "shape.height", "persona.casual.styles", "persona.casual.quickAdjust",
            "persona.developer.devModeSpec", "persona.editor.scopesDock", "image.tool.liquify"
        ]
        for key in requiredKeys {
            #expect(manager.t(key) != key, "Untranslated key: \(key)")
        }
    }

    @Test("CoreImage Y-up layer movement, crop bounds, and multi-clip trim modes compute cleanly")
    func coordinateSystemAndTrimModesIntegrity() {
        var doc = ImageDocument(
            name: "CoordAudit",
            width: 1920,
            height: 1080,
            layers: [
                ImageLayer(name: "A", kind: .shape, shapeSpec: ShapeSpec(width: 200, height: 100), transform: Transform3D(x: 0, y: 0)),
                ImageLayer(name: "B", kind: .shape, shapeSpec: ShapeSpec(width: 100, height: 100), transform: Transform3D(x: 50, y: 50))
            ]
        )
        let b0 = RenderEngine.shared.layerBounds(for: doc.layers[0], in: doc)
        doc.layers[0].transform.y += 100
        let bUp = RenderEngine.shared.layerBounds(for: doc.layers[0], in: doc)
        #expect(bUp.midY > b0.midY)

        let union = RenderEngine.shared.unionLayerBounds(for: Set(doc.layers.map(\.id)), in: doc)
        #expect(union != nil)
        #expect((union?.width ?? 0) >= 200)

        var track = TimelineTrack(
            name: "V1",
            kind: .video,
            clips: [
                VideoClip(name: "C1", sourceKind: .adjustment, startTime: 0, duration: 4.0, trimIn: 0),
                VideoClip(name: "C2", sourceKind: .adjustment, startTime: 4.0, duration: 4.0, trimIn: 1.0)
            ]
        )
        #expect(TimelineMath.rippleTrim(clipID: track.clips[0].id, newDuration: 5.5, in: &track))
        #expect(abs(track.clips[1].startTime - 5.5) < 0.001)
        #expect(TimelineMath.slipClip(clipID: track.clips[1].id, deltaSeconds: 0.5, in: &track))
        #expect(abs(track.clips[1].trimIn - 1.5) < 0.001)
    }

    @Test("v2.2.0 DAW/NLE/localization keys exist across all 10 locales and VideoClip title/3D/adjustment round-trip cleanly")
    func v220CreationAndLocalizationParity() throws {
        let manager = LocalizationManager(initialLanguage: .en)
        let v220Keys = [
            "audio.importAudio", "audio.importMIDI", "audio.noSend",
            "audio.pianoRollHint", "audio.selectMIDITrackHint", "audio.sidechainOff",
            "video.addTitle", "video.add3DClip", "video.addAdjustmentClip",
            "video.addVideoTrack", "video.addAudioTrack", "video.addAdjustmentTrack",
            "video.titleStyle", "video.speedConstant", "video.quickVertical", "video.quickLofiScore",
            "text.color", "view.removeGuide", "common.copy", "common.copied", "common.refresh",
            "dev.sendJSONRPC", "shortcuts.nudgeLayer", "shortcuts.canvasZoomFit", "shortcuts.shuttle"
        ]
        for lang in AppLanguage.allCases {
            for key in v220Keys {
                let translated = manager.t(key, language: lang)
                #expect(!translated.isEmpty && translated != key, "Missing translation for \(key) in \(lang.rawValue)")
            }
        }

        let titleSpec = TextStyleSpec(text: "Intro Title", fontSize: 96, color: ColorRGBA(r: 0.2, g: 0.85, b: 0.95, a: 1.0), alignment: "left", strokeWidth: 2)
        let clips = [
            VideoClip(name: "Title", sourceKind: .textTitle(titleSpec), duration: 4.0),
            VideoClip(name: "3D Torus", sourceKind: .model3D(Model3DSpec(primitive: .torus)), duration: 4.0),
            VideoClip(name: "Color Grade", sourceKind: .adjustment, duration: 5.0)
        ]
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let data = try encoder.encode(clips)
        let decoded = try decoder.decode([VideoClip].self, from: data)
        #expect(decoded.count == 3)
        if case .textTitle(let decodedTitle) = decoded[0].sourceKind {
            #expect(decodedTitle.text == "Intro Title")
            #expect(decodedTitle.fontSize == 96)
            #expect(decodedTitle.alignment == "left")
        } else {
            Issue.record("Expected .textTitle sourceKind after round-trip")
        }
        if case .model3D(let decoded3D) = decoded[1].sourceKind {
            #expect(decoded3D.primitive == .torus)
        } else {
            Issue.record("Expected .model3D sourceKind after round-trip")
        }
        if case .adjustment = decoded[2].sourceKind {
        } else {
            Issue.record("Expected .adjustment sourceKind after round-trip")
        }
    }
}
