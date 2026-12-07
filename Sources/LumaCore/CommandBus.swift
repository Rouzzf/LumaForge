import Foundation
import Observation

public struct StudioCommandRecord: Identifiable, Sendable {
    public let id: UUID
    public let actionNameKey: String
    public let beforeProject: LumaProject
    public let afterProject: LumaProject
    public let timestamp: Date

    public init(
        id: UUID = UUID(),
        actionNameKey: String,
        beforeProject: LumaProject,
        afterProject: LumaProject,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.actionNameKey = actionNameKey
        self.beforeProject = beforeProject
        self.afterProject = afterProject
        self.timestamp = timestamp
    }
}

@Observable
@MainActor
public final class CommandHistory {
    public private(set) var undoStack: [StudioCommandRecord] = []
    public private(set) var redoStack: [StudioCommandRecord] = []
    public let maxDepth: Int

    public init(maxDepth: Int = 100) {
        self.maxDepth = maxDepth
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public var nextUndoTitleKey: String? { undoStack.last?.actionNameKey }
    public var nextRedoTitleKey: String? { redoStack.last?.actionNameKey }

    public func record(actionNameKey: String, before: LumaProject, after: LumaProject) {
        guard before != after else { return }
        let entry = StudioCommandRecord(
            actionNameKey: actionNameKey,
            beforeProject: before,
            afterProject: after
        )
        undoStack.append(entry)
        if undoStack.count > maxDepth {
            undoStack.removeFirst(undoStack.count - maxDepth)
        }
        redoStack.removeAll()
    }

    public func undo() -> LumaProject? {
        guard let record = undoStack.popLast() else { return nil }
        redoStack.append(record)
        return record.beforeProject
    }

    public func redo() -> LumaProject? {
        guard let record = redoStack.popLast() else { return nil }
        undoStack.append(record)
        return record.afterProject
    }

    public func clear() {
        undoStack.removeAll()
        redoStack.removeAll()
    }
}

public struct StudioActionDescriptor: Identifiable, Sendable, Hashable {
    public let id: String
    public let titleKey: String
    public let categoryKey: String
    public let shortcutHint: String
    public let iconName: String
    public let studioScope: StudioMode?

    public init(
        id: String,
        titleKey: String,
        categoryKey: String,
        shortcutHint: String = "",
        iconName: String = "command",
        studioScope: StudioMode? = nil
    ) {
        self.id = id
        self.titleKey = titleKey
        self.categoryKey = categoryKey
        self.shortcutHint = shortcutHint
        self.iconName = iconName
        self.studioScope = studioScope
    }
}

public enum ActionCatalog {
    public static let standardActions: [StudioActionDescriptor] = [
        StudioActionDescriptor(id: "studio.switch.image", titleKey: "action.switchImage", categoryKey: "cat.studio", shortcutHint: "⌘1", iconName: "photo"),
        StudioActionDescriptor(id: "studio.switch.audio", titleKey: "action.switchAudio", categoryKey: "cat.studio", shortcutHint: "⌘2", iconName: "waveform"),
        StudioActionDescriptor(id: "studio.switch.video", titleKey: "action.switchVideo", categoryKey: "cat.studio", shortcutHint: "⌘3", iconName: "film"),
        StudioActionDescriptor(id: "edit.undo", titleKey: "menu.undo", categoryKey: "cat.edit", shortcutHint: "⌘Z", iconName: "arrow.uturn.backward"),
        StudioActionDescriptor(id: "edit.redo", titleKey: "menu.redo", categoryKey: "cat.edit", shortcutHint: "⇧⌘Z", iconName: "arrow.uturn.forward"),
        StudioActionDescriptor(id: "file.save", titleKey: "menu.save", categoryKey: "cat.file", shortcutHint: "⌘S", iconName: "square.and.arrow.down"),
        StudioActionDescriptor(id: "file.export", titleKey: "menu.export", categoryKey: "cat.file", shortcutHint: "⌘E", iconName: "square.and.arrow.up"),
        StudioActionDescriptor(id: "image.addText", titleKey: "action.addTextLayer", categoryKey: "cat.image", shortcutHint: "T", iconName: "textformat", studioScope: .image),
        StudioActionDescriptor(id: "image.addShape", titleKey: "action.addShapeLayer", categoryKey: "cat.image", shortcutHint: "", iconName: "square.on.circle", studioScope: .image),
        StudioActionDescriptor(id: "image.add3D", titleKey: "action.add3DLayer", categoryKey: "cat.image", shortcutHint: "", iconName: "cube.transparent", studioScope: .image),
        StudioActionDescriptor(id: "image.visionCutout", titleKey: "action.visionCutout", categoryKey: "cat.image", shortcutHint: "", iconName: "person.crop.rectangle", studioScope: .image),
        StudioActionDescriptor(id: "image.sendToVideo", titleKey: "action.sendImageToVideo", categoryKey: "cat.crossModal", shortcutHint: "", iconName: "arrow.right.doc.on.clipboard", studioScope: .image),
        StudioActionDescriptor(id: "audio.addTrack", titleKey: "action.addAudioTrack", categoryKey: "cat.audio", shortcutHint: "", iconName: "plus.circle", studioScope: .audio),
        StudioActionDescriptor(id: "audio.addMIDI", titleKey: "action.addMIDITrack", categoryKey: "cat.audio", shortcutHint: "", iconName: "pianokeys", studioScope: .audio),
        StudioActionDescriptor(id: "audio.generateTone", titleKey: "action.generateTone", categoryKey: "cat.audio", shortcutHint: "", iconName: "tuningfork", studioScope: .audio),
        StudioActionDescriptor(id: "audio.toggleRecord", titleKey: "action.toggleRecord", categoryKey: "cat.audio", shortcutHint: "R", iconName: "record.circle", studioScope: .audio),
        StudioActionDescriptor(id: "audio.sendToVideo", titleKey: "action.sendAudioToVideo", categoryKey: "cat.crossModal", shortcutHint: "", iconName: "waveform.badge.plus", studioScope: .audio),
        StudioActionDescriptor(id: "video.splitClip", titleKey: "action.splitClip", categoryKey: "cat.video", shortcutHint: "B", iconName: "scissors", studioScope: .video),
        StudioActionDescriptor(id: "video.insertImageComp", titleKey: "action.insertImageComp", categoryKey: "cat.crossModal", shortcutHint: "", iconName: "photo.badge.plus", studioScope: .video),
        StudioActionDescriptor(id: "video.insertAudioDoc", titleKey: "action.insertAudioDoc", categoryKey: "cat.crossModal", shortcutHint: "", iconName: "music.note.list", studioScope: .video),
        StudioActionDescriptor(id: "video.captureFrameToImage", titleKey: "action.captureFrameToImage", categoryKey: "cat.crossModal", shortcutHint: "", iconName: "camera.viewfinder", studioScope: .video),
        StudioActionDescriptor(id: "app.toggleLanguage", titleKey: "action.toggleLanguage", categoryKey: "cat.app", shortcutHint: "", iconName: "globe"),
        StudioActionDescriptor(id: "app.openPlugins", titleKey: "action.openPlugins", categoryKey: "cat.app", shortcutHint: "", iconName: "puzzlepiece.extension")
    ]
}
