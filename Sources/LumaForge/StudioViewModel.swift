import AppKit
@preconcurrency import CoreImage
import Foundation
import LumaAI
import LumaAudio
import LumaCore
import LumaLocalization
import LumaPlugins
import LumaRender
import LumaVideo
import Observation
import QuartzCore
import UniformTypeIdentifiers

public enum ImageTool: String, CaseIterable, Sendable {
    case select
    case directSelect
    case marquee
    case lasso
    case magicWand
    case pen
    case brush
    case cloneStamp
    case spotHeal
    case eraser
    case dodge
    case burn
    case liquify
    case eyedropper
    case crop
    case text
    case shape
    case model3D
    case maskBrush
}

@Observable
@MainActor
public final class StudioViewModel {
    public var project: LumaProject
    public var packageURL: URL?
    public let history = CommandHistory()
    public let l10n = LocalizationManager.shared
    public let renderEngine = RenderEngine.shared
    public let audioEngine = AudioEngineManager()
    public let compositor = TimelineCompositor()
    public let videoPipeline: VideoPlaybackPipeline
    public let autosave = AutosaveManager()
    public let pluginManager = PluginManager.shared
    public let videoExporter = VideoExporter()

    // UI & Persona State
    public var persona: WorkspacePersona = .designer
    public var keymap: KeymapProfile = .lumaStandard
    public var appearance: AppearanceMode = .dark
    public var showCommandPalette = false
    public var showExportSheet = false
    public var showPluginManager = false
    public var showAICopilot = false
    public var showTemplateSheet = false
    public var showBeforeAfter = false
    public var showDevConsole = false
    public var showShortcutsSheet = false
    public var showMediaBin = false
    public var statusMessage: String = ""

    // AI Copilot State
    public var aiSettings: AIProviderSettings = .load()
    public var aiMessages: [AIChatMessage] = []
    public var isAIWorking: Bool = false

    // Image Studio State
    public var activeImageTool: ImageTool = .select
    public var selectedLayerID: UUID?
    public var selectedLayerIDs: Set<UUID> = []
    public var canvasZoom: Double = 1.0
    public var canvasPan: CGSize = .zero
    public var showCanvasGrid: Bool = false
    public var showRulers: Bool = true
    public var showCheckerboard: Bool = true
    public var showCMYKSoftProof: Bool = false
    public var showHistoryPanel: Bool = false
    public var beforeAfterSplitRatio: Double = 0.5
    public var snapGuideX: Bool = false
    public var snapGuideY: Bool = false
    public var rgbHistogram: RGBHistogramData = .empty
    public var videoScopes: VideoScopesData = .empty
    public var scopeDisplayMode: Int = 0 // 0 = Histogram, 1 = Luma Waveform, 2 = RGB Parade, 3 = Vectorscope
    public var imageRenderVersion: Int = 0
    public var brushSize: Double = 28
    public var brushHardness: Double = 0.72
    public var brushColor: ColorRGBA = ColorRGBA(r: 0.25, g: 0.72, b: 1.0, a: 1)
    public var liquifyKind: LiquifyKind = .push
    public var liquifyRadius: Double = 0.14
    public var liquifyStrength: Double = 0.45
    public var magicWandTolerance: Double = 0.14
    public var cloneSourcePoint: CGPoint? = nil
    public var activeLassoPoints: [CurvePoint] = []
    public var activeSelectionPolygon: [CurvePoint] = []
    public var editingTextInline: Bool = false
    public var cropRect: Rect2D = Rect2D(x: 0.1, y: 0.1, width: 0.8, height: 0.8)
    public var activeSelectionRect: Rect2D? = nil
    public var activePenLayerID: UUID? = nil

    // Audio Studio State
    public var selectedAudioTrackID: UUID?
    public var selectedAudioClipID: UUID?
    public var audioPlayhead: Double = 0
    public var audioViewMode: Int = 0 // 0 = Waveform, 1 = Spectrogram
    public var audioBottomTab: Int = 0 // 0 = Piano Roll, 1 = Mixer & DSP
    public var showAudioAutomation: Bool = false
    public var waveformCache: [UUID: WaveformAnalysis] = [:]
    public var midiInput = CoreMIDIInputManager()
    public var auv3Host = AUv3WindowHost()
    public var pianoRollBars: Int = 2

    // Video Studio State
    public var selectedVideoClipID: UUID?
    public var selectedVideoClipIDs: Set<UUID> = []
    public var videoPlayhead: Double = 0
    public var isVideoPlaying: Bool = false
    public var videoPlaybackRate: Double = 1.0
    public var isVideoLoopEnabled: Bool = false
    public var isSnappingEnabled: Bool = true
    public var videoPreviewImage: CGImage?
    public var videoRenderVersion: Int = 0
    public var clipThumbnails: [UUID: [CGImage]] = [:]
    public var videoClipWaveforms: [UUID: [Float]] = [:]
    public var timelineZoom: Double = 70.0 // pixels per second
    public var videoTrimMode: TimelineTrimMode = .select
    public var useProxyMedia: Bool = false
    public var isGeneratingProxies: Bool = false

    // Export & Recovery State
    public var isExporting: Bool = false
    public var exportProgress: Double = 0
    public var hasUnsavedChanges: Bool = false
    public var pendingRecoveryURL: URL?

    private var playbackTimer: Timer?
    private var lastPlaybackWallTime: CFTimeInterval = 0
    private var playbackTickCount: Int = 0
    private var activePaintStrokeID: UUID?
    private var isMaskPainting: Bool = false
    private var marqueeOriginTopLeft: CGPoint?
    internal var liquifyOrigin: CGPoint?
    internal var liquifyCurrent: CGPoint?
    public var exportTask: Task<Void, Never>?

    public init(project: LumaProject = .makeStarterProject()) {
        self.project = project
        self.videoPipeline = VideoPlaybackPipeline(compositor: compositor)
        self.selectedLayerID = project.imageDocuments.first?.layers.last?.id
        self.selectedAudioTrackID = project.audioDocuments.first?.tracks.first?.id
        self.selectedVideoClipID = project.videoDocuments.first?.tracks.first?.clips.first?.id
        self.pluginManager.reloadAll(projectURL: nil, renderEngine: renderEngine, localization: l10n)
        self.midiInput.onNoteOn = { [weak self] pitch, velocity in
            self?.handleIncomingCoreMIDINote(pitch: pitch, velocity: velocity)
        }
        self.midiInput.startListening()
        refreshVideoPreview()
        refreshAudioWaveforms()
        refreshHistogram()
        checkAvailableRecoveries()
    }

    public func checkAvailableRecoveries() {
        let candidates = autosave.availableRecoveries()
        pendingRecoveryURL = candidates.first
    }

    public func restorePendingRecovery() {
        guard let url = pendingRecoveryURL else { return }
        do {
            let restored = try autosave.loadRecovery(at: url)
            stopAllPlayback()
            history.clear()
            project = restored
            packageURL = nil
            selectedLayerID = restored.imageDocuments.first?.layers.last?.id
            selectedAudioTrackID = restored.audioDocuments.first?.tracks.first?.id
            selectedVideoClipID = restored.videoDocuments.first?.tracks.first?.clips.first?.id
            hasUnsavedChanges = true
            imageRenderVersion += 1
            videoPipeline.invalidateCache()
            refreshVideoPreview()
            refreshAudioWaveforms()
            refreshHistogram()
            pendingRecoveryURL = nil
            statusMessage = l10n.t("autosave.recovered")
        } catch {
            statusMessage = error.localizedDescription
            pendingRecoveryURL = nil
        }
    }

    public func dismissPendingRecovery() {
        if let url = pendingRecoveryURL {
            try? FileManager.default.removeItem(at: url)
        }
        pendingRecoveryURL = nil
    }

    public func cancelExport() {
        exportTask?.cancel()
        exportTask = nil
        isExporting = false
        exportProgress = 0
    }

    // MARK: - Active Document Accessors

    public var activeImageDocument: ImageDocument? {
        guard let id = project.activeImageDocID ?? project.imageDocuments.first?.id else { return nil }
        return project.imageDocument(id: id)
    }

    public var activeAudioDocument: AudioDocument? {
        guard let id = project.activeAudioDocID ?? project.audioDocuments.first?.id else { return nil }
        return project.audioDocument(id: id)
    }

    public var activeVideoDocument: VideoDocument? {
        guard let id = project.activeVideoDocID ?? project.videoDocuments.first?.id else { return nil }
        return project.videoDocument(id: id)
    }

    public var selectedLayer: ImageLayer? {
        guard let doc = activeImageDocument, let id = selectedLayerID else { return nil }
        return doc.layers.first { $0.id == id }
    }

    public var selectedAudioTrack: AudioTrack? {
        guard let doc = activeAudioDocument, let id = selectedAudioTrackID else { return nil }
        return doc.tracks.first { $0.id == id }
    }

    public var selectedVideoClip: VideoClip? {
        guard let doc = activeVideoDocument, let id = selectedVideoClipID else { return nil }
        return doc.tracks.flatMap(\.clips).first { $0.id == id }
    }

    // MARK: - Mutation & Undo

    public func mutateProject(actionKey: String, _ mutation: (inout LumaProject) -> Void) {
        let before = project
        var updated = project
        mutation(&updated)
        history.record(actionNameKey: actionKey, before: before, after: updated)
        project = updated
        hasUnsavedChanges = true
        imageRenderVersion += 1
        videoPipeline.invalidateCache()
        refreshVideoPreview()
        refreshHistogram()
        scheduleAutosave()
    }

    public func beginInteractiveEdit(actionKey: String) {
        history.beginTransaction(actionNameKey: actionKey, snapshot: project)
    }

    public func mutateWithoutRecording(_ mutation: (inout LumaProject) -> Void) {
        var updated = project
        mutation(&updated)
        project = updated
        hasUnsavedChanges = true
        imageRenderVersion += 1
        videoPipeline.invalidateCache()
        refreshVideoPreview()
    }

    public func commitInteractiveEdit() {
        history.commitTransaction(finalSnapshot: project)
        hasUnsavedChanges = true
        refreshHistogram()
        scheduleAutosave()
    }

    private func scheduleAutosave() {
        let snapshot = project
        let saver = autosave
        Task.detached(priority: .background) {
            try? saver.saveRecoverySnapshot(project: snapshot)
        }
    }

    public func refreshHistogram() {
        guard let doc = activeImageDocument else { return }
        let ci = renderEngine.render(document: doc, project: project, packageURL: packageURL, time: videoPlayhead)
        rgbHistogram = renderEngine.computeHistogram(for: ci)
        videoScopes = renderEngine.computeVideoScopes(for: ci)
    }

    public func refreshVideoScopes() {
        let ci = currentVideoCI()
        rgbHistogram = renderEngine.computeHistogram(for: ci)
        videoScopes = renderEngine.computeVideoScopes(for: ci)
    }

    public func undo() {
        if let prev = history.undo() {
            project = prev
            imageRenderVersion += 1
            refreshVideoPreview()
            refreshAudioWaveforms()
            refreshHistogram()
        }
    }

    public func redo() {
        if let next = history.redo() {
            project = next
            imageRenderVersion += 1
            refreshVideoPreview()
            refreshAudioWaveforms()
            refreshHistogram()
        }
    }

    // MARK: - Persistence (.luma Folder Package)

    public func newStarterProject() {
        stopAllPlayback()
        history.clear()
        project = .makeStarterProject()
        packageURL = nil
        hasUnsavedChanges = false
        selectedLayerID = project.imageDocuments.first?.layers.last?.id
        selectedAudioTrackID = project.audioDocuments.first?.tracks.first?.id
        selectedVideoClipID = project.videoDocuments.first?.tracks.first?.clips.first?.id
        imageRenderVersion += 1
        refreshVideoPreview()
        refreshAudioWaveforms()
    }

    public func openProjectPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = l10n.t("menu.openProject")
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let loaded = try ProjectPackageStore().load(from: url)
                stopAllPlayback()
                history.clear()
                project = loaded
                packageURL = url
                hasUnsavedChanges = false
                pluginManager.reloadAll(projectURL: url, renderEngine: renderEngine, localization: l10n)
                selectedLayerID = loaded.imageDocuments.first?.layers.last?.id
                selectedAudioTrackID = loaded.audioDocuments.first?.tracks.first?.id
                selectedVideoClipID = loaded.videoDocuments.first?.tracks.first?.clips.first?.id
                imageRenderVersion += 1
                refreshVideoPreview()
                refreshAudioWaveforms()
                statusMessage = "Loaded \(url.lastPathComponent)"
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }

    public func saveProject(forceSaveAs: Bool = false) {
        if !forceSaveAs, let url = packageURL {
            do {
                try ProjectPackageStore().save(project: project, to: url)
                hasUnsavedChanges = false
                autosave.clearRecovery(for: project.id)
                statusMessage = "Saved \(url.lastPathComponent)"
            } catch {
                statusMessage = error.localizedDescription
            }
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(project.name).luma"
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            let finalURL = url.pathExtension == "luma" ? url : url.appendingPathExtension("luma")
            do {
                try ProjectPackageStore().save(project: project, to: finalURL)
                packageURL = finalURL
                hasUnsavedChanges = false
                autosave.clearRecovery(for: project.id)
                statusMessage = "Saved \(finalURL.lastPathComponent)"
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }

    internal func ensureTemporaryPackageIfNeeded() throws -> URL {
        if let packageURL { return packageURL }
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("LumaForge-Unsaved-\(project.id.uuidString).luma", isDirectory: true)
        try ProjectPackageStore().save(project: project, to: tempDir)
        packageURL = tempDir
        return tempDir
    }

    // MARK: - Image Studio Actions

    public func currentImageCI() -> CIImage {
        guard let doc = activeImageDocument else {
            return CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        }
        let ci = renderEngine.render(document: doc, project: project, packageURL: packageURL, time: videoPlayhead)
        return showCMYKSoftProof ? renderEngine.applyCMYKSoftProof(to: ci) : ci
    }

    public func ungradedImageCI() -> CIImage {
        guard var doc = activeImageDocument else {
            return currentImageCI()
        }
        doc.layers = doc.layers.compactMap { layer in
            if layer.kind == .adjustment { return nil }
            var copy = layer
            copy.colorAdjustments = .neutral
            copy.effects = []
            return copy
        }
        return renderEngine.render(document: doc, project: project, packageURL: packageURL, time: videoPlayhead)
    }

    public func addTextLayer(text: String = "New Headline") {
        let newLayer = ImageLayer(name: text, kind: .text, textSpec: TextStyleSpec(text: text, fontSize: 72))
        mutateProject(actionKey: "action.addTextLayer") { proj in
            if proj.imageDocuments.isEmpty { proj.imageDocuments.append(ImageDocument()) }
            let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            proj.imageDocuments[docIdx].layers.append(newLayer)
        }
        selectedLayerID = newLayer.id
    }

    public func addShapeLayer(kind: ShapePrimitiveKind = .roundedRectangle) {
        let newLayer = ImageLayer(
            name: "Shape",
            kind: .shape,
            shapeSpec: ShapeSpec(
                kind: kind,
                fillColor: ColorRGBA(r: 0.25, g: 0.56, b: 0.98, a: 1),
                secondaryColor: ColorRGBA(r: 0.62, g: 0.28, b: 0.96, a: 1),
                useGradient: true
            )
        )
        mutateProject(actionKey: "action.addShapeLayer") { proj in
            if proj.imageDocuments.isEmpty { proj.imageDocuments.append(ImageDocument()) }
            let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            proj.imageDocuments[docIdx].layers.append(newLayer)
        }
        selectedLayerID = newLayer.id
    }

    public func add3DLayer(primitive: Model3DPrimitiveKind = .torus) {
        let newLayer = ImageLayer(
            name: "3D \(primitive.rawValue.capitalized)",
            kind: .model3D,
            model3DSpec: Model3DSpec(primitive: primitive),
            transform: Transform3D(rotationX: 20, rotationY: -25)
        )
        mutateProject(actionKey: "action.add3DLayer") { proj in
            if proj.imageDocuments.isEmpty { proj.imageDocuments.append(ImageDocument()) }
            let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            proj.imageDocuments[docIdx].layers.append(newLayer)
        }
        selectedLayerID = newLayer.id
    }

    public func addAdjustmentLayer() {
        let newLayer = ImageLayer(name: "Adjustment", kind: .adjustment, colorAdjustments: ColorAdjustments(contrast: 1.1, vibrance: 0.2))
        mutateProject(actionKey: "action.addAdjustmentLayer") { proj in
            if proj.imageDocuments.isEmpty { proj.imageDocuments.append(ImageDocument()) }
            let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            proj.imageDocuments[docIdx].layers.append(newLayer)
        }
        selectedLayerID = newLayer.id
    }

    public func importImageOrRAWPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .rawImage]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            let rawExtensions = Set(["dng", "cr2", "cr3", "nef", "arw", "raf", "orf", "rw2"])
            let isRAW = rawExtensions.contains(url.pathExtension.lowercased())
            do {
                let pkg = try ensureTemporaryPackageIfNeeded()
                let entry = try ProjectPackageStore().importAsset(from: url, mediaKind: isRAW ? .rawImage : .image, into: pkg)
                let newLayer = ImageLayer(
                    name: url.deletingPathExtension().lastPathComponent,
                    kind: isRAW ? .rawImage : .raster,
                    assetID: entry.id,
                    rawSettings: isRAW ? RAWDevelopSettings() : nil
                )
                mutateProject(actionKey: "action.importImage") { proj in
                    proj.assets.append(entry)
                    let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
                    proj.imageDocuments[docIdx].layers.append(newLayer)
                }
                selectedLayerID = newLayer.id
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }

    public func import3DModelPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.usdz, UTType(filenameExtension: "obj") ?? .data]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let pkg = try ensureTemporaryPackageIfNeeded()
                let entry = try ProjectPackageStore().importAsset(from: url, mediaKind: .model3D, into: pkg)
                let newLayer = ImageLayer(
                    name: url.deletingPathExtension().lastPathComponent,
                    kind: .model3D,
                    model3DSpec: Model3DSpec(primitive: .externalAsset, assetID: entry.id)
                )
                mutateProject(actionKey: "action.import3D") { proj in
                    proj.assets.append(entry)
                    let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
                    proj.imageDocuments[docIdx].layers.append(newLayer)
                }
                selectedLayerID = newLayer.id
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }

    public func importLUTForSelectedLayer() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "cube") ?? .plainText]
        if panel.runModal() == .OK, let url = panel.url, let layerID = selectedLayerID {
            do {
                let pkg = try ensureTemporaryPackageIfNeeded()
                let entry = try ProjectPackageStore().importAsset(from: url, mediaKind: .lut, into: pkg)
                mutateProject(actionKey: "color.importLUT") { proj in
                    proj.assets.append(entry)
                    updateLayerInProject(&proj, layerID: layerID) { layer in
                        layer.colorAdjustments.lutAssetID = entry.id
                        layer.colorAdjustments.lutIntensity = 0.85
                    }
                }
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }

    public func applyVisionCutoutToSelectedLayer() {
        guard let layer = selectedLayer,
              let assetID = layer.assetID,
              let pkg = packageURL,
              let entry = project.asset(id: assetID) else {
            statusMessage = "Select a raster/RAW photo layer first."
            return
        }
        let url = ProjectPackageStore().resolveAssetURL(entry, in: pkg)
        guard let ci = CIImage(contentsOf: url),
              let cutout = VisionCutoutEngine.generateSubjectCutout(from: ci, context: renderEngine.ciContext),
              let cg = renderEngine.ciContext.createCGImage(cutout, from: cutout.extent) else {
            statusMessage = "Vision could not isolate a foreground subject."
            return
        }
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("cutout-\(UUID().uuidString).png")
        let rep = NSBitmapImageRep(cgImage: cg)
        if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: outURL)
            if let newEntry = try? ProjectPackageStore().importAsset(from: outURL, mediaKind: .image, into: pkg) {
                let cutoutLayer = ImageLayer(name: "\(layer.name) (Cutout)", kind: .raster, assetID: newEntry.id, transform: layer.transform)
                mutateProject(actionKey: "action.visionCutout") { proj in
                    proj.assets.append(newEntry)
                    let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
                    proj.imageDocuments[docIdx].layers.append(cutoutLayer)
                }
                selectedLayerID = cutoutLayer.id
            }
        }
    }

    public func updateSelectedLayer(_ transform: (inout ImageLayer) -> Void) {
        guard let id = selectedLayerID else { return }
        mutateProject(actionKey: "menu.edit") { proj in
            updateLayerInProject(&proj, layerID: id, transform)
        }
    }

    public func deleteSelectedLayer() {
        var ids = selectedLayerIDs
        if ids.isEmpty, let id = selectedLayerID {
            ids.insert(id)
        }
        guard !ids.isEmpty else { return }
        mutateProject(actionKey: "common.delete") { proj in
            let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            guard docIdx < proj.imageDocuments.count else { return }
            proj.imageDocuments[docIdx].layers.removeAll { ids.contains($0.id) }
        }
        selectedLayerIDs.removeAll()
        selectedLayerID = activeImageDocument?.layers.last?.id
    }

    public func moveSelectedLayer(direction: Int) {
        guard let id = selectedLayerID else { return }
        mutateProject(actionKey: "common.layers") { proj in
            let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            guard docIdx < proj.imageDocuments.count,
                  let idx = proj.imageDocuments[docIdx].layers.firstIndex(where: { $0.id == id }) else { return }
            let target = idx + direction
            guard target >= 0 && target < proj.imageDocuments[docIdx].layers.count else { return }
            proj.imageDocuments[docIdx].layers.swapAt(idx, target)
        }
    }

    internal func updateLayerInProject(_ proj: inout LumaProject, layerID: UUID, _ mutate: (inout ImageLayer) -> Void) {
        let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
        guard docIdx < proj.imageDocuments.count,
              let lIdx = proj.imageDocuments[docIdx].layers.firstIndex(where: { $0.id == layerID }) else { return }
        mutate(&proj.imageDocuments[docIdx].layers[lIdx])
    }

    // MARK: - Audio & Basic DAW Actions

    public func addAudioTrack() {
        let track = AudioTrack(name: "Audio Track \((activeAudioDocument?.tracks.count ?? 0) + 1)", kind: .audio)
        mutateProject(actionKey: "action.addAudioTrack") { proj in
            if proj.audioDocuments.isEmpty { proj.audioDocuments.append(AudioDocument()) }
            let docIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
            proj.audioDocuments[docIdx].tracks.append(track)
        }
        selectedAudioTrackID = track.id
    }

    public func addMIDITrack(preset: InstrumentPreset = .synthPad) {
        let track = AudioTrack(
            name: "MIDI · \(preset.rawValue.capitalized)",
            kind: .midi,
            midiNotes: [
                MIDINote(pitch: 60, startBeat: 0, durationBeats: 1.0),
                MIDINote(pitch: 64, startBeat: 1, durationBeats: 1.0),
                MIDINote(pitch: 67, startBeat: 2, durationBeats: 1.5)
            ],
            instrumentPreset: preset
        )
        mutateProject(actionKey: "action.addMIDITrack") { proj in
            if proj.audioDocuments.isEmpty { proj.audioDocuments.append(AudioDocument()) }
            let docIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
            proj.audioDocuments[docIdx].tracks.append(track)
        }
        selectedAudioTrackID = track.id
        refreshAudioWaveforms()
    }

    public func generateTestToneClip(kind: SignalWaveformKind = .sine, frequencyHz: Double = 440) {
        do {
            let pkg = try ensureTemporaryPackageIfNeeded()
            let samples = SignalAndMIDISynthesizer.generateSignal(kind: kind, frequencyHz: frequencyHz, durationSeconds: 2.5, sampleRate: 48000)
            let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("tone-\(kind.rawValue)-\(UUID().uuidString).wav")
            try audioEngine.writeWAV(left: samples, right: samples, sampleRate: 48000, to: tempURL)
            let entry = try ProjectPackageStore().importAsset(from: tempURL, mediaKind: .audio, into: pkg)
            let clip = AudioClip(name: "\(kind.rawValue.capitalized) \(Int(frequencyHz))Hz", assetID: entry.id, startTime: audioPlayhead, duration: 2.5)
            mutateProject(actionKey: "action.generateTone") { proj in
                proj.assets.append(entry)
                if proj.audioDocuments.isEmpty { proj.audioDocuments.append(AudioDocument()) }
                let docIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
                if let tIdx = proj.audioDocuments[docIdx].tracks.firstIndex(where: { $0.kind == .audio }) {
                    proj.audioDocuments[docIdx].tracks[tIdx].clips.append(clip)
                } else {
                    proj.audioDocuments[docIdx].tracks.append(AudioTrack(name: "Signal Track", kind: .audio, clips: [clip]))
                }
            }
            refreshAudioWaveforms()
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    public func stopAudioPlayback() {
        audioEngine.stopPlayback()
        playbackTimer?.invalidate()
        playbackTimer = nil
        audioPlayhead = 0
    }

    public func toggleAudioPlayback() {
        if audioEngine.isPlaying {
            audioEngine.stopPlayback()
            playbackTimer?.invalidate()
            return
        }
        guard let doc = activeAudioDocument else { return }
        audioEngine.play(document: doc, project: project, packageURL: packageURL, fromSeconds: audioPlayhead) { [weak self] in
            self?.playbackTimer?.invalidate()
            self?.audioPlayhead = 0
        }
        playbackTimer?.invalidate()
        playbackTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.audioEngine.isPlaying else { return }
                if let hwClock = self.audioEngine.currentPlaybackSeconds {
                    self.audioPlayhead = hwClock
                }
            }
        }
    }

    public func moveAudioClip(clipID: UUID, toStartTime newStart: Double) {
        mutateWithoutRecording { proj in
            let docIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
            for tIdx in proj.audioDocuments[docIdx].tracks.indices {
                AudioClipMath.moveAudioClip(id: clipID, toStartTime: newStart, in: &proj.audioDocuments[docIdx].tracks[tIdx])
            }
        }
    }

    public func trimAudioClip(clipID: UUID, leadingDelta: Double, trailingDelta: Double) {
        mutateWithoutRecording { proj in
            let docIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
            for tIdx in proj.audioDocuments[docIdx].tracks.indices {
                AudioClipMath.trimAudioClip(id: clipID, leadingDelta: leadingDelta, trailingDelta: trailingDelta, in: &proj.audioDocuments[docIdx].tracks[tIdx])
            }
        }
    }

    public func splitSelectedAudioClipAtPlayhead() {
        guard let clipID = selectedAudioClipID else { return }
        let t = audioPlayhead
        mutateProject(actionKey: "audio.splitClip") { proj in
            let docIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
            for tIdx in proj.audioDocuments[docIdx].tracks.indices {
                if AudioClipMath.splitAudioClip(id: clipID, at: t, in: &proj.audioDocuments[docIdx].tracks[tIdx]) {
                    return
                }
            }
        }
        refreshAudioWaveforms()
    }

    public func deleteSelectedAudioClip() {
        guard let clipID = selectedAudioClipID else { return }
        mutateProject(actionKey: "common.delete") { proj in
            let docIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
            for tIdx in proj.audioDocuments[docIdx].tracks.indices {
                proj.audioDocuments[docIdx].tracks[tIdx].clips.removeAll { $0.id == clipID }
            }
        }
        selectedAudioClipID = nil
        refreshAudioWaveforms()
    }

    public func toggleAudioRecording() {
        if audioEngine.isRecording {
            guard let recordedURL = audioEngine.stopRecording(),
                  let pkg = try? ensureTemporaryPackageIfNeeded(),
                  let entry = try? ProjectPackageStore().importAsset(from: recordedURL, mediaKind: .audio, into: pkg) else {
                return
            }
            let clip = AudioClip(name: "Mic Take", assetID: entry.id, startTime: audioPlayhead, duration: 4.0)
            mutateProject(actionKey: "action.toggleRecord") { proj in
                proj.assets.append(entry)
                let docIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
                if let tIdx = proj.audioDocuments[docIdx].tracks.firstIndex(where: { $0.kind == .audio }) {
                    proj.audioDocuments[docIdx].tracks[tIdx].clips.append(clip)
                } else {
                    proj.audioDocuments[docIdx].tracks.append(AudioTrack(name: "Vocals", kind: .audio, clips: [clip]))
                }
            }
            refreshAudioWaveforms()
            return
        }

        do {
            _ = try ensureTemporaryPackageIfNeeded()
            let recURL = FileManager.default.temporaryDirectory.appendingPathComponent("rec-\(UUID().uuidString).wav")
            try audioEngine.startRecording(to: recURL)
        } catch {
            statusMessage = "Mic unavailable: \(error.localizedDescription)"
        }
    }

    public func toggleMIDINote(trackID: UUID, pitch: Int, beat: Double) {
        mutateProject(actionKey: "audio.tab.pianoRoll") { proj in
            let docIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
            guard docIdx < proj.audioDocuments.count,
                  let tIdx = proj.audioDocuments[docIdx].tracks.firstIndex(where: { $0.id == trackID }) else { return }
            if let existing = proj.audioDocuments[docIdx].tracks[tIdx].midiNotes.firstIndex(where: {
                $0.pitch == pitch && abs($0.startBeat - beat) < 0.1
            }) {
                proj.audioDocuments[docIdx].tracks[tIdx].midiNotes.remove(at: existing)
            } else {
                proj.audioDocuments[docIdx].tracks[tIdx].midiNotes.append(MIDINote(pitch: pitch, startBeat: beat, durationBeats: 0.5))
            }
        }
        refreshAudioWaveforms()
    }

    public func upsertAudioVolumeAutomation(trackID: UUID, at time: Double, value: Double, commit: Bool = true) {
        let clampedVal = max(0.0, min(1.5, value))
        let clampedTime = max(0.0, time)
        let mutation: (inout LumaProject) -> Void = { proj in
            let docIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
            guard docIdx < proj.audioDocuments.count,
                  let tIdx = proj.audioDocuments[docIdx].tracks.firstIndex(where: { $0.id == trackID }) else { return }
            KeyframeEvaluator.upsert(
                value: clampedVal,
                at: clampedTime,
                in: &proj.audioDocuments[docIdx].tracks[tIdx].volumeAutomation,
                tolerance: 0.12
            )
        }
        if commit {
            mutateProject(actionKey: "audio.automation", mutation)
        } else {
            mutateWithoutRecording(mutation)
        }
    }

    public func clearAudioVolumeAutomation(trackID: UUID) {
        mutateProject(actionKey: "audio.automation") { proj in
            let docIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
            guard docIdx < proj.audioDocuments.count,
                  let tIdx = proj.audioDocuments[docIdx].tracks.firstIndex(where: { $0.id == trackID }) else { return }
            proj.audioDocuments[docIdx].tracks[tIdx].volumeAutomation.removeAll()
        }
    }

    public func updateSelectedAudioTrack(_ mutate: (inout AudioTrack) -> Void) {
        guard let id = selectedAudioTrackID else { return }
        mutateProject(actionKey: "audio.tab.mixer") { proj in
            let docIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
            guard docIdx < proj.audioDocuments.count,
                  let tIdx = proj.audioDocuments[docIdx].tracks.firstIndex(where: { $0.id == id }) else { return }
            mutate(&proj.audioDocuments[docIdx].tracks[tIdx])
        }
        refreshAudioWaveforms()
    }

    public func refreshAudioWaveforms() {
        guard let doc = activeAudioDocument else { return }
        for track in doc.tracks {
            var samples: [Float] = []
            if track.kind == .midi {
                let rendered = SignalAndMIDISynthesizer.renderMIDITrack(
                    notes: track.midiNotes,
                    preset: track.instrumentPreset,
                    bpm: doc.bpm,
                    totalDurationSeconds: doc.durationSeconds,
                    sampleRate: 22050
                )
                samples = rendered.left
            } else if let firstClip = track.clips.first,
                      let asset = project.asset(id: firstClip.assetID),
                      let pkg = packageURL {
                let url = ProjectPackageStore().resolveAssetURL(asset, in: pkg)
                samples = audioEngine.readStereoSamples(from: url, targetSampleRate: 22050)?.left ?? []
            }
            waveformCache[track.id] = WaveformAnalyzer.analyze(samples: samples, binCount: 160)
        }
    }

    // MARK: - Video Studio Actions

    public func refreshVideoPreview() {
        videoRenderVersion += 1
        guard let doc = activeVideoDocument else { return }
        if isVideoPlaying {
            videoPipeline.prefetchAhead(document: doc, project: project, packageURL: packageURL, from: videoPlayhead, frameCount: 8, rate: videoPlaybackRate, useProxyMedia: useProxyMedia)
        } else {
            refreshVideoScopes()
        }
    }

    public func currentVideoCI() -> CIImage {
        guard let doc = activeVideoDocument else {
            return CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        }
        return videoPipeline.frame(
            document: doc,
            project: project,
            packageURL: packageURL,
            at: videoPlayhead,
            useProxyMedia: useProxyMedia
        )
    }

    public func generateProxiesForVideoTimeline() {
        guard !isGeneratingProxies, let doc = activeVideoDocument else { return }
        guard let pkg = try? ensureTemporaryPackageIfNeeded() else { return }

        var targets: [(UUID, URL)] = []
        let store = ProjectPackageStore()
        for track in doc.tracks {
            for clip in track.clips {
                if case .videoAsset(let assetID) = clip.sourceKind,
                   let entry = project.asset(id: assetID),
                   !ProxyMediaManager.shared.hasProxy(for: assetID, in: pkg) {
                    targets.append((assetID, store.resolveAssetURL(entry, in: pkg)))
                }
            }
        }
        guard !targets.isEmpty else {
            useProxyMedia = true
            statusMessage = l10n.t("video.proxyToggle")
            return
        }
        isGeneratingProxies = true
        Task {
            for (assetID, srcURL) in targets {
                let destURL = ProxyMediaManager.shared.proxyURL(for: assetID, in: pkg)
                _ = try? await ProxyMediaManager.shared.generateProxy(sourceURL: srcURL, destinationURL: destURL)
            }
            self.isGeneratingProxies = false
            self.useProxyMedia = true
            self.videoPipeline.invalidateCache()
            self.refreshVideoPreview()
            self.statusMessage = self.l10n.t("video.proxyToggle")
        }
    }

    public func toggleVideoPlayback() {
        if isVideoPlaying {
            isVideoPlaying = false
            videoPlaybackRate = 1.0
            playbackTimer?.invalidate()
            audioEngine.stopPlayback()
            return
        }
        startVideoPlayback(rate: 1.0)
    }

    public func startVideoPlayback(rate: Double) {
        guard let doc = activeVideoDocument else { return }
        playbackTimer?.invalidate()
        audioEngine.stopPlayback()
        videoPlaybackRate = rate
        isVideoPlaying = true

        if abs(rate - 1.0) < 0.05 {
            let snapshotDoc = doc
            let snapshotProject = project
            let snapshotPackageURL = packageURL
            audioEngine.playStream(
                durationSeconds: snapshotDoc.durationSeconds,
                sampleRate: 48000,
                fromSeconds: videoPlayhead,
                chunkRenderer: { chunkStart, chunkDuration in
                    TimelineAudioMixer.shared.renderVideoTimelineChunk(
                        document: snapshotDoc,
                        project: snapshotProject,
                        packageURL: snapshotPackageURL,
                        startTime: chunkStart,
                        chunkDuration: chunkDuration,
                        sampleRate: 48000
                    )
                }
            )
        }

        let fps = max(24.0, min(60.0, doc.fps))
        let step = 1.0 / fps
        lastPlaybackWallTime = CACurrentMediaTime()
        playbackTickCount = 0
        playbackTimer = Timer.scheduledTimer(withTimeInterval: step, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isVideoPlaying, let currentDoc = self.activeVideoDocument else { return }
                let now = CACurrentMediaTime()
                let wallDt = max(0, now - self.lastPlaybackWallTime)
                self.lastPlaybackWallTime = now

                if abs(self.videoPlaybackRate - 1.0) < 0.05, let hwClock = self.audioEngine.currentPlaybackSeconds {
                    self.videoPlayhead = hwClock
                } else {
                    self.videoPlayhead += wallDt * self.videoPlaybackRate
                }

                self.playbackTickCount += 1
                if self.playbackTickCount % 6 == 0 {
                    self.videoPipeline.prefetchAhead(
                        document: currentDoc,
                        project: self.project,
                        packageURL: self.packageURL,
                        from: self.videoPlayhead,
                        frameCount: 8,
                        rate: self.videoPlaybackRate,
                        useProxyMedia: self.useProxyMedia
                    )
                }

                let loopEnd = currentDoc.outPoint ?? currentDoc.durationSeconds
                let loopStart = currentDoc.inPoint ?? 0
                if self.videoPlaybackRate > 0 && self.videoPlayhead >= loopEnd {
                    if self.isVideoLoopEnabled {
                        self.videoPlayhead = loopStart
                        if abs(self.videoPlaybackRate - 1.0) < 0.05 {
                            self.audioEngine.playStream(
                                durationSeconds: currentDoc.durationSeconds,
                                sampleRate: 48000,
                                fromSeconds: loopStart,
                                chunkRenderer: { [projSnapshot = self.project, pkgSnapshot = self.packageURL] chunkStart, chunkDuration in
                                    TimelineAudioMixer.shared.renderVideoTimelineChunk(
                                        document: currentDoc,
                                        project: projSnapshot,
                                        packageURL: pkgSnapshot,
                                        startTime: chunkStart,
                                        chunkDuration: chunkDuration,
                                        sampleRate: 48000
                                    )
                                }
                            )
                        }
                    } else {
                        self.videoPlayhead = loopStart
                        self.isVideoPlaying = false
                        self.videoPlaybackRate = 1.0
                        self.playbackTimer?.invalidate()
                        self.audioEngine.stopPlayback()
                    }
                } else if self.videoPlaybackRate < 0 && self.videoPlayhead <= loopStart {
                    self.videoPlayhead = loopStart
                    self.isVideoPlaying = false
                    self.videoPlaybackRate = 1.0
                    self.playbackTimer?.invalidate()
                }
                self.refreshVideoPreview()
            }
        }
    }

    /// DaVinci / Premiere Pro style J / K / L multi-speed shuttle (`-4x, -2x, -1x, 0, 1x, 2x, 4x`).
    public func shuttleVideoRate(direction: Int) {
        if direction == 0 {
            if isVideoPlaying { toggleVideoPlayback() }
            return
        }
        let rates: [Double] = [-4.0, -2.0, -1.0, 1.0, 2.0, 4.0]
        if !isVideoPlaying {
            startVideoPlayback(rate: direction < 0 ? -1.0 : 1.0)
            return
        }
        if direction > 0 {
            let next = rates.first(where: { $0 > videoPlaybackRate + 0.1 }) ?? 4.0
            startVideoPlayback(rate: next)
        } else {
            let next = rates.reversed().first(where: { $0 < videoPlaybackRate - 0.1 }) ?? -4.0
            startVideoPlayback(rate: next)
        }
    }

    public func scrubVideo(to time: Double) {
        let maxDur = activeVideoDocument?.durationSeconds ?? 10
        videoPlayhead = max(0, min(maxDur, time))
        refreshVideoPreview()
    }

    public func importVideoOrAudioToTimelinePanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [
            .movie, .mpeg4Movie, .quickTimeMovie, .audio, .mp3, .wav, .aiff,
            UTType(filenameExtension: "mkv") ?? .movie,
            UTType(filenameExtension: "webm") ?? .movie,
            UTType(filenameExtension: "mxf") ?? .movie,
            UTType(filenameExtension: "flac") ?? .audio
        ]
        if panel.runModal() == .OK, let rawURL = panel.url {
            Task {
                do {
                    let url = FFmpegBridge.remuxToMP4IfNeeded(sourceURL: rawURL)
                    let pkg = try ensureTemporaryPackageIfNeeded()
                    let isAudioOnly = ["wav", "mp3", "m4a", "aiff", "flac", "caf", "ogg"].contains(url.pathExtension.lowercased())
                    let info = await VideoMediaStore.shared.probe(url: url)
                    var entry = try ProjectPackageStore().importAsset(from: url, mediaKind: isAudioOnly ? .audio : .video, into: pkg)
                    entry.durationSeconds = info.durationSeconds
                    let clip = VideoClip(
                        name: url.deletingPathExtension().lastPathComponent,
                        sourceKind: isAudioOnly ? .audioAsset(entry.id) : .videoAsset(entry.id),
                        startTime: videoPlayhead,
                        duration: max(1.0, info.durationSeconds)
                    )
                    mutateProject(actionKey: "video.importMedia") { proj in
                        proj.assets.append(entry)
                        let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
                        let targetKind: TimelineTrackKind = isAudioOnly ? .audio : .video
                        if let tIdx = proj.videoDocuments[docIdx].tracks.firstIndex(where: { $0.kind == targetKind }) {
                            proj.videoDocuments[docIdx].tracks[tIdx].clips.append(clip)
                        } else {
                            proj.videoDocuments[docIdx].tracks.append(TimelineTrack(name: targetKind.rawValue.capitalized, kind: targetKind, clips: [clip]))
                        }
                    }
                    selectedVideoClipID = clip.id
                } catch {
                    statusMessage = error.localizedDescription
                }
            }
        }
    }

    public func importSubtitleFilePanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "srt") ?? .plainText, UTType(filenameExtension: "vtt") ?? .plainText]
        if panel.runModal() == .OK, let url = panel.url, let content = try? String(contentsOf: url, encoding: .utf8) {
            let parsed = url.pathExtension.lowercased() == "vtt"
                ? SubtitleCodec.parseVTT(content)
                : SubtitleCodec.parseSRT(content)
            mutateProject(actionKey: "video.importSRT") { proj in
                let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
                proj.videoDocuments[docIdx].subtitles.append(contentsOf: parsed)
            }
        }
    }

    public func splitSelectedVideoClipAtPlayhead() {
        guard let clipID = selectedVideoClipID else { return }
        mutateProject(actionKey: "action.splitClip") { proj in
            let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            for tIdx in proj.videoDocuments[docIdx].tracks.indices {
                if let cIdx = proj.videoDocuments[docIdx].tracks[tIdx].clips.firstIndex(where: { $0.id == clipID }) {
                    let clip = proj.videoDocuments[docIdx].tracks[tIdx].clips[cIdx]
                    if videoPlayhead > clip.startTime + 0.1 && videoPlayhead < clip.startTime + clip.duration - 0.1 {
                        let firstDur = videoPlayhead - clip.startTime
                        let secondDur = clip.duration - firstDur
                        var left = clip
                        left.duration = firstDur
                        var right = clip
                        right.id = UUID()
                        right.name = "\(clip.name) (2)"
                        right.startTime = videoPlayhead
                        right.duration = secondDur
                        right.trimIn = clip.trimIn + firstDur * clip.speed
                        proj.videoDocuments[docIdx].tracks[tIdx].clips.remove(at: cIdx)
                        proj.videoDocuments[docIdx].tracks[tIdx].clips.insert(contentsOf: [left, right], at: cIdx)
                    }
                    break
                }
            }
        }
    }

    public func updateSelectedVideoClip(_ mutate: (inout VideoClip) -> Void) {
        guard let clipID = selectedVideoClipID else { return }
        mutateProject(actionKey: "menu.edit") { proj in
            let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            for tIdx in proj.videoDocuments[docIdx].tracks.indices {
                if let cIdx = proj.videoDocuments[docIdx].tracks[tIdx].clips.firstIndex(where: { $0.id == clipID }) {
                    mutate(&proj.videoDocuments[docIdx].tracks[tIdx].clips[cIdx])
                    return
                }
            }
        }
    }

    // MARK: - Cross-Modal Workflows

    public func sendActiveImageToVideoTimeline() {
        guard let imgDoc = activeImageDocument else { return }
        let clip = VideoClip(
            name: "\(imgDoc.name) (Comp)",
            sourceKind: .imageDocument(imgDoc.id),
            startTime: videoPlayhead,
            duration: 4.0,
            transitionIn: TransitionSpec(transitionID: "crossDissolve", duration: 0.4)
        )
        mutateProject(actionKey: "action.sendImageToVideo") { proj in
            if proj.videoDocuments.isEmpty { proj.videoDocuments.append(VideoDocument()) }
            let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            if let tIdx = proj.videoDocuments[docIdx].tracks.firstIndex(where: { $0.kind == .video }) {
                proj.videoDocuments[docIdx].tracks[tIdx].clips.append(clip)
            } else {
                proj.videoDocuments[docIdx].tracks.append(TimelineTrack(name: "V1", kind: .video, clips: [clip]))
            }
            proj.activeMode = .video
        }
        selectedVideoClipID = clip.id
    }

    public func sendActiveAudioToVideoTimeline() {
        guard let audioDoc = activeAudioDocument else { return }
        let clip = VideoClip(
            name: "\(audioDoc.name) (Mix)",
            sourceKind: .audioDocument(audioDoc.id),
            startTime: 0,
            duration: audioDoc.durationSeconds
        )
        mutateProject(actionKey: "action.sendAudioToVideo") { proj in
            if proj.videoDocuments.isEmpty { proj.videoDocuments.append(VideoDocument()) }
            let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            if let tIdx = proj.videoDocuments[docIdx].tracks.firstIndex(where: { $0.kind == .audio }) {
                proj.videoDocuments[docIdx].tracks[tIdx].clips.append(clip)
            } else {
                proj.videoDocuments[docIdx].tracks.append(TimelineTrack(name: "A1", kind: .audio, clips: [clip]))
            }
            proj.activeMode = .video
        }
        selectedVideoClipID = clip.id
    }

    public func captureVideoFrameToImageStudio() {
        guard let doc = activeVideoDocument,
              let cg = compositor.renderCGFrame(document: doc, project: project, packageURL: packageURL, at: videoPlayhead) else {
            return
        }
        do {
            let pkg = try ensureTemporaryPackageIfNeeded()
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("frame-\(UUID().uuidString).png")
            let rep = NSBitmapImageRep(cgImage: cg)
            if let data = rep.representation(using: .png, properties: [:]) {
                try data.write(to: tmp)
                let entry = try ProjectPackageStore().importAsset(from: tmp, mediaKind: .image, into: pkg)
                let newLayer = ImageLayer(name: "Video Frame @ \(String(format: "%.1fs", videoPlayhead))", kind: .raster, assetID: entry.id)
                mutateProject(actionKey: "action.captureFrameToImage") { proj in
                    proj.assets.append(entry)
                    let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
                    proj.imageDocuments[docIdx].layers.append(newLayer)
                    proj.activeMode = .image
                }
                selectedLayerID = newLayer.id
            }
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    // MARK: - Command Dispatch

    public func dispatchAction(_ actionID: String) {
        switch actionID {
        case "studio.switch.image": project.activeMode = .image
        case "studio.switch.audio": project.activeMode = .audio
        case "studio.switch.video": project.activeMode = .video; refreshVideoPreview()
        case "edit.undo": undo()
        case "edit.redo": redo()
        case "file.save": saveProject()
        case "file.export": showExportSheet = true
        case "image.addText": addTextLayer()
        case "image.addShape": addShapeLayer()
        case "image.add3D": add3DLayer()
        case "image.visionCutout": applyVisionCutoutToSelectedLayer()
        case "image.sendToVideo": sendActiveImageToVideoTimeline()
        case "audio.addTrack": addAudioTrack()
        case "audio.importAudio":
            project.activeMode = .audio
            importAudioFileToSelectedTrackPanel()
        case "audio.addMIDITrack", "audio.addMIDI": addMIDITrack()
        case "audio.generateTone": generateTestToneClip()
        case "audio.toggleRecord": toggleAudioRecording()
        case "audio.sendToVideo": sendActiveAudioToVideoTimeline()
        case "video.splitClip": splitSelectedVideoClipAtPlayhead()
        case "video.insertImageComp": sendActiveImageToVideoTimeline()
        case "video.insertAudioDoc": sendActiveAudioToVideoTimeline()
        case "video.captureFrameToImage": captureVideoFrameToImageStudio()
        case "app.toggleLanguage": l10n.toggleLanguage()
        case "app.openPlugins": showPluginManager = true
        case "app.cycleTheme": cycleAppearance()
        case "file.templates": showTemplateSheet = true
        case "view.beforeAfter": showBeforeAfter.toggle()
        case "ai.openCopilot": showAICopilot.toggle()
        case "ai.autoColor": runAIAutoColor()
        case "ai.removeSilence": runAIRemoveSilence()
        case "ai.detectBeats": runAIDetectBeats()
        case "ai.composeMusic": runAIComposeMusic(mood: .lofi)
        case "ai.autoCaptions": runAIAutoCaptions()
        case "ai.smartReframe": runAISmartReframe()
        case "persona.casual": applyPersona(.casual)
        case "persona.designer": applyPersona(.designer)
        case "persona.editor": applyPersona(.editor)
        case "persona.developer": applyPersona(.developer)
        case "app.showShortcuts": showShortcutsSheet.toggle()
        case "edit.duplicate":
            if project.activeMode == .image {
                duplicateSelectedLayer()
            } else if project.activeMode == .video {
                duplicateSelectedVideoClip()
            } else if let t = selectedAudioTrack {
                duplicateAudioTrack(id: t.id)
            }
        case "video.toggleSnap": isSnappingEnabled.toggle()
        case "video.addMarker": addMarkerAtPlayhead()
        case "view.toggleRulers": showRulers.toggle()
        case "layer.group": groupSelectedLayers()
        case "layer.ungroup": ungroupSelectedLayer()
        case "video.detachAudio": detachAudioFromSelectedVideoClip()
        case "audio.toggleMetronome": toggleAudioMetronome()
        case "image.importPSD": importPSDPanel()
        case "image.booleanUnion": applyVectorBoolean(.union)
        case "image.booleanSubtract": applyVectorBoolean(.subtract)
        case "image.booleanIntersect": applyVectorBoolean(.intersect)
        case "image.booleanExclude": applyVectorBoolean(.exclude)
        case "view.toggleHistory": showHistoryPanel.toggle()
        case "view.cmykProof": showCMYKSoftProof.toggle()
        case "video.markIn": markVideoInPoint()
        case "video.markOut": markVideoOutPoint()
        case "video.extractRange": extractVideoInOutRange()
        case "audio.quantizeMIDI": quantizeSelectedMIDITrack(gridBeats: 0.5)
        case "audio.addAUv3Insert":
            project.activeMode = .audio
            if let firstAU = pluginManager.discoveredAUv3.first {
                addAUv3InsertToSelectedTrack(firstAU)
            } else {
                showPluginManager = true
            }
        case "image.createComponent":
            project.activeMode = .image
            createComponentFromSelectedLayer()
        case "image.toggleTheme":
            toggleDesignTheme()
        case "image.exportPSD":
            project.activeMode = .image
            exportPSDPanel()
        case "image.contentAwareFill":
            project.activeMode = .image
            applyContentAwareFillToSelectedLayer()
        case "video.trackObject":
            project.activeMode = .video
            runVisionMotionTrackOnSelectedClip()
        case "video.makeCompoundClip":
            project.activeMode = .video
            createCompoundClipFromSelectedTrack()
        case "video.exportEDL":
            project.activeMode = .video
            exportEDLPanel()
        case "video.addTitle":
            project.activeMode = .video
            addVideoTextTitleClip()
        case "video.add3DClip":
            project.activeMode = .video
            addVideo3DClip()
        case "video.addAdjustmentClip":
            project.activeMode = .video
            addVideoAdjustmentClip()
        default: break
        }
    }

    // MARK: - Pro Layer, Audio & Timeline Manipulation

    public func duplicateSelectedLayer() {
        guard let layer = selectedLayer else { return }
        var copy = layer
        copy.id = UUID()
        copy.name = "\(layer.name) Copy"
        copy.transform.x += 24
        copy.transform.y -= 24
        mutateProject(actionKey: "common.duplicate") { proj in
            let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            proj.imageDocuments[docIdx].layers.append(copy)
        }
        selectedLayerID = copy.id
    }

    public func dragSelectedLayer(deltaCanvas: CGSize) {
        var ids = selectedLayerIDs
        if ids.isEmpty, let primary = selectedLayerID {
            ids.insert(primary)
        }
        guard !ids.isEmpty else { return }
        let primaryID = selectedLayerID ?? ids.first

        mutateWithoutRecording { proj in
            let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            guard docIdx < proj.imageDocuments.count else { return }

            let targetIndices = proj.imageDocuments[docIdx].layers.indices.filter { idx in
                let layer = proj.imageDocuments[docIdx].layers[idx]
                return ids.contains(layer.id) && !layer.isLocked
            }
            guard !targetIndices.isEmpty else { return }

            let primaryIdx = targetIndices.first(where: { proj.imageDocuments[docIdx].layers[$0].id == primaryID }) ?? targetIndices[0]
            var effDX = deltaCanvas.width
            var effDY = deltaCanvas.height

            let baseX = proj.imageDocuments[docIdx].layers[primaryIdx].transform.x
            let baseY = proj.imageDocuments[docIdx].layers[primaryIdx].transform.y
            let docW = Double(max(1, proj.imageDocuments[docIdx].width))
            let docH = Double(max(1, proj.imageDocuments[docIdx].height))
            let snapThresh = 10.0

            var snappedX = false
            var snappedY = false
            if abs(baseX + effDX) < snapThresh {
                effDX = -baseX
                snappedX = true
            } else if showRulers {
                let cx = docW * 0.5 + baseX + effDX
                for guide in proj.imageDocuments[docIdx].guides where !guide.isHorizontal {
                    if abs(cx - guide.position) < snapThresh {
                        effDX = (guide.position - docW * 0.5) - baseX
                        snappedX = true
                        break
                    }
                }
            }

            if abs(baseY + effDY) < snapThresh {
                effDY = -baseY
                snappedY = true
            } else if showRulers {
                let cyTopLeft = docH * 0.5 - (baseY + effDY)
                for guide in proj.imageDocuments[docIdx].guides where guide.isHorizontal {
                    if abs(cyTopLeft - guide.position) < snapThresh {
                        effDY = (docH * 0.5 - guide.position) - baseY
                        snappedY = true
                        break
                    }
                }
            }

            snapGuideX = snappedX
            snapGuideY = snappedY
            for idx in targetIndices {
                proj.imageDocuments[docIdx].layers[idx].transform.x += effDX
                proj.imageDocuments[docIdx].layers[idx].transform.y += effDY
            }
        }
    }

    public func nudgeSelectedLayers(dx: Double, dy: Double) {
        var ids = selectedLayerIDs
        if ids.isEmpty, let primary = selectedLayerID {
            ids.insert(primary)
        }
        guard !ids.isEmpty else { return }
        mutateProject(actionKey: "transform.section") { proj in
            let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            guard docIdx < proj.imageDocuments.count else { return }
            for idx in proj.imageDocuments[docIdx].layers.indices {
                let layer = proj.imageDocuments[docIdx].layers[idx]
                if ids.contains(layer.id) && !layer.isLocked {
                    proj.imageDocuments[docIdx].layers[idx].transform.x += dx
                    proj.imageDocuments[docIdx].layers[idx].transform.y += dy
                }
            }
        }
    }

    public func clearCanvasSnapGuides() {
        snapGuideX = false
        snapGuideY = false
    }

    public func moveVideoClipAcrossTracks(clipID: UUID, toTrackID: UUID, newStartTime: Double) {
        let playhead = videoPlayhead
        let snap = isSnappingEnabled
        mutateWithoutRecording { proj in
            let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            _ = TimelineMath.moveClipAcrossTracks(
                clipID: clipID,
                toTrackID: toTrackID,
                newStartTime: newStartTime,
                in: &proj.videoDocuments[docIdx],
                snappingEnabled: snap,
                playhead: playhead
            )
        }
    }

    // MARK: - Direct Canvas Hit-Testing, Handles, Paint & Keyframes

    public func hitTestAndSelectLayer(normalizedPoint: CGPoint) {
        guard let doc = activeImageDocument else { return }
        let canvasPt = CGPoint(
            x: normalizedPoint.x * CGFloat(doc.width),
            y: normalizedPoint.y * CGFloat(doc.height)
        )
        if let hitID = renderEngine.hitTestLayer(at: canvasPt, in: doc) {
            selectedLayerID = hitID
        }
    }

    public func selectedLayerNormalizedBounds() -> CGRect? {
        guard let doc = activeImageDocument, let layer = selectedLayer else { return nil }
        let rect = renderEngine.layerBounds(for: layer, in: doc)
        let w = max(1.0, CGFloat(doc.width))
        let h = max(1.0, CGFloat(doc.height))
        return CGRect(
            x: rect.minX / w,
            y: 1.0 - rect.maxY / h,
            width: rect.width / w,
            height: rect.height / h
        )
    }

    public func scaleSelectedLayer(deltaScale: Double) {
        guard let id = selectedLayerID else { return }
        mutateWithoutRecording { proj in
            updateLayerInProject(&proj, layerID: id) { layer in
                let next = max(0.1, min(4.0, layer.transform.scaleX + deltaScale))
                layer.transform.scaleX = next
                layer.transform.scaleY = next
                layer.transform.scaleZ = next
            }
        }
    }

    public func rotateSelectedLayer(deltaDegrees: Double) {
        guard let id = selectedLayerID else { return }
        mutateWithoutRecording { proj in
            updateLayerInProject(&proj, layerID: id) { layer in
                layer.transform.rotationZ += deltaDegrees
            }
        }
    }

    public func selectedUnionNormalizedBounds() -> CGRect? {
        guard let doc = activeImageDocument else { return nil }
        let ids = selectedLayerIDs.count > 1 ? selectedLayerIDs : (selectedLayerID.map { Set([$0]) } ?? [])
        guard let rect = renderEngine.unionLayerBounds(for: ids, in: doc) else { return nil }
        let w = max(1.0, CGFloat(doc.width))
        let h = max(1.0, CGFloat(doc.height))
        return CGRect(
            x: rect.minX / w,
            y: 1.0 - rect.maxY / h,
            width: rect.width / w,
            height: rect.height / h
        )
    }

    public func scaleSelectedLayersBatch(deltaScale: Double) {
        let ids = selectedLayerIDs.count > 1 ? selectedLayerIDs : (selectedLayerID.map { Set([$0]) } ?? [])
        guard !ids.isEmpty else { return }
        mutateWithoutRecording { proj in
            let dIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            for idx in proj.imageDocuments[dIdx].layers.indices where ids.contains(proj.imageDocuments[dIdx].layers[idx].id) && !proj.imageDocuments[dIdx].layers[idx].isLocked {
                let next = max(0.1, min(4.0, proj.imageDocuments[dIdx].layers[idx].transform.scaleX + deltaScale))
                proj.imageDocuments[dIdx].layers[idx].transform.scaleX = next
                proj.imageDocuments[dIdx].layers[idx].transform.scaleY = next
            }
        }
    }

    public func rotateSelectedLayersBatch(deltaDegrees: Double) {
        let ids = selectedLayerIDs.count > 1 ? selectedLayerIDs : (selectedLayerID.map { Set([$0]) } ?? [])
        guard !ids.isEmpty else { return }
        mutateWithoutRecording { proj in
            let dIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            for idx in proj.imageDocuments[dIdx].layers.indices where ids.contains(proj.imageDocuments[dIdx].layers[idx].id) && !proj.imageDocuments[dIdx].layers[idx].isLocked {
                proj.imageDocuments[dIdx].layers[idx].transform.rotationZ += deltaDegrees
            }
        }
    }

    public func beginPaintStroke(normalizedPoint: CGPoint, pressure: Double = 1.0, optionDown: Bool = false) {
        if activeImageTool == .marquee {
            let topY = 1.0 - normalizedPoint.y
            marqueeOriginTopLeft = CGPoint(x: normalizedPoint.x, y: topY)
            activeSelectionRect = Rect2D(x: normalizedPoint.x, y: topY, width: 0.01, height: 0.01)
            activeSelectionPolygon = []
            return
        }
        if activeImageTool == .lasso {
            let topY = 1.0 - normalizedPoint.y
            activeLassoPoints = [CurvePoint(x: normalizedPoint.x, y: topY)]
            activeSelectionRect = nil
            activeSelectionPolygon = []
            return
        }
        if activeImageTool == .liquify {
            let pt = CGPoint(x: normalizedPoint.x, y: 1.0 - normalizedPoint.y)
            liquifyOrigin = pt
            liquifyCurrent = pt
            return
        }
        if activeImageTool == .cloneStamp && optionDown {
            cloneSourcePoint = normalizedPoint
            statusMessage = l10n.t("clone.sourceSet")
            return
        }
        guard let id = selectedLayerID else { return }
        if activeImageTool == .maskBrush {
            isMaskPainting = true
            beginInteractiveEdit(actionKey: "tool.maskBrush")
            mutateWithoutRecording { proj in
                updateLayerInProject(&proj, layerID: id) { layer in
                    layer.mask.kind = .brush
                    layer.mask.brushPoints.append(
                        BrushStrokePoint(x: normalizedPoint.x, y: normalizedPoint.y, radius: brushSize * 0.5, pressure: pressure)
                    )
                }
            }
            return
        }
        isMaskPainting = false
        let mode: PaintStrokeMode
        let actionKey: String
        switch activeImageTool {
        case .eraser: mode = .eraser; actionKey = "tool.eraser"
        case .cloneStamp: mode = .cloneStamp; actionKey = "tool.cloneStamp"
        case .spotHeal: mode = .spotHeal; actionKey = "tool.spotHeal"
        case .dodge: mode = .dodge; actionKey = "tool.dodge"
        case .burn: mode = .burn; actionKey = "tool.burn"
        default: mode = .brush; actionKey = "tool.brush"
        }

        let sourcePt = cloneSourcePoint ?? CGPoint(x: max(0, normalizedPoint.x - 0.08), y: normalizedPoint.y)
        let offsetX = sourcePt.x - normalizedPoint.x
        let offsetY = sourcePt.y - normalizedPoint.y

        beginInteractiveEdit(actionKey: actionKey)
        let stroke = PaintStroke(
            points: [BrushStrokePoint(x: normalizedPoint.x, y: normalizedPoint.y, radius: brushSize * 0.5, pressure: pressure)],
            color: brushColor,
            size: brushSize,
            hardness: brushHardness,
            opacity: 1.0,
            isEraser: mode == .eraser,
            mode: mode,
            sourceOffsetX: offsetX,
            sourceOffsetY: offsetY
        )
        activePaintStrokeID = stroke.id
        mutateWithoutRecording { proj in
            updateLayerInProject(&proj, layerID: id) { layer in
                layer.paintStrokes.append(stroke)
            }
        }
    }

    public func appendPaintPoint(normalizedPoint: CGPoint, pressure: Double = 1.0) {
        if activeImageTool == .marquee, let origin = marqueeOriginTopLeft {
            let curY = 1.0 - normalizedPoint.y
            let minX = max(0, min(origin.x, normalizedPoint.x))
            let maxX = min(1, max(origin.x, normalizedPoint.x))
            let minY = max(0, min(origin.y, curY))
            let maxY = min(1, max(origin.y, curY))
            activeSelectionRect = Rect2D(x: minX, y: minY, width: max(0.01, maxX - minX), height: max(0.01, maxY - minY))
            return
        }
        if activeImageTool == .lasso {
            let topY = 1.0 - normalizedPoint.y
            activeLassoPoints.append(CurvePoint(x: normalizedPoint.x, y: topY))
            return
        }
        if activeImageTool == .liquify {
            liquifyCurrent = CGPoint(x: normalizedPoint.x, y: 1.0 - normalizedPoint.y)
            return
        }
        guard let id = selectedLayerID else { return }
        if isMaskPainting {
            mutateWithoutRecording { proj in
                updateLayerInProject(&proj, layerID: id) { layer in
                    layer.mask.brushPoints.append(
                        BrushStrokePoint(x: normalizedPoint.x, y: normalizedPoint.y, radius: brushSize * 0.5, pressure: pressure)
                    )
                }
            }
            return
        }
        guard let strokeID = activePaintStrokeID else { return }
        mutateWithoutRecording { proj in
            updateLayerInProject(&proj, layerID: id) { layer in
                if let idx = layer.paintStrokes.firstIndex(where: { $0.id == strokeID }) {
                    layer.paintStrokes[idx].points.append(
                        BrushStrokePoint(x: normalizedPoint.x, y: normalizedPoint.y, radius: brushSize * 0.5, pressure: pressure)
                    )
                }
            }
        }
    }

    public func endPaintStroke() {
        if activeImageTool == .marquee {
            marqueeOriginTopLeft = nil
            return
        }
        if activeImageTool == .lasso {
            if activeLassoPoints.count >= 3 {
                let xs = activeLassoPoints.map(\.x)
                let ys = activeLassoPoints.map(\.y)
                let minX = xs.min() ?? 0, maxX = xs.max() ?? 1
                let minY = ys.min() ?? 0, maxY = ys.max() ?? 1
                activeSelectionRect = Rect2D(x: minX, y: minY, width: max(0.01, maxX - minX), height: max(0.01, maxY - minY))
                activeSelectionPolygon = activeLassoPoints
            }
            activeLassoPoints = []
            return
        }
        if activeImageTool == .liquify {
            if let origin = liquifyOrigin {
                let endPt = liquifyCurrent ?? origin
                applyLiquifyStroke(
                    normalizedCenter: origin,
                    delta: CGSize(width: endPt.x - origin.x, height: endPt.y - origin.y)
                )
            }
            liquifyOrigin = nil
            liquifyCurrent = nil
            return
        }
        isMaskPainting = false
        activePaintStrokeID = nil
        commitInteractiveEdit()
    }

    public func distributeSelectedLayers(horizontal: Bool) {
        guard selectedLayerIDs.count >= 3 else { return }
        let ids = selectedLayerIDs
        mutateProject(actionKey: horizontal ? "align.distributeH" : "align.distributeV") { proj in
            let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            guard docIdx < proj.imageDocuments.count else { return }
            ImageMath.distributeLayers(ids: ids, horizontal: horizontal, in: &proj.imageDocuments[docIdx])
        }
    }

    public func applyMaskFromSelection(inverted: Bool = false) {
        guard let id = selectedLayerID, let sel = activeSelectionRect else { return }
        let poly = activeSelectionPolygon
        let bottomLeftRect = Rect2D(
            x: sel.x,
            y: max(0, 1.0 - (sel.y + sel.height)),
            width: sel.width,
            height: sel.height
        )
        mutateProject(actionKey: "selection.mask") { proj in
            updateLayerInProject(&proj, layerID: id) { layer in
                if poly.count >= 3 {
                    layer.mask.kind = .polygon
                    layer.mask.polygonPoints = poly
                } else {
                    layer.mask.kind = .rectangle
                    layer.mask.bounds = bottomLeftRect
                }
                layer.mask.inverted = inverted
            }
        }
        activeSelectionRect = nil
        activeSelectionPolygon = []
    }

    public func applyMagicWandSelection(normalizedPoint: CGPoint) {
        guard let doc = activeImageDocument,
              let res = renderEngine.magicWandSelection(
                atNormalizedPoint: normalizedPoint,
                tolerance: magicWandTolerance,
                in: doc,
                project: project,
                packageURL: packageURL,
                time: videoPlayhead
              ) else { return }
        activeSelectionRect = res.rect
        activeSelectionPolygon = res.contour
    }

    public func applyVectorBoolean(_ op: VectorBooleanOp) {
        guard let doc = activeImageDocument else { return }
        let shapes = doc.layers.filter { selectedLayerIDs.contains($0.id) && $0.kind == .shape }
        guard shapes.count >= 2 else { return }
        let layerA = shapes[0], layerB = shapes[1]
        guard let combinedSpec = VectorBooleanEngine.combine(
            layerA: layerA,
            layerB: layerB,
            operation: op,
            canvasSize: CGSize(width: doc.width, height: doc.height)
        ) else { return }

        let mergedLayer = ImageLayer(
            name: "\(layerA.name) \(op.rawValue.capitalized)",
            kind: .shape,
            shapeSpec: combinedSpec,
            opacity: layerA.opacity,
            blendMode: layerA.blendMode
        )
        mutateProject(actionKey: op.localizationKey) { proj in
            let dIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            proj.imageDocuments[dIdx].layers.removeAll { $0.id == layerA.id || $0.id == layerB.id }
            proj.imageDocuments[dIdx].layers.append(mergedLayer)
        }
        selectedLayerID = mergedLayer.id
        selectedLayerIDs = [mergedLayer.id]
    }

    public func movePenAnchorPoint(index: Int, to normalizedPoint: CGPoint) {
        guard let id = selectedLayerID else { return }
        let nx = max(0, min(1, Double(normalizedPoint.x)))
        let ny = max(0, min(1, Double(normalizedPoint.y)))
        mutateWithoutRecording { proj in
            updateLayerInProject(&proj, layerID: id) { layer in
                guard var spec = layer.shapeSpec, index >= 0 && index < spec.pathPoints.count else { return }
                let dx = nx - spec.pathPoints[index].anchorX
                let dy = ny - spec.pathPoints[index].anchorY
                spec.pathPoints[index].anchorX = nx
                spec.pathPoints[index].anchorY = ny
                spec.pathPoints[index].inX += dx
                spec.pathPoints[index].inY += dy
                spec.pathPoints[index].outX += dx
                spec.pathPoints[index].outY += dy
                layer.shapeSpec = spec
            }
        }
    }

    public func movePenHandle(index: Int, isOut: Bool, to normalizedPoint: CGPoint) {
        guard let id = selectedLayerID else { return }
        let nx = max(0, min(1, Double(normalizedPoint.x)))
        let ny = max(0, min(1, Double(normalizedPoint.y)))
        mutateWithoutRecording { proj in
            updateLayerInProject(&proj, layerID: id) { layer in
                guard var spec = layer.shapeSpec, index >= 0 && index < spec.pathPoints.count else { return }
                if isOut {
                    spec.pathPoints[index].outX = nx
                    spec.pathPoints[index].outY = ny
                } else {
                    spec.pathPoints[index].inX = nx
                    spec.pathPoints[index].inY = ny
                }
                layer.shapeSpec = spec
            }
        }
    }

    public func jumpToHistory(undoIndex: Int) {
        if let restored = history.jumpTo(undoIndex: undoIndex) {
            project = restored
            imageRenderVersion += 1
            refreshVideoPreview()
            refreshAudioWaveforms()
            refreshHistogram()
        }
    }

    public func jumpToRedoHistory(redoIndex: Int) {
        if let restored = history.jumpToRedo(index: redoIndex) {
            project = restored
            imageRenderVersion += 1
            refreshVideoPreview()
            refreshAudioWaveforms()
            refreshHistogram()
        }
    }

    public func importPSDPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "psd") ?? .data]
        if panel.runModal() == .OK, let url = panel.url {
            importPSD(from: url)
        }
    }

    public func importPSD(from url: URL) {
        do {
            let pkg = try ensureTemporaryPackageIfNeeded()
            let (doc, assets) = try PSDImporter.importPSD(from: url, into: pkg)
            mutateProject(actionKey: "action.importPSD") { proj in
                proj.assets.append(contentsOf: assets)
                proj.imageDocuments.append(doc)
                proj.activeImageDocID = doc.id
                proj.activeMode = .image
            }
            selectedLayerID = doc.layers.last?.id
            statusMessage = "Imported PSD: \(doc.layers.count) layers"
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    public func cropToSelection() {
        guard let sel = activeSelectionRect else { return }
        mutateProject(actionKey: "selection.crop") { proj in
            let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            guard docIdx < proj.imageDocuments.count else { return }
            ImageMath.cropDocument(&proj.imageDocuments[docIdx], toNormalizedRect: sel)
        }
        activeSelectionRect = nil
        activeImageTool = .select
        canvasPan = .zero
    }

    public func addPenAnchorPoint(normalizedPoint: CGPoint) {
        let newPt = VectorPathPoint(
            anchorX: normalizedPoint.x,
            anchorY: normalizedPoint.y,
            inX: max(0, normalizedPoint.x - 0.04),
            inY: normalizedPoint.y,
            outX: min(1, normalizedPoint.x + 0.04),
            outY: normalizedPoint.y
        )
        if let penID = activePenLayerID,
           activeImageDocument?.layers.contains(where: { $0.id == penID }) == true {
            mutateProject(actionKey: "tool.pen") { proj in
                updateLayerInProject(&proj, layerID: penID) { layer in
                    var spec = layer.shapeSpec ?? ShapeSpec(kind: .bezierPath, fillColor: brushColor, strokeColor: .white, strokeWidth: 4, isClosedPath: false)
                    spec.pathPoints.append(newPt)
                    layer.shapeSpec = spec
                }
            }
            selectedLayerID = penID
        } else {
            let layer = ImageLayer(
                name: "Vector Path",
                kind: .shape,
                shapeSpec: ShapeSpec(
                    kind: .bezierPath,
                    fillColor: brushColor,
                    strokeColor: .white,
                    strokeWidth: 4,
                    pathPoints: [newPt],
                    isClosedPath: false
                )
            )
            mutateProject(actionKey: "tool.pen") { proj in
                let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
                proj.imageDocuments[docIdx].layers.append(layer)
            }
            activePenLayerID = layer.id
            selectedLayerID = layer.id
        }
    }

    public func finishPenPath(closed: Bool) {
        guard let penID = activePenLayerID ?? selectedLayerID else {
            activePenLayerID = nil
            activeImageTool = .select
            return
        }
        mutateProject(actionKey: "pen.finish") { proj in
            updateLayerInProject(&proj, layerID: penID) { layer in
                if var spec = layer.shapeSpec, spec.kind == .bezierPath {
                    spec.isClosedPath = closed
                    layer.shapeSpec = spec
                }
            }
        }
        activePenLayerID = nil
        activeImageTool = .select
    }

    public func applyColorToken(_ token: ColorToken) {
        brushColor = token.color
        guard let id = selectedLayerID else { return }
        mutateProject(actionKey: "tokens.section") { proj in
            updateLayerInProject(&proj, layerID: id) { layer in
                switch layer.kind {
                case .shape:
                    layer.shapeSpec?.fillColor = token.color
                case .text:
                    layer.textSpec?.color = token.color
                case .model3D:
                    layer.model3DSpec?.tintColor = token.color
                default:
                    break
                }
            }
        }
    }

    public func addCurrentColorAsToken() {
        let count = project.designTokens.colors.count + 1
        let token = ColorToken(name: "Token \(count)", color: brushColor)
        mutateProject(actionKey: "tokens.section") { proj in
            proj.designTokens.colors.append(token)
        }
    }

    public func copyLayerHandoffCode(swiftUI: Bool) {
        guard let layer = selectedLayer else { return }
        let code = swiftUI
            ? DesignHandoffGenerator.swiftUISnippet(for: layer)
            : DesignHandoffGenerator.cssSnippet(for: layer)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
        statusMessage = swiftUI ? "Copied SwiftUI snippet" : "Copied CSS snippet"
    }

    public func applySpeedRampPreset(_ preset: SpeedRampPreset) {
        guard let clip = selectedVideoClip else { return }
        let ramp = ClipSpeedMath.presetRamp(kind: preset, duration: clip.duration)
        mutateProject(actionKey: "video.speedRamp") { proj in
            let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            for tIdx in proj.videoDocuments[docIdx].tracks.indices {
                if let cIdx = proj.videoDocuments[docIdx].tracks[tIdx].clips.firstIndex(where: { $0.id == clip.id }) {
                    proj.videoDocuments[docIdx].tracks[tIdx].clips[cIdx].speedRamp = ramp
                    return
                }
            }
        }
    }

    public func insertFreezeFrameAtPlayhead() {
        guard let doc = activeVideoDocument,
              let cg = compositor.renderCGFrame(document: doc, project: project, packageURL: packageURL, at: videoPlayhead, useProxyMedia: false),
              let pkg = try? ensureTemporaryPackageIfNeeded() else { return }
        let tempPNG = FileManager.default.temporaryDirectory.appendingPathComponent("freeze-\(UUID().uuidString).png")
        let rep = NSBitmapImageRep(cgImage: cg)
        guard let data = rep.representation(using: .png, properties: [:]) else { return }
        do {
            try data.write(to: tempPNG, options: .atomic)
            let entry = try ProjectPackageStore().importAsset(from: tempPNG, mediaKind: .image, into: pkg)
            try? FileManager.default.removeItem(at: tempPNG)
            let imgDoc = ImageDocument(
                name: String(format: "Freeze %.1fs", videoPlayhead),
                width: doc.width,
                height: doc.height,
                layers: [ImageLayer(name: "Frozen Frame", kind: .raster, assetID: entry.id)]
            )
            let freezeClip = VideoClip(
                name: "Freeze Frame",
                sourceKind: .imageDocument(imgDoc.id),
                startTime: videoPlayhead,
                duration: 2.0
            )
            mutateProject(actionKey: "video.freezeFrame") { proj in
                proj.assets.append(entry)
                proj.imageDocuments.append(imgDoc)
                let vDocIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
                if let tIdx = proj.videoDocuments[vDocIdx].tracks.firstIndex(where: { $0.kind == .video && !$0.isLocked }) {
                    proj.videoDocuments[vDocIdx].tracks[tIdx].clips.append(freezeClip)
                }
            }
            selectedVideoClipID = freezeClip.id
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    public func runAIAutoDuckMusic() {
        guard let doc = activeAudioDocument, doc.tracks.count >= 2 else { return }
        guard let voiceTrack = doc.tracks.first(where: { $0.kind == .audio && !$0.clips.isEmpty }) else {
            statusMessage = "Import speech audio clip to auto-duck music"
            return
        }
        guard let musicTrack = doc.tracks.first(where: { $0.id != voiceTrack.id && (!$0.clips.isEmpty || !$0.midiNotes.isEmpty) }) else {
            return
        }
        guard let pkg = packageURL else { return }
        let store = ProjectPackageStore()
        let sr = 22050.0
        let totalSamples = max(1, Int(ceil(doc.durationSeconds * sr)))
        var voiceBuf = [Float](repeating: 0, count: totalSamples)
        for clip in voiceTrack.clips {
            guard let asset = project.asset(id: clip.assetID) else { continue }
            let url = store.resolveAssetURL(asset, in: pkg)
            guard let samples = audioEngine.readStereoSamples(from: url, targetSampleRate: sr) else { continue }
            let startIdx = max(0, Int(clip.startTime * sr))
            let trimIdx = max(0, Int(clip.trimIn * sr))
            let len = Int(clip.duration * sr)
            for i in 0..<len {
                let dst = startIdx + i
                let src = trimIdx + i
                if dst >= totalSamples || src >= samples.left.count { break }
                voiceBuf[dst] += samples.left[src]
            }
        }
        let duckKeys = AudioDuckingEngine.computeDuckingKeyframes(voiceSamples: voiceBuf, sampleRate: sr)
        guard !duckKeys.isEmpty else { return }
        mutateProject(actionKey: "ai.autoDuck") { proj in
            let dIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
            if let tIdx = proj.audioDocuments[dIdx].tracks.firstIndex(where: { $0.id == musicTrack.id }) {
                proj.audioDocuments[dIdx].tracks[tIdx].volumeAutomation = duckKeys
            }
        }
        showAudioAutomation = true
        statusMessage = "Applied \(duckKeys.count) auto-ducking keyframes"
    }

    public func sampleCanvasColor(atNormalizedPoint pt: CGPoint) {
        guard let doc = activeImageDocument,
              let color = renderEngine.sampleColor(atNormalizedPoint: pt, in: doc, project: project, packageURL: packageURL, time: videoPlayhead) else {
            return
        }
        brushColor = color
        let r = Int((color.r * 255).rounded())
        let g = Int((color.g * 255).rounded())
        let b = Int((color.b * 255).rounded())
        statusMessage = String(format: "Sampled #%02X%02X%02X", r, g, b)
    }

    public func flipSelectedLayer(horizontal: Bool) {
        guard let id = selectedLayerID else { return }
        mutateProject(actionKey: horizontal ? "action.flipH" : "action.flipV") { proj in
            updateLayerInProject(&proj, layerID: id) { layer in
                if horizontal {
                    layer.transform.scaleX *= -1
                } else {
                    layer.transform.scaleY *= -1
                }
            }
        }
    }

    public func clearSelectedLayerPaintStrokes() {
        guard let id = selectedLayerID else { return }
        mutateProject(actionKey: "action.clearPaint") { proj in
            updateLayerInProject(&proj, layerID: id) { layer in
                layer.paintStrokes.removeAll()
                if layer.mask.kind == .brush {
                    layer.mask.brushPoints.removeAll()
                    layer.mask.kind = .none
                }
            }
        }
    }

    public func flattenVisibleLayers() {
        guard let doc = activeImageDocument,
              let cg = renderEngine.renderCGImage(document: doc, project: project, packageURL: packageURL, time: videoPlayhead),
              let pkg = try? ensureTemporaryPackageIfNeeded() else { return }
        let tempPNG = FileManager.default.temporaryDirectory.appendingPathComponent("flattened-\(UUID().uuidString).png")
        let rep = NSBitmapImageRep(cgImage: cg)
        guard let pngData = rep.representation(using: .png, properties: [:]) else { return }
        do {
            try pngData.write(to: tempPNG, options: .atomic)
            let entry = try ProjectPackageStore().importAsset(from: tempPNG, mediaKind: .image, into: pkg)
            try? FileManager.default.removeItem(at: tempPNG)
            let flatLayer = ImageLayer(name: "Flattened Image", kind: .raster, assetID: entry.id)
            mutateProject(actionKey: "action.flattenVisible") { proj in
                proj.assets.append(entry)
                let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
                let hiddenLayers = proj.imageDocuments[docIdx].layers.filter { !$0.isVisible }
                proj.imageDocuments[docIdx].layers = hiddenLayers + [flatLayer]
            }
            selectedLayerID = flatLayer.id
            selectedLayerIDs = [flatLayer.id]
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    public func applyCanvasCrop() {
        let targetRect = cropRect
        mutateProject(actionKey: "tool.crop") { proj in
            let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            guard docIdx < proj.imageDocuments.count else { return }
            ImageMath.cropDocument(&proj.imageDocuments[docIdx], toNormalizedRect: targetRect)
        }
        cropRect = Rect2D(x: 0.1, y: 0.1, width: 0.8, height: 0.8)
        activeImageTool = .select
        canvasPan = .zero
    }

    public func alignSelectedLayers(_ alignment: LayerAlignment) {
        var ids = selectedLayerIDs
        if ids.isEmpty, let primary = selectedLayerID {
            ids.insert(primary)
        }
        guard !ids.isEmpty else { return }
        mutateProject(actionKey: alignment.localizationKey) { proj in
            let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            guard docIdx < proj.imageDocuments.count else { return }
            ImageMath.alignLayers(ids: ids, alignment: alignment, in: &proj.imageDocuments[docIdx])
        }
    }

    // MARK: - Rulers, Guides, Layer Grouping, Detach Audio & DAW Polish (v1.1.0)

    public func addCanvasGuide(horizontal: Bool, position: Double? = nil) {
        guard let doc = activeImageDocument else { return }
        let pos = position ?? (horizontal ? Double(doc.height) * 0.5 : Double(doc.width) * 0.5)
        let clamped = max(0, min(horizontal ? Double(doc.height) : Double(doc.width), pos))
        let guide = CanvasGuide(isHorizontal: horizontal, position: clamped)
        showRulers = true
        mutateProject(actionKey: horizontal ? "action.addGuideH" : "action.addGuideV") { proj in
            let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            guard docIdx < proj.imageDocuments.count else { return }
            proj.imageDocuments[docIdx].guides.append(guide)
        }
    }

    public func updateCanvasGuide(id: UUID, position: Double) {
        mutateWithoutRecording { proj in
            let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            guard docIdx < proj.imageDocuments.count,
                  let gIdx = proj.imageDocuments[docIdx].guides.firstIndex(where: { $0.id == id }) else { return }
            let isH = proj.imageDocuments[docIdx].guides[gIdx].isHorizontal
            let limit = Double(isH ? proj.imageDocuments[docIdx].height : proj.imageDocuments[docIdx].width)
            proj.imageDocuments[docIdx].guides[gIdx].position = max(0, min(limit, position))
        }
    }

    public func removeCanvasGuide(id: UUID) {
        mutateProject(actionKey: "action.clearGuides") { proj in
            let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            guard docIdx < proj.imageDocuments.count else { return }
            proj.imageDocuments[docIdx].guides.removeAll { $0.id == id }
        }
    }

    public func clearCanvasGuides() {
        mutateProject(actionKey: "action.clearGuides") { proj in
            let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            guard docIdx < proj.imageDocuments.count else { return }
            proj.imageDocuments[docIdx].guides.removeAll()
        }
    }

    public func groupSelectedLayers() {
        var ids = selectedLayerIDs
        if ids.isEmpty, let primary = selectedLayerID {
            ids.insert(primary)
        }
        guard !ids.isEmpty else { return }
        var createdGroupID: UUID?
        mutateProject(actionKey: "action.groupLayers") { proj in
            let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            guard docIdx < proj.imageDocuments.count else { return }
            createdGroupID = ImageMath.groupLayers(ids: ids, groupName: l10n.t("layer.kind.group"), in: &proj.imageDocuments[docIdx])
        }
        if let createdGroupID {
            selectedLayerID = createdGroupID
            selectedLayerIDs = [createdGroupID]
        }
    }

    public func ungroupSelectedLayer() {
        guard let targetID = selectedLayerID, selectedLayer?.kind == .group else { return }
        var restoredIDs: [UUID] = []
        mutateProject(actionKey: "action.ungroupLayers") { proj in
            let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            guard docIdx < proj.imageDocuments.count else { return }
            restoredIDs = ImageMath.ungroupLayer(id: targetID, in: &proj.imageDocuments[docIdx])
        }
        if !restoredIDs.isEmpty {
            selectedLayerID = restoredIDs.last
            selectedLayerIDs = Set(restoredIDs)
        }
    }

    public func detachAudioFromSelectedVideoClip() {
        guard let clip = selectedVideoClip,
              case .videoAsset(let assetID) = clip.sourceKind else {
            return
        }
        let audioClip = VideoClip(
            name: "\(clip.name) (Audio)",
            sourceKind: .audioAsset(assetID),
            startTime: clip.startTime,
            duration: clip.duration,
            trimIn: clip.trimIn,
            speed: clip.speed,
            isReversed: clip.isReversed,
            audioGainDB: clip.audioGainDB
        )
        mutateProject(actionKey: "video.detachAudio") { proj in
            let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            guard docIdx < proj.videoDocuments.count else { return }
            // Mute the source video clip's embedded audio so audio isn't doubled
            for tIdx in proj.videoDocuments[docIdx].tracks.indices {
                if let cIdx = proj.videoDocuments[docIdx].tracks[tIdx].clips.firstIndex(where: { $0.id == clip.id }) {
                    proj.videoDocuments[docIdx].tracks[tIdx].clips[cIdx].audioGainDB = -60
                }
            }
            if let aIdx = proj.videoDocuments[docIdx].tracks.firstIndex(where: { $0.kind == .audio && !$0.isLocked }) {
                proj.videoDocuments[docIdx].tracks[aIdx].clips.append(audioClip)
            } else {
                proj.videoDocuments[docIdx].tracks.append(TimelineTrack(name: "A1", kind: .audio, clips: [audioClip]))
            }
        }
        selectedVideoClipID = audioClip.id
        selectedVideoClipIDs = [audioClip.id]
        statusMessage = "\(l10n.t("video.detachAudio")): \(audioClip.name)"
    }

    public func toggleAudioMetronome() {
        mutateProject(actionKey: "audio.metronome") { proj in
            let idx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
            guard idx < proj.audioDocuments.count else { return }
            proj.audioDocuments[idx].metronomeEnabled.toggle()
        }
    }

    public func setMIDINoteVelocity(trackID: UUID, noteID: UUID, velocity: Int) {
        let clamped = max(1, min(127, velocity))
        mutateWithoutRecording { proj in
            let dIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
            guard dIdx < proj.audioDocuments.count,
                  let tIdx = proj.audioDocuments[dIdx].tracks.firstIndex(where: { $0.id == trackID }),
                  let nIdx = proj.audioDocuments[dIdx].tracks[tIdx].midiNotes.firstIndex(where: { $0.id == noteID }) else {
                return
            }
            proj.audioDocuments[dIdx].tracks[tIdx].midiNotes[nIdx].velocity = clamped
        }
    }

    public func batchShiftSelectedClips(deltaSeconds: Double) {
        var ids = selectedVideoClipIDs
        if ids.isEmpty, let primary = selectedVideoClipID {
            ids.insert(primary)
        }
        guard !ids.isEmpty else { return }
        mutateProject(actionKey: "menu.edit") { proj in
            let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            guard docIdx < proj.videoDocuments.count else { return }
            _ = TimelineMath.shiftClips(ids: ids, deltaSeconds: deltaSeconds, in: &proj.videoDocuments[docIdx])
        }
    }

    public func toggleKeyframe(property: KeyframeProperty) {
        guard let clip = selectedVideoClip else { return }
        let localTime = max(0, min(clip.duration, videoPlayhead - clip.startTime))
        mutateProject(actionKey: "keyframe.section") { proj in
            let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            for tIdx in proj.videoDocuments[docIdx].tracks.indices {
                if let cIdx = proj.videoDocuments[docIdx].tracks[tIdx].clips.firstIndex(where: { $0.id == clip.id }) {
                    var list = proj.videoDocuments[docIdx].tracks[tIdx].clips[cIdx].keyframes.keyframeList(for: property)
                    if KeyframeEvaluator.hasKeyframe(near: localTime, in: list) {
                        KeyframeEvaluator.remove(near: localTime, in: &list)
                    } else {
                        let currentVal: Double
                        switch property {
                        case .positionX: currentVal = KeyframeEvaluator.evaluate(list, at: localTime, fallback: clip.transform.x)
                        case .positionY: currentVal = KeyframeEvaluator.evaluate(list, at: localTime, fallback: clip.transform.y)
                        case .scale: currentVal = KeyframeEvaluator.evaluate(list, at: localTime, fallback: clip.transform.scaleX)
                        case .rotationZ: currentVal = KeyframeEvaluator.evaluate(list, at: localTime, fallback: clip.transform.rotationZ)
                        case .opacity: currentVal = KeyframeEvaluator.evaluate(list, at: localTime, fallback: clip.opacity)
                        }
                        KeyframeEvaluator.upsert(value: currentVal, at: localTime, in: &list)
                    }
                    proj.videoDocuments[docIdx].tracks[tIdx].clips[cIdx].keyframes.setKeyframeList(list, for: property)
                    return
                }
            }
        }
    }

    public func moveVideoClipKeyframe(clipID: UUID, fromTime: Double, toTime: Double) {
        mutateWithoutRecording { proj in
            let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            for tIdx in proj.videoDocuments[docIdx].tracks.indices {
                if let cIdx = proj.videoDocuments[docIdx].tracks[tIdx].clips.firstIndex(where: { $0.id == clipID }) {
                    let dur = proj.videoDocuments[docIdx].tracks[tIdx].clips[cIdx].duration
                    _ = proj.videoDocuments[docIdx].tracks[tIdx].clips[cIdx].keyframes.moveAllKeyframes(
                        near: fromTime,
                        to: toTime,
                        maxDuration: dur
                    )
                    return
                }
            }
        }
    }

    public func setSelectedClipKeyframeEasing(property: KeyframeProperty, preset: EasingPreset) {
        guard let clip = selectedVideoClip else { return }
        let localTime = max(0, min(clip.duration, videoPlayhead - clip.startTime))
        mutateProject(actionKey: "keyframe.curve") { proj in
            let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            for tIdx in proj.videoDocuments[docIdx].tracks.indices {
                if let cIdx = proj.videoDocuments[docIdx].tracks[tIdx].clips.firstIndex(where: { $0.id == clip.id }) {
                    var kfs = proj.videoDocuments[docIdx].tracks[tIdx].clips[cIdx].keyframes
                    if !kfs.setEasing(EasingCurve(preset: preset), near: localTime, for: property) {
                        var list = kfs.keyframeList(for: property)
                        if !list.isEmpty {
                            let nearestIdx = list.enumerated().min(by: { abs($0.element.time - localTime) < abs($1.element.time - localTime) })?.offset ?? 0
                            list[nearestIdx].easing = EasingCurve(preset: preset)
                            kfs.setKeyframeList(list, for: property)
                        }
                    }
                    proj.videoDocuments[docIdx].tracks[tIdx].clips[cIdx].keyframes = kfs
                    return
                }
            }
        }
    }

    public func updateSelectedClipBezierHandles(property: KeyframeProperty, cp1x: Double, cp1y: Double, cp2x: Double, cp2y: Double, commit: Bool) {
        guard let clip = selectedVideoClip else { return }
        let localTime = max(0, min(clip.duration, videoPlayhead - clip.startTime))
        let curve = EasingCurve(preset: .customBezier, cp1x: cp1x, cp1y: cp1y, cp2x: cp2x, cp2y: cp2y)
        let block: (inout LumaProject) -> Void = { proj in
            let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            for tIdx in proj.videoDocuments[docIdx].tracks.indices {
                if let cIdx = proj.videoDocuments[docIdx].tracks[tIdx].clips.firstIndex(where: { $0.id == clip.id }) {
                    var kfs = proj.videoDocuments[docIdx].tracks[tIdx].clips[cIdx].keyframes
                    if !kfs.setEasing(curve, near: localTime, for: property) {
                        var list = kfs.keyframeList(for: property)
                        if !list.isEmpty {
                            let nearestIdx = list.enumerated().min(by: { abs($0.element.time - localTime) < abs($1.element.time - localTime) })?.offset ?? 0
                            list[nearestIdx].easing = curve
                            kfs.setKeyframeList(list, for: property)
                        }
                    }
                    proj.videoDocuments[docIdx].tracks[tIdx].clips[cIdx].keyframes = kfs
                    return
                }
            }
        }
        if commit {
            commitInteractiveEdit()
        } else {
            mutateWithoutRecording(block)
        }
    }

    public func markVideoInPoint() {
        mutateProject(actionKey: "video.markIn") { proj in
            let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            guard docIdx < proj.videoDocuments.count else { return }
            proj.videoDocuments[docIdx].inPoint = videoPlayhead
        }
    }

    public func markVideoOutPoint() {
        mutateProject(actionKey: "video.markOut") { proj in
            let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            guard docIdx < proj.videoDocuments.count else { return }
            proj.videoDocuments[docIdx].outPoint = videoPlayhead
        }
    }

    public func clearVideoInOutPoints() {
        mutateProject(actionKey: "common.reset") { proj in
            let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            guard docIdx < proj.videoDocuments.count else { return }
            proj.videoDocuments[docIdx].inPoint = nil
            proj.videoDocuments[docIdx].outPoint = nil
        }
    }

    public func extractVideoInOutRange() {
        guard let doc = activeVideoDocument,
              let i = doc.inPoint,
              let o = doc.outPoint,
              o > i + 0.05 else { return }
        mutateProject(actionKey: "video.extractRange") { proj in
            let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            guard docIdx < proj.videoDocuments.count else { return }
            _ = TimelineMath.extractRange(inTime: i, outTime: o, in: &proj.videoDocuments[docIdx])
            proj.videoDocuments[docIdx].inPoint = nil
            proj.videoDocuments[docIdx].outPoint = nil
        }
        videoPlayhead = i
    }

    public func refreshVideoClipWaveform(for clip: VideoClip) {
        guard videoClipWaveforms[clip.id] == nil else { return }
        let assetID: UUID?
        switch clip.sourceKind {
        case .videoAsset(let id), .audioAsset(let id): assetID = id
        default: assetID = nil
        }
        guard let aid = assetID,
              let entry = project.asset(id: aid),
              let pkg = packageURL else { return }
        let url = ProjectPackageStore().resolveAssetURL(entry, in: pkg)
        let cid = clip.id
        Task.detached(priority: .utility) {
            guard let samples = AudioOfflineMixer.readStereoSamples(from: url, targetSampleRate: 8000) else { return }
            let peaks = WaveformAnalyzer.analyze(samples: samples.left, binCount: 64).peaks
            await MainActor.run {
                self.videoClipWaveforms[cid] = peaks
            }
        }
    }

    public func quantizeSelectedMIDITrack(gridBeats: Double) {
        guard let track = selectedAudioTrack, track.kind == .midi else { return }
        mutateProject(actionKey: "audio.quantize") { proj in
            let dIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
            guard dIdx < proj.audioDocuments.count,
                  let tIdx = proj.audioDocuments[dIdx].tracks.firstIndex(where: { $0.id == track.id }) else { return }
            proj.audioDocuments[dIdx].tracks[tIdx].midiNotes = MIDIMath.quantize(
                notes: proj.audioDocuments[dIdx].tracks[tIdx].midiNotes,
                gridBeats: gridBeats
            )
        }
    }

    public func resizeMIDINote(trackID: UUID, noteID: UUID, durationBeats: Double) {
        let clamped = max(0.125, min(8.0, durationBeats))
        mutateWithoutRecording { proj in
            let dIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
            guard dIdx < proj.audioDocuments.count,
                  let tIdx = proj.audioDocuments[dIdx].tracks.firstIndex(where: { $0.id == trackID }),
                  let nIdx = proj.audioDocuments[dIdx].tracks[tIdx].midiNotes.firstIndex(where: { $0.id == noteID }) else { return }
            proj.audioDocuments[dIdx].tracks[tIdx].midiNotes[nIdx].durationBeats = clamped
        }
    }

    public func addMixBusTrack() {
        let bus = AudioTrack(name: "Aux Bus", kind: .bus)
        mutateProject(actionKey: "audio.trackKind.bus") { proj in
            let dIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
            guard dIdx < proj.audioDocuments.count else { return }
            proj.audioDocuments[dIdx].tracks.append(bus)
        }
        selectedAudioTrackID = bus.id
    }

    public func openAUv3PluginUI(_ plugin: DiscoveredAUv3Plugin) {
        auv3Host.openPluginWindow(componentDescription: plugin.componentDescription, title: plugin.name) { [weak self] err in
            self?.statusMessage = err
        }
    }

    private func handleIncomingCoreMIDINote(pitch: Int, velocity: Int) {
        guard let track = selectedAudioTrack ?? activeAudioDocument?.tracks.first(where: { $0.kind == .midi }) else {
            auditionMIDINote(pitch: pitch, preset: .piano)
            return
        }
        auditionMIDINote(pitch: pitch, preset: track.instrumentPreset)
        if audioEngine.isRecording {
            let bpm = activeAudioDocument?.bpm ?? 120
            let beat = max(0, audioPlayhead * bpm / 60.0)
            let note = MIDINote(pitch: pitch, startBeat: beat, durationBeats: 0.5, velocity: velocity)
            mutateWithoutRecording { proj in
                let dIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
                if let tIdx = proj.audioDocuments[dIdx].tracks.firstIndex(where: { $0.id == track.id }) {
                    proj.audioDocuments[dIdx].tracks[tIdx].midiNotes.append(note)
                }
            }
        }
    }

    public func refreshClipThumbnails(for clip: VideoClip) {
        guard clipThumbnails[clip.id] == nil else { return }
        if case .videoAsset(let assetID) = clip.sourceKind,
           let entry = project.asset(id: assetID),
           let pkg = packageURL {
            let url = ProjectPackageStore().resolveAssetURL(entry, in: pkg)
            let clipID = clip.id
            Task {
                let thumbs = await VideoMediaStore.shared.generateThumbnails(url: url, count: 6, maxHeight: 40)
                await MainActor.run {
                    self.clipThumbnails[clipID] = thumbs
                }
            }
        }
    }

    public func moveVideoClip(clipID: UUID, toStartTime newStart: Double) {
        guard let doc = activeVideoDocument else { return }
        let candidates = TimelineMath.snapTargets(in: doc, excludingClipID: clipID, playhead: videoPlayhead)
        mutateWithoutRecording { proj in
            let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            for tIdx in proj.videoDocuments[docIdx].tracks.indices where !proj.videoDocuments[docIdx].tracks[tIdx].isLocked {
                if let cIdx = proj.videoDocuments[docIdx].tracks[tIdx].clips.firstIndex(where: { $0.id == clipID }) {
                    TimelineMath.moveClip(
                        &proj.videoDocuments[docIdx].tracks[tIdx].clips[cIdx],
                        toStartTime: newStart,
                        snapCandidates: candidates,
                        snappingEnabled: isSnappingEnabled
                    )
                    return
                }
            }
        }
    }

    public func trimVideoClip(clipID: UUID, leadingDelta: Double, trailingDelta: Double) {
        let activeTrimMode = videoTrimMode
        mutateWithoutRecording { proj in
            let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            for tIdx in proj.videoDocuments[docIdx].tracks.indices where !proj.videoDocuments[docIdx].tracks[tIdx].isLocked {
                if let cIdx = proj.videoDocuments[docIdx].tracks[tIdx].clips.firstIndex(where: { $0.id == clipID }) {
                    let clip = proj.videoDocuments[docIdx].tracks[tIdx].clips[cIdx]
                    switch activeTrimMode {
                    case .ripple:
                        if abs(trailingDelta) > 0.0001 {
                            _ = TimelineMath.rippleTrim(clipID: clipID, newDuration: clip.duration + trailingDelta, in: &proj.videoDocuments[docIdx].tracks[tIdx])
                        } else if abs(leadingDelta) > 0.0001 {
                            TimelineMath.trimLeading(&proj.videoDocuments[docIdx].tracks[tIdx].clips[cIdx], deltaSeconds: leadingDelta)
                        }
                    case .roll:
                        let sorted = proj.videoDocuments[docIdx].tracks[tIdx].clips.sorted { $0.startTime < $1.startTime }
                        if abs(trailingDelta) > 0.0001,
                           let pos = sorted.firstIndex(where: { $0.id == clipID }),
                           pos + 1 < sorted.count {
                            _ = TimelineMath.rollEdit(leftClipID: clipID, rightClipID: sorted[pos + 1].id, deltaSeconds: trailingDelta, in: &proj.videoDocuments[docIdx].tracks[tIdx])
                        } else if abs(leadingDelta) > 0.0001 {
                            TimelineMath.trimLeading(&proj.videoDocuments[docIdx].tracks[tIdx].clips[cIdx], deltaSeconds: leadingDelta)
                        } else if abs(trailingDelta) > 0.0001 {
                            TimelineMath.trimTrailing(&proj.videoDocuments[docIdx].tracks[tIdx].clips[cIdx], deltaSeconds: trailingDelta)
                        }
                    case .slip:
                        let d = abs(trailingDelta) > 0.0001 ? trailingDelta : leadingDelta
                        _ = TimelineMath.slipClip(clipID: clipID, deltaSeconds: d, in: &proj.videoDocuments[docIdx].tracks[tIdx])
                    case .slide:
                        let d = abs(trailingDelta) > 0.0001 ? trailingDelta : leadingDelta
                        _ = TimelineMath.slideClip(clipID: clipID, deltaSeconds: d, in: &proj.videoDocuments[docIdx].tracks[tIdx])
                    case .select:
                        if abs(leadingDelta) > 0.0001 {
                            TimelineMath.trimLeading(&proj.videoDocuments[docIdx].tracks[tIdx].clips[cIdx], deltaSeconds: leadingDelta)
                        }
                        if abs(trailingDelta) > 0.0001 {
                            TimelineMath.trimTrailing(&proj.videoDocuments[docIdx].tracks[tIdx].clips[cIdx], deltaSeconds: trailingDelta)
                        }
                    }
                    return
                }
            }
        }
    }

    public func duplicateSelectedVideoClip() {
        guard let clipID = selectedVideoClipID, let clip = selectedVideoClip else { return }
        var copy = clip
        copy.id = UUID()
        copy.name = "\(clip.name) Copy"
        copy.startTime = clip.startTime + clip.duration
        mutateProject(actionKey: "common.duplicate") { proj in
            let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            for tIdx in proj.videoDocuments[docIdx].tracks.indices {
                if proj.videoDocuments[docIdx].tracks[tIdx].clips.contains(where: { $0.id == clipID }) {
                    proj.videoDocuments[docIdx].tracks[tIdx].clips.append(copy)
                    break
                }
            }
        }
        selectedVideoClipID = copy.id
    }

    public func deleteSelectedVideoClip(ripple: Bool) {
        if !ripple && selectedVideoClipIDs.count > 1 {
            let batchIDs = selectedVideoClipIDs
            mutateProject(actionKey: "common.delete") { proj in
                let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
                for tIdx in proj.videoDocuments[docIdx].tracks.indices where !proj.videoDocuments[docIdx].tracks[tIdx].isLocked {
                    proj.videoDocuments[docIdx].tracks[tIdx].clips.removeAll { batchIDs.contains($0.id) }
                }
            }
            selectedVideoClipIDs.removeAll()
            selectedVideoClipID = activeVideoDocument?.tracks.first?.clips.first?.id
            return
        }
        guard let clipID = selectedVideoClipID else { return }
        mutateProject(actionKey: ripple ? "video.rippleDelete" : "common.delete") { proj in
            let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            for tIdx in proj.videoDocuments[docIdx].tracks.indices {
                if ripple {
                    if TimelineMath.rippleDeleteClip(id: clipID, in: &proj.videoDocuments[docIdx].tracks[tIdx]) {
                        break
                    }
                } else {
                    proj.videoDocuments[docIdx].tracks[tIdx].clips.removeAll { $0.id == clipID }
                }
            }
        }
        selectedVideoClipIDs.remove(clipID)
        selectedVideoClipID = activeVideoDocument?.tracks.first?.clips.first?.id
    }

    public func exportSubtitlesPanel() {
        guard let doc = activeVideoDocument, !doc.subtitles.isEmpty else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(doc.name).srt"
        panel.allowedContentTypes = [.plainText]
        if panel.runModal() == .OK, let url = panel.url {
            let ext = url.pathExtension.lowercased()
            let content = ext == "vtt" ? SubtitleCodec.serializeVTT(doc.subtitles) : SubtitleCodec.serializeSRT(doc.subtitles)
            do {
                try content.write(to: url, atomically: true, encoding: .utf8)
                statusMessage = "\(l10n.t("export.success")): \(url.lastPathComponent)"
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }

    public func deleteSubtitleCue(id: UUID) {
        mutateProject(actionKey: "video.subtitles") { proj in
            let idx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            proj.videoDocuments[idx].subtitles.removeAll { $0.id == id }
        }
    }

    public func addVideoTrack(kind: TimelineTrackKind) {
        let count = (activeVideoDocument?.tracks.count ?? 0) + 1
        let track = TimelineTrack(name: "\(kind.rawValue.prefix(1).uppercased())\(count) · \(kind.rawValue.capitalized)", kind: kind)
        mutateProject(actionKey: "common.tracks") { proj in
            let docIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            proj.videoDocuments[docIdx].tracks.append(track)
        }
    }

    public func jumpToMarker(next: Bool) {
        let markers = (project.activeMode == .audio ? activeAudioDocument?.markers : activeVideoDocument?.markers) ?? []
        let sorted = markers.map(\.time).sorted()
        guard !sorted.isEmpty else { return }
        let cur = project.activeMode == .audio ? audioPlayhead : videoPlayhead
        let target: Double? = next
            ? sorted.first(where: { $0 > cur + 0.05 }) ?? sorted.first
            : sorted.last(where: { $0 < cur - 0.05 }) ?? sorted.last
        if let target {
            if project.activeMode == .audio { audioPlayhead = target } else { scrubVideo(to: target) }
        }
    }

    public func duplicateAudioTrack(id: UUID) {
        guard let track = activeAudioDocument?.tracks.first(where: { $0.id == id }) else { return }
        var copy = track
        copy.id = UUID()
        copy.name = "\(track.name) Copy"
        mutateProject(actionKey: "common.duplicate") { proj in
            let idx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
            proj.audioDocuments[idx].tracks.append(copy)
        }
        selectedAudioTrackID = copy.id
        refreshAudioWaveforms()
    }

    public func deleteAudioTrack(id: UUID) {
        mutateProject(actionKey: "common.delete") { proj in
            let idx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
            proj.audioDocuments[idx].tracks.removeAll { $0.id == id }
        }
        selectedAudioTrackID = activeAudioDocument?.tracks.first?.id
        refreshAudioWaveforms()
    }

    public func clearMIDINotes(trackID: UUID) {
        mutateProject(actionKey: "common.reset") { proj in
            let dIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
            if let tIdx = proj.audioDocuments[dIdx].tracks.firstIndex(where: { $0.id == trackID }) {
                proj.audioDocuments[dIdx].tracks[tIdx].midiNotes.removeAll()
            }
        }
        refreshAudioWaveforms()
    }

    public func auditionMIDINote(pitch: Int, preset: InstrumentPreset) {
        let tempDoc = AudioDocument(
            name: "Audition",
            sampleRate: 48000,
            bpm: 120,
            tracks: [
                AudioTrack(
                    name: "Note",
                    kind: .midi,
                    volume: 0.75,
                    midiNotes: [MIDINote(pitch: pitch, startBeat: 0, durationBeats: 0.5, velocity: 105)],
                    instrumentPreset: preset
                )
            ]
        )
        audioEngine.play(document: tempDoc, project: nil, packageURL: nil, fromSeconds: 0)
    }

    public func handleDroppedURLs(_ urls: [URL]) {
        for rawURL in urls {
            let route = MediaFileRouter.classify(url: rawURL)
            switch route {
            case .lumaProject:
                if let loaded = try? ProjectPackageStore().load(from: rawURL) {
                    stopAllPlayback()
                    history.clear()
                    project = loaded
                    packageURL = rawURL
                    selectedLayerID = loaded.imageDocuments.first?.layers.last?.id
                    selectedAudioTrackID = loaded.audioDocuments.first?.tracks.first?.id
                    selectedVideoClipID = loaded.videoDocuments.first?.tracks.first?.clips.first?.id
                    imageRenderVersion += 1
                    refreshVideoPreview()
                    refreshAudioWaveforms()
                    refreshHistogram()
                }
            case .psd:
                importPSD(from: rawURL)
            case .image, .rawImage:
                if let pkg = try? ensureTemporaryPackageIfNeeded(),
                   let entry = try? ProjectPackageStore().importAsset(from: rawURL, mediaKind: route == .rawImage ? .rawImage : .image, into: pkg) {
                    let layer = ImageLayer(
                        name: rawURL.deletingPathExtension().lastPathComponent,
                        kind: route == .rawImage ? .rawImage : .raster,
                        assetID: entry.id,
                        rawSettings: route == .rawImage ? RAWDevelopSettings() : nil
                    )
                    mutateProject(actionKey: "action.importImage") { proj in
                        proj.assets.append(entry)
                        let dIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
                        proj.imageDocuments[dIdx].layers.append(layer)
                    }
                    selectedLayerID = layer.id
                }
            case .model3D:
                if let pkg = try? ensureTemporaryPackageIfNeeded(),
                   let entry = try? ProjectPackageStore().importAsset(from: rawURL, mediaKind: .model3D, into: pkg) {
                    let layer = ImageLayer(
                        name: rawURL.deletingPathExtension().lastPathComponent,
                        kind: .model3D,
                        model3DSpec: Model3DSpec(primitive: .externalAsset, assetID: entry.id)
                    )
                    mutateProject(actionKey: "action.import3D") { proj in
                        proj.assets.append(entry)
                        let dIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
                        proj.imageDocuments[dIdx].layers.append(layer)
                    }
                    selectedLayerID = layer.id
                }
            case .lut:
                if let layerID = selectedLayerID,
                   let pkg = try? ensureTemporaryPackageIfNeeded(),
                   let entry = try? ProjectPackageStore().importAsset(from: rawURL, mediaKind: .lut, into: pkg) {
                    mutateProject(actionKey: "color.importLUT") { proj in
                        proj.assets.append(entry)
                        updateLayerInProject(&proj, layerID: layerID) { layer in
                            layer.colorAdjustments.lutAssetID = entry.id
                            layer.colorAdjustments.lutIntensity = 0.85
                        }
                    }
                }
            case .midi:
                if let notes = try? MIDIFileCodec.importSMF(from: rawURL) {
                    let track = AudioTrack(name: rawURL.deletingPathExtension().lastPathComponent, kind: .midi, midiNotes: notes, instrumentPreset: .piano)
                    mutateProject(actionKey: "action.addMIDITrack") { proj in
                        let aIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
                        proj.audioDocuments[aIdx].tracks.append(track)
                    }
                    selectedAudioTrackID = track.id
                    refreshAudioWaveforms()
                }
            case .subtitle:
                if let content = try? String(contentsOf: rawURL, encoding: .utf8) {
                    let parsed = rawURL.pathExtension.lowercased() == "vtt" ? SubtitleCodec.parseVTT(content) : SubtitleCodec.parseSRT(content)
                    mutateProject(actionKey: "video.importSRT") { proj in
                        let vIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
                        proj.videoDocuments[vIdx].subtitles.append(contentsOf: parsed)
                    }
                }
            case .audio, .video:
                Task {
                    let url = FFmpegBridge.remuxToMP4IfNeeded(sourceURL: rawURL)
                    guard let pkg = try? ensureTemporaryPackageIfNeeded() else { return }
                    let info = await VideoMediaStore.shared.probe(url: url)
                    guard var entry = try? ProjectPackageStore().importAsset(from: url, mediaKind: route == .audio ? .audio : .video, into: pkg) else { return }
                    entry.durationSeconds = info.durationSeconds
                    if route == .audio && project.activeMode == .audio {
                        let clip = AudioClip(name: rawURL.deletingPathExtension().lastPathComponent, assetID: entry.id, startTime: audioPlayhead, duration: max(1.0, info.durationSeconds))
                        mutateProject(actionKey: "video.importMedia") { proj in
                            proj.assets.append(entry)
                            let aIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
                            if let tIdx = proj.audioDocuments[aIdx].tracks.firstIndex(where: { $0.kind == .audio }) {
                                proj.audioDocuments[aIdx].tracks[tIdx].clips.append(clip)
                            } else {
                                proj.audioDocuments[aIdx].tracks.append(AudioTrack(name: "Audio", kind: .audio, clips: [clip]))
                            }
                        }
                        refreshAudioWaveforms()
                    } else {
                        let clip = VideoClip(
                            name: rawURL.deletingPathExtension().lastPathComponent,
                            sourceKind: route == .audio ? .audioAsset(entry.id) : .videoAsset(entry.id),
                            startTime: videoPlayhead,
                            duration: max(1.0, info.durationSeconds)
                        )
                        mutateProject(actionKey: "video.importMedia") { proj in
                            proj.assets.append(entry)
                            let vIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
                            let targetKind: TimelineTrackKind = route == .audio ? .audio : .video
                            if let tIdx = proj.videoDocuments[vIdx].tracks.firstIndex(where: { $0.kind == targetKind }) {
                                proj.videoDocuments[vIdx].tracks[tIdx].clips.append(clip)
                            } else {
                                proj.videoDocuments[vIdx].tracks.append(TimelineTrack(name: targetKind.rawValue.capitalized, kind: targetKind, clips: [clip]))
                            }
                        }
                        selectedVideoClipID = clip.id
                    }
                }
            case .unknown:
                statusMessage = "Unsupported drop file: \(rawURL.lastPathComponent)"
            }
        }
    }

    // MARK: - Persona, Theme, Presets & Templates

    public func applyPersona(_ newPersona: WorkspacePersona) {
        persona = newPersona
        keymap = newPersona.defaultKeymap
        showDevConsole = newPersona.showsDevConsoleByDefault
        showHistoryPanel = newPersona.showsHistoryPanelByDefault
        showRulers = newPersona.showsRulersByDefault
        audioBottomTab = newPersona.prefersAudioMixerByDefault ? 1 : 0

        switch newPersona {
        case .casual:
            showCanvasGrid = false
            showCMYKSoftProof = false
            if activeImageTool != .select && activeImageTool != .crop && activeImageTool != .brush && activeImageTool != .eraser && activeImageTool != .text && activeImageTool != .shape {
                activeImageTool = .select
            }
        case .designer:
            project.activeMode = .image
            showCMYKSoftProof = false
        case .editor:
            project.activeMode = .video
            isSnappingEnabled = true
            scopeDisplayMode = 3
            refreshVideoScopes()
        case .developer:
            break
        }
        statusMessage = "\(l10n.t(newPersona.titleKey)) · \(l10n.t(newPersona.descriptionKey))"
    }

    public func applyCasualStylePreset(_ preset: CasualStylePreset) {
        if project.activeMode == .video {
            guard selectedVideoClipID != nil else { return }
            updateSelectedVideoClip { clip in
                clip.colorAdjustments = preset.adjustments
            }
        } else {
            guard selectedLayerID != nil else { return }
            updateSelectedLayer { layer in
                layer.colorAdjustments = preset.adjustments
            }
        }
        statusMessage = "\(l10n.t(preset.nameKey))"
    }

    public func copyVideoInterchangeToPasteboard(edl: Bool) {
        guard let doc = activeVideoDocument else { return }
        let text = edl ? EDLExporter.serializeCMX3600(document: doc) : FCPXMLExporter.serialize(document: doc)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        statusMessage = edl ? "CMX 3600 EDL copied" : "FCPXML 1.10 copied"
    }

    public func cycleAppearance() {
        let all = AppearanceMode.allCases
        let nextIdx = ((all.firstIndex(of: appearance) ?? 0) + 1) % all.count
        appearance = all[nextIdx]
    }

    public func applyCanvasPreset(_ preset: CanvasPreset) {
        mutateProject(actionKey: preset.nameKey) { proj in
            if !proj.imageDocuments.isEmpty {
                let dIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
                proj.imageDocuments[dIdx].width = preset.width
                proj.imageDocuments[dIdx].height = preset.height
            }
            if !proj.videoDocuments.isEmpty {
                let vIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
                proj.videoDocuments[vIdx].width = preset.width
                proj.videoDocuments[vIdx].height = preset.height
            }
        }
        statusMessage = "\(preset.width)×\(preset.height) (\(preset.aspectLabel))"
    }

    public func applyQuickTemplate(id: String) {
        stopAllPlayback()
        history.clear()
        var fresh = LumaProject.makeStarterProject()
        switch id {
        case "vertical9x16":
            fresh = AICopilotEngine.applySmartReframe(presetID: "vertical9x16", to: fresh, packageURL: nil)
            fresh.name = "Vertical Short 9:16"
            fresh.activeMode = .video
            applyPersona(.casual)
        case "xiaohongshu3x4":
            fresh = AICopilotEngine.applySmartReframe(presetID: "social3x4", to: fresh, packageURL: nil)
            fresh.name = "Social Cover 3:4"
            fresh.activeMode = .image
            applyPersona(.designer)
        case "uhd4k":
            if !fresh.videoDocuments.isEmpty {
                fresh.videoDocuments[0].width = 3840
                fresh.videoDocuments[0].height = 2160
            }
            fresh.name = "4K Master Sequence"
            fresh.activeMode = .video
            applyPersona(.editor)
        case "podcast":
            fresh.name = "Podcast Studio"
            fresh.activeMode = .audio
            fresh.audioDocuments[0].targetLoudnessLUFS = -16.0
        case "lofiBeat":
            let beatDoc = AIMusicComposer.composeDocument(mood: .lofi, bars: 4, name: "Lo-Fi Beat Maker")
            fresh.audioDocuments = [beatDoc]
            fresh.activeAudioDocID = beatDoc.id
            fresh.name = "Lo-Fi Beat"
            fresh.activeMode = .audio
        default:
            break
        }
        project = fresh
        packageURL = nil
        selectedLayerID = fresh.imageDocuments.first?.layers.last?.id
        selectedLayerIDs = selectedLayerID.map { [$0] } ?? []
        selectedAudioTrackID = fresh.audioDocuments.first?.tracks.first?.id
        selectedVideoClipID = fresh.videoDocuments.first?.tracks.first?.clips.first?.id
        selectedVideoClipIDs = selectedVideoClipID.map { [$0] } ?? []
        imageRenderVersion += 1
        refreshVideoPreview()
        refreshAudioWaveforms()
        showTemplateSheet = false
    }

    public func addMarkerAtPlayhead(label: String = "Marker") {
        mutateProject(actionKey: "menu.edit") { proj in
            let marker = TimelineMarker(time: proj.activeMode == .audio ? audioPlayhead : videoPlayhead, label: label)
            if proj.activeMode == .audio, !proj.audioDocuments.isEmpty {
                let idx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
                proj.audioDocuments[idx].markers.append(marker)
            } else if !proj.videoDocuments.isEmpty {
                let idx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
                proj.videoDocuments[idx].markers.append(marker)
            }
        }
    }

    public func shuttleVideo(stepSeconds: Double) {
        scrubVideo(to: videoPlayhead + stepSeconds)
    }

    // MARK: - AI Studio Actions

    public func runAIPrompt(_ prompt: String) {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        aiMessages.append(AIChatMessage(role: .user, text: trimmed))
        isAIWorking = true
        let projSnapshot = project
        let pkg = packageURL
        let settings = aiSettings
        Task {
            let res = await AICopilotEngine.execute(prompt: trimmed, project: projSnapshot, packageURL: pkg, settings: settings)
            await MainActor.run {
                self.mutateProject(actionKey: "ai.copilot") { proj in
                    proj = res.project
                }
                self.refreshAudioWaveforms()
                self.aiMessages.append(AIChatMessage(role: .assistant, text: res.replyText, appliedActions: res.appliedActions))
                self.isAIWorking = false
            }
        }
    }

    public func runAIAutoColor() {
        mutateProject(actionKey: "ai.autoColor") { proj in
            proj = AICopilotEngine.applyAutoColor(to: proj, packageURL: packageURL)
        }
        statusMessage = l10n.t("ai.autoColor")
    }

    public func runAIRemoveSilence() {
        mutateProject(actionKey: "ai.removeSilence") { proj in
            proj = AICopilotEngine.applyRemoveSilence(to: proj, packageURL: packageURL)
        }
        refreshAudioWaveforms()
        statusMessage = l10n.t("ai.removeSilence")
    }

    public func runAIDetectBeats() {
        mutateProject(actionKey: "ai.detectBeats") { proj in
            proj = AICopilotEngine.applyBeatDetectionAndCut(to: proj, packageURL: packageURL)
        }
        statusMessage = l10n.t("ai.detectBeats")
    }

    public func runAIComposeMusic(mood: MusicMood) {
        let composed = AIMusicComposer.composeDocument(mood: mood)
        mutateProject(actionKey: "ai.composeMusic") { proj in
            if proj.audioDocuments.isEmpty {
                proj.audioDocuments.append(composed)
                proj.activeAudioDocID = composed.id
            } else {
                let idx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
                proj.audioDocuments[idx].tracks.append(contentsOf: composed.tracks)
                proj.audioDocuments[idx].bpm = composed.bpm
            }
        }
        selectedAudioTrackID = composed.tracks.first?.id
        refreshAudioWaveforms()
        statusMessage = "AI Composed \(mood.rawValue.capitalized) (\(Int(mood.bpm)) BPM)"
    }

    public func runAISmartReframe() {
        mutateProject(actionKey: "ai.smartReframe") { proj in
            proj = AICopilotEngine.applySmartReframe(presetID: "vertical9x16", to: proj, packageURL: packageURL)
        }
        statusMessage = "Smart Reframed to 9:16 (1080×1920)"
    }

    public func runAIAutoCaptions() {
        guard let pkg = packageURL,
              let audioAsset = project.assets.first(where: { $0.mediaKind == .audio || $0.mediaKind == .video }) else {
            // Fallback starter cue if no external speech asset imported yet
            mutateProject(actionKey: "ai.autoCaptions") { proj in
                if !proj.videoDocuments.isEmpty {
                    let idx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
                    proj.videoDocuments[idx].subtitles.append(
                        SubtitleCue(startTime: videoPlayhead, endTime: videoPlayhead + 2.5, text: "AI Auto Caption · Import speech audio to transcribe")
                    )
                }
            }
            return
        }
        let fileURL = ProjectPackageStore().resolveAssetURL(audioAsset, in: pkg)
        let locale = l10n.currentLanguage.speechLocaleIdentifier
        Task {
            do {
                let cues = try await SpeechCaptionEngine.transcribe(audioURL: fileURL, localeIdentifier: locale)
                await MainActor.run {
                    self.mutateProject(actionKey: "ai.autoCaptions") { proj in
                        let idx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
                        proj.videoDocuments[idx].subtitles.append(contentsOf: cues)
                    }
                    self.statusMessage = "Transcribed \(cues.count) subtitle cues"
                }
            } catch {
                await MainActor.run {
                    self.statusMessage = error.localizedDescription
                }
            }
        }
    }

    public func importMIDIPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "mid") ?? .midi]
        if panel.runModal() == .OK, let url = panel.url,
           let notes = try? MIDIFileCodec.importSMF(from: url) {
            let track = AudioTrack(name: url.deletingPathExtension().lastPathComponent, kind: .midi, midiNotes: notes, instrumentPreset: .piano)
            mutateProject(actionKey: "action.addMIDITrack") { proj in
                if proj.audioDocuments.isEmpty { proj.audioDocuments.append(AudioDocument()) }
                let idx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
                proj.audioDocuments[idx].tracks.append(track)
            }
            selectedAudioTrackID = track.id
            refreshAudioWaveforms()
        }
    }

    public func resizeActiveImageCanvas(width: Int, height: Int) {
        let w = max(16, min(8192, width))
        let h = max(16, min(8192, height))
        mutateProject(actionKey: "tool.crop") { proj in
            let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            guard docIdx < proj.imageDocuments.count else { return }
            proj.imageDocuments[docIdx].width = w
            proj.imageDocuments[docIdx].height = h
        }
    }

    public func insertAssetIntoActiveStudio(_ entry: AssetEntry) {
        switch entry.mediaKind {
        case .image, .rawImage:
            let layer = ImageLayer(
                name: entry.originalFilename,
                kind: entry.mediaKind == .rawImage ? .rawImage : .raster,
                assetID: entry.id,
                rawSettings: entry.mediaKind == .rawImage ? RAWDevelopSettings() : nil
            )
            mutateProject(actionKey: "action.importImage") { proj in
                let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
                proj.imageDocuments[docIdx].layers.append(layer)
            }
            project.activeMode = .image
            selectedLayerID = layer.id

        case .model3D:
            let layer = ImageLayer(
                name: entry.originalFilename,
                kind: .model3D,
                model3DSpec: Model3DSpec(assetID: entry.id)
            )
            mutateProject(actionKey: "action.import3D") { proj in
                let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
                proj.imageDocuments[docIdx].layers.append(layer)
            }
            project.activeMode = .image
            selectedLayerID = layer.id

        case .audio:
            if project.activeMode == .audio {
                let dur = entry.durationSeconds ?? 5.0
                let clip = AudioClip(name: entry.originalFilename, assetID: entry.id, startTime: audioPlayhead, duration: dur)
                let track = AudioTrack(name: entry.originalFilename, kind: .audio, clips: [clip])
                mutateProject(actionKey: "action.addAudioTrack") { proj in
                    let idx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
                    proj.audioDocuments[idx].tracks.append(track)
                }
                selectedAudioTrackID = track.id
                selectedAudioClipID = clip.id
                refreshAudioWaveforms()
            } else {
                let dur = entry.durationSeconds ?? 5.0
                let clip = VideoClip(name: entry.originalFilename, sourceKind: .audioAsset(entry.id), startTime: videoPlayhead, duration: dur)
                mutateProject(actionKey: "video.importMedia") { proj in
                    let idx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
                    if let aIdx = proj.videoDocuments[idx].tracks.firstIndex(where: { $0.kind == .audio }) {
                        proj.videoDocuments[idx].tracks[aIdx].clips.append(clip)
                    } else {
                        proj.videoDocuments[idx].tracks.append(TimelineTrack(name: "A1", kind: .audio, clips: [clip]))
                    }
                }
                project.activeMode = .video
                selectedVideoClipID = clip.id
            }

        case .video:
            let dur = entry.durationSeconds ?? 5.0
            let clip = VideoClip(name: entry.originalFilename, sourceKind: .videoAsset(entry.id), startTime: videoPlayhead, duration: dur)
            mutateProject(actionKey: "video.importMedia") { proj in
                let idx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
                if let vIdx = proj.videoDocuments[idx].tracks.firstIndex(where: { $0.kind == .video }) {
                    proj.videoDocuments[idx].tracks[vIdx].clips.append(clip)
                } else {
                    proj.videoDocuments[idx].tracks.append(TimelineTrack(name: "V1", kind: .video, clips: [clip]))
                }
            }
            project.activeMode = .video
            selectedVideoClipID = clip.id
            refreshClipThumbnails(for: clip)

        case .lut:
            if let id = selectedLayerID {
                mutateProject(actionKey: "color.loadLUT") { proj in
                    updateLayerInProject(&proj, layerID: id) { $0.colorAdjustments.lutAssetID = entry.id }
                }
            }

        default:
            statusMessage = entry.originalFilename
        }
    }

    @discardableResult
    public func purgeUnusedAssets() -> Int {
        var used = Set<UUID>()
        func collectLayers(_ layers: [ImageLayer]) {
            for layer in layers {
                if let id = layer.assetID { used.insert(id) }
                if let mID = layer.model3DSpec?.assetID { used.insert(mID) }
                if let lID = layer.colorAdjustments.lutAssetID { used.insert(lID) }
                collectLayers(layer.children)
            }
        }
        for doc in project.imageDocuments {
            collectLayers(doc.layers)
        }
        for doc in project.audioDocuments {
            for track in doc.tracks {
                if let sf = track.soundFontAssetID { used.insert(sf) }
                for clip in track.clips { used.insert(clip.assetID) }
            }
        }
        for doc in project.videoDocuments {
            for track in doc.tracks {
                for clip in track.clips {
                    if let lID = clip.colorAdjustments.lutAssetID { used.insert(lID) }
                    switch clip.sourceKind {
                    case .videoAsset(let id), .audioAsset(let id):
                        used.insert(id)
                    case .model3D(let spec):
                        if let mID = spec.assetID { used.insert(mID) }
                    case .compound(let subClips):
                        for sub in subClips {
                            switch sub.sourceKind {
                            case .videoAsset(let sid), .audioAsset(let sid): used.insert(sid)
                            case .model3D(let s): if let mid = s.assetID { used.insert(mid) }
                            default: break
                            }
                        }
                    default:
                        break
                    }
                }
            }
        }
        let before = project.assets.count
        let removedCount = project.assets.filter { !used.contains($0.id) }.count
        guard removedCount > 0 else { return 0 }
        mutateProject(actionKey: "mediaBin.purgeUnused") { proj in
            proj.assets.removeAll { !used.contains($0.id) }
        }
        statusMessage = "Removed \(before - project.assets.count) unused assets"
        return removedCount
    }

    /// Global studio single-key & zoom shortcut dispatcher (ignores text fields so typing is never intercepted).
    public func handleStudioKeyEvent(keyCode: UInt16, chars rawChars: String, modifierFlagsRaw: UInt) -> Bool {
        if let responder = NSApp.keyWindow?.firstResponder, responder is NSTextView {
            if keyCode == 53 && editingTextInline {
                editingTextInline = false
                return true
            }
            return false
        }

        let flags = NSEvent.ModifierFlags(rawValue: modifierFlagsRaw)
        let mods = flags.intersection([.command, .option, .control])
        let hasShift = flags.contains(.shift)
        let chars = rawChars.lowercased()

        // Zoom shortcuts: Cmd+Plus / Cmd+Equal / Cmd+Minus / Cmd+0
        if mods == .command {
            switch chars {
            case "=", "+":
                if project.activeMode == .image {
                    canvasZoom = min(4.0, canvasZoom + 0.15)
                } else if project.activeMode == .video {
                    timelineZoom = min(160.0, timelineZoom + 15.0)
                }
                return true
            case "-":
                if project.activeMode == .image {
                    canvasZoom = max(0.2, canvasZoom - 0.15)
                } else if project.activeMode == .video {
                    timelineZoom = max(30.0, timelineZoom - 15.0)
                }
                return true
            case "0":
                if project.activeMode == .image {
                    canvasZoom = 1.0
                    canvasPan = .zero
                } else if project.activeMode == .video {
                    timelineZoom = 70.0
                }
                return true
            default:
                return false
            }
        }

        guard mods.isEmpty else { return false }

        // Escape cancels active modal/subtool cleanly
        if keyCode == 53 {
            if editingTextInline { editingTextInline = false; return true }
            if showMediaBin { showMediaBin = false; return true }
            if showAICopilot { showAICopilot = false; return true }
            if project.activeMode == .image && activeImageTool != .select {
                activeImageTool = .select
                return true
            }
            return false
        }

        // Space toggles playback in Video & Audio Studios
        if keyCode == 49 {
            if project.activeMode == .video {
                toggleVideoPlayback()
                return true
            } else if project.activeMode == .audio {
                toggleAudioPlayback()
                return true
            }
        }

        // Backspace / Forward Delete removes active selection
        if keyCode == 51 || keyCode == 117 {
            switch project.activeMode {
            case .image:
                deleteSelectedLayer()
                return true
            case .video:
                deleteSelectedVideoClip(ripple: hasShift)
                return true
            case .audio:
                if selectedAudioClipID != nil {
                    deleteSelectedAudioClip()
                } else if let trackID = selectedAudioTrackID {
                    deleteAudioTrack(id: trackID)
                }
                return true
            }
        }

        switch project.activeMode {
        case .image:
            if keyCode == 36, activeImageTool == .pen {
                finishPenPath(closed: hasShift)
                return true
            }
            let nudgeStep = hasShift ? 10.0 : 1.0
            switch keyCode {
            case 123: nudgeSelectedLayers(dx: -nudgeStep, dy: 0); return true
            case 124: nudgeSelectedLayers(dx: nudgeStep, dy: 0); return true
            case 125: nudgeSelectedLayers(dx: 0, dy: -nudgeStep); return true
            case 126: nudgeSelectedLayers(dx: 0, dy: nudgeStep); return true
            default: break
            }
            switch chars {
            case "v": activeImageTool = .select; return true
            case "a": activeImageTool = .directSelect; return true
            case "m": activeImageTool = .marquee; return true
            case "l": activeImageTool = .lasso; return true
            case "w": activeImageTool = .magicWand; return true
            case "p": activeImageTool = .pen; return true
            case "b": activeImageTool = .brush; return true
            case "s": activeImageTool = .cloneStamp; return true
            case "j": activeImageTool = .spotHeal; return true
            case "e": activeImageTool = .eraser; return true
            case "x":
                if !persona.usesSimplifiedTools { activeImageTool = .liquify }
                return true
            case "i": activeImageTool = .eyedropper; return true
            case "c":
                cropRect = Rect2D(x: 0.1, y: 0.1, width: 0.8, height: 0.8)
                activeImageTool = .crop
                return true
            case "q": activeImageTool = .maskBrush; return true
            case "t": addTextLayer(); return true
            case "[":
                brushSize = max(4, brushSize - 6)
                return true
            case "]":
                brushSize = min(160, brushSize + 6)
                return true
            default:
                return false
            }

        case .video:
            if hasShift && chars == "f" {
                insertFreezeFrameAtPlayhead()
                return true
            }
            switch keyCode {
            case 123: // Left Arrow: -1 frame
                let fps = max(12.0, activeVideoDocument?.fps ?? 30.0)
                scrubVideo(to: videoPlayhead - 1.0 / fps)
                return true
            case 124: // Right Arrow: +1 frame
                let fps = max(12.0, activeVideoDocument?.fps ?? 30.0)
                scrubVideo(to: videoPlayhead + 1.0 / fps)
                return true
            default:
                break
            }
            switch chars {
            case "j": shuttleVideoRate(direction: -1); return true
            case "k": shuttleVideoRate(direction: 0); return true
            case "l": shuttleVideoRate(direction: 1); return true
            case "i": markVideoInPoint(); return true
            case "o": markVideoOutPoint(); return true
            case "b": splitSelectedVideoClipAtPlayhead(); return true
            case "n": isSnappingEnabled.toggle(); return true
            case "m": addMarkerAtPlayhead(); return true
            default: return false
            }

        case .audio:
            switch chars {
            case "r": toggleAudioRecording(); return true
            case "a": showAudioAutomation.toggle(); return true
            case "b": splitSelectedAudioClipAtPlayhead(); return true
            default: return false
            }
        }
    }

    public func stopAllPlayback() {
        isVideoPlaying = false
        playbackTimer?.invalidate()
        audioEngine.stopPlayback()
    }
}
