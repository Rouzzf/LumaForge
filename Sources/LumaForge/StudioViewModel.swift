import AppKit
@preconcurrency import CoreImage
import Foundation
import LumaAudio
import LumaCore
import LumaLocalization
import LumaPlugins
import LumaRender
import LumaVideo
import Observation
import UniformTypeIdentifiers

public enum ImageTool: String, CaseIterable, Sendable {
    case select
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
    public let pluginManager = PluginManager.shared
    public let videoExporter = VideoExporter()

    // UI State
    public var showCommandPalette = false
    public var showExportSheet = false
    public var showPluginManager = false
    public var statusMessage: String = ""

    // Image Studio State
    public var activeImageTool: ImageTool = .select
    public var selectedLayerID: UUID?
    public var canvasZoom: Double = 1.0
    public var canvasPan: CGSize = .zero
    public var showCanvasGrid: Bool = false
    public var imageRenderVersion: Int = 0

    // Audio Studio State
    public var selectedAudioTrackID: UUID?
    public var audioPlayhead: Double = 0
    public var audioViewMode: Int = 0 // 0 = Waveform, 1 = Spectrogram
    public var audioBottomTab: Int = 0 // 0 = Piano Roll, 1 = Mixer & DSP
    public var waveformCache: [UUID: WaveformAnalysis] = [:]

    // Video Studio State
    public var selectedVideoClipID: UUID?
    public var videoPlayhead: Double = 0
    public var isVideoPlaying: Bool = false
    public var videoPreviewImage: CGImage?
    public var timelineZoom: Double = 70.0 // pixels per second

    // Export State
    public var isExporting: Bool = false
    public var exportProgress: Double = 0

    private var playbackTimer: Timer?

    public init(project: LumaProject = .makeStarterProject()) {
        self.project = project
        self.selectedLayerID = project.imageDocuments.first?.layers.last?.id
        self.selectedAudioTrackID = project.audioDocuments.first?.tracks.first?.id
        self.selectedVideoClipID = project.videoDocuments.first?.tracks.first?.clips.first?.id
        self.pluginManager.reloadAll(projectURL: nil, renderEngine: renderEngine, localization: l10n)
        refreshVideoPreview()
        refreshAudioWaveforms()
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
        imageRenderVersion += 1
        refreshVideoPreview()
    }

    public func undo() {
        if let prev = history.undo() {
            project = prev
            imageRenderVersion += 1
            refreshVideoPreview()
            refreshAudioWaveforms()
        }
    }

    public func redo() {
        if let next = history.redo() {
            project = next
            imageRenderVersion += 1
            refreshVideoPreview()
            refreshAudioWaveforms()
        }
    }

    // MARK: - Persistence (.luma Folder Package)

    public func newStarterProject() {
        stopAllPlayback()
        history.clear()
        project = .makeStarterProject()
        packageURL = nil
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
                statusMessage = "Saved \(finalURL.lastPathComponent)"
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }

    private func ensureTemporaryPackageIfNeeded() throws -> URL {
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
        guard let id = selectedLayerID else { return }
        mutateProject(actionKey: "common.delete") { proj in
            let docIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            guard docIdx < proj.imageDocuments.count else { return }
            proj.imageDocuments[docIdx].layers.removeAll { $0.id == id }
        }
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

    private func updateLayerInProject(_ proj: inout LumaProject, layerID: UUID, _ mutate: (inout ImageLayer) -> Void) {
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
        playbackTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.audioEngine.isPlaying else { return }
                self.audioPlayhead += 1.0 / 30.0
            }
        }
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
        guard let doc = activeVideoDocument else { return }
        videoPreviewImage = compositor.renderCGFrame(document: doc, project: project, packageURL: packageURL, at: videoPlayhead)
    }

    public func toggleVideoPlayback() {
        if isVideoPlaying {
            isVideoPlaying = false
            playbackTimer?.invalidate()
            audioEngine.stopPlayback()
            return
        }
        guard let doc = activeVideoDocument else { return }
        isVideoPlaying = true
        if let audioDoc = activeAudioDocument {
            audioEngine.play(document: audioDoc, project: project, packageURL: packageURL, fromSeconds: videoPlayhead)
        }
        let fps = max(15.0, min(30.0, doc.fps))
        let step = 1.0 / fps
        playbackTimer?.invalidate()
        playbackTimer = Timer.scheduledTimer(withTimeInterval: step, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isVideoPlaying, let currentDoc = self.activeVideoDocument else { return }
                self.videoPlayhead += step
                if self.videoPlayhead >= currentDoc.durationSeconds {
                    self.videoPlayhead = 0
                    self.isVideoPlaying = false
                    self.playbackTimer?.invalidate()
                    self.audioEngine.stopPlayback()
                }
                self.refreshVideoPreview()
            }
        }
    }

    public func scrubVideo(to time: Double) {
        let maxDur = activeVideoDocument?.durationSeconds ?? 10
        videoPlayhead = max(0, min(maxDur, time))
        refreshVideoPreview()
    }

    public func importVideoOrAudioToTimelinePanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie, .audio, .mp3, .wav]
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                do {
                    let pkg = try ensureTemporaryPackageIfNeeded()
                    let isAudioOnly = ["wav", "mp3", "m4a", "aiff", "flac"].contains(url.pathExtension.lowercased())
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
        default: break
        }
    }

    public func stopAllPlayback() {
        isVideoPlaying = false
        playbackTimer?.invalidate()
        audioEngine.stopPlayback()
    }
}
