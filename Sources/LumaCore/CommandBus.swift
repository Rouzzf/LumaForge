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

    private var activeTransactionKey: String?
    private var activeTransactionBefore: LumaProject?

    public init(maxDepth: Int = 100) {
        self.maxDepth = maxDepth
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    public var isInTransaction: Bool { activeTransactionBefore != nil }

    public var nextUndoTitleKey: String? { undoStack.last?.actionNameKey }
    public var nextRedoTitleKey: String? { redoStack.last?.actionNameKey }

    public func beginTransaction(actionNameKey: String, snapshot: LumaProject) {
        if activeTransactionBefore == nil {
            activeTransactionKey = actionNameKey
            activeTransactionBefore = snapshot
        }
    }

    public func commitTransaction(finalSnapshot: LumaProject) {
        guard let before = activeTransactionBefore else { return }
        let key = activeTransactionKey ?? "menu.edit"
        activeTransactionBefore = nil
        activeTransactionKey = nil
        record(actionNameKey: key, before: before, after: finalSnapshot)
    }

    public func cancelTransaction() {
        activeTransactionBefore = nil
        activeTransactionKey = nil
    }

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
        cancelTransaction()
    }

    /// Jumps directly to an index inside `undoStack` (`0` restores before the oldest recorded action).
    public func jumpTo(undoIndex targetIdx: Int) -> LumaProject? {
        guard targetIdx >= 0 && targetIdx < undoStack.count else { return nil }
        let stepsToUndo = undoStack.count - targetIdx
        var restored: LumaProject?
        for _ in 0..<stepsToUndo {
            restored = undo()
        }
        return restored
    }

    /// Jumps directly forward into `redoStack` (`0` = first redoable state, `redoStack.count - 1` = latest redoable state).
    public func jumpToRedo(index targetIdx: Int) -> LumaProject? {
        guard targetIdx >= 0 && targetIdx < redoStack.count else { return nil }
        let stepsToRedo = (redoStack.count - 1) - targetIdx + 1
        var restored: LumaProject?
        for _ in 0..<stepsToRedo {
            restored = redo()
        }
        return restored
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
        StudioActionDescriptor(id: "app.toggleLanguage", titleKey: "action.toggleLanguage", categoryKey: "cat.app", shortcutHint: "⌥⌘L", iconName: "globe"),
        StudioActionDescriptor(id: "app.openPlugins", titleKey: "action.openPlugins", categoryKey: "cat.app", shortcutHint: "", iconName: "puzzlepiece.extension"),
        StudioActionDescriptor(id: "app.cycleTheme", titleKey: "action.cycleTheme", categoryKey: "cat.app", shortcutHint: "", iconName: "circle.lefthalf.filled"),
        StudioActionDescriptor(id: "file.templates", titleKey: "action.openTemplates", categoryKey: "cat.file", shortcutHint: "⇧⌘N", iconName: "square.grid.2x2"),
        StudioActionDescriptor(id: "view.beforeAfter", titleKey: "action.toggleBeforeAfter", categoryKey: "cat.image", shortcutHint: "\\", iconName: "rectangle.split.2x1"),
        StudioActionDescriptor(id: "ai.openCopilot", titleKey: "ai.copilot", categoryKey: "cat.ai", shortcutHint: "⌘I", iconName: "sparkles"),
        StudioActionDescriptor(id: "ai.autoColor", titleKey: "ai.autoColor", categoryKey: "cat.ai", shortcutHint: "", iconName: "wand.and.rays"),
        StudioActionDescriptor(id: "ai.removeSilence", titleKey: "ai.removeSilence", categoryKey: "cat.ai", shortcutHint: "", iconName: "waveform.slash"),
        StudioActionDescriptor(id: "ai.detectBeats", titleKey: "ai.detectBeats", categoryKey: "cat.ai", shortcutHint: "", iconName: "metronome"),
        StudioActionDescriptor(id: "ai.composeMusic", titleKey: "ai.composeMusic", categoryKey: "cat.ai", shortcutHint: "", iconName: "music.quarternote.3"),
        StudioActionDescriptor(id: "ai.autoCaptions", titleKey: "ai.autoCaptions", categoryKey: "cat.ai", shortcutHint: "", iconName: "captions.bubble.fill"),
        StudioActionDescriptor(id: "ai.smartReframe", titleKey: "ai.smartReframe", categoryKey: "cat.ai", shortcutHint: "", iconName: "aspectratio"),
        StudioActionDescriptor(id: "persona.casual", titleKey: "persona.casual", categoryKey: "cat.persona", shortcutHint: "", iconName: "wand.and.stars"),
        StudioActionDescriptor(id: "persona.designer", titleKey: "persona.designer", categoryKey: "cat.persona", shortcutHint: "", iconName: "paintpalette"),
        StudioActionDescriptor(id: "persona.editor", titleKey: "persona.editor", categoryKey: "cat.persona", shortcutHint: "", iconName: "film"),
        StudioActionDescriptor(id: "persona.developer", titleKey: "persona.developer", categoryKey: "cat.persona", shortcutHint: "⌥⌘J", iconName: "terminal"),
        StudioActionDescriptor(id: "app.showShortcuts", titleKey: "action.showShortcuts", categoryKey: "cat.app", shortcutHint: "⌘/", iconName: "keyboard"),
        StudioActionDescriptor(id: "edit.duplicate", titleKey: "common.duplicate", categoryKey: "cat.edit", shortcutHint: "⌘D", iconName: "plus.square.on.square"),
        StudioActionDescriptor(id: "video.toggleSnap", titleKey: "video.snap", categoryKey: "cat.video", shortcutHint: "N", iconName: "magnet", studioScope: .video),
        StudioActionDescriptor(id: "video.addMarker", titleKey: "video.addMarker", categoryKey: "cat.video", shortcutHint: "M", iconName: "bookmark.fill", studioScope: .video),
        StudioActionDescriptor(id: "view.toggleRulers", titleKey: "view.rulers", categoryKey: "cat.image", shortcutHint: "⌘R", iconName: "ruler", studioScope: .image),
        StudioActionDescriptor(id: "layer.group", titleKey: "action.groupLayers", categoryKey: "cat.image", shortcutHint: "⌘G", iconName: "folder", studioScope: .image),
        StudioActionDescriptor(id: "layer.ungroup", titleKey: "action.ungroupLayers", categoryKey: "cat.image", shortcutHint: "⇧⌘G", iconName: "folder.badge.minus", studioScope: .image),
        StudioActionDescriptor(id: "video.detachAudio", titleKey: "video.detachAudio", categoryKey: "cat.video", shortcutHint: "", iconName: "waveform.path.ecg", studioScope: .video),
        StudioActionDescriptor(id: "audio.toggleMetronome", titleKey: "audio.metronome", categoryKey: "cat.audio", shortcutHint: "", iconName: "metronome", studioScope: .audio),
        StudioActionDescriptor(id: "image.importPSD", titleKey: "action.importPSD", categoryKey: "cat.image", shortcutHint: "", iconName: "doc.richtext", studioScope: .image),
        StudioActionDescriptor(id: "image.booleanUnion", titleKey: "boolean.union", categoryKey: "cat.image", shortcutHint: "", iconName: "square.on.square", studioScope: .image),
        StudioActionDescriptor(id: "image.booleanSubtract", titleKey: "boolean.subtract", categoryKey: "cat.image", shortcutHint: "", iconName: "square.on.square.dashed", studioScope: .image),
        StudioActionDescriptor(id: "view.toggleHistory", titleKey: "history.title", categoryKey: "cat.edit", shortcutHint: "", iconName: "clock.arrow.circlepath"),
        StudioActionDescriptor(id: "view.cmykProof", titleKey: "view.cmykProof", categoryKey: "cat.image", shortcutHint: "", iconName: "printer", studioScope: .image),
        StudioActionDescriptor(id: "video.markIn", titleKey: "video.markIn", categoryKey: "cat.video", shortcutHint: "I", iconName: "bracket.square", studioScope: .video),
        StudioActionDescriptor(id: "video.markOut", titleKey: "video.markOut", categoryKey: "cat.video", shortcutHint: "O", iconName: "bracket.square", studioScope: .video),
        StudioActionDescriptor(id: "video.extractRange", titleKey: "video.extractRange", categoryKey: "cat.video", shortcutHint: "", iconName: "scissors.badge.ellipsis", studioScope: .video),
        StudioActionDescriptor(id: "audio.quantizeMIDI", titleKey: "audio.quantize", categoryKey: "cat.audio", shortcutHint: "", iconName: "grid", studioScope: .audio),
        StudioActionDescriptor(id: "audio.addAUv3Insert", titleKey: "audio.addInsert", categoryKey: "cat.audio", shortcutHint: "", iconName: "waveform.badge.plus", studioScope: .audio),
        StudioActionDescriptor(id: "image.createComponent", titleKey: "design.createComponent", categoryKey: "cat.image", shortcutHint: "⌥⌘K", iconName: "square.grid.3x3.topleft.filled", studioScope: .image),
        StudioActionDescriptor(id: "image.toggleTheme", titleKey: "design.theme.dark", categoryKey: "cat.image", shortcutHint: "", iconName: "circle.lefthalf.filled", studioScope: .image),
        StudioActionDescriptor(id: "image.exportPSD", titleKey: "export.psd", categoryKey: "cat.file", shortcutHint: "", iconName: "doc.richtext", studioScope: .image),
        StudioActionDescriptor(id: "image.contentAwareFill", titleKey: "image.contentAwareFill", categoryKey: "cat.image", shortcutHint: "", iconName: "wand.and.stars", studioScope: .image),
        StudioActionDescriptor(id: "video.trackObject", titleKey: "video.motionTrack", categoryKey: "cat.video", shortcutHint: "", iconName: "viewfinder.circle", studioScope: .video),
        StudioActionDescriptor(id: "video.makeCompoundClip", titleKey: "video.compoundClip", categoryKey: "cat.video", shortcutHint: "⌥G", iconName: "rectangle.stack", studioScope: .video),
        StudioActionDescriptor(id: "video.exportEDL", titleKey: "export.edl", categoryKey: "cat.file", shortcutHint: "", iconName: "doc.plaintext", studioScope: .video),
        StudioActionDescriptor(id: "audio.importAudio", titleKey: "audio.importAudio", categoryKey: "cat.audio", shortcutHint: "", iconName: "waveform.badge.plus", studioScope: .audio),
        StudioActionDescriptor(id: "video.addTitle", titleKey: "video.addTitle", categoryKey: "cat.video", shortcutHint: "", iconName: "textformat", studioScope: .video),
        StudioActionDescriptor(id: "video.add3DClip", titleKey: "video.add3DClip", categoryKey: "cat.video", shortcutHint: "", iconName: "cube.transparent", studioScope: .video),
        StudioActionDescriptor(id: "video.addAdjustmentClip", titleKey: "video.addAdjustmentClip", categoryKey: "cat.video", shortcutHint: "", iconName: "slider.horizontal.below.rectangle", studioScope: .video)
    ]
}
