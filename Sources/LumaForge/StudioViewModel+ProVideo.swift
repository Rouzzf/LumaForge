import AppKit
import CoreGraphics
import Foundation
import LumaCore
import LumaVideo
import UniformTypeIdentifiers

extension StudioViewModel {
    /// Applies Ripple, Roll, Slip, or Slide editing math to a clip according to `videoTrimMode`.
    public func applyTrimAction(clipID: UUID, deltaSeconds: Double) {
        guard let doc = activeVideoDocument,
              let track = doc.tracks.first(where: { $0.clips.contains(where: { $0.id == clipID }) }),
              let clip = track.clips.first(where: { $0.id == clipID }) else { return }

        switch videoTrimMode {
        case .select:
            trimVideoClip(clipID: clipID, leadingDelta: 0, trailingDelta: deltaSeconds)
        case .ripple:
            mutateProject(actionKey: "video.trim.ripple") { proj in
                let dIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
                guard dIdx < proj.videoDocuments.count,
                      let tIdx = proj.videoDocuments[dIdx].tracks.firstIndex(where: { $0.id == track.id }) else { return }
                _ = TimelineMath.rippleTrim(clipID: clipID, newDuration: clip.duration + deltaSeconds, in: &proj.videoDocuments[dIdx].tracks[tIdx])
            }
        case .roll:
            let sorted = track.clips.sorted { $0.startTime < $1.startTime }
            guard let pos = sorted.firstIndex(where: { $0.id == clipID }), pos + 1 < sorted.count else { return }
            let nextClip = sorted[pos + 1]
            mutateProject(actionKey: "video.trim.roll") { proj in
                let dIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
                guard dIdx < proj.videoDocuments.count,
                      let tIdx = proj.videoDocuments[dIdx].tracks.firstIndex(where: { $0.id == track.id }) else { return }
                _ = TimelineMath.rollEdit(leftClipID: clipID, rightClipID: nextClip.id, deltaSeconds: deltaSeconds, in: &proj.videoDocuments[dIdx].tracks[tIdx])
            }
        case .slip:
            mutateProject(actionKey: "video.trim.slip") { proj in
                let dIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
                guard dIdx < proj.videoDocuments.count,
                      let tIdx = proj.videoDocuments[dIdx].tracks.firstIndex(where: { $0.id == track.id }) else { return }
                _ = TimelineMath.slipClip(clipID: clipID, deltaSeconds: deltaSeconds, in: &proj.videoDocuments[dIdx].tracks[tIdx])
            }
        case .slide:
            mutateProject(actionKey: "video.trim.slide") { proj in
                let dIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
                guard dIdx < proj.videoDocuments.count,
                      let tIdx = proj.videoDocuments[dIdx].tracks.firstIndex(where: { $0.id == track.id }) else { return }
                _ = TimelineMath.slideClip(clipID: clipID, deltaSeconds: deltaSeconds, in: &proj.videoDocuments[dIdx].tracks[tIdx])
            }
        }
    }

    /// Packages selected clips (or the active clip's track) into a single nested `.compound` clip.
    public func createCompoundClipFromSelectedTrack() {
        guard let doc = activeVideoDocument,
              let targetClip = selectedVideoClip,
              let tIdx = doc.tracks.firstIndex(where: { $0.clips.contains(where: { $0.id == targetClip.id }) }) else { return }
        let selectedSet = selectedVideoClipIDs.isEmpty ? Set([targetClip.id]) : selectedVideoClipIDs
        let sourceClips = doc.tracks[tIdx].clips.filter { selectedSet.contains($0.id) }.sorted { $0.startTime < $1.startTime }
        guard !sourceClips.isEmpty else { return }

        let minStart = sourceClips.map(\.startTime).min() ?? 0
        let maxEnd = sourceClips.map { $0.startTime + $0.duration }.max() ?? (minStart + 1.0)
        let localChildren = sourceClips.map { c -> VideoClip in
            var copy = c
            copy.startTime = max(0, c.startTime - minStart)
            return copy
        }
        let compound = VideoClip(
            name: "Compound (\(localChildren.count))",
            sourceKind: .compound(clips: localChildren),
            startTime: minStart,
            duration: max(0.5, maxEnd - minStart)
        )
        mutateProject(actionKey: "video.makeCompoundClip") { proj in
            let dIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            guard dIdx < proj.videoDocuments.count, tIdx < proj.videoDocuments[dIdx].tracks.count else { return }
            proj.videoDocuments[dIdx].tracks[tIdx].clips.removeAll { selectedSet.contains($0.id) }
            proj.videoDocuments[dIdx].tracks[tIdx].clips.append(compound)
            proj.videoDocuments[dIdx].tracks[tIdx].clips.sort { $0.startTime < $1.startTime }
        }
        selectedVideoClipID = compound.id
        selectedVideoClipIDs = [compound.id]
    }

    /// Runs Apple Vision `VNTrackObjectRequest` across the selected clip and writes motion-follow keyframes onto it (or a companion overlay).
    public func runVisionMotionTrackOnSelectedClip() {
        guard let doc = activeVideoDocument, let clip = selectedVideoClip else { return }
        let pkg = packageURL
        let projSnap = project
        let initialBox = CGRect(x: 0.35, y: 0.35, width: 0.30, height: 0.30)
        statusMessage = l10n.t("video.motionTrack")

        Task.detached(priority: .userInitiated) { [weak self] in
            let result = MotionTrackerEngine.trackClip(
                in: doc,
                clipID: clip.id,
                project: projSnap,
                packageURL: pkg,
                initialNormalizedRect: initialBox
            )
            await MainActor.run { [weak self] in
                guard let self else { return }
                guard !result.samples.isEmpty else {
                    self.statusMessage = "Motion Track: 0 samples"
                    return
                }
                self.mutateProject(actionKey: "video.trackObject") { proj in
                    let dIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
                    guard dIdx < proj.videoDocuments.count else { return }
                    // Attach to a non-target overlay clip if present, otherwise to the tracked clip's transform keyframes
                    if let ovIdx = proj.videoDocuments[dIdx].tracks.firstIndex(where: { track in
                        track.kind == .video && track.clips.contains(where: { $0.id != clip.id })
                    }), let ovClipIdx = proj.videoDocuments[dIdx].tracks[ovIdx].clips.firstIndex(where: { $0.id != clip.id }) {
                        proj.videoDocuments[dIdx].tracks[ovIdx].clips[ovClipIdx].keyframes = result.keyframes
                    } else {
                        for tIdx in proj.videoDocuments[dIdx].tracks.indices {
                            if let cIdx = proj.videoDocuments[dIdx].tracks[tIdx].clips.firstIndex(where: { $0.id == clip.id }) {
                                proj.videoDocuments[dIdx].tracks[tIdx].clips[cIdx].keyframes = result.keyframes
                            }
                        }
                    }
                }
                self.statusMessage = "Motion Track: \(result.samples.count) keyframes"
            }
        }
    }

    public func exportEDLPanel() {
        guard let doc = activeVideoDocument else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "edl") ?? .plainText]
        panel.nameFieldStringValue = "\(doc.name).edl"
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        do {
            try EDLExporter.export(document: doc, to: dest)
            statusMessage = "\(l10n.t("export.success")): \(dest.lastPathComponent)"
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    /// Inserts an editable typography title clip onto a video track at the current playhead.
    public func addVideoTextTitleClip(text: String = "LumaForge Title") {
        let clip = VideoClip(
            name: text,
            sourceKind: .textTitle(TextStyleSpec(text: text, fontSize: 72, color: .white)),
            startTime: max(0, videoPlayhead),
            duration: 4.0
        )
        insertCreatedVideoClip(clip, preferredTrackKind: .video, actionKey: "video.addTitle")
    }

    /// Inserts a native SceneKit/Metal 3D primitive clip onto a video track at the current playhead.
    public func addVideo3DClip(primitive: Model3DPrimitiveKind = .torus) {
        let clip = VideoClip(
            name: "3D \(primitive.rawValue.capitalized)",
            sourceKind: .model3D(Model3DSpec(primitive: primitive)),
            startTime: max(0, videoPlayhead),
            duration: 4.0
        )
        insertCreatedVideoClip(clip, preferredTrackKind: .video, actionKey: "video.add3DClip")
    }

    /// Inserts an adjustment-grade clip onto an adjustment track (creating one if needed).
    public func addVideoAdjustmentClip() {
        let clip = VideoClip(
            name: l10n.t("video.addAdjustmentClip"),
            sourceKind: .adjustment,
            startTime: max(0, videoPlayhead),
            duration: 5.0,
            colorAdjustments: ColorAdjustments(contrast: 1.08, vibrance: 0.18)
        )
        insertCreatedVideoClip(clip, preferredTrackKind: .adjustment, actionKey: "video.addAdjustmentClip")
    }

    private func insertCreatedVideoClip(_ clip: VideoClip, preferredTrackKind: TimelineTrackKind, actionKey: String) {
        mutateProject(actionKey: actionKey) { proj in
            let dIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            guard dIdx < proj.videoDocuments.count else { return }
            let tIdx: Int
            if let existing = proj.videoDocuments[dIdx].tracks.firstIndex(where: { $0.kind == preferredTrackKind }) {
                tIdx = existing
            } else {
                let trackName = preferredTrackKind == .adjustment
                    ? l10n.t("video.trackKind.adjustment")
                    : "V\(proj.videoDocuments[dIdx].tracks.filter { $0.kind == .video }.count + 1)"
                proj.videoDocuments[dIdx].tracks.append(TimelineTrack(name: trackName, kind: preferredTrackKind))
                tIdx = proj.videoDocuments[dIdx].tracks.count - 1
            }
            proj.videoDocuments[dIdx].tracks[tIdx].clips.append(clip)
            proj.videoDocuments[dIdx].tracks[tIdx].clips.sort { $0.startTime < $1.startTime }
        }
        selectedVideoClipID = clip.id
        selectedVideoClipIDs = [clip.id]
        refreshVideoPreview()
    }
}
