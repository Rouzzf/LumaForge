import Foundation
import LumaAudio
import LumaCore
import LumaRender
import LumaVideo
import Testing

@Suite("Multi-Format, Persona & Preset Tests")
struct MultiFormatTests {
    @Test("Standard MIDI (.mid) export and import round-trips notes cleanly")
    func midiRoundTrip() throws {
        let starter = LumaProject.makeStarterProject()
        let audioDoc = starter.audioDocuments[0]
        let expectedCount = audioDoc.tracks.filter { $0.kind == .midi }.flatMap(\.midiNotes).count

        let midURL = FileManager.default.temporaryDirectory.appendingPathComponent("luma-midi-\(UUID().uuidString).mid")
        defer { try? FileManager.default.removeItem(at: midURL) }

        try MIDIFileCodec.exportSMF(document: audioDoc, to: midURL)
        let imported = try MIDIFileCodec.importSMF(from: midURL)
        #expect(imported.count == expectedCount)
    }

    @Test("Multi-format image exports (.pdf, .bmp, .webp) produce valid non-empty files")
    func multiFormatImageExports() throws {
        let project = LumaProject.makeStarterProject()
        var doc = project.imageDocuments[0]
        doc.width = 320
        doc.height = 180
        let engine = RenderEngine.shared

        for fmt in [ImageExportFormat.pdf, .bmp, .webp] {
            let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("luma-fmt-\(UUID().uuidString).\(fmt.fileExtension)")
            defer { try? FileManager.default.removeItem(at: outURL) }
            try engine.exportImage(document: doc, project: project, packageURL: nil, format: fmt, to: outURL)
            let attrs = try FileManager.default.attributesOfItem(atPath: outURL.path)
            let size = (attrs[.size] as? NSNumber)?.intValue ?? 0
            #expect(size > 500)
        }
    }

    @Test("Video Animated GIF and FCPXML (.fcpxml) exports succeed")
    func gifAndFCPXMLExport() async throws {
        let project = LumaProject.makeStarterProject()
        var videoDoc = project.videoDocuments[0]
        videoDoc.width = 320
        videoDoc.height = 180
        videoDoc.fps = 12
        for tIdx in videoDoc.tracks.indices {
            for cIdx in videoDoc.tracks[tIdx].clips.indices {
                videoDoc.tracks[tIdx].clips[cIdx].duration = 0.6
                if videoDoc.tracks[tIdx].clips[cIdx].startTime > 0.6 {
                    videoDoc.tracks[tIdx].clips[cIdx].startTime = 0.2
                }
            }
        }
        videoDoc.markers = [TimelineMarker(time: 0.25, label: "Beat 1", kind: .beat)]

        let exporter = VideoExporter()

        let gifURL = FileManager.default.temporaryDirectory.appendingPathComponent("luma-gif-\(UUID().uuidString).gif")
        defer { try? FileManager.default.removeItem(at: gifURL) }
        try await exporter.exportVideo(document: videoDoc, project: project, packageURL: nil, codec: .animatedGIF, to: gifURL)
        let gifData = try Data(contentsOf: gifURL)
        #expect(gifData.count > 1000)

        let xmlURL = FileManager.default.temporaryDirectory.appendingPathComponent("luma-seq-\(UUID().uuidString).fcpxml")
        defer { try? FileManager.default.removeItem(at: xmlURL) }
        try await exporter.exportVideo(document: videoDoc, project: project, packageURL: nil, codec: .fcpxml, to: xmlURL)
        let xmlStr = try String(contentsOf: xmlURL, encoding: .utf8)
        #expect(xmlStr.contains("<fcpxml version=\"1.10\">"))
        #expect(xmlStr.contains("Beat 1"))
    }

    @Test("WorkspacePersona, KeymapProfile, CanvasPreset, and CasualStylePreset are mutually distinct")
    func personasAndPresets() {
        #expect(WorkspacePersona.allCases.count == 4)
        #expect(KeymapProfile.allCases.count == 4)
        #expect(CanvasPreset.allPresets.count == 7)

        // Verify all 4 personas configure distinct UI capability matrices
        #expect(WorkspacePersona.casual.usesSimplifiedTools)
        #expect(WorkspacePersona.casual.showsQuickMagicBar)
        #expect(!WorkspacePersona.designer.usesSimplifiedTools)
        #expect(WorkspacePersona.designer.showsProDesignDock)
        #expect(WorkspacePersona.designer.showsRulersByDefault)
        #expect(!WorkspacePersona.designer.showsHistoryPanelByDefault)
        #expect(WorkspacePersona.editor.showsBroadcastScopesDock)
        #expect(WorkspacePersona.editor.prefersAudioMixerByDefault)
        #expect(WorkspacePersona.editor.defaultStudioMode == .video)
        #expect(WorkspacePersona.developer.showsDevConsoleByDefault)
        #expect(WorkspacePersona.developer.showsDevCodeInspector)

        #expect(CasualStylePreset.allPresets.count == 6)
        for style in CasualStylePreset.allPresets {
            #expect(!style.adjustments.isNeutral)
        }
    }
}
