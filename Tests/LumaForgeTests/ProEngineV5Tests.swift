@preconcurrency import AVFoundation
import Foundation
import LumaAudio
import LumaCore
import LumaVideo
import Testing

@Suite("Production Engine v5.0 Tests")
struct ProEngineV5Tests {
    @Test("ProxyMediaManager transcodes 720p MP4 proxy and TimelineCompositor switches between proxy and source")
    func proxyMediaGenerationAndCompositorResolution() async throws {
        var project = LumaProject.makeStarterProject()
        var starterVideo = project.videoDocuments[0]
        starterVideo.width = 1280
        starterVideo.height = 720
        starterVideo.fps = 15
        for tIdx in starterVideo.tracks.indices {
            for cIdx in starterVideo.tracks[tIdx].clips.indices {
                starterVideo.tracks[tIdx].clips[cIdx].duration = min(1.0, starterVideo.tracks[tIdx].clips[cIdx].duration)
                if starterVideo.tracks[tIdx].clips[cIdx].startTime > 0.8 {
                    starterVideo.tracks[tIdx].clips[cIdx].startTime = 0.1
                }
            }
        }

        let pkgURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("luma-v5-proxy-\(UUID().uuidString).luma", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: pkgURL) }
        try ProjectPackageStore().save(project: project, to: pkgURL)

        let fullURL = pkgURL.appendingPathComponent("Assets/master.mp4")
        try await VideoExporter().exportVideo(
            document: starterVideo,
            project: project,
            packageURL: pkgURL,
            codec: .h264,
            to: fullURL
        )

        let entry = AssetEntry(relativePath: "Assets/master.mp4", mediaKind: .video, originalFilename: "master.mp4")
        project.assets.append(entry)

        let proxyDest = ProxyMediaManager.shared.proxyURL(for: entry.id, in: pkgURL)
        #expect(!ProxyMediaManager.shared.hasProxy(for: entry.id, in: pkgURL))
        _ = try await ProxyMediaManager.shared.generateProxy(sourceURL: fullURL, destinationURL: proxyDest)
        #expect(ProxyMediaManager.shared.hasProxy(for: entry.id, in: pkgURL))

        let resolvedProxy = ProxyMediaManager.shared.resolvePlaybackURL(
            assetID: entry.id,
            entry: entry,
            in: pkgURL,
            preferProxy: true
        )
        let resolvedSource = ProxyMediaManager.shared.resolvePlaybackURL(
            assetID: entry.id,
            entry: entry,
            in: pkgURL,
            preferProxy: false
        )
        #expect(resolvedProxy == proxyDest)
        #expect(resolvedSource == fullURL)

        let clip = VideoClip(name: "Proxy Clip", sourceKind: .videoAsset(entry.id), startTime: 0, duration: 1.0)
        let vidDoc = VideoDocument(
            name: "Proxy Playback Test",
            width: 640,
            height: 360,
            fps: 15,
            tracks: [TimelineTrack(name: "V1", kind: .video, clips: [clip])]
        )
        let frameCG = TimelineCompositor().renderCGFrame(
            document: vidDoc,
            project: project,
            packageURL: pkgURL,
            at: 0.25,
            useProxyMedia: true
        )
        #expect(frameCG?.width == 640)
        #expect(frameCG?.height == 360)
    }

    @Test("AudioTrack volumeAutomation envelope smoothly shapes chunked DAW mix output")
    func audioVolumeAutomationEnvelope() {
        let midiNotes = [
            MIDINote(pitch: 60, startBeat: 0.0, durationBeats: 3.0, velocity: 110)
        ]
        let track = AudioTrack(
            name: "Automated Pad",
            kind: .midi,
            volume: 1.0,
            pan: 0.0,
            midiNotes: midiNotes,
            instrumentPreset: .synthPad,
            volumeAutomation: [
                Keyframe(time: 0.0, value: 0.0, easing: EasingCurve(preset: .linear)),
                Keyframe(time: 1.0, value: 1.0, easing: EasingCurve(preset: .linear))
            ]
        )
        let doc = AudioDocument(name: "Auto Test", sampleRate: 48000, bpm: 120, tracks: [track])
        let chunk = AudioOfflineMixer.renderChunk(
            document: doc,
            project: nil,
            packageURL: nil,
            startTime: 0.0,
            chunkDuration: 1.2
        )

        let headEnd = Int(0.10 * 48000)
        let tailStart = Int(0.95 * 48000)
        let tailEnd = min(chunk.left.count, Int(1.15 * 48000))

        let headPeak = chunk.left[0..<headEnd].map { abs($0) }.max() ?? 0
        let tailPeak = chunk.left[tailStart..<tailEnd].map { abs($0) }.max() ?? 0
        #expect(headPeak < 0.03)
        #expect(tailPeak > 0.08)
        #expect(tailPeak > headPeak * 4.0)
    }

    @Test("ImageMath.alignLayers (single & multi-selection) and TimelineMath.shiftClips batch preserve gaps")
    func figmaAlignmentAndBatchClipShift() {
        let layerA = ImageLayer(
            name: "Shape A",
            kind: .shape,
            shapeSpec: ShapeSpec(kind: .rectangle, width: 200, height: 100),
            transform: Transform3D(x: -200, y: 0)
        )
        let layerB = ImageLayer(
            name: "Shape B",
            kind: .shape,
            shapeSpec: ShapeSpec(kind: .rectangle, width: 200, height: 100),
            transform: Transform3D(x: 200, y: 0)
        )
        var doc = ImageDocument(name: "Align Test", width: 1000, height: 800, layers: [layerA, layerB])

        // Single-layer canvas alignment
        ImageMath.alignLayers(ids: [layerA.id], alignment: .left, in: &doc)
        #expect(abs(doc.layers[0].transform.x - (-400)) < 0.001)
        ImageMath.alignLayers(ids: [layerA.id], alignment: .top, in: &doc)
        #expect(abs(doc.layers[0].transform.y - 350) < 0.001)

        // Multi-layer collective alignment (align both right edges to rightmost bound x=200)
        ImageMath.alignLayers(ids: [layerA.id, layerB.id], alignment: .right, in: &doc)
        #expect(abs(doc.layers[0].transform.x - 200) < 0.001)
        #expect(abs(doc.layers[1].transform.x - 200) < 0.001)

        // Batch clip shift clamps cleanly without collapsing relative spacing
        let clip1 = VideoClip(name: "Clip 1", sourceKind: .textTitle(TextStyleSpec()), startTime: 1.0, duration: 1.5)
        let clip2 = VideoClip(name: "Clip 2", sourceKind: .textTitle(TextStyleSpec()), startTime: 3.5, duration: 1.5)
        let lockedClip = VideoClip(name: "Locked", sourceKind: .textTitle(TextStyleSpec()), startTime: 2.0, duration: 1.0)
        var lockedTrack = TimelineTrack(name: "Locked V2", kind: .video, clips: [lockedClip])
        lockedTrack.isLocked = true

        var vidDoc = VideoDocument(
            name: "Batch Shift",
            tracks: [
                TimelineTrack(name: "V1", kind: .video, clips: [clip1, clip2]),
                lockedTrack
            ]
        )
        let moved = TimelineMath.shiftClips(ids: [clip1.id, clip2.id, lockedClip.id], deltaSeconds: -2.0, in: &vidDoc)
        #expect(moved)
        #expect(abs(vidDoc.tracks[0].clips[0].startTime - 0.0) < 0.001)
        #expect(abs(vidDoc.tracks[0].clips[1].startTime - 2.5) < 0.001)
        #expect(abs(vidDoc.tracks[1].clips[0].startTime - 2.0) < 0.001)
    }
}
