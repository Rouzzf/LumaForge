import Foundation
import LumaCore
import LumaRender
import Testing

@Suite("Pro Craft UX, Snapping & Coalesced Undo Tests")
struct ProWorkflowUXTests {
    @Test("Coalesced interactive undo transaction collapses continuous edits into 1 Undo step")
    @MainActor
    func coalescedUndoTransaction() {
        let history = CommandHistory()
        let p0 = LumaProject.makeStarterProject()
        var current = p0

        history.beginTransaction(actionNameKey: "transform.section", snapshot: current)
        for step in 1...10 {
            current.imageDocuments[0].layers[0].transform.x = Double(step * 15)
        }
        history.commitTransaction(finalSnapshot: current)

        #expect(history.undoStack.count == 1)
        let undone = history.undo()
        #expect(undone?.imageDocuments[0].layers[0].transform.x == p0.imageDocuments[0].layers[0].transform.x)
    }

    @Test("TimelineMath performs magnetic snapping, trimming, and ripple delete accurately")
    func timelineMathOperations() {
        let clipA = VideoClip(name: "A", sourceKind: .adjustment, startTime: 0, duration: 3.0)
        var clipB = VideoClip(name: "B", sourceKind: .adjustment, startTime: 5.0, duration: 2.0)
        let clipC = VideoClip(name: "C", sourceKind: .adjustment, startTime: 8.0, duration: 2.0)

        var track = TimelineTrack(name: "V1", kind: .video, clips: [clipA, clipB, clipC])

        // Snap clipB near end of clipA (3.0) from 3.08
        TimelineMath.moveClip(&clipB, toStartTime: 3.08, snapCandidates: [0.0, 3.0], snappingEnabled: true, thresholdSeconds: 0.14)
        #expect(clipB.startTime == 3.0)

        // Trim leading edge by +0.5s
        TimelineMath.trimLeading(&clipB, deltaSeconds: 0.5)
        #expect(clipB.startTime == 3.5)
        #expect(clipB.duration == 1.5)

        // Trim trailing edge by +0.5s
        TimelineMath.trimTrailing(&clipB, deltaSeconds: 0.5)
        #expect(clipB.duration == 2.0)

        // Ripple delete clipA (3.0s) -> clipC at 8.0s shifts left to 5.0s
        let removed = TimelineMath.rippleDeleteClip(id: clipA.id, in: &track)
        #expect(removed)
        #expect(track.clips.count == 2)
        #expect(track.clips.last?.startTime == 5.0)
    }

    @Test("MediaFileRouter classifies all 9 creative media categories")
    func mediaFileRouting() {
        #expect(MediaFileRouter.classify(url: URL(fileURLWithPath: "/tmp/photo.dng")) == .rawImage)
        #expect(MediaFileRouter.classify(url: URL(fileURLWithPath: "/tmp/model.usdz")) == .model3D)
        #expect(MediaFileRouter.classify(url: URL(fileURLWithPath: "/tmp/grade.cube")) == .lut)
        #expect(MediaFileRouter.classify(url: URL(fileURLWithPath: "/tmp/clip.mkv")) == .video)
        #expect(MediaFileRouter.classify(url: URL(fileURLWithPath: "/tmp/song.mid")) == .midi)
        #expect(MediaFileRouter.classify(url: URL(fileURLWithPath: "/tmp/subs.srt")) == .subtitle)
        #expect(MediaFileRouter.classify(url: URL(fileURLWithPath: "/tmp/proj.luma")) == .lumaProject)
        #expect(MediaFileRouter.classify(url: URL(fileURLWithPath: "/tmp/cover.png")) == .image)
        #expect(MediaFileRouter.classify(url: URL(fileURLWithPath: "/tmp/voice.flac")) == .audio)
    }

    @Test("RenderEngine computes valid 64-bin normalized RGB + Luma histogram")
    func histogramComputation() {
        let project = LumaProject.makeStarterProject()
        let engine = RenderEngine.shared
        let ci = engine.render(document: project.imageDocuments[0], project: project, packageURL: nil)
        let hist = engine.computeHistogram(for: ci)

        #expect(hist.red.count == 64)
        #expect(hist.green.count == 64)
        #expect(hist.blue.count == 64)
        #expect(hist.luma.count == 64)
        let peak = max(hist.red.max() ?? 0, max(hist.green.max() ?? 0, hist.blue.max() ?? 0))
        #expect(peak > 0.5 && peak <= 1.0001)
    }
}
