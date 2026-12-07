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
                .frame(minHeight: 260)

                // Bottom: Multi-Track Nonlinear Timeline
                videoTimelinePanel
                    .frame(minHeight: 220)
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
            .frame(minWidth: 280, idealWidth: 310, maxWidth: 360)
        }
    }

    private var videoTransportBar: some View {
        HStack(spacing: 8) {
            Button { vm.shuttleVideo(stepSeconds: -1.0) } label: { Image(systemName: "backward.fill") }
                .controlSize(.small)
                .help("J (-1s)")

            Button { vm.scrubVideo(to: vm.videoPlayhead - (1.0 / 30.0)) } label: {
                Image(systemName: "backward.frame.fill")
            }
            .controlSize(.small)

            Button { vm.toggleVideoPlayback() } label: {
                Image(systemName: vm.isVideoPlaying ? "pause.fill" : "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

            Button { vm.scrubVideo(to: vm.videoPlayhead + (1.0 / 30.0)) } label: {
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

            Button { vm.addMarkerAtPlayhead() } label: {
                Label("M", systemImage: "bookmark.fill")
                    .font(.system(size: 11))
            }
            .controlSize(.small)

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

                Slider(value: $vm.timelineZoom, in: 30...160)
                    .frame(width: 110)
                    .controlSize(.small)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.bar)

            Divider()

            ScrollView([.horizontal, .vertical]) {
                if let doc = vm.activeVideoDocument {
                    let totalWidth = max(720, CGFloat(doc.durationSeconds + 2) * CGFloat(vm.timelineZoom))
                    VStack(alignment: .leading, spacing: 6) {
                        // Time Ruler (click to scrub)
                        ZStack(alignment: .leading) {
                            Rectangle()
                                .fill(Color.primary.opacity(0.06))
                                .frame(width: totalWidth, height: 24)
                            ForEach(0...Int(ceil(doc.durationSeconds)), id: \.self) { sec in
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

                        // Track Lanes
                        ForEach(doc.tracks) { track in
                            HStack(spacing: 0) {
                                Text(track.name)
                                    .font(.system(size: 11, weight: .medium))
                                    .frame(width: 150, alignment: .leading)
                                    .padding(.horizontal, 8)
                                    .frame(height: 46)
                                    .background(Color.primary.opacity(0.05))

                                ZStack(alignment: .leading) {
                                    Rectangle()
                                        .fill(Color.black.opacity(0.22))
                                        .frame(width: totalWidth, height: 46)

                                    ForEach(track.clips) { clip in
                                        let clipX = CGFloat(clip.startTime) * CGFloat(vm.timelineZoom)
                                        let clipW = max(28, CGFloat(clip.duration) * CGFloat(vm.timelineZoom))
                                        let isSelected = vm.selectedVideoClipID == clip.id

                                        RoundedRectangle(cornerRadius: 6)
                                            .fill(colorForClip(clip.sourceKind).opacity(isSelected ? 0.92 : 0.72))
                                            .frame(width: clipW, height: 38)
                                            .overlay(
                                                Text(clip.name)
                                                    .font(.system(size: 11, weight: .semibold))
                                                    .foregroundStyle(.white)
                                                    .lineLimit(1)
                                                    .padding(.horizontal, 6),
                                                alignment: .leading
                                            )
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 6)
                                                    .stroke(isSelected ? Color.white : Color.clear, lineWidth: 2)
                                            )
                                            .offset(x: clipX)
                                            .onTapGesture {
                                                vm.selectedVideoClipID = clip.id
                                            }
                                    }

                                    // Playhead indicator
                                    Rectangle()
                                        .fill(Color.orange)
                                        .frame(width: 2, height: 46)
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

    @ViewBuilder
    private func clipInspector(clip: VideoClip) -> some View {
        let binding = Binding<VideoClip>(
            get: { vm.selectedVideoClip ?? clip },
            set: { updated in vm.updateSelectedVideoClip { $0 = updated } }
        )

        InspectorCard(title: clip.name) {
            LabeledSliderRow(vm.l10n.t("video.speed"), value: binding.speed, in: 0.25...4.0, format: "%.2fx")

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
