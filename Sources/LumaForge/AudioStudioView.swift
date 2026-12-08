import LumaAI
import LumaAudio
import LumaCore
import SwiftUI

struct AudioStudioView: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        VStack(spacing: 0) {
            audioToolbar
            Divider()

            if vm.persona.showsQuickMagicBar {
                casualPodcastExpressBar
                Divider()
            } else if vm.persona.showsDevCodeInspector {
                audioDeveloperTelemetryBar
                Divider()
            }

            VSplitView {
                // Top: Multi-track Waveform / Spectrogram Timeline (Click/Drag to Scrub + Markers)
                audioTimelineArea
                    .frame(minHeight: 220)

                // Bottom: Switchable Piano Roll (Basic DAW) vs Mixer & DSP Rack
                VStack(spacing: 0) {
                    HStack {
                        Picker("", selection: $vm.audioBottomTab) {
                            Text(vm.l10n.t("audio.tab.pianoRoll")).tag(0)
                            Text(vm.l10n.t("audio.tab.mixer")).tag(1)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 340)

                        Spacer()

                        if let doc = vm.activeAudioDocument {
                            HStack(spacing: 6) {
                                Text(vm.l10n.t("audio.targetLUFS"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                Picker("", selection: Binding(
                                    get: { doc.targetLoudnessLUFS },
                                    set: { val in
                                        vm.mutateProject(actionKey: "audio.targetLUFS") { proj in
                                            let d = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
                                            proj.audioDocuments[d].targetLoudnessLUFS = val
                                        }
                                    }
                                )) {
                                    Text("-14 LUFS (YouTube)").tag(-14.0)
                                    Text("-16 LUFS (Podcast)").tag(-16.0)
                                    Text("-23 LUFS (Broadcast)").tag(-23.0)
                                }
                                .labelsHidden()
                                .controlSize(.small)
                                .frame(width: 170)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.bar)

                    Divider()

                    if vm.audioBottomTab == 0 {
                        pianoRollWorkspace
                    } else {
                        mixerAndDSPRack
                    }
                }
                .frame(minHeight: 230)
            }
        }
    }

    private var audioToolbar: some View {
        HStack(spacing: 8) {
            StudioIconButton(
                systemImage: vm.audioEngine.isPlaying ? "pause.fill" : "play.fill",
                size: 26,
                isActive: vm.audioEngine.isPlaying,
                helpText: vm.audioEngine.isPlaying ? vm.l10n.t("common.pause") : vm.l10n.t("common.play")
            ) { vm.toggleAudioPlayback() }

            StudioIconButton(systemImage: "stop.fill", size: 26, helpText: vm.l10n.t("common.stop")) {
                vm.stopAudioPlayback()
            }

            StudioIconButton(
                systemImage: vm.audioEngine.isRecording ? "stop.circle.fill" : "record.circle",
                size: 26,
                isActive: vm.audioEngine.isRecording,
                activeColor: .red,
                helpText: "\(vm.l10n.t("common.record")) (R)"
            ) { vm.toggleAudioRecording() }

            // Compact Live VU Meter
            HStack(spacing: 2) {
                VUMeterBar(level: vm.audioEngine.meterLevelLeft)
                VUMeterBar(level: vm.audioEngine.meterLevelRight)
            }
            .frame(width: 64, height: 12)

            if let doc = vm.activeAudioDocument {
                Text(String(format: "%.2fs", vm.audioPlayhead))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Stepper("\(Int(doc.bpm)) BPM", value: Binding(
                    get: { doc.bpm },
                    set: { newBPM in
                        vm.mutateProject(actionKey: "common.bpm") { proj in
                            let idx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
                            proj.audioDocuments[idx].bpm = newBPM
                        }
                    }
                ), in: 40...220, step: 2)
                .font(.system(size: 10.5, design: .monospaced))
                .fixedSize()

                StudioIconButton(
                    systemImage: doc.metronomeEnabled ? "metronome.fill" : "metronome",
                    size: 26,
                    isActive: doc.metronomeEnabled,
                    activeColor: .orange,
                    helpText: vm.l10n.t("audio.metronome")
                ) {
                    vm.toggleAudioMetronome()
                }
            }

            Spacer(minLength: 8)

            Picker("", selection: $vm.audioViewMode) {
                Image(systemName: "waveform").tag(0)
                Image(systemName: "chart.bar.xaxis").tag(1)
            }
            .pickerStyle(.segmented)
            .frame(width: 68)
            .help("\(vm.l10n.t("audio.view.waveform")) / \(vm.l10n.t("audio.view.spectrogram"))")

            StudioIconButton(
                systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                size: 26,
                isActive: vm.showAudioAutomation,
                activeColor: .yellow,
                helpText: vm.l10n.t("audio.automation")
            ) {
                vm.showAudioAutomation.toggle()
            }

            Menu {
                Button(vm.l10n.t("action.addAudioTrack")) { vm.addAudioTrack() }
                Button(vm.l10n.t("action.addMIDITrack")) { vm.addMIDITrack() }
                Button("+ \(vm.l10n.t("audio.trackKind.bus"))") { vm.addMixBusTrack() }
                Divider()
                Menu(vm.l10n.t("action.generateTone")) {
                    ForEach(SignalWaveformKind.allCases) { kind in
                        Button("\(kind.rawValue.capitalized) (440 Hz)") {
                            vm.generateTestToneClip(kind: kind, frequencyHz: 440)
                        }
                    }
                }
                Button(vm.l10n.t("audio.importAudio")) { vm.importAudioFileToSelectedTrackPanel() }
                Button(vm.l10n.t("audio.importMIDI")) { vm.importMIDIPanel() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                    Text(vm.l10n.t("common.tracks"))
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                }
                .fixedSize()
                .padding(.horizontal, 8)
                .frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.07)))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Menu {
                Button(vm.l10n.t("ai.removeSilence")) { vm.runAIRemoveSilence() }
                Button(vm.l10n.t("ai.autoDuck")) { vm.runAIAutoDuckMusic() }
                Button(vm.l10n.t("ai.detectBeats")) { vm.runAIDetectBeats() }
                Divider()
                ForEach(MusicMood.allCases) { mood in
                    Button("\(vm.l10n.t("ai.composeMusic")): \(mood.rawValue.capitalized)") {
                        vm.runAIComposeMusic(mood: mood)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles")
                    Text("AI")
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                }
                .fixedSize()
                .padding(.horizontal, 8)
                .frame(height: 26)
                .background(Capsule().fill(Color.purple.opacity(0.18)))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            StudioIconButton(
                systemImage: "scissors",
                size: 26,
                helpText: "\(vm.l10n.t("audio.splitClip")) (B)"
            ) {
                vm.splitSelectedAudioClipAtPlayhead()
            }
            .disabled(vm.selectedAudioClipID == nil)

            StudioIconButton(
                systemImage: "film.stack",
                size: 26,
                helpText: vm.l10n.t("action.sendAudioToVideo")
            ) {
                vm.sendActiveAudioToVideoTimeline()
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 38)
        .background(.bar)
    }

    private var audioTimelineArea: some View {
        ScrollView {
            VStack(spacing: 8) {
                if let doc = vm.activeAudioDocument {
                    ForEach(doc.tracks) { track in
                        HStack(spacing: 0) {
                            // Track Header
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Image(systemName: track.kind == .midi ? "pianokeys" : "waveform")
                                        .foregroundStyle(track.kind == .midi ? .purple : .cyan)
                                    Text(track.name)
                                        .font(.system(size: 12, weight: .semibold))
                                        .lineLimit(1)
                                    Spacer()
                                }
                                Text(vm.l10n.t(track.kind.localizationKey))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 6) {
                                    Button("M") {
                                        vm.mutateProject(actionKey: "audio.mute") { proj in
                                            let d = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
                                            if let t = proj.audioDocuments[d].tracks.firstIndex(where: { $0.id == track.id }) {
                                                proj.audioDocuments[d].tracks[t].isMuted.toggle()
                                            }
                                        }
                                        vm.syncLiveAudioTrackMix(trackID: track.id)
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(track.isMuted ? .red : .secondary)
                                    .controlSize(.mini)

                                    Button("S") {
                                        vm.mutateProject(actionKey: "audio.solo") { proj in
                                            let d = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
                                            if let t = proj.audioDocuments[d].tracks.firstIndex(where: { $0.id == track.id }) {
                                                proj.audioDocuments[d].tracks[t].isSolo.toggle()
                                            }
                                        }
                                        vm.syncLiveAudioTrackMix(trackID: track.id)
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(track.isSolo ? .yellow : .secondary)
                                    .controlSize(.mini)

                                    if let analysis = vm.waveformCache[track.id] {
                                        Text(String(format: "%.1f LUFS", analysis.estimatedLUFS))
                                            .font(.system(size: 9, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(10)
                            .frame(width: 215, height: 86)
                            .background(vm.selectedAudioTrackID == track.id ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.04))
                            .onTapGesture { vm.selectedAudioTrackID = track.id }
                            .contextMenu {
                                Button(vm.l10n.t("common.duplicate")) { vm.duplicateAudioTrack(id: track.id) }
                                if !track.volumeAutomation.isEmpty {
                                    Button("\(vm.l10n.t("audio.automation")) ×") { vm.clearAudioVolumeAutomation(trackID: track.id) }
                                }
                                Button(vm.l10n.t("common.delete"), role: .destructive) { vm.deleteAudioTrack(id: track.id) }
                            }

                            Divider()

                            // Waveform or Spectrogram Canvas (click/drag to scrub!)
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    if vm.audioViewMode == 0 {
                                        WaveformCanvas(peaks: vm.waveformCache[track.id]?.peaks ?? [], tint: track.kind == .midi ? .purple : .cyan)
                                    } else {
                                        SpectrogramCanvas(columns: vm.waveformCache[track.id]?.spectrogramColumns ?? [])
                                    }

                                    // Interactive Audio Clips on Track Lane
                                    if !vm.showAudioAutomation {
                                        ForEach(track.clips) { clip in
                                            InteractiveAudioClipBlock(
                                                clip: clip,
                                                duration: max(1.0, doc.durationSeconds),
                                                laneSize: geo.size,
                                                isSelected: vm.selectedAudioClipID == clip.id,
                                                onSelect: {
                                                    vm.selectedAudioTrackID = track.id
                                                    vm.selectedAudioClipID = clip.id
                                                },
                                                onDragStart: { vm.beginInteractiveEdit(actionKey: "menu.edit") },
                                                onMoveStart: { newStart in vm.moveAudioClip(clipID: clip.id, toStartTime: newStart) },
                                                onTrim: { leadDelta, trailDelta in vm.trimAudioClip(clipID: clip.id, leadingDelta: leadDelta, trailingDelta: trailDelta) },
                                                onDragEnd: {
                                                    vm.commitInteractiveEdit()
                                                    vm.refreshAudioWaveforms()
                                                },
                                                onSplit: {
                                                    vm.selectedAudioClipID = clip.id
                                                    vm.splitSelectedAudioClipAtPlayhead()
                                                },
                                                onDelete: {
                                                    vm.selectedAudioClipID = clip.id
                                                    vm.deleteSelectedAudioClip()
                                                },
                                                splitLabel: "\(vm.l10n.t("action.splitClip")) (B)",
                                                deleteLabel: vm.l10n.t("common.delete")
                                            )
                                        }
                                    }

                                    // Markers on Audio Lane
                                    ForEach(doc.markers) { marker in
                                        let ratio = min(1.0, marker.time / max(1.0, doc.durationSeconds))
                                        Rectangle()
                                            .fill(Color.purple.opacity(0.6))
                                            .frame(width: 1, height: 86)
                                            .offset(x: geo.size.width * ratio)
                                    }

                                    // Volume Automation Curve Overlay
                                    if vm.showAudioAutomation {
                                        AudioVolumeAutomationOverlay(
                                            track: track,
                                            duration: max(1.0, doc.durationSeconds),
                                            size: geo.size
                                        )
                                    }

                                    // Playhead line
                                    let ratio = min(1.0, vm.audioPlayhead / max(1.0, doc.durationSeconds))
                                    Rectangle()
                                        .fill(Color.orange)
                                        .frame(width: 2)
                                        .offset(x: geo.size.width * ratio)
                                        .allowsHitTesting(false)
                                }
                                .contentShape(Rectangle())
                                .gesture(
                                    DragGesture(minimumDistance: 0)
                                        .onChanged { val in
                                            vm.selectedAudioTrackID = track.id
                                            if vm.showAudioAutomation {
                                                let rX = max(0, min(1, val.location.x / max(1, geo.size.width)))
                                                let rY = max(0, min(1, 1.0 - val.location.y / max(1, geo.size.height)))
                                                vm.upsertAudioVolumeAutomation(
                                                    trackID: track.id,
                                                    at: rX * max(1.0, doc.durationSeconds),
                                                    value: rY * 1.5,
                                                    commit: false
                                                )
                                            } else {
                                                let r = max(0, min(1, val.location.x / max(1, geo.size.width)))
                                                vm.audioPlayhead = r * doc.durationSeconds
                                            }
                                        }
                                        .onEnded { _ in
                                            if vm.showAudioAutomation {
                                                vm.commitInteractiveEdit()
                                            }
                                        }
                                )
                            }
                            .frame(height: 86)
                            .background(Color.black.opacity(0.28))
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(vm.selectedAudioTrackID == track.id ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: 1)
                        )
                    }
                }
            }
            .padding(12)
        }
    }

    private var pianoRollWorkspace: some View {
        let midiTrack = vm.selectedAudioTrack?.kind == .midi
            ? vm.selectedAudioTrack
            : vm.activeAudioDocument?.tracks.first(where: { $0.kind == .midi })

        return HStack(spacing: 0) {
            if let track = midiTrack {
                VStack(alignment: .leading, spacing: 10) {
                    Text(track.name)
                        .font(.system(size: 13, weight: .bold))
                    Picker("Instrument", selection: Binding(
                        get: { track.instrumentPreset },
                        set: { newPreset in
                            vm.selectedAudioTrackID = track.id
                            vm.updateSelectedAudioTrack { $0.instrumentPreset = newPreset }
                        }
                    )) {
                        ForEach(InstrumentPreset.allCases) { p in
                            Text(vm.l10n.t(p.localizationKey)).tag(p)
                        }
                    }
                    .controlSize(.small)

                    Text(vm.l10n.t("audio.pianoRollHint"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 6) {
                        Menu(vm.l10n.t("audio.quantize")) {
                            Button("1/4 Beat") { vm.quantizeSelectedMIDITrack(gridBeats: 1.0) }
                            Button("1/8 Beat") { vm.quantizeSelectedMIDITrack(gridBeats: 0.5) }
                            Button("1/16 Beat") { vm.quantizeSelectedMIDITrack(gridBeats: 0.25) }
                        }
                        .controlSize(.small)

                        Button(vm.l10n.t("common.reset")) {
                            vm.clearMIDINotes(trackID: track.id)
                        }
                        .controlSize(.small)
                    }

                    Stepper("\(vm.pianoRollBars) Bars", value: $vm.pianoRollBars, in: 2...8, step: 2)
                        .font(.system(size: 10.5, design: .monospaced))
                        .controlSize(.small)

                    if !vm.persona.usesSimplifiedTools {
                        Button {
                            vm.importSoundFontForSelectedTrack()
                        } label: {
                            Label(vm.l10n.t("audio.loadSoundFont"), systemImage: "pianokeys.inverse")
                                .font(.system(size: 10.5))
                        }
                        .controlSize(.small)
                    }

                    HStack(spacing: 4) {
                        Circle()
                            .fill(vm.midiInput.connectedDeviceNames.isEmpty ? Color.secondary : Color.green)
                            .frame(width: 6, height: 6)
                        Text(vm.midiInput.connectedDeviceNames.first ?? vm.l10n.t("audio.midiNoDevice"))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .padding(12)
                .frame(width: 220)

                Divider()

                let pitches = Array((60...72).reversed())
                let drumPitches = [36, 38, 42, 46, 48, 50]
                let rows = track.instrumentPreset == .drumKit ? drumPitches : pitches
                let totalSteps = vm.pianoRollBars * 8

                ScrollView([.horizontal, .vertical]) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(rows, id: \.self) { pitch in
                            HStack(spacing: 2) {
                                Button {
                                    vm.auditionMIDINote(pitch: pitch, preset: track.instrumentPreset)
                                } label: {
                                    Text(noteLabel(pitch: pitch, isDrum: track.instrumentPreset == .drumKit))
                                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                                        .frame(width: 52, height: 18, alignment: .trailing)
                                        .padding(.trailing, 4)
                                        .background(RoundedRectangle(cornerRadius: 3).fill(Color.primary.opacity(0.08)))
                                }
                                .buttonStyle(.plain)

                                ForEach(0..<totalSteps, id: \.self) { step in
                                    let beat = Double(step) * 0.5
                                    let activeNote = track.midiNotes.first { $0.pitch == pitch && abs($0.startBeat - beat) < 0.1 }
                                    ZStack(alignment: .trailing) {
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(activeNote != nil ? Color.purple.opacity(0.45 + 0.55 * Double(activeNote?.velocity ?? 100) / 127.0) : Color.primary.opacity(step % 8 == 0 ? 0.16 : (step % 2 == 0 ? 0.09 : 0.05)))
                                            .frame(width: activeNote.map { max(22, CGFloat($0.durationBeats / 0.5) * 34) } ?? 34, height: 18)

                                        if let note = activeNote {
                                            Rectangle()
                                                .fill(Color.white.opacity(0.6))
                                                .frame(width: 4, height: 14)
                                                .gesture(
                                                    DragGesture(minimumDistance: 1)
                                                        .onChanged { val in
                                                            let deltaBeats = Double(val.translation.width / 34.0) * 0.5
                                                            vm.resizeMIDINote(trackID: track.id, noteID: note.id, durationBeats: note.durationBeats + deltaBeats * 0.2)
                                                        }
                                                )
                                        }
                                    }
                                    .frame(width: 34, height: 18, alignment: .leading)
                                    .onTapGesture {
                                        vm.toggleMIDINote(trackID: track.id, pitch: pitch, beat: beat)
                                        if activeNote == nil {
                                            vm.auditionMIDINote(pitch: pitch, preset: track.instrumentPreset)
                                        }
                                    }
                                }
                            }
                        }

                        // Interactive MIDI Velocity Lane
                        HStack(spacing: 2) {
                            Text(vm.l10n.t("piano.velocity"))
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 56, alignment: .trailing)

                            ForEach(0..<totalSteps, id: \.self) { step in
                                let beat = Double(step) * 0.5
                                let stepNote = track.midiNotes.first { abs($0.startBeat - beat) < 0.1 }
                                let velNorm = stepNote.map { Double($0.velocity) / 127.0 } ?? 0.0
                                ZStack(alignment: .bottom) {
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(Color.primary.opacity(0.06))
                                    if stepNote != nil {
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(Color.cyan.opacity(0.8))
                                            .frame(height: max(4, CGFloat(velNorm) * 32))
                                    }
                                }
                                .frame(width: 34, height: 34)
                                .contentShape(Rectangle())
                                .gesture(
                                    DragGesture(minimumDistance: 0)
                                        .onChanged { val in
                                            guard let note = stepNote else { return }
                                            let frac = max(0.05, min(1.0, 1.0 - Double(val.location.y / 34.0)))
                                            vm.setMIDINoteVelocity(trackID: track.id, noteID: note.id, velocity: Int((frac * 127.0).rounded()))
                                        }
                                )
                            }
                        }
                        .padding(.top, 6)
                    }
                    .padding(10)
                }
            } else {
                VStack {
                    Text(vm.l10n.t("audio.selectMIDITrackHint"))
                        .foregroundStyle(.secondary)
                    Button(vm.l10n.t("action.addMIDITrack")) { vm.addMIDITrack() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var mixerAndDSPRack: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    if let doc = vm.activeAudioDocument {
                        ForEach(doc.tracks) { track in
                            VStack(spacing: 8) {
                                Text(track.name)
                                    .font(.system(size: 11, weight: .semibold))
                                    .lineLimit(1)
                                Slider(value: Binding(
                                    get: { track.volume },
                                    set: { val in
                                        vm.selectedAudioTrackID = track.id
                                        vm.updateSelectedAudioTrack { $0.volume = val }
                                        vm.syncLiveAudioTrackMix(trackID: track.id)
                                    }
                                ), in: 0...1.5)
                                .controlSize(.small)
                                Text(String(format: "%.0f%%", track.volume * 100))
                                    .font(.system(size: 10, design: .monospaced))

                                Slider(value: Binding(
                                    get: { track.pan },
                                    set: { val in
                                        vm.selectedAudioTrackID = track.id
                                        vm.updateSelectedAudioTrack { $0.pan = val }
                                        vm.syncLiveAudioTrackMix(trackID: track.id)
                                    }
                                ), in: -1...1)
                                .controlSize(.small)
                                Text(String(format: "Pan %.2f", track.pan))
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(.secondary)

                                if !vm.persona.usesSimplifiedTools, track.kind != .bus, let doc = vm.activeAudioDocument {
                                    let buses = doc.tracks.filter { $0.kind == .bus }
                                    if !buses.isEmpty {
                                        Picker("Bus", selection: Binding(
                                            get: { track.sendBusID },
                                            set: { busID in
                                                vm.selectedAudioTrackID = track.id
                                                vm.updateSelectedAudioTrack { $0.sendBusID = busID }
                                            }
                                        )) {
                                            Text(vm.l10n.t("audio.noSend")).tag(UUID?.none)
                                            ForEach(buses) { b in Text(b.name).tag(UUID?.some(b.id)) }
                                        }
                                        .labelsHidden()
                                        .controlSize(.mini)

                                        if track.sendBusID != nil {
                                            Slider(value: Binding(
                                                get: { track.sendLevel },
                                                set: { val in
                                                    vm.selectedAudioTrackID = track.id
                                                    vm.updateSelectedAudioTrack { $0.sendLevel = val }
                                                }
                                            ), in: 0...1.0)
                                            .controlSize(.mini)
                                        }
                                    }
                                }
                            }
                            .padding(10)
                            .frame(width: 135)
                            .background(RoundedRectangle(cornerRadius: 8).fill(vm.selectedAudioTrackID == track.id ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05)))
                            .onTapGesture { vm.selectedAudioTrackID = track.id }
                        }
                    }
                }
                .padding(10)
            }
            .frame(maxWidth: .infinity)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if let track = vm.selectedAudioTrack {
                        HStack {
                            Text("\(track.name) · DSP")
                                .font(.system(size: 12, weight: .bold))
                            Spacer()
                            if !vm.persona.usesSimplifiedTools, let doc = vm.activeAudioDocument {
                                let scSources = doc.tracks.filter { $0.id != track.id && $0.kind != .bus }
                                Picker("SC", selection: Binding(
                                    get: { track.sidechainSourceTrackID },
                                    set: { srcID in
                                        vm.updateSelectedAudioTrack { $0.sidechainSourceTrackID = srcID }
                                    }
                                )) {
                                    Text(vm.l10n.t("audio.sidechainOff")).tag(UUID?.none)
                                    ForEach(scSources) { src in Text("SC: \(src.name)").tag(UUID?.some(src.id)) }
                                }
                                .controlSize(.mini)
                            }

                            if !vm.persona.usesSimplifiedTools, !vm.pluginManager.discoveredAUv3.isEmpty {
                                Menu(vm.l10n.t("audio.addInsert")) {
                                    ForEach(vm.pluginManager.discoveredAUv3.prefix(16)) { au in
                                        Button(au.name) { vm.addAUv3InsertToSelectedTrack(au) }
                                    }
                                }
                                .controlSize(.small)
                            }

                            Menu(vm.l10n.t("common.add")) {
                                ForEach(AudioEffectCatalog.builtInEffects) { desc in
                                    Button(vm.l10n.t(desc.nameKey)) {
                                        vm.updateSelectedAudioTrack { t in
                                            t.effects.append(desc.makeDefaultInstance())
                                        }
                                    }
                                }
                            }
                            .controlSize(.small)
                        }

                        if !track.auv3Inserts.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(vm.l10n.t("audio.auv3Rack"))
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.secondary)
                                ForEach(track.auv3Inserts) { ins in
                                    HStack(spacing: 6) {
                                        Button {
                                            vm.toggleAUv3InsertBypass(trackID: track.id, insertID: ins.id)
                                        } label: {
                                            Image(systemName: ins.isBypassed ? "circle" : "power.circle.fill")
                                                .foregroundStyle(ins.isBypassed ? Color.secondary : Color.green)
                                        }
                                        .buttonStyle(.plain)

                                        Text(ins.name)
                                            .font(.system(size: 11, weight: .medium))
                                            .lineLimit(1)
                                        Spacer()
                                        Button("UI") {
                                            vm.openTrackAUv3Insert(trackID: track.id, insert: ins)
                                        }
                                        .controlSize(.mini)
                                        Button {
                                            vm.removeAUv3Insert(trackID: track.id, insertID: ins.id)
                                        } label: {
                                            Image(systemName: "trash").font(.system(size: 10))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(6)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.08)))
                                }
                            }
                        }

                        ForEach(track.effects) { fx in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(vm.l10n.t(fx.displayNameKey))
                                        .font(.system(size: 11, weight: .semibold))
                                    Spacer()
                                    Button {
                                        vm.updateSelectedAudioTrack { t in
                                            t.effects.removeAll { $0.id == fx.id }
                                        }
                                    } label: {
                                        Image(systemName: "trash").font(.system(size: 10))
                                    }
                                    .buttonStyle(.plain)
                                }
                                if let schema = AudioEffectCatalog.descriptor(for: fx.effectID) {
                                    ForEach(schema.parameters) { param in
                                        LabeledSliderRow(
                                            param.key,
                                            value: Binding(
                                                get: { fx.parameters[param.key]?.doubleValue ?? param.defaultValue },
                                                set: { val in
                                                    vm.updateSelectedAudioTrack { t in
                                                        if let idx = t.effects.firstIndex(where: { $0.id == fx.id }) {
                                                            t.effects[idx].parameters[param.key] = .number(val)
                                                        }
                                                    }
                                                    vm.syncLiveAudioTrackMix(trackID: track.id)
                                                }
                                            ),
                                            in: param.minValue...param.maxValue,
                                            defaultValue: param.defaultValue
                                        )
                                    }
                                }
                            }
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
                        }
                    }
                }
                .padding(10)
            }
            .frame(width: 300)
        }
    }

    private func noteLabel(pitch: Int, isDrum: Bool) -> String {
        if isDrum {
            switch pitch {
            case 36: return "Kick"
            case 38: return "Snare"
            case 42: return "HiHat"
            case 46: return "OpenHH"
            default: return "Tom\(pitch)"
            }
        }
        let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
        let octave = (pitch / 12) - 1
        return "\(names[pitch % 12])\(octave)"
    }
}

private struct VUMeterBar: View {
    let level: Float
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3).fill(Color.primary.opacity(0.12))
                RoundedRectangle(cornerRadius: 3)
                    .fill(level > 0.85 ? Color.red : (level > 0.6 ? Color.yellow : Color.green))
                    .frame(width: max(2, geo.size.width * CGFloat(min(1, level))))
            }
        }
        .frame(height: 5)
    }
}

private struct InteractiveAudioClipBlock: View {
    let clip: AudioClip
    let duration: Double
    let laneSize: CGSize
    let isSelected: Bool
    let onSelect: () -> Void
    let onDragStart: () -> Void
    let onMoveStart: (Double) -> Void
    let onTrim: (Double, Double) -> Void
    let onDragEnd: () -> Void
    let onSplit: () -> Void
    let onDelete: () -> Void
    let splitLabel: String
    let deleteLabel: String

    @State private var baseStart: Double?
    @State private var lastTrimX: CGFloat = 0

    var body: some View {
        let pxPerSec = laneSize.width / max(1.0, duration)
        let clipX = CGFloat(clip.startTime) * pxPerSec
        let clipW = max(24, CGFloat(clip.duration) * pxPerSec)

        HStack(spacing: 0) {
            if isSelected {
                Rectangle()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 5, height: laneSize.height - 20)
                    .gesture(
                        DragGesture()
                            .onChanged { val in
                                if baseStart == nil {
                                    baseStart = clip.startTime
                                    lastTrimX = 0
                                    onDragStart()
                                }
                                let deltaSec = Double(val.translation.width - lastTrimX) / max(1, pxPerSec)
                                lastTrimX = val.translation.width
                                onTrim(deltaSec, 0)
                            }
                            .onEnded { _ in
                                baseStart = nil
                                lastTrimX = 0
                                onDragEnd()
                            }
                    )
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(clip.name)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(String(format: "%.1fs", clip.duration))
                    .font(.system(size: 8.5, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.75))
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.top, 5)

            if isSelected {
                Rectangle()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 5, height: laneSize.height - 20)
                    .gesture(
                        DragGesture()
                            .onChanged { val in
                                if baseStart == nil {
                                    baseStart = clip.startTime
                                    lastTrimX = 0
                                    onDragStart()
                                }
                                let deltaSec = Double(val.translation.width - lastTrimX) / max(1, pxPerSec)
                                lastTrimX = val.translation.width
                                onTrim(0, deltaSec)
                            }
                            .onEnded { _ in
                                baseStart = nil
                                lastTrimX = 0
                                onDragEnd()
                            }
                    )
            }
        }
        .frame(width: clipW, height: laneSize.height - 14)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.teal.opacity(isSelected ? 0.42 : 0.25))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(isSelected ? Color.white : Color.teal.opacity(0.7), lineWidth: isSelected ? 1.8 : 1)
        )
        .offset(x: clipX, y: 0)
        .onTapGesture { onSelect() }
        .gesture(
            DragGesture()
                .onChanged { val in
                    if baseStart == nil {
                        onSelect()
                        baseStart = clip.startTime
                        onDragStart()
                    }
                    let deltaSec = Double(val.translation.width) / max(1, pxPerSec)
                    onMoveStart((baseStart ?? clip.startTime) + deltaSec)
                }
                .onEnded { _ in
                    baseStart = nil
                    onDragEnd()
                }
        )
        .contextMenu {
            Button(splitLabel, action: onSplit)
            Button(deleteLabel, role: .destructive, action: onDelete)
        }
    }
}

private struct AudioVolumeAutomationOverlay: View {
    let track: AudioTrack
    let duration: Double
    let size: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            Path { path in
                let steps = 48
                for s in 0...steps {
                    let frac = Double(s) / Double(steps)
                    let t = frac * duration
                    let vol = max(0, min(1.5, KeyframeEvaluator.evaluate(track.volumeAutomation, at: t, fallback: track.volume)))
                    let pt = CGPoint(
                        x: CGFloat(frac) * size.width,
                        y: (1.0 - CGFloat(vol / 1.5)) * size.height
                    )
                    if s == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                }
            }
            .stroke(Color.yellow, lineWidth: 1.8)
            .allowsHitTesting(false)

            ForEach(track.volumeAutomation) { kf in
                let x = CGFloat(max(0, min(1, kf.time / duration))) * size.width
                let y = (1.0 - CGFloat(max(0, min(1.5, kf.value)) / 1.5)) * size.height
                Circle()
                    .fill(Color.yellow)
                    .overlay(Circle().stroke(Color.black, lineWidth: 1))
                    .frame(width: 8, height: 8)
                    .position(x: x, y: y)
                    .allowsHitTesting(false)
            }
        }
    }
}

private struct WaveformCanvas: View {
    let peaks: [Float]
    let tint: Color

    var body: some View {
        Canvas { ctx, size in
            guard !peaks.isEmpty else { return }
            let midY = size.height * 0.5
            let step = size.width / CGFloat(peaks.count)
            var path = Path()
            for (idx, peak) in peaks.enumerated() {
                let x = CGFloat(idx) * step
                let h = max(2, CGFloat(peak) * size.height * 0.85)
                path.addRoundedRect(in: CGRect(x: x, y: midY - h * 0.5, width: max(1.5, step * 0.68), height: h), cornerSize: CGSize(width: 1, height: 1))
            }
            ctx.fill(path, with: .color(tint.opacity(0.85)))
        }
    }
}

private struct SpectrogramCanvas: View {
    let columns: [[Float]]

    var body: some View {
        Canvas { ctx, size in
            guard !columns.isEmpty else { return }
            let colW = size.width / CGFloat(columns.count)
            for (cIdx, bins) in columns.enumerated() {
                let binH = size.height / CGFloat(max(1, bins.count))
                for (bIdx, mag) in bins.enumerated() {
                    let y = size.height - CGFloat(bIdx + 1) * binH
                    let rect = CGRect(x: CGFloat(cIdx) * colW, y: y, width: ceil(colW), height: ceil(binH))
                    let color = Color(hue: 0.72 - Double(mag) * 0.58, saturation: 0.85, brightness: 0.2 + Double(mag) * 0.8)
                    ctx.fill(Path(rect), with: .color(color))
                }
            }
        }
    }
}

extension AudioStudioView {
    private var casualPodcastExpressBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Label(vm.l10n.t("persona.casual.podcastBar"), systemImage: "sparkles")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.purple)
                    .fixedSize()
                StudioPillButton(title: vm.l10n.t("ai.removeSilence"), systemImage: "waveform.slash", height: 24) { vm.runAIRemoveSilence() }
                StudioPillButton(title: vm.l10n.t("ai.autoDuck"), systemImage: "speaker.wave.2", height: 24) { vm.runAIAutoDuckMusic() }
                StudioPillButton(title: "AI Lo-Fi Beat", systemImage: "music.quarternote.3", height: 24) { vm.runAIComposeMusic(mood: .lofi) }
                StudioPillButton(title: "AI Cinematic", systemImage: "film", height: 24) { vm.runAIComposeMusic(mood: .cinematic) }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
        }
        .background(Color.purple.opacity(0.08))
    }

    private var audioDeveloperTelemetryBar: some View {
        HStack(spacing: 12) {
            Label(vm.l10n.t("persona.developer.audioTelemetry"), systemImage: "waveform.and.magnifyingglass")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(.green)
            if let doc = vm.activeAudioDocument {
                let inserts = doc.tracks.reduce(0) { $0 + $1.auv3Inserts.count }
                Text("\(Int(doc.sampleRate)) Hz · \(Int(doc.bpm)) BPM · Live Strips: \(vm.audioEngine.liveTrackStripCount) · AUv3 Inserts: \(inserts) · CoreMIDI: \(vm.midiInput.connectedDeviceNames.count)")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(Color.green.opacity(0.07))
    }
}
