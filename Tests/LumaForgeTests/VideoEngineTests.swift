@preconcurrency import AVFoundation
import Foundation
import LumaCore
import LumaVideo
import Testing

@Suite("Video Compositor, Subtitles & Exporter Tests")
struct VideoEngineTests {
    @Test("SRT and VTT subtitle round-trip parsing and serialization")
    func subtitleCodecRoundTrip() {
        let cues = [
            SubtitleCue(startTime: 0.5, endTime: 2.75, text: "Hello LumaForge"),
            SubtitleCue(startTime: 3.0, endTime: 5.25, text: "多语言字幕测试")
        ]
        let srt = SubtitleCodec.serializeSRT(cues)
        let parsedSRT = SubtitleCodec.parseSRT(srt)
        #expect(parsedSRT.count == 2)
        #expect(parsedSRT[1].text == "多语言字幕测试")

        let vtt = SubtitleCodec.serializeVTT(cues)
        let parsedVTT = SubtitleCodec.parseVTT(vtt)
        #expect(parsedVTT.count == 2)
    }

    @Test("TimelineCompositor and AVAssetWriter export valid playable MP4 with nested Image, 3D, Audio, and Subtitles")
    func videoExportEndToEnd() async throws {
        let project = LumaProject.makeStarterProject()
        var videoDoc = project.videoDocuments[0]
        // Keep test fast: 640x360 @ 15fps, 2.0s duration
        videoDoc.width = 640
        videoDoc.height = 360
        videoDoc.fps = 15
        for tIdx in videoDoc.tracks.indices {
            for cIdx in videoDoc.tracks[tIdx].clips.indices {
                videoDoc.tracks[tIdx].clips[cIdx].duration = min(1.5, videoDoc.tracks[tIdx].clips[cIdx].duration)
                if videoDoc.tracks[tIdx].clips[cIdx].startTime > 1.5 {
                    videoDoc.tracks[tIdx].clips[cIdx].startTime = 0.8
                }
            }
        }
        videoDoc.subtitles = [SubtitleCue(startTime: 0.1, endTime: 1.5, text: "Test Export")]

        let compositor = TimelineCompositor()
        let frame = compositor.renderCGFrame(document: videoDoc, project: project, packageURL: nil, at: 0.5)
        #expect(frame?.width == 640)
        #expect(frame?.height == 360)

        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("luma-video-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: outURL) }

        let exporter = VideoExporter(compositor: compositor)
        try await exporter.exportVideo(document: videoDoc, project: project, packageURL: nil, codec: .h264, to: outURL)

        let asset = AVURLAsset(url: outURL)
        let vTracks = try await asset.loadTracks(withMediaType: .video)
        let aTracks = try await asset.loadTracks(withMediaType: .audio)
        let duration = try await asset.load(.duration)
        #expect(!vTracks.isEmpty)
        #expect(!aTracks.isEmpty)
        #expect(CMTimeGetSeconds(duration) > 1.0)
    }
}
