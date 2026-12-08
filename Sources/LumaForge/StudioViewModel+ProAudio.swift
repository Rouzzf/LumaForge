import AppKit
import AVFoundation
import Foundation
import LumaAudio
import LumaCore
import UniformTypeIdentifiers

extension StudioViewModel {
    /// Attaches a third-party/system AUv3 plugin insert to the currently selected Audio Track.
    public func addAUv3InsertToSelectedTrack(_ plugin: DiscoveredAUv3Plugin) {
        guard let trackID = selectedAudioTrackID else { return }
        let insert = AUv3InsertSpec(
            name: plugin.name,
            manufacturer: plugin.manufacturer,
            componentType: plugin.componentType,
            componentSubType: plugin.componentSubType,
            componentManufacturer: plugin.componentManufacturer
        )
        mutateProject(actionKey: "audio.addAUv3Insert") { proj in
            let dIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
            guard dIdx < proj.audioDocuments.count,
                  let tIdx = proj.audioDocuments[dIdx].tracks.firstIndex(where: { $0.id == trackID }) else { return }
            proj.audioDocuments[dIdx].tracks[tIdx].auv3Inserts.append(insert)
        }
        statusMessage = "+ \(plugin.name)"
    }

    public func removeAUv3Insert(trackID: UUID, insertID: UUID) {
        mutateProject(actionKey: "audio.addAUv3Insert") { proj in
            let dIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
            guard dIdx < proj.audioDocuments.count,
                  let tIdx = proj.audioDocuments[dIdx].tracks.firstIndex(where: { $0.id == trackID }) else { return }
            proj.audioDocuments[dIdx].tracks[tIdx].auv3Inserts.removeAll { $0.id == insertID }
        }
    }

    public func toggleAUv3InsertBypass(trackID: UUID, insertID: UUID) {
        var nextBypass = false
        mutateProject(actionKey: "audio.addAUv3Insert") { proj in
            let dIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
            guard dIdx < proj.audioDocuments.count,
                  let tIdx = proj.audioDocuments[dIdx].tracks.firstIndex(where: { $0.id == trackID }),
                  let iIdx = proj.audioDocuments[dIdx].tracks[tIdx].auv3Inserts.firstIndex(where: { $0.id == insertID }) else { return }
            proj.audioDocuments[dIdx].tracks[tIdx].auv3Inserts[iIdx].isBypassed.toggle()
            nextBypass = proj.audioDocuments[dIdx].tracks[tIdx].auv3Inserts[iIdx].isBypassed
        }
        audioEngine.setLiveAUv3Bypass(trackID: trackID, insertID: insertID, isBypassed: nextBypass)
    }

    /// Opens the AUv3 native plugin window bound to the live DSP chain unit (or restores state) and saves tweaks back into the project on close.
    public func openTrackAUv3Insert(trackID: UUID, insert: AUv3InsertSpec) {
        let panelKey = "\(trackID.uuidString)-\(insert.id.uuidString)"
        if let liveUnit = audioEngine.liveAUv3Unit(trackID: trackID, insertID: insert.id) {
            auv3Host.openLivePluginWindow(unit: liveUnit, key: panelKey, title: insert.name) { [weak self] b64 in
                self?.persistAUv3State(trackID: trackID, insertID: insert.id, base64: b64)
            } onError: { [weak self] err in
                self?.statusMessage = err
            }
            return
        }

        let desc = AudioComponentDescription(
            componentType: insert.componentType,
            componentSubType: insert.componentSubType,
            componentManufacturer: insert.componentManufacturer,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        Task { [weak self] in
            guard let self else { return }
            do {
                let unit = try await self.audioEngine.instantiateAUv3(componentDescription: desc)
                if let b64 = insert.fullStateBase64 {
                    _ = AudioOfflineMixer.restoreFullState(b64, onto: unit)
                }
                self.auv3Host.openLivePluginWindow(unit: unit, key: panelKey, title: insert.name) { [weak self] b64 in
                    self?.persistAUv3State(trackID: trackID, insertID: insert.id, base64: b64)
                } onError: { [weak self] err in
                    self?.statusMessage = err
                }
            } catch {
                self.statusMessage = error.localizedDescription
            }
        }
    }

    private func persistAUv3State(trackID: UUID, insertID: UUID, base64: String) {
        mutateWithoutRecording { proj in
            let dIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
            guard dIdx < proj.audioDocuments.count,
                  let tIdx = proj.audioDocuments[dIdx].tracks.firstIndex(where: { $0.id == trackID }),
                  let iIdx = proj.audioDocuments[dIdx].tracks[tIdx].auv3Inserts.firstIndex(where: { $0.id == insertID }) else { return }
            proj.audioDocuments[dIdx].tracks[tIdx].auv3Inserts[iIdx].fullStateBase64 = base64
        }
    }

    /// Pushes volume, pan, mute, solo, and 3-band EQ changes straight to live `AVAudioEngine` nodes with zero glitch or restart.
    public func syncLiveAudioTrackMix(trackID: UUID) {
        guard audioEngine.isPlaying,
              let doc = activeAudioDocument,
              let track = doc.tracks.first(where: { $0.id == trackID }) else { return }
        audioEngine.updateLiveTrackMix(
            trackID: trackID,
            volume: track.volume,
            pan: track.pan,
            isMuted: track.isMuted,
            isSolo: track.isSolo,
            allTracks: doc.tracks
        )
        if let eqFX = track.effects.first(where: { $0.effectID == "audio.eq10" && $0.isEnabled }) {
            let low = eqFX.parameters["lowGainDB"]?.doubleValue ?? 0
            let mid = eqFX.parameters["midGainDB"]?.doubleValue ?? 0
            let high = eqFX.parameters["highGainDB"]?.doubleValue ?? 0
            audioEngine.updateLiveTrackEQ(trackID: trackID, lowDB: low, midDB: mid, highDB: high)
        }
    }

    /// Imports a `.sf2` or `.dls` SoundFont instrument bank onto the selected MIDI track.
    public func importSoundFontForSelectedTrack() {
        guard let trackID = selectedAudioTrackID else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [
            UTType(filenameExtension: "sf2") ?? .data,
            UTType(filenameExtension: "dls") ?? .data
        ]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let pkg = try ensureTemporaryPackageIfNeeded()
            let entry = try ProjectPackageStore().importAsset(from: url, mediaKind: .audio, into: pkg)
            mutateProject(actionKey: "audio.loadSoundFont") { proj in
                proj.assets.append(entry)
                let dIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
                guard dIdx < proj.audioDocuments.count,
                      let tIdx = proj.audioDocuments[dIdx].tracks.firstIndex(where: { $0.id == trackID }) else { return }
                proj.audioDocuments[dIdx].tracks[tIdx].soundFontAssetID = entry.id
            }
            statusMessage = entry.originalFilename
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    /// Opens an audio file picker and adds the selected audio file as a clip on the active or first audio track at the current playhead.
    public func importAudioFileToSelectedTrackPanel() {
        let panel = NSOpenPanel()
        var types: [UTType] = [.audio, .wav, .mp3, .mpeg4Audio, .aiff]
        if let flac = UTType(filenameExtension: "flac") {
            types.append(flac)
        }
        panel.allowedContentTypes = types
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let pkg = try ensureTemporaryPackageIfNeeded()
            let entry = try ProjectPackageStore().importAsset(from: url, mediaKind: .audio, into: pkg)
            let clipDuration: Double = {
                if let file = try? AVAudioFile(forReading: url), file.processingFormat.sampleRate > 0 {
                    return max(0.5, Double(file.length) / file.processingFormat.sampleRate)
                }
                return 4.0
            }()
            let clipName = url.deletingPathExtension().lastPathComponent
            var newClipID = UUID()
            var targetTrackID: UUID?

            mutateProject(actionKey: "audio.importAudio") { proj in
                proj.assets.append(entry)
                let dIdx = proj.audioDocuments.firstIndex(where: { $0.id == proj.activeAudioDocID }) ?? 0
                guard dIdx < proj.audioDocuments.count else { return }
                let tIdx: Int
                if let selID = selectedAudioTrackID,
                   let idx = proj.audioDocuments[dIdx].tracks.firstIndex(where: { $0.id == selID && $0.kind == .audio }) {
                    tIdx = idx
                } else if let idx = proj.audioDocuments[dIdx].tracks.firstIndex(where: { $0.kind == .audio }) {
                    tIdx = idx
                } else {
                    let count = proj.audioDocuments[dIdx].tracks.count + 1
                    proj.audioDocuments[dIdx].tracks.append(AudioTrack(name: "Audio \(count)", kind: .audio))
                    tIdx = proj.audioDocuments[dIdx].tracks.count - 1
                }

                let clip = AudioClip(
                    name: clipName.isEmpty ? entry.originalFilename : clipName,
                    assetID: entry.id,
                    startTime: max(0, audioPlayhead),
                    duration: clipDuration
                )
                newClipID = clip.id
                targetTrackID = proj.audioDocuments[dIdx].tracks[tIdx].id
                proj.audioDocuments[dIdx].tracks[tIdx].clips.append(clip)
                proj.audioDocuments[dIdx].tracks[tIdx].clips.sort { $0.startTime < $1.startTime }
            }
            if let targetTrackID { selectedAudioTrackID = targetTrackID }
            selectedAudioClipID = newClipID
            refreshAudioWaveforms()
            statusMessage = "\(l10n.t("audio.importAudio")): \(entry.originalFilename)"
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}
