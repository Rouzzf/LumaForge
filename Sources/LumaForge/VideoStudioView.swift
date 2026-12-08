import LumaCore
import LumaRender
import SwiftUI

struct VideoStudioView: View {
    @Bindable var vm: StudioViewModel
    @State private var selectedKeyframeProperty: KeyframeProperty = .positionY

    var body: some View {
        HStack(spacing: 0) {
            // Left + Center: Persona-Adaptive Monitor + Multi-Track Timeline
            VSplitView {
                // Top: Express Casual Bar (Easy Mode) + GPU Video Preview Monitor + Optional Broadcast Scopes Dock (Pro Editor)
                VStack(spacing: 0) {
                    if vm.persona.showsQuickMagicBar {
                        casualShortVideoBar
                        Divider()
                    }

                    HStack(spacing: 0) {
                        MetalCanvasView(
                            ciImage: vm.currentVideoCI(),
                            showCheckerboard: false,
                            zoom: 1.0,
                            pan: .zero,
                            renderVersion: vm.videoRenderVersion,
                            docSize: CGSize(
                                width: CGFloat(vm.activeVideoDocument?.width ?? 1920),
                                height: CGFloat(vm.activeVideoDocument?.height ?? 1080)
                            ),
                            onDragDelta: { _ in }
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        if vm.persona.showsBroadcastScopesDock {
                            Divider()
                            BroadcastVideoScopesDock(vm: vm)
                                .frame(width: 200)
                        }
                    }

                    Divider()
                    videoTransportBar
                }
                .frame(minHeight: 250)

                // Bottom: Multi-Track Nonlinear Timeline
                videoTimelinePanel
                    .frame(minHeight: 220)
            }
            .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
            .layoutPriority(1)

            Divider()

            // Right: Persona-Adaptive Clip & Subtitle Inspector
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if vm.persona.showsDevCodeInspector {
                        VideoDeveloperTelemetryCard(vm: vm)
                    }
                    if let clip = vm.selectedVideoClip {
                        if vm.persona.usesSimplifiedTools {
                            casualVideoClipInspector(clip: clip)
                        } else {
                            clipInspector(clip: clip)
                        }
                    }
                    subtitleInspector
                }
                .padding(12)
            }
            .frame(width: vm.persona.showsDevCodeInspector ? 310 : 286)
        }
    }

    private var videoTransportBar: some View {
        HStack(spacing: 6) {
            StudioIconButton(systemImage: "backward.fill", size: 24, helpText: "J (-1s)") {
                vm.shuttleVideo(stepSeconds: -1.0)
            }
            StudioIconButton(systemImage: "backward.frame.fill", size: 24, helpText: "-1 Frame") {
                vm.scrubVideo(to: vm.videoPlayhead - (1.0 / 30.0))
            }
            StudioIconButton(
                systemImage: vm.isVideoPlaying ? "pause.fill" : "play.fill",
                size: 26,
                isActive: vm.isVideoPlaying,
                helpText: vm.keymap.shortcutHint(for: "playPause")
            ) {
                vm.toggleVideoPlayback()
            }
            StudioIconButton(systemImage: "forward.frame.fill", size: 24, helpText: "+1 Frame") {
                vm.scrubVideo(to: vm.videoPlayhead + (1.0 / 30.0))
            }
            StudioIconButton(systemImage: "forward.fill", size: 24, helpText: "L (+1s)") {
                vm.shuttleVideo(stepSeconds: 1.0)
            }
            StudioIconButton(
                systemImage: "repeat",
                size: 24,
                isActive: vm.isVideoLoopEnabled,
                activeColor: .accentColor,
                helpText: vm.l10n.t("video.loop")
            ) {
                vm.isVideoLoopEnabled.toggle()
            }

            if let doc = vm.activeVideoDocument {
                Text("\(TimelineMath.formatSMPTE(seconds: vm.videoPlayhead, fps: doc.fps)) / \(TimelineMath.formatSMPTE(seconds: doc.durationSeconds, fps: doc.fps))")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            StudioIconButton(systemImage: "chevron.left", size: 24, helpText: "Previous Marker") {
                vm.jumpToMarker(next: false)
            }
            StudioIconButton(systemImage: "bookmark.fill", size: 24, helpText: "\(vm.l10n.t("video.addMarker")) (M)") {
                vm.addMarkerAtPlayhead()
            }
            StudioIconButton(systemImage: "chevron.right", size: 24, helpText: "Next Marker") {
                vm.jumpToMarker(next: true)
            }

            Divider().frame(height: 14)

            StudioIconButton(
                systemImage: "scissors",
                size: 24,
                helpText: "\(vm.l10n.t("action.splitClip")) (\(vm.keymap.shortcutHint(for: "split")))"
            ) {
                vm.splitSelectedVideoClipAtPlayhead()
            }
            StudioIconButton(
                systemImage: "camera.viewfinder",
                size: 24,
                helpText: vm.l10n.t("action.captureFrameToImage")
            ) {
                vm.captureVideoFrameToImageStudio()
            }
            StudioIconButton(
                systemImage: "snowflake",
                size: 24,
                helpText: "\(vm.l10n.t("video.freezeFrame")) (⇧F)"
            ) {
                vm.insertFreezeFrameAtPlayhead()
            }

            if !vm.persona.usesSimplifiedTools {
                Divider().frame(height: 14)

                StudioIconButton(
                    systemImage: "bolt.circle",
                    size: 24,
                    isActive: vm.useProxyMedia,
                    activeColor: .yellow,
                    helpText: vm.l10n.t("video.proxyToggle")
                ) {
                    vm.useProxyMedia.toggle()
                    vm.videoPipeline.invalidateCache()
                    vm.refreshVideoPreview()
                }
                StudioIconButton(
                    systemImage: vm.isGeneratingProxies ? "hourglass" : "film.circle",
                    size: 24,
                    helpText: vm.l10n.t("video.generateProxies")
                ) {
                    vm.generateProxiesForVideoTimeline()
                }
                .disabled(vm.isGeneratingProxies)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(.bar)
    }

    private var videoTimelinePanel: some View {
        VStack(spacing: 0) {
            // Compact Timeline Action Strip
            HStack(spacing: 6) {
                Menu {
                    Button(vm.l10n.t("video.importMedia")) { vm.importVideoOrAudioToTimelinePanel() }
                    Button(vm.l10n.t("video.addTitle")) { vm.addVideoTextTitleClip() }
                    Button(vm.l10n.t("video.add3DClip")) { vm.addVideo3DClip() }
                    Button(vm.l10n.t("video.addAdjustmentClip")) { vm.addVideoAdjustmentClip() }
                    Divider()
                    Button(vm.l10n.t("action.insertImageComp")) { vm.sendActiveImageToVideoTimeline() }
                    Button(vm.l10n.t("action.insertAudioDoc")) { vm.sendActiveAudioToVideoTimeline() }
                    Button(vm.l10n.t("video.importSRT")) { vm.importSubtitleFilePanel() }
                    Divider()
                    Button(vm.l10n.t("video.addVideoTrack")) { vm.addVideoTrack(kind: .video) }
                    Button(vm.l10n.t("video.addAudioTrack")) { vm.addVideoTrack(kind: .audio) }
                    Button(vm.l10n.t("video.addAdjustmentTrack")) { vm.addVideoTrack(kind: .adjustment) }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                        Text(vm.l10n.t("common.add"))
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                    }
                    .fixedSize()
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.07)))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Menu {
                    Button(vm.l10n.t("ai.autoColor")) { vm.runAIAutoColor() }
                    Button(vm.l10n.t("ai.smartReframe")) { vm.runAISmartReframe() }
                    Button(vm.l10n.t("ai.detectBeats")) { vm.runAIDetectBeats() }
                    Button(vm.l10n.t("ai.autoCaptions")) { vm.runAIAutoCaptions() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                        Text("AI")
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                    }
                    .fixedSize()
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(Capsule().fill(Color.purple.opacity(0.18)))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Spacer(minLength: 8)

                if !vm.persona.usesSimplifiedTools {
                    Picker("", selection: $vm.videoTrimMode) {
                        ForEach(TimelineTrimMode.allCases, id: \.self) { m in
                            Text(vm.l10n.t(m.localizationKey)).tag(m)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.mini)
                    .frame(width: 96)
                    .help(vm.l10n.t("video.trimMode"))

                    if let clipID = vm.selectedVideoClipID, vm.videoTrimMode != .select {
                        Button("-0.5s") { vm.applyTrimAction(clipID: clipID, deltaSeconds: -0.5) }.controlSize(.mini)
                        Button("+0.5s") { vm.applyTrimAction(clipID: clipID, deltaSeconds: 0.5) }.controlSize(.mini)
                    }

                    if vm.isVideoPlaying || abs(vm.videoPlaybackRate - 1.0) > 0.1 {
                        Text(String(format: "%.1fx", vm.videoPlaybackRate))
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.orange.opacity(0.24)))
                    }

                    Button("I") { vm.markVideoInPoint() }
                        .controlSize(.mini)
                        .help("\(vm.l10n.t("video.markIn")) (I)")
                    Button("O") { vm.markVideoOutPoint() }
                        .controlSize(.mini)
                        .help("\(vm.l10n.t("video.markOut")) (O)")
                    if vm.activeVideoDocument?.inPoint != nil, vm.activeVideoDocument?.outPoint != nil {
                        Button {
                            vm.extractVideoInOutRange()
                        } label: {
                            Image(systemName: "scissors.badge.ellipsis")
                        }
                        .controlSize(.mini)
                        .help(vm.l10n.t("video.extractRange"))
                    }
                }

                StudioIconButton(
                    systemImage: "magnet",
                    size: 24,
                    isActive: vm.isSnappingEnabled,
                    helpText: "\(vm.l10n.t("video.snap")) (N)"
                ) {
                    vm.isSnappingEnabled.toggle()
                }

                Slider(value: $vm.timelineZoom, in: 30...160)
                    .frame(width: 82)
                    .controlSize(.small)
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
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
                                if let inT = doc.inPoint {
                                    let outT = max(inT + 0.1, doc.outPoint ?? doc.durationSeconds)
                                    Rectangle()
                                        .fill(Color.accentColor.opacity(0.28))
                                        .frame(width: CGFloat(outT - inT) * CGFloat(vm.timelineZoom), height: 24)
                                        .offset(x: CGFloat(inT) * CGFloat(vm.timelineZoom))
                                }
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
                        ForEach(Array(doc.tracks.enumerated()), id: \.element.id) { trackIndex, track in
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
                                        let isClipSelected = vm.selectedVideoClipID == clip.id || vm.selectedVideoClipIDs.contains(clip.id)
                                        let useBatchShift = vm.selectedVideoClipIDs.count > 1 && vm.selectedVideoClipIDs.contains(clip.id)
                                        InteractiveTimelineClipView(
                                            clip: clip,
                                            isSelected: isClipSelected,
                                            isBatchSelected: useBatchShift,
                                            isLocked: track.isLocked,
                                            zoom: vm.timelineZoom,
                                            tint: colorForClip(clip.sourceKind),
                                            thumbnails: vm.clipThumbnails[clip.id] ?? [],
                                            waveformPeaks: vm.videoClipWaveforms[clip.id] ?? [],
                                            onAppearLoadThumbnails: {
                                                vm.refreshClipThumbnails(for: clip)
                                                vm.refreshVideoClipWaveform(for: clip)
                                            },
                                            onSelect: {
                                                if NSEvent.modifierFlags.contains(.command) {
                                                    if vm.selectedVideoClipIDs.contains(clip.id) {
                                                        vm.selectedVideoClipIDs.remove(clip.id)
                                                    } else {
                                                        if let prev = vm.selectedVideoClipID { vm.selectedVideoClipIDs.insert(prev) }
                                                        vm.selectedVideoClipIDs.insert(clip.id)
                                                    }
                                                } else {
                                                    vm.selectedVideoClipIDs = [clip.id]
                                                }
                                                vm.selectedVideoClipID = clip.id
                                            },
                                            onDragStart: { vm.beginInteractiveEdit(actionKey: "menu.edit") },
                                            onMoveStartTime: { newStart in vm.moveVideoClip(clipID: clip.id, toStartTime: newStart) },
                                            onBatchShiftDelta: { deltaSec in vm.batchShiftSelectedClips(deltaSeconds: deltaSec) },
                                            onMoveAcrossTracks: { deltaTracks, newStart in
                                                let targetIdx = max(0, min(doc.tracks.count - 1, trackIndex + deltaTracks))
                                                vm.moveVideoClipAcrossTracks(clipID: clip.id, toTrackID: doc.tracks[targetIdx].id, newStartTime: newStart)
                                            },
                                            onMoveKeyframe: { fromTime, toTime in
                                                vm.moveVideoClipKeyframe(clipID: clip.id, fromTime: fromTime, toTime: toTime)
                                            },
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
                                            },
                                            onDetachAudio: {
                                                vm.selectedVideoClipID = clip.id
                                                vm.detachAudioFromSelectedVideoClip()
                                            },
                                            splitLabel: "\(vm.l10n.t("action.splitClip")) (B)",
                                            duplicateLabel: "\(vm.l10n.t("common.duplicate")) (⌘D)",
                                            detachAudioLabel: vm.l10n.t("video.detachAudio"),
                                            rippleDeleteLabel: vm.l10n.t("video.rippleDelete"),
                                            deleteLabel: vm.l10n.t("common.delete")
                                        )
                                    }

                                    // Playhead indicator
                                    Rectangle()
                                        .fill(Color.orange)
                                        .frame(width: 2, height: 48)
                                        .offset(x: CGFloat(vm.videoPlayhead) * CGFloat(vm.timelineZoom))
                                }
                            }
                            .zIndex(track.clips.contains(where: { $0.id == vm.selectedVideoClipID }) ? 2 : 0)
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
            LabeledSliderRow(vm.l10n.t("video.fadeIn"), value: binding.fadeIn, in: 0...3.0, defaultValue: 0, format: "%.2fs")
            LabeledSliderRow(vm.l10n.t("video.fadeOut"), value: binding.fadeOut, in: 0...3.0, defaultValue: 0, format: "%.2fs")

            if case .videoAsset = clip.sourceKind {
                Button {
                    vm.detachAudioFromSelectedVideoClip()
                } label: {
                    Label(vm.l10n.t("video.detachAudio"), systemImage: "waveform.path.ecg")
                        .font(.system(size: 11, weight: .medium))
                }
                .controlSize(.small)
            }

            HStack(spacing: 6) {
                Button {
                    vm.createCompoundClipFromSelectedTrack()
                } label: {
                    Label(vm.l10n.t("video.compoundClip"), systemImage: "rectangle.stack")
                        .font(.system(size: 10.5))
                }
                .controlSize(.small)

                Button {
                    vm.runVisionMotionTrackOnSelectedClip()
                } label: {
                    Label(vm.l10n.t("video.motionTrack"), systemImage: "viewfinder.circle")
                        .font(.system(size: 10.5))
                }
                .controlSize(.small)
            }

            HStack {
                Text(vm.l10n.t("video.speedRamp")).font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Menu(clip.speedRamp.isEmpty ? vm.l10n.t("video.speedConstant") : "\(clip.speedRamp.count) pts") {
                    ForEach(SpeedRampPreset.allCases) { preset in
                        Button(preset.rawValue) { vm.applySpeedRampPreset(preset) }
                    }
                }
                .controlSize(.small)
            }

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

        if case .textTitle(let currentSpec) = binding.wrappedValue.sourceKind {
            let titleSpecBinding = Binding<TextStyleSpec>(
                get: {
                    if case .textTitle(let s) = binding.wrappedValue.sourceKind { return s }
                    return currentSpec
                },
                set: { updated in
                    binding.wrappedValue.sourceKind = .textTitle(updated)
                    if !updated.text.isEmpty {
                        binding.wrappedValue.name = String(updated.text.prefix(32))
                    }
                }
            )
            InspectorCard(title: vm.l10n.t("video.titleStyle")) {
                TextField(vm.l10n.t("text.content"), text: titleSpecBinding.text)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                ColorPicker(vm.l10n.t("text.color"), selection: Binding(
                    get: { swiftUIColor(from: titleSpecBinding.wrappedValue.color) },
                    set: { titleSpecBinding.wrappedValue.color = rgbaColor(from: $0) }
                ))
                .controlSize(.small)
                LabeledSliderRow(vm.l10n.t("text.size"), value: titleSpecBinding.fontSize, in: 18...220, defaultValue: 72, format: "%.0f")
                LabeledSliderRow(vm.l10n.t("shape.strokeWidth"), value: titleSpecBinding.strokeWidth, in: 0...12, defaultValue: 0, format: "%.1f")
                Picker("", selection: titleSpecBinding.alignment) {
                    Image(systemName: "text.alignleft").help(vm.l10n.t("align.left")).tag("left")
                    Image(systemName: "text.aligncenter").help(vm.l10n.t("align.centerH")).tag("center")
                    Image(systemName: "text.alignright").help(vm.l10n.t("align.right")).tag("right")
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
            }
        }

        TransformInspectorSection(
            l10n: vm.l10n,
            transform: binding.transform,
            opacity: binding.opacity,
            blendMode: binding.blendMode
        )

        InspectorCard(title: vm.l10n.t("keyframe.section")) {
            let localTime = max(0, min(clip.duration, vm.videoPlayhead - clip.startTime))
            let currentClip = binding.wrappedValue
            ForEach(KeyframeProperty.allCases, id: \.self) { prop in
                let kfs = currentClip.keyframes.keyframeList(for: prop)
                let hasKf = KeyframeEvaluator.hasKeyframe(near: localTime, in: kfs)
                HStack(spacing: 6) {
                    Button {
                        selectedKeyframeProperty = prop
                    } label: {
                        Text(vm.l10n.t(prop.localizationKey))
                            .font(.system(size: 11, weight: selectedKeyframeProperty == prop ? .semibold : .regular))
                            .foregroundStyle(selectedKeyframeProperty == prop ? Color.accentColor : Color.primary)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Text("\(kfs.count)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Button {
                        selectedKeyframeProperty = prop
                        vm.toggleKeyframe(property: prop)
                    } label: {
                        Image(systemName: hasKf ? "diamond.fill" : "diamond")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(hasKf ? Color.orange : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(vm.l10n.t("keyframe.section"))
                }
            }

            let activeList = currentClip.keyframes.keyframeList(for: selectedKeyframeProperty)
            let activeEasing = activeList.min(by: { abs($0.time - localTime) < abs($1.time - localTime) })?.easing ?? EasingCurve()
            Divider()
            HStack {
                Text(vm.l10n.t("keyframe.curve"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: Binding(
                    get: { activeEasing.preset },
                    set: { vm.setSelectedClipKeyframeEasing(property: selectedKeyframeProperty, preset: $0) }
                )) {
                    ForEach(EasingPreset.allCases, id: \.self) { preset in
                        Text(preset.rawValue).tag(preset)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
            }
            InteractiveBezierGraphEditor(
                curve: activeEasing,
                onBegin: { vm.beginInteractiveEdit(actionKey: "keyframe.curve") },
                onChangeHandles: { cp1x, cp1y, cp2x, cp2y in
                    vm.updateSelectedClipBezierHandles(
                        property: selectedKeyframeProperty,
                        cp1x: cp1x,
                        cp1y: cp1y,
                        cp2x: cp2x,
                        cp2y: cp2y,
                        commit: false
                    )
                },
                onEnd: { vm.commitInteractiveEdit() }
            )
            .frame(height: 82)
        }

        ColorGradingSection(
            l10n: vm.l10n,
            adjustments: binding.colorAdjustments,
            histogram: vm.rgbHistogram,
            scopes: vm.videoScopes
        )

        VisualEffectsSection(
            l10n: vm.l10n,
            availableEffects: vm.renderEngine.allAvailableEffects(),
            effects: binding.effects
        )
    }

    private var subtitleInspector: some View {
        InspectorCard(title: vm.l10n.t("video.subtitles"), initiallyExpanded: false) {
            HStack(spacing: 6) {
                Button(vm.l10n.t("video.addSubtitle")) {
                    vm.mutateProject(actionKey: "video.addSubtitle") { proj in
                        let idx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
                        proj.videoDocuments[idx].subtitles.append(
                            SubtitleCue(startTime: vm.videoPlayhead, endTime: vm.videoPlayhead + 2.5, text: "New Subtitle")
                        )
                    }
                }
                .controlSize(.small)

                Button {
                    vm.runAIAutoCaptions()
                } label: {
                    Label(vm.l10n.t("ai.autoCaptions"), systemImage: "waveform.badge.magnifyingglass")
                }
                .controlSize(.small)

                Button {
                    vm.exportSubtitlesPanel()
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .controlSize(.small)
                .help(vm.l10n.t("action.exportSRT"))
            }

            if let doc = vm.activeVideoDocument {
                ForEach(doc.subtitles) { cue in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Button {
                                vm.scrubVideo(to: cue.startTime)
                            } label: {
                                Text(String(format: "%.1fs → %.1fs", cue.startTime, cue.endTime))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(Color.accentColor)
                            }
                            .buttonStyle(.plain)
                            Spacer()
                            Stepper("", value: Binding(
                                get: { cue.endTime },
                                set: { newEnd in
                                    vm.mutateProject(actionKey: "video.subtitles") { proj in
                                        let idx = proj.videoDocuments.firstIndex(where: { $0.id == proj.activeVideoDocID }) ?? 0
                                        if let cIdx = proj.videoDocuments[idx].subtitles.firstIndex(where: { $0.id == cue.id }) {
                                            proj.videoDocuments[idx].subtitles[cIdx].endTime = max(cue.startTime + 0.3, newEnd)
                                        }
                                    }
                                }
                            ), in: (cue.startTime + 0.3)...doc.durationSeconds, step: 0.2)
                            .labelsHidden()
                            .controlSize(.mini)

                            Button {
                                vm.deleteSubtitleCue(id: cue.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }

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
                    .padding(.vertical, 2)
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
        case .compound: return .mint
        }
    }
}

private struct InteractiveTimelineClipView: View {
    let clip: VideoClip
    let isSelected: Bool
    let isBatchSelected: Bool
    let isLocked: Bool
    let zoom: Double
    let tint: Color
    let thumbnails: [CGImage]
    let waveformPeaks: [Float]
    let onAppearLoadThumbnails: () -> Void
    let onSelect: () -> Void
    let onDragStart: () -> Void
    let onMoveStartTime: (Double) -> Void
    let onBatchShiftDelta: (Double) -> Void
    let onMoveAcrossTracks: (Int, Double) -> Void
    let onMoveKeyframe: (Double, Double) -> Void
    let onTrim: (Double, Double) -> Void
    let onDragEnd: () -> Void
    let onSplit: () -> Void
    let onDuplicate: () -> Void
    let onRippleDelete: () -> Void
    let onDelete: () -> Void
    let onDetachAudio: () -> Void
    let splitLabel: String
    let duplicateLabel: String
    let detachAudioLabel: String
    let rippleDeleteLabel: String
    let deleteLabel: String

    @State private var dragBaseStart: Double?
    @State private var dragOffsetY: CGFloat = 0
    @State private var lastTrimTranslation: CGFloat = 0
    @State private var lastBatchTranslation: CGFloat = 0

    var body: some View {
        let clipX = CGFloat(clip.startTime) * CGFloat(zoom)
        let clipW = max(32, CGFloat(clip.duration) * CGFloat(zoom))
        let kfTimes = clip.keyframes.allKeyframeTimes

        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 6)
                .fill(tint.opacity(isSelected ? 0.92 : 0.72))

            if clip.fadeIn > 0.01 || clip.fadeOut > 0.01 {
                Canvas { ctx, size in
                    if clip.fadeIn > 0.01 {
                        let fw = min(size.width * 0.5, CGFloat(clip.fadeIn * zoom))
                        var p = Path()
                        p.move(to: .zero)
                        p.addLine(to: CGPoint(x: fw, y: 0))
                        p.addLine(to: CGPoint(x: 0, y: size.height))
                        p.closeSubpath()
                        ctx.fill(p, with: .color(.black.opacity(0.45)))
                    }
                    if clip.fadeOut > 0.01 {
                        let fw = min(size.width * 0.5, CGFloat(clip.fadeOut * zoom))
                        var p = Path()
                        p.move(to: CGPoint(x: size.width, y: 0))
                        p.addLine(to: CGPoint(x: size.width - fw, y: 0))
                        p.addLine(to: CGPoint(x: size.width, y: size.height))
                        p.closeSubpath()
                        ctx.fill(p, with: .color(.black.opacity(0.45)))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .allowsHitTesting(false)
            }

            if !waveformPeaks.isEmpty {
                Canvas { ctx, size in
                    let midY = size.height * 0.78
                    let step = size.width / CGFloat(max(1, waveformPeaks.count - 1))
                    for (idx, amp) in waveformPeaks.enumerated() {
                        let x = CGFloat(idx) * step
                        let h = max(1, CGFloat(amp) * size.height * 0.38)
                        ctx.fill(Path(CGRect(x: x, y: midY - h, width: max(1, step * 0.72), height: h * 2)), with: .color(.white.opacity(0.45)))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .allowsHitTesting(false)
            }

            if !thumbnails.isEmpty {
                HStack(spacing: 1) {
                    ForEach(Array(thumbnails.enumerated()), id: \.offset) { _, cg in
                        Image(decorative: cg, scale: 1.0)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(maxWidth: .infinity, maxHeight: 40)
                            .clipped()
                    }
                }
                .opacity(0.62)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .allowsHitTesting(false)
            }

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
                    .shadow(color: .black.opacity(0.75), radius: 2, x: 0, y: 1)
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
            .frame(height: 40)

            // Draggable Keyframe diamonds along bottom edge
            ForEach(Array(kfTimes.enumerated()), id: \.offset) { _, kfT in
                DraggableKeyframeDiamond(
                    kfTime: kfT,
                    clipDuration: clip.duration,
                    clipW: clipW,
                    zoom: zoom,
                    isLocked: isLocked,
                    onSelectClip: onSelect,
                    onDragStart: onDragStart,
                    onCommitMove: onMoveKeyframe,
                    onDragEnd: onDragEnd
                )
            }
        }
        .frame(width: clipW, height: 40)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(isSelected ? Color.white : Color.clear, lineWidth: 2)
        )
        .offset(x: clipX, y: dragOffsetY)
        .onAppear { onAppearLoadThumbnails() }
        .onTapGesture { onSelect() }
        .gesture(
            DragGesture()
                .onChanged { val in
                    guard !isLocked else { return }
                    if dragBaseStart == nil {
                        if !isBatchSelected { onSelect() }
                        dragBaseStart = clip.startTime
                        lastBatchTranslation = 0
                        onDragStart()
                    }
                    if isBatchSelected {
                        let d = Double(val.translation.width - lastBatchTranslation) / zoom
                        lastBatchTranslation = val.translation.width
                        onBatchShiftDelta(d)
                    } else {
                        let deltaSec = Double(val.translation.width) / zoom
                        onMoveStartTime((dragBaseStart ?? clip.startTime) + deltaSec)
                        dragOffsetY = val.translation.height
                    }
                }
                .onEnded { val in
                    let base = dragBaseStart ?? clip.startTime
                    let finalStart = max(0, base + Double(val.translation.width) / zoom)
                    let deltaTracks = Int((val.translation.height / 54.0).rounded())
                    dragOffsetY = 0
                    dragBaseStart = nil
                    lastBatchTranslation = 0
                    if !isBatchSelected && deltaTracks != 0 && !isLocked {
                        onMoveAcrossTracks(deltaTracks, finalStart)
                    }
                    onDragEnd()
                }
        )
        .contextMenu {
            Button(splitLabel, action: onSplit)
            Button(duplicateLabel, action: onDuplicate)
            if case .videoAsset = clip.sourceKind {
                Button(detachAudioLabel, action: onDetachAudio)
            }
            Divider()
            Button(rippleDeleteLabel, role: .destructive, action: onRippleDelete)
            Button(deleteLabel, role: .destructive, action: onDelete)
        }
    }
}

private struct DraggableKeyframeDiamond: View {
    let kfTime: Double
    let clipDuration: Double
    let clipW: CGFloat
    let zoom: Double
    let isLocked: Bool
    let onSelectClip: () -> Void
    let onDragStart: () -> Void
    let onCommitMove: (Double, Double) -> Void
    let onDragEnd: () -> Void

    @State private var dragShiftX: CGFloat = 0
    @State private var isDragging = false

    var body: some View {
        let ratio = max(0, min(1, kfTime / max(0.05, clipDuration)))
        let baseX = CGFloat(ratio) * max(1, clipW - 8) + 2
        let clampedX = max(2, min(max(2, clipW - 6), baseX + dragShiftX))

        Rectangle()
            .fill(isDragging ? Color.orange : Color.purple)
            .overlay(Rectangle().stroke(Color.white.opacity(0.9), lineWidth: 0.8))
            .frame(width: 7, height: 7)
            .rotationEffect(.degrees(45))
            .offset(x: clampedX, y: -3)
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { val in
                        guard !isLocked else { return }
                        if !isDragging {
                            isDragging = true
                            onSelectClip()
                            onDragStart()
                        }
                        dragShiftX = val.translation.width
                    }
                    .onEnded { val in
                        guard !isLocked else {
                            dragShiftX = 0
                            isDragging = false
                            return
                        }
                        let newTime = max(0, min(clipDuration, kfTime + Double(val.translation.width) / zoom))
                        onCommitMove(kfTime, newTime)
                        dragShiftX = 0
                        isDragging = false
                        onDragEnd()
                    }
            )
    }
}

private struct InteractiveBezierGraphEditor: View {
    let curve: EasingCurve
    let onBegin: () -> Void
    let onChangeHandles: (Double, Double, Double, Double) -> Void
    let onEnd: () -> Void

    @State private var isDragging = false

    var body: some View {
        GeometryReader { geo in
            let insetX: CGFloat = 8
            let insetY: CGFloat = 8
            let w = max(1, geo.size.width - insetX * 2)
            let h = max(1, geo.size.height - insetY * 2)
            let p0 = CGPoint(x: insetX, y: insetY + h)
            let p3 = CGPoint(x: insetX + w, y: insetY)
            let c1 = CGPoint(x: insetX + CGFloat(curve.cp1x) * w, y: insetY + (1.0 - CGFloat(curve.cp1y)) * h)
            let c2 = CGPoint(x: insetX + CGFloat(curve.cp2x) * w, y: insetY + (1.0 - CGFloat(curve.cp2y)) * h)

            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    ctx.stroke(Path(CGRect(x: insetX, y: insetY, width: w, height: h)), with: .color(.secondary.opacity(0.25)), lineWidth: 1)

                    var guides = Path()
                    guides.move(to: p0); guides.addLine(to: c1)
                    guides.move(to: p3); guides.addLine(to: c2)
                    ctx.stroke(guides, with: .color(.cyan.opacity(0.65)), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))

                    var path = Path()
                    let steps = 32
                    for s in 0...steps {
                        let p = Double(s) / Double(steps)
                        let yVal = max(-0.2, min(1.2, curve.evaluate(progress: p)))
                        let pt = CGPoint(x: insetX + CGFloat(p) * w, y: insetY + (1.0 - CGFloat(yVal)) * h)
                        if s == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                    }
                    ctx.stroke(path, with: .color(.purple), lineWidth: 2)
                }

                // Handle 1
                Circle()
                    .fill(Color.cyan)
                    .frame(width: 9, height: 9)
                    .position(c1)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { val in
                                if !isDragging { isDragging = true; onBegin() }
                                let nx = max(0, min(1, Double((val.location.x - insetX) / w)))
                                let ny = max(-0.2, min(1.2, 1.0 - Double((val.location.y - insetY) / h)))
                                onChangeHandles(nx, ny, curve.cp2x, curve.cp2y)
                            }
                            .onEnded { _ in isDragging = false; onEnd() }
                    )

                // Handle 2
                Circle()
                    .fill(Color.orange)
                    .frame(width: 9, height: 9)
                    .position(c2)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { val in
                                if !isDragging { isDragging = true; onBegin() }
                                let nx = max(0, min(1, Double((val.location.x - insetX) / w)))
                                let ny = max(-0.2, min(1.2, 1.0 - Double((val.location.y - insetY) / h)))
                                onChangeHandles(curve.cp1x, curve.cp1y, nx, ny)
                            }
                            .onEnded { _ in isDragging = false; onEnd() }
                    )
            }
        }
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
    }
}

extension VideoStudioView {
    private var casualShortVideoBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Label(vm.l10n.t("persona.casual.shortVideoBar"), systemImage: "sparkles")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.purple)
                    .fixedSize()
                StudioPillButton(title: vm.l10n.t("video.quickVertical"), systemImage: "aspectratio", height: 24) {
                    if let p = CanvasPreset.preset(id: "vertical9x16") { vm.applyCanvasPreset(p) }
                }
                StudioPillButton(title: vm.l10n.t("ai.autoCaptions"), systemImage: "captions.bubble", height: 24) { vm.runAIAutoCaptions() }
                StudioPillButton(title: vm.l10n.t("ai.autoColor"), systemImage: "wand.and.rays", height: 24) { vm.runAIAutoColor() }
                StudioPillButton(title: vm.l10n.t("ai.detectBeats"), systemImage: "metronome", height: 24) { vm.runAIDetectBeats() }
                StudioPillButton(title: vm.l10n.t("video.quickLofiScore"), systemImage: "music.quarternote.3", height: 24) { vm.runAIComposeMusic(mood: .lofi) }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
        }
        .background(Color.purple.opacity(0.08))
    }

    @ViewBuilder
    private func casualVideoClipInspector(clip: VideoClip) -> some View {
        let binding = Binding<VideoClip>(
            get: { vm.selectedVideoClip ?? clip },
            set: { updated in vm.updateSelectedVideoClip { $0 = updated } }
        )
        InspectorCard(title: clip.name) {
            LabeledSliderRow(vm.l10n.t("video.speed"), value: binding.speed, in: 0.5...3.0, defaultValue: 1.0, format: "%.2fx")
            LabeledSliderRow(vm.l10n.t("video.fadeIn"), value: binding.fadeIn, in: 0...3.0, defaultValue: 0, format: "%.2fs")
            LabeledSliderRow(vm.l10n.t("video.fadeOut"), value: binding.fadeOut, in: 0...3.0, defaultValue: 0, format: "%.2fs")

            Text(vm.l10n.t("persona.casual.styles"))
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                ForEach(CasualStylePreset.allPresets) { preset in
                    Button(vm.l10n.t(preset.nameKey)) {
                        vm.applyCasualStylePreset(preset)
                    }
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

private struct BroadcastVideoScopesDock: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "waveform.path.ecg")
                        .foregroundStyle(.orange)
                    Text(vm.l10n.t("persona.editor.scopesDock"))
                        .font(.system(size: 11, weight: .bold))
                    Spacer()
                }

                if let doc = vm.activeVideoDocument {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(TimelineMath.formatSMPTE(seconds: vm.videoPlayhead, fps: doc.fps))
                            .font(.system(size: 18, weight: .bold, design: .monospaced))
                            .foregroundStyle(.orange)
                        Text("\(doc.width)×\(doc.height) · \(Int(doc.fps)) fps · \(vm.l10n.t(vm.videoTrimMode.localizationKey))")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.35)))
                }

                ProVideoScopeView(
                    l10n: vm.l10n,
                    histogram: vm.rgbHistogram,
                    scopes: vm.videoScopes,
                    initialMode: 3
                )

                HStack(spacing: 6) {
                    Button(vm.l10n.t("persona.developer.copyFCPXML")) {
                        vm.copyVideoInterchangeToPasteboard(edl: false)
                    }
                    .controlSize(.mini)
                    Button(vm.l10n.t("persona.developer.copyEDL")) {
                        vm.copyVideoInterchangeToPasteboard(edl: true)
                    }
                    .controlSize(.mini)
                }
            }
            .padding(10)
        }
        .background(Color.orange.opacity(0.04))
    }
}

private struct VideoDeveloperTelemetryCard: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        InspectorCard(title: vm.l10n.t("persona.developer.devModeSpec"), initiallyExpanded: true) {
            if let doc = vm.activeVideoDocument {
                let clipCount = doc.tracks.reduce(0) { $0 + $1.clips.count }
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(doc.width)×\(doc.height) @ \(Int(doc.fps))fps · \(TimelineMath.formatSMPTE(seconds: vm.videoPlayhead, fps: doc.fps))")
                        .font(.system(size: 10.5, design: .monospaced))
                    Text("tracks: \(doc.tracks.count) · clips: \(clipCount) · markers: \(doc.markers.count)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                    if let sel = vm.selectedVideoClip {
                        Text("selected: \(sel.name) · kf: \(sel.keyframes.allKeyframeTimes.count)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.green)
                    }
                }
            }
            HStack(spacing: 6) {
                Button(vm.l10n.t("persona.developer.copyFCPXML")) {
                    vm.copyVideoInterchangeToPasteboard(edl: false)
                }
                .controlSize(.small)
                Button(vm.l10n.t("persona.developer.copyEDL")) {
                    vm.copyVideoInterchangeToPasteboard(edl: true)
                }
                .controlSize(.small)
            }
        }
    }
}
