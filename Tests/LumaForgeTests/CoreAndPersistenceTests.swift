import Foundation
import LumaCore
import Testing

@Suite("Core Model & Persistence Tests")
struct CoreAndPersistenceTests {
    @Test("Starter project contains Image, Audio, and cross-modal nested Video documents")
    func starterProjectStructure() {
        let project = LumaProject.makeStarterProject()
        #expect(!project.imageDocuments.isEmpty)
        #expect(!project.audioDocuments.isEmpty)
        #expect(!project.videoDocuments.isEmpty)

        let videoDoc = project.videoDocuments[0]
        let allClips = videoDoc.tracks.flatMap(\.clips)
        let hasNestedImage = allClips.contains {
            if case .imageDocument(let id) = $0.sourceKind {
                return id == project.imageDocuments[0].id
            }
            return false
        }
        let hasNestedAudio = allClips.contains {
            if case .audioDocument(let id) = $0.sourceKind {
                return id == project.audioDocuments[0].id
            }
            return false
        }
        #expect(hasNestedImage)
        #expect(hasNestedAudio)
    }

    @Test(".luma folder package saves atomically and round-trips cleanly")
    func packageRoundTrip() throws {
        let tmpRoot = FileManager.default.temporaryDirectory.appendingPathComponent("LumaTest-\(UUID().uuidString).luma", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpRoot) }

        var project = LumaProject.makeStarterProject()
        project.name = "RoundTripTest"

        let store = ProjectPackageStore()
        try store.save(project: project, to: tmpRoot)
        // Save a second time to exercise atomic replaceItemAt path
        project.name = "RoundTripTestV2"
        try store.save(project: project, to: tmpRoot)

        let loaded = try store.load(from: tmpRoot)
        #expect(loaded.name == "RoundTripTestV2")
        #expect(loaded.imageDocuments.count == project.imageDocuments.count)
        #expect(loaded.audioDocuments.count == project.audioDocuments.count)
        #expect(loaded.videoDocuments.count == project.videoDocuments.count)
    }

    @Test("CommandHistory Undo/Redo restores exact snapshots")
    @MainActor
    func undoRedoStack() {
        let history = CommandHistory()
        let p0 = LumaProject.makeStarterProject()
        var p1 = p0
        p1.name = "Edited"

        history.record(actionNameKey: "menu.edit", before: p0, after: p1)
        #expect(history.canUndo)
        #expect(!history.canRedo)

        let undone = history.undo()
        #expect(undone?.name == p0.name)
        #expect(history.canRedo)

        let redone = history.redo()
        #expect(redone?.name == "Edited")
    }
}
