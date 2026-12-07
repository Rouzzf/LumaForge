import LumaCore
import LumaRender
import SwiftUI

struct VideoStudioView: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        HSplitView {
            // Left + Center: Monitor & Multi-Track Timeline
            VSplitView {
                // Top: GPU Video Preview Monitor + Transport
                VStack(spacing: 0) {
                    ZStack {
                        Color.black
                        if let cg = vm.videoPreviewImage {
                            Image(nsImage: NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)))
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    Divider()
                    videoTransportBar
                }
                .frame(minHeight: 250)

                // Bottom: Multi-Track Nonlinear Timeline
                videoTimelinePanel
                    .frame(minHeight: 230)
            }
            .frame(minWidth: 560)

            // Right: Clip & Subtitle Inspector
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let clip = vm.selectedVideoClip {
                        clipInspector(clip: clip)
                    }
                    subtitleInspector
                }
                .padding(12)
            }
            .frame(minWidth: 280, idealWidth: 315, maxWidth: 365)
        }
    }

    private var videoTransportBar: some View {
        HStack(spacing: 8) {
            Button { vm.shuttleVideo(stepSeconds: -1.0) } label: { Image(systemName: "backward.fill") }
                .controlSize(.small)
                .help("J (-1s)")

            Button {
                vm.scrubVideo(to: vm.videoPlayhead - (1.0 / 30.0))
            } label: {
                Image(systemName: "backward.frame.fill")
            }
            .controlSize(.small)

            Button {
                vm.toggleVideoPlayback()
            } label: {
                Image(systemName: vm.isVideoPlaying ? "pause.fill" : "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

            Button {
                vm.scrubVideo(to: vm.videoPlayhead + (1.0 / 30.0))
            } label: {
                Image(systemName: "forward.frame.fill")
            }
            .controlSize(.small)

            Button { vm.shuttleVideo(stepSeconds: 1.0) } label: { Image(systemName: "forward.fill") }
                .controlSize(.small)
                .help("L (+1s)")

            if let doc = vm.activeVideoDocument {
                Text(String(format: "%.2fs / %.2fs", vm.videoPlayhead, doc.durationSeconds))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button { vm.jumpToMarker(next: false) } label: { Image(systemName: "chevron.left.circle") }
                .controlSize(.small)
                .help("Previous Marker")
            Button { vm.addMarkerAtPlayhead() } label: {
                Label("M", systemImage: "bookmark.fill")
                    .font(.system(size: 11))
            }
            .controlSize(.small)
            Button { vm.jumpToMarker(next: true) } label: { Image(systemName: "chevron.right.circle") }
                .controlSize(.small)
                .help("Next Marker")

            Button {
                vm.splitSelectedVideoClipAtPlayhead()
            } label: {
                Label("Split (\(vm.keymap.shortcutHint(for: "split")))", systemImage: "scissors")
                    .font(.system(size: 11))
            }
            .controlSize(.small)

            Button {
                vm.captureVideoFrameToImageStudio()
            } label: {
                Label(vm.l10n.t("action.captureFrameToImage"), systemImage: "camera.viewfinder")
                    .font(.system(size: 11))
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private var videoTimelinePanel: some View {
        VStack(spacing: 0) {
            // Timeline Action Strip
            HStack(spacing: 8) {
                Button { vm.importVideoOrAudioToTimelinePanel() } label: {
                    Label(vm.l10n.t("video.importMedia"), systemImage: "plus.rectangle.on.folder")
                        .font(.system(size: 11))
                }
                .controlSize(.small)

                Button { vm.sendActiveImageToVideoTimeline() } label: {
                    Label(vm.l10n.t("action.insertImageComp"), systemImage: "photo.badge.plus")
                        .font(.system(size: 11))
                }
                .controlSize(.small)

                Button { vm.sendActiveAudioToVideoTimeline() } label: {
                    Label(vm.l10n.t("action.insertAudioDoc"), systemImage: "music.note.list")
                        .font(.system(size: 11))
                }
                .controlSize(.small)

                Button { vm.importSubtitleFilePanel() } label: {
                    Label("SRT/VTT", systemImage: "captions.bubble")
                        .font(.system(size: 11))
                }
                .controlSize(.small)

                Menu {
                    Button("+ Video Track") { vm.addVideoTrack(kind: .video) }
                    Button("+ Audio Track") { vm.addVideoTrack(kind: .audio) }
                    Button("+ Adjustment Track") { vm.addVideoTrack(kind: .adjustment) }
                } label: {
                    Label("+ Track", systemImage: "rectangle.stack.badge.plus")
                        .font(.system(size: 11))
                }
                .controlSize(.small)

                Menu {
                    Button(vm.l10n.t("ai.autoColor")) { vm.runAIAutoColor() }
                    Button(vm.l10n.t("ai.smartReframe")) { vm.runAISmartReframe() }
                    Button(vm.l10n.t("ai.detectBeats")) { vm.runAIDetectBeats() }
                    Button(vm.l10n.t("ai.autoCaptions")) { vm.runAIAutoCaptions() }
                } label: {
                    Label(vm.l10n.t("ai.magicBar"), systemImage: "sparkles")
                        .font(.system(size: 11))
                }
                .controlSize(.small)

                Spacer()

                Toggle(isOn: $vm.isSnappingEnabled) {
                    Label(vm.l10n.t("video.snap"), systemImage: "magnet")
                        .font(.system(size: 10))
                }
                .toggleStyle(.button)
                .controlSize(.small)
                .help("\(vm.l10n.t("video.snap")) (N)")

                Slider(value: $vm.timelineZoom, in: 30...160)
                    .frame(width: 100)
                    .controlSize(.small)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.bar)

            Divider()

            ScrollView([.horizontal, .vertical]) {
                if let doc = vm.activeVideoDocument {
                    let totalWidth = max(720, CGFloat(doc.durationSeconds + 4) * CGFloat(vm.timelineZoom))
                    VStack(alignment: .leading, spacing: 6) {
                        // Time Ruler (click & drag to scrub)
                        HStack(spacing: 0) {
                            Text("Time")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 175, alignment: .leading)
                                .padding(.horizontal, 8)

                            ZStack(alignment: .leading) {
                                Rectangle()
                                    .fill(Color.primary.opacity(0.06))
                                    .frame(width: totalWidth, height: 24)
                                ForEach(0...Int(ceil(doc.durationSeconds + 2)), id: \.self) { sec in
                                    Text("\(sec)s")
                                        .font(.system(size: 9, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .offset(x: CGFloat(sec) * CGFloat(vm.timelineZoom) + 4)
                                }
                                ForEach(doc.markers) { marker in
                                    Circle()
                                        .fill(marker.kind == .beat ? Color.purple : Color.green)
                                        .frame(width: 7, height: 7)
                                        .offset(x: CGFloat(marker.time) * CGFloat(vm.timelineZoom) - 3.5, y: 7)
                                        .help(marker.label)
                                }
                                Rectangle()
                                    .fill(Color.orange)
                                    .frame(width: 2, height: 24)
                                    .offset(x: CGFloat(vm.videoPlayhead) * CGFloat(vm.timelineZoom))
                            }
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { val in
                                        let t = max(0, Double(val.location.x) / vm.timelineZoom)
                                        vm.scrubVideo(to: t)
                                    }
                            )
                        }

                        // Track Lanes with Interactive Draggable & Trimmable Clips
                        ForEach(doc.tracks) { track in
                            HStack(spacing: 0) {
                                // Track Header Controls (Hide / Mute / Lock)
                                HStack(spacing: 5) {
                                    Text(track.name)
                                        .font(.system(size: 11, weight: .medium))
                                        .lineLimit(1)
                                    Spacer()
                                    Button {
                                        toggleTrackFlag(trackID: track.id, keyPath: \.isHidden)
                                    } label: {
                                        Image(systemName: track.isHidden ? "eye.slash" : "eye")
                                            .font(.system(size: 10))
                                            .foregroundStyle(track.isHidden ? .orange : .secondary)
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        toggleTrackFlag(trackID: track.id, keyPath: \.isMuted)
                                    } label: {
                                        Image(systemName: track.isMuted ? "speaker.slash.fill" : "speaker.wave.2")
                                            .font(.system(size: 10))
                                            .foregroundStyle(track.isMuted ? .red : .secondary)
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        toggleTrackFlag(trackID: track.id, keyPath: \.isLocked)
                                    } label: {
                                        Image(systemName: track.isLocked ? "lock.fill" : "lock.open")
                                            .font(.system(size: 10))
                                            .foregroundStyle(track.isLocked ? .yellow : .secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .frame(width: 175)
                                .padding(.horizontal, 8)
                                .frame(height: 48)
                                .background(Color.primary.opacity(0.05))

                                ZStack(alignment: .leading) {
                                    Rectangle()
                                        .fill(Color.black.opacity(0.22))
                                        .frame(width: totalWidth, height: 48)

                                    ForEach(track.clips) { clip in
                                        InteractiveTimelineClipView(
                                            clip: clip,
                                            isSelected: vm.selectedVideoClipID == clip.id,
                                            isLocked: track.isLocked,
                                            zoom: vm.timelineZoom,
                                            tint: colorForClip(clip.sourceKind),
                                            onSelect: { vm.selectedVideoClipID = clip.id },
                                            onDragStart: { vm.beginInteractiveEdit(actionKey: "menu.edit") },
                                            onMoveStartTime: { newStart in vm.moveVideoClip(clipID: clip.id, toStartTime: newStart) },
                                            onTrim: { leadDelta, trailDelta in vm.trimVideoClip(clipID: clip.id, leadingDelta: leadDelta, trailingDelta: trailDelta) },
                                            onDragEnd: { vm.commitInteractiveEdit() },
                                            onSplit: {
                                                vm.selectedVideoClipID = clip.id
                                                vm.splitSelectedVideoClipAtPlayhead()
                                            },
                                            onDuplicate: {
                                                vm.selectedVideoClipID = clip.id
                                                vm.duplicateSelectedVideoClip()
                                            },
                                            onRippleDelete: {
                                                vm.selectedVideoClipID = clip.id
                                                vm.deleteSelectedVideoClip(ripple: true)
                                            },
                                            onDelete: {
                                                vm.selectedVideoClipID = clip.id
                                                vm.deleteSelectedVideoClip(ripple: false)
                                            }
                                        )
                                    }

                                    // Playhead indicator
                                    Rectangle()
                                        .fill(Color.orange)
                                        .frame(width: 2, height: 48)
                                        .offset(x: CGFloat(vm.videoPlayhead) * CGFloat(vm.timelineZoom))
                                }
                            }
                        }
                    }
                    .padding(10)
                }
            }
        }
    }

    private func toggleTrackFlag(trackID: UUID, keyPath: WritableKeyPath<TimelineTrack, Bool>) {
        vm.mutateProject(actionKey: "common.tracks") { proj in
            let dIdx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
            if let tIdx = proj.videoDocuments[dIdx].tracks.firstIndex(where: { $0.id == trackID }) {
                proj.videoDocuments[dIdx].tracks[tIdx][keyPath: keyPath].toggle()
            }
        }
    }

    @ViewBuilder
    private func clipInspector(clip: VideoClip) -> some View {
        let binding = Binding<VideoClip>(
            get: { vm.selectedVideoClip ?? clip },
            set: { updated in vm.updateSelectedVideoClip { $0 = updated } }
        )

        InspectorCard(title: clip.name) {
            LabeledSliderRow(vm.l10n.t("video.speed"), value: binding.speed, in: 0.25...4.0, defaultValue: 1.0, format: "%.2fx")

            HStack {
                Text(vm.l10n.t("video.transitionIn")).font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: Binding(
                    get: { binding.wrappedValue.transitionIn?.transitionID ?? "none" },
                    set: { id in
                        binding.wrappedValue.transitionIn = (id == "none") ? nil : TransitionSpec(transitionID: id, duration: 0.6)
                    }
                )) {
                    Text(vm.l10n.t("common.none")).tag("none")
                    ForEach(EffectCatalog.builtInTransitions) { tr in
                        Text(vm.l10n.t(tr.nameKey)).tag(tr.id)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
            }
        }

        TransformInspectorSection(
            l10n: vm.l10n,
            transform: binding.transform,
            opacity: binding.opacity,
            blendMode: binding.blendMode
        )

        ColorGradingSection(l10n: vm.l10n, adjustments: binding.colorAdjustments)

        VisualEffectsSection(
            l10n: vm.l10n,
            availableEffects: vm.renderEngine.allAvailableEffects(),
            effects: binding.effects
        )
    }

    private var subtitleInspector: some View {
        InspectorCard(title: vm.l10n.t("video.subtitles"), initiallyExpanded: false) {
            Button(vm.l10n.t("video.addSubtitle")) {
                vm.mutateProject(actionKey: "video.addSubtitle") { proj in
                    let idx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
                    proj.videoDocuments[idx].subtitles.append(
                        SubtitleCue(startTime: vm.videoPlayhead, endTime: vm.videoPlayhead + 2.5, text: "New Subtitle")
                    )
                }
            }
            .controlSize(.small)

            if let doc = vm.activeVideoDocument {
                ForEach(doc.subtitles) { cue in
                    HStack {
                        Text(String(format: "%.1fs", cue.startTime))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                        TextField("", text: Binding(
                            get: { cue.text },
                            set: { newText in
                                vm.mutateProject(actionKey: "video.subtitles") { proj in
                                    let idx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
                                    if let cIdx = proj.videoDocuments[idx].subtitles.firstIndex(where: { $0.id == cue.id }) {
                                        proj.videoDocuments[idx].subtitles[cIdx].text = newText
                                    }
                                }
                            }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11))
                    }
                }
            }
        }
    }

    private func colorForClip(_ kind: VideoClipSourceKind) -> Color {
        switch kind {
        case .videoAsset: return .blue
        case .audioAsset, .audioDocument: return .teal
        case .imageDocument: return .indigo
        case .textTitle: return .purple
        case .model3D: return .orange
        case .adjustment: return .pink
        }
    }
}

private struct InteractiveTimelineClipView: View {
    let clip: VideoClip
    let isSelected: Bool
    let isLocked: Bool
    let zoom: Double
    let tint: Color
    let onSelect: () -> Void
    let onDragStart: () -> Void
    let onMoveStartTime: (Double) -> Void
    let onTrim: (Double, Double) -> Void
    let onDragEnd: () -> Void
    let onSplit: () -> Void
    let onDuplicate: () -> Void
    let onRippleDelete: () -> Void
    let onDelete: () -> Void

    @State private var dragBaseStart: Double?
    @State private var lastTrimTranslation: CGFloat = 0

    var body: some View {
        let clipX = CGFloat(clip.startTime) * CGFloat(zoom)
        let clipW = max(32, CGFloat(clip.duration) * CGFloat(zoom))

        ZStack {
            RoundedRectangle(cornerRadius: 6)
                .fill(tint.opacity(isSelected ? 0.92 : 0.72))
            HStack(spacing: 0) {
                // Left Trim Handle
                if isSelected && !isLocked {
                    Rectangle()
                        .fill(Color.white.opacity(0.85))
                        .frame(width: 6, height: 34)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                        .gesture(
                            DragGesture()
                                .onChanged { val in
                                    if dragBaseStart == nil {
                                        dragBaseStart = clip.startTime
                                        onDragStart()
                                        lastTrimTranslation = 0
                                    }
                                    let deltaSec = Double(val.translation.width - lastTrimTranslation) / zoom
                                    lastTrimTranslation = val.translation.width
                                    onTrim(deltaSec, 0)
                                }
                                .onEnded { _ in
                                    dragBaseStart = nil
                                    lastTrimTranslation = 0
                                    onDragEnd()
                                }
                        )
                }

                Text(clip.name)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)

                // Right Trim Handle
                if isSelected && !isLocked {
                    Rectangle()
                        .fill(Color.white.opacity(0.85))
                        .frame(width: 6, height: 34)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                        .gesture(
                            DragGesture()
                                .onChanged { val in
                                    if dragBaseStart == nil {
                                        dragBaseStart = clip.startTime
                                        onDragStart()
                                        lastTrimTranslation = 0
                                    }
                                    let deltaSec = Double(val.translation.width - lastTrimTranslation) / zoom
                                    lastTrimTranslation = val.translation.width
                                    onTrim(0, deltaSec)
                                }
                                .onEnded { _ in
                                    dragBaseStart = nil
                                    lastTrimTranslation = 0
                                    onDragEnd()
                                }
                        )
                }
            }
        }
        .frame(width: clipW, height: 40)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(isSelected ? Color.white : Color.clear, lineWidth: 2)
        )
        .offset(x: clipX)
        .onTapGesture { onSelect() }
        .gesture(
            DragGesture()
                .onChanged { val in
                    guard !isLocked else { return }
                    if dragBaseStart == nil {
                        onSelect()
                        dragBaseStart = clip.startTime
                        onDragStart()
                    }
                    let deltaSec = Double(val.translation.width) / zoom
                    onMoveStartTime((dragBaseStart ?? clip.startTime) + deltaSec)
                }
                .onEnded { _ in
                    dragBaseStart = nil
                    onDragEnd()
                }
        )
        .contextMenu {
            Button("Split (B)", action: onSplit)
            Button("Duplicate (⌘D)", action: onDuplicate)
            Divider()
            Button("Ripple Delete", role: .destructive, action: onRippleDelete)
            Button("Delete", role: .destructive, action: onDelete)
        }
    }
}
