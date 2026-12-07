@preconcurrency import AVFoundation
@preconcurrency import CoreMedia
import Foundation
import LumaCore
import Observation
import QuartzCore

public enum AudioExportFormat: String, CaseIterable, Sendable, Identifiable {
    case wav
    case flac
    case m4a
    case alac
    case aiff
    case caf
    case midi

    public var id: String { rawValue }
    public var fileExtension: String {
        switch self {
        case .alac: return "m4a"
        case .midi: return "mid"
        default: return rawValue
        }
    }
}

public enum AudioOfflineMixer {
    /// Serializes a live `AVAudioUnit` plugin's fullState dictionary to Base64 for project persistence.
    public static func serializeFullState(of unit: AVAudioUnit) -> String? {
        guard let state = unit.auAudioUnit.fullState else { return nil }
        guard let data = try? PropertyListSerialization.data(fromPropertyList: state, format: .binary, options: 0) else {
            return nil
        }
        return data.base64EncodedString()
    }

    /// Restores a previously serialized Base64 fullState onto an `AVAudioUnit`.
    @discardableResult
    public static func restoreFullState(_ base64: String, onto unit: AVAudioUnit) -> Bool {
        guard let data = Data(base64Encoded: base64),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return false
        }
        unit.auAudioUnit.fullState = plist
        return true
    }

    /// Processes a stereo track buffer offline through all active AUv3 inserts with exact state fidelity.
    public static func processBufferThroughAUv3Inserts(
        left: inout [Float],
        right: inout [Float],
        sampleRate: Double,
        inserts: [AUv3InsertSpec]
    ) {
        let activeInserts = inserts.filter { !$0.isBypassed }
        guard !activeInserts.isEmpty, !left.isEmpty else { return }
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 2, interleaved: false) else {
            return
        }

        var units: [AVAudioUnit] = []
        for ins in activeInserts {
            let desc = AudioComponentDescription(
                componentType: ins.componentType,
                componentSubType: ins.componentSubType,
                componentManufacturer: ins.componentManufacturer,
                componentFlags: 0,
                componentFlagsMask: 0
            )
            let sem = DispatchSemaphore(value: 0)
            nonisolated(unsafe) var instantiated: AVAudioUnit?
            Task.detached {
                instantiated = try? await AVAudioUnit.instantiate(with: desc, options: [])
                sem.signal()
            }
            _ = sem.wait(timeout: .now() + 2.0)
            if let u = instantiated {
                if let b64 = ins.fullStateBase64 {
                    _ = restoreFullState(b64, onto: u)
                }
                units.append(u)
            }
        }
        guard !units.isEmpty else { return }

        let chunkMax: AVAudioFrameCount = 4096
        let totalFrames = left.count
        guard let srcBuf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(totalFrames)),
              let srcCh = srcBuf.floatChannelData else { return }
        srcBuf.frameLength = AVAudioFrameCount(totalFrames)
        for i in 0..<totalFrames {
            srcCh[0][i] = left[i]
            srcCh[1][i] = i < right.count ? right[i] : left[i]
        }

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        var prevNode: AVAudioNode = player
        for u in units {
            u.auAudioUnit.maximumFramesToRender = chunkMax
            engine.attach(u)
            engine.connect(prevNode, to: u, format: format)
            prevNode = u
        }
        engine.connect(prevNode, to: engine.mainMixerNode, format: format)

        guard let renderBuf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkMax) else { return }
        do {
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: chunkMax)
            try engine.start()
            player.scheduleBuffer(srcBuf, at: nil, options: [])
            player.play()

            var cursor = 0
            while cursor < totalFrames {
                let n = min(Int(chunkMax), totalFrames - cursor)
                let status = try engine.renderOffline(AVAudioFrameCount(n), to: renderBuf)
                if status == .success, let ch = renderBuf.floatChannelData {
                    let cnt = min(n, Int(renderBuf.frameLength))
                    for i in 0..<cnt {
                        left[cursor + i] = ch[0][i]
                        if cursor + i < right.count {
                            right[cursor + i] = renderBuf.format.channelCount > 1 ? ch[1][i] : ch[0][i]
                        }
                    }
                }
                cursor += n
            }
        } catch {
            // Keep pre-AUv3 samples on offline render error
        }
        engine.stop()
    }

    /// Renders a single track's dry signal (MIDI + Audio Clips + built-in DSP + AUv3 inserts) before track volume/pan/sidechain.
    public static func renderTrackDry(
        track: AudioTrack,
        document: AudioDocument,
        project: LumaProject?,
        packageURL: URL?,
        totalFrames: Int,
        sampleRate: Double,
        includeAUv3: Bool = true
    ) -> (left: [Float], right: [Float]) {
        let store = ProjectPackageStore()
        let duration = Double(totalFrames) / sampleRate
        var trackL = [Float](repeating: 0, count: totalFrames)
        var trackR = [Float](repeating: 0, count: totalFrames)

        if track.kind == .midi {
            let sfURL: URL? = track.soundFontAssetID.flatMap { sfID in
                guard let asset = project?.asset(id: sfID), let pkg = packageURL else { return nil }
                return store.resolveAssetURL(asset, in: pkg)
            }
            let synth: (left: [Float], right: [Float])
            if let sfURL,
               let sampled = SoundFontSamplerEngine.renderMIDINotesWithSampler(
                   notes: track.midiNotes,
                   preset: track.instrumentPreset,
                   soundFontURL: sfURL,
                   bpm: document.bpm,
                   totalDurationSeconds: duration,
                   sampleRate: sampleRate
               ) {
                synth = sampled
            } else {
                synth = SignalAndMIDISynthesizer.renderMIDITrack(
                    notes: track.midiNotes,
                    preset: track.instrumentPreset,
                    bpm: document.bpm,
                    totalDurationSeconds: duration,
                    sampleRate: sampleRate
                )
            }
            let count = min(totalFrames, synth.left.count)
            for i in 0..<count {
                trackL[i] += synth.left[i]
                trackR[i] += synth.right[i]
            }
        }

        for clip in track.clips {
            guard let asset = project?.asset(id: clip.assetID), let pkgURL = packageURL else { continue }
            let fileURL = store.resolveAssetURL(asset, in: pkgURL)
            guard let clipSamples = readStereoSamples(from: fileURL, targetSampleRate: sampleRate) else { continue }

            let clipStartIdx = max(0, Int(clip.startTime * sampleRate))
            let trimIdx = max(0, Int(clip.trimIn * sampleRate))
            let clipFrames = Int(clip.duration * sampleRate)
            let gain = Float(pow(10.0, clip.gainDB / 20.0))
            let fadeInFrames = max(1, Int(clip.fadeIn * sampleRate))
            let fadeOutFrames = max(1, Int(clip.fadeOut * sampleRate))

            for f in 0..<clipFrames {
                let dstIdx = clipStartIdx + f
                if dstIdx >= totalFrames { break }
                let srcPos = trimIdx + Int(Double(f) * max(0.1, clip.speed))
                let actualSrc = clip.isReversed ? (clipSamples.left.count - 1 - srcPos) : srcPos
                guard actualSrc >= 0 && actualSrc < clipSamples.left.count else { continue }

                var env: Float = 1.0
                if f < fadeInFrames { env *= Float(f) / Float(fadeInFrames) }
                if f > clipFrames - fadeOutFrames {
                    env *= Float(max(0, clipFrames - f)) / Float(fadeOutFrames)
                }
                trackL[dstIdx] += clipSamples.left[actualSrc] * gain * env
                trackR[dstIdx] += clipSamples.right[actualSrc] * gain * env
            }
        }

        AudioDSPProcessor.process(effects: track.effects, left: &trackL, right: &trackR, sampleRate: sampleRate)
        if includeAUv3 {
            processBufferThroughAUv3Inserts(left: &trackL, right: &trackR, sampleRate: sampleRate, inserts: track.auv3Inserts)
        }
        return (trackL, trackR)
    }

    /// Mixes an entire AudioDocument (Audio clips + MIDI synthesizer tracks + DSP effects) into stereo Float buffers.
    public static func renderOfflineMix(
        document: AudioDocument,
        project: LumaProject?,
        packageURL: URL?
    ) -> (left: [Float], right: [Float], sampleRate: Double) {
        let sampleRate = max(22050, document.sampleRate)
        let duration = max(1.0, document.durationSeconds)
        let totalFrames = Int(ceil(duration * sampleRate))
        var masterL = [Float](repeating: 0, count: totalFrames)
        var masterR = [Float](repeating: 0, count: totalFrames)

        let anySolo = document.tracks.contains { $0.isSolo }

        // Pass 1: Render audio & MIDI tracks into per-track buffers + accumulate Bus sends & Sidechain keys
        var renderedBuffers: [(track: AudioTrack, left: [Float], right: [Float])] = []
        var busInputs: [UUID: (left: [Float], right: [Float])] = [:]
        var sidechainKeys: [UUID: [Float]] = [:]

        for track in document.tracks where track.kind != .bus {
            if track.isMuted { continue }
            if anySolo && !track.isSolo { continue }

            let dry = renderTrackDry(
                track: track,
                document: document,
                project: project,
                packageURL: packageURL,
                totalFrames: totalFrames,
                sampleRate: sampleRate,
                includeAUv3: true
            )
            let trackL = dry.left
            let trackR = dry.right

            // Store mono sidechain reference buffer if any track keys from this track
            var keyMono = [Float](repeating: 0, count: totalFrames)
            for i in 0..<totalFrames {
                keyMono[i] = 0.5 * (trackL[i] + trackR[i])
            }
            sidechainKeys[track.id] = keyMono

            // Route aux send into target Bus
            if let busID = track.sendBusID, track.sendLevel > 0.005 {
                let sLvl = Float(max(0, min(1.5, track.sendLevel)))
                var busBuf = busInputs[busID] ?? ([Float](repeating: 0, count: totalFrames), [Float](repeating: 0, count: totalFrames))
                for i in 0..<totalFrames {
                    busBuf.left[i] += trackL[i] * sLvl
                    busBuf.right[i] += trackR[i] * sLvl
                }
                busInputs[busID] = busBuf
            }

            renderedBuffers.append((track, trackL, trackR))
        }

        // Pass 2: Apply sidechain compression + Bus DSP and mix all into Master
        for entry in renderedBuffers {
            var bufL = entry.left
            var bufR = entry.right
            if let scID = entry.track.sidechainSourceTrackID, let key = sidechainKeys[scID] {
                AudioDSPProcessor.applySidechainCompression(sidechain: key, left: &bufL, right: &bufR)
            }
            mixTrackWithVolumeAutomation(
                track: entry.track,
                trackL: bufL,
                trackR: bufR,
                into: &masterL,
                masterR: &masterR,
                startTime: 0,
                sampleRate: sampleRate
            )
        }

        for busTrack in document.tracks where busTrack.kind == .bus {
            if busTrack.isMuted { continue }
            if anySolo && !busTrack.isSolo { continue }
            guard var busBuf = busInputs[busTrack.id] else { continue }
            AudioDSPProcessor.process(effects: busTrack.effects, left: &busBuf.left, right: &busBuf.right, sampleRate: sampleRate)
            mixTrackWithVolumeAutomation(
                track: busTrack,
                trackL: busBuf.left,
                trackR: busBuf.right,
                into: &masterL,
                masterR: &masterR,
                startTime: 0,
                sampleRate: sampleRate
            )
        }

        // Metronome click synthesis
        if document.metronomeEnabled {
            mixMetronome(bpm: document.bpm, startTime: 0, sampleRate: sampleRate, into: &masterL, masterR: &masterR)
        }

        // Master soft limiter
        for i in 0..<totalFrames {
            masterL[i] = tanh(masterL[i])
            masterR[i] = tanh(masterR[i])
        }

        return (masterL, masterR, sampleRate)
    }

    /// Constant-memory windowed mixer: renders only `[startTime, startTime + chunkDuration)` for streaming playback.
    public static func renderChunk(
        document: AudioDocument,
        project: LumaProject?,
        packageURL: URL?,
        startTime: Double,
        chunkDuration: Double
    ) -> (left: [Float], right: [Float], sampleRate: Double) {
        let sampleRate = max(22050, document.sampleRate)
        let totalFrames = max(1, Int(ceil(chunkDuration * sampleRate)))
        var masterL = [Float](repeating: 0, count: totalFrames)
        var masterR = [Float](repeating: 0, count: totalFrames)

        let anySolo = document.tracks.contains { $0.isSolo }
        let store = ProjectPackageStore()
        let chunkEnd = startTime + chunkDuration
        let secPerBeat = 60.0 / max(20.0, document.bpm)

        var renderedBuffers: [(track: AudioTrack, left: [Float], right: [Float])] = []
        var busInputs: [UUID: (left: [Float], right: [Float])] = [:]
        var sidechainKeys: [UUID: [Float]] = [:]

        for track in document.tracks where track.kind != .bus {
            if track.isMuted { continue }
            if anySolo && !track.isSolo { continue }

            var trackL = [Float](repeating: 0, count: totalFrames)
            var trackR = [Float](repeating: 0, count: totalFrames)

            if track.kind == .midi {
                let activeNotes = track.midiNotes.filter { note in
                    let ns = note.startBeat * secPerBeat
                    let ne = ns + note.durationBeats * secPerBeat + 0.4
                    return ne >= startTime && ns <= chunkEnd
                }.map { note -> MIDINote in
                    var shifted = note
                    shifted.startBeat = max(0, note.startBeat - startTime / secPerBeat)
                    return shifted
                }
                if !activeNotes.isEmpty {
                    let synth = SignalAndMIDISynthesizer.renderMIDITrack(
                        notes: activeNotes,
                        preset: track.instrumentPreset,
                        bpm: document.bpm,
                        totalDurationSeconds: chunkDuration,
                        sampleRate: sampleRate
                    )
                    let count = min(totalFrames, synth.left.count)
                    for i in 0..<count {
                        trackL[i] += synth.left[i]
                        trackR[i] += synth.right[i]
                    }
                }
            }

            for clip in track.clips {
                let clipEnd = clip.startTime + clip.duration
                if clipEnd < startTime || clip.startTime > chunkEnd { continue }
                guard let asset = project?.asset(id: clip.assetID), let pkgURL = packageURL else { continue }
                let fileURL = store.resolveAssetURL(asset, in: pkgURL)
                guard let clipSamples = readStereoSamples(from: fileURL, targetSampleRate: sampleRate) else { continue }

                for f in 0..<totalFrames {
                    let timelineT = startTime + Double(f) / sampleRate
                    if timelineT < clip.startTime || timelineT >= clipEnd { continue }
                    let localT = timelineT - clip.startTime
                    let srcPos = max(0, Int((clip.trimIn + localT * max(0.1, clip.speed)) * sampleRate))
                    let actualSrc = clip.isReversed ? (clipSamples.left.count - 1 - srcPos) : srcPos
                    guard actualSrc >= 0 && actualSrc < clipSamples.left.count else { continue }
                    let gain = Float(pow(10.0, clip.gainDB / 20.0))
                    trackL[f] += clipSamples.left[actualSrc] * gain
                    trackR[f] += clipSamples.right[actualSrc] * gain
                }
            }

            AudioDSPProcessor.process(effects: track.effects, left: &trackL, right: &trackR, sampleRate: sampleRate)

            var keyMono = [Float](repeating: 0, count: totalFrames)
            for i in 0..<totalFrames {
                keyMono[i] = 0.5 * (trackL[i] + trackR[i])
            }
            sidechainKeys[track.id] = keyMono

            if let busID = track.sendBusID, track.sendLevel > 0.005 {
                let sLvl = Float(max(0, min(1.5, track.sendLevel)))
                var busBuf = busInputs[busID] ?? ([Float](repeating: 0, count: totalFrames), [Float](repeating: 0, count: totalFrames))
                for i in 0..<totalFrames {
                    busBuf.left[i] += trackL[i] * sLvl
                    busBuf.right[i] += trackR[i] * sLvl
                }
                busInputs[busID] = busBuf
            }

            renderedBuffers.append((track, trackL, trackR))
        }

        for entry in renderedBuffers {
            var bufL = entry.left
            var bufR = entry.right
            if let scID = entry.track.sidechainSourceTrackID, let key = sidechainKeys[scID] {
                AudioDSPProcessor.applySidechainCompression(sidechain: key, left: &bufL, right: &bufR)
            }
            mixTrackWithVolumeAutomation(
                track: entry.track,
                trackL: bufL,
                trackR: bufR,
                into: &masterL,
                masterR: &masterR,
                startTime: startTime,
                sampleRate: sampleRate
            )
        }

        for busTrack in document.tracks where busTrack.kind == .bus {
            if busTrack.isMuted { continue }
            if anySolo && !busTrack.isSolo { continue }
            guard var busBuf = busInputs[busTrack.id] else { continue }
            AudioDSPProcessor.process(effects: busTrack.effects, left: &busBuf.left, right: &busBuf.right, sampleRate: sampleRate)
            mixTrackWithVolumeAutomation(
                track: busTrack,
                trackL: busBuf.left,
                trackR: busBuf.right,
                into: &masterL,
                masterR: &masterR,
                startTime: startTime,
                sampleRate: sampleRate
            )
        }

        if document.metronomeEnabled {
            mixMetronome(bpm: document.bpm, startTime: startTime, sampleRate: sampleRate, into: &masterL, masterR: &masterR)
        }

        for i in 0..<totalFrames {
            masterL[i] = tanh(masterL[i])
            masterR[i] = tanh(masterR[i])
        }
        return (masterL, masterR, sampleRate)
    }

    private static func mixMetronome(
        bpm: Double,
        startTime: Double,
        sampleRate: Double,
        into masterL: inout [Float],
        masterR: inout [Float]
    ) {
        let totalFrames = masterL.count
        guard totalFrames > 0 else { return }
        let secPerBeat = 60.0 / max(20.0, bpm)
        let windowEnd = startTime + Double(totalFrames) / sampleRate
        let firstBeat = max(0, Int(floor((startTime - 0.05) / secPerBeat)))
        let lastBeat = max(firstBeat, Int(ceil(windowEnd / secPerBeat)))
        let clickDuration = 0.035
        let clickFrames = Int(clickDuration * sampleRate)

        for beatIdx in firstBeat...lastBeat {
            let beatTime = Double(beatIdx) * secPerBeat
            let isDownbeat = (beatIdx % 4 == 0)
            let freq = isDownbeat ? 1320.0 : 880.0
            let amp: Float = isDownbeat ? 0.38 : 0.24
            let beatStartFrame = Int(((beatTime - startTime) * sampleRate).rounded())

            for f in 0..<clickFrames {
                let dst = beatStartFrame + f
                guard dst >= 0 && dst < totalFrames else { continue }
                let t = Double(f) / sampleRate
                let env = Float(exp(-t * 85.0))
                let sample = Float(sin(2.0 * .pi * freq * t)) * env * amp
                masterL[dst] += sample
                masterR[dst] += sample
            }
        }
    }

    private static func mixTrackWithVolumeAutomation(
        track: AudioTrack,
        trackL: [Float],
        trackR: [Float],
        into masterL: inout [Float],
        masterR: inout [Float],
        startTime: Double,
        sampleRate: Double
    ) {
        let totalFrames = min(trackL.count, masterL.count)
        let pan = Float(max(-1.0, min(1.0, track.pan)))
        let panL = cos((pan + 1.0) * 0.25 * .pi)
        let panR = sin((pan + 1.0) * 0.25 * .pi)

        if track.volumeAutomation.isEmpty {
            let vol = Float(track.volume)
            for i in 0..<totalFrames {
                masterL[i] += trackL[i] * vol * panL
                masterR[i] += trackR[i] * vol * panR
            }
            return
        }

        let blockSize = 64
        var idx = 0
        while idx < totalFrames {
            let end = min(totalFrames, idx + blockSize)
            let t0 = startTime + Double(idx) / sampleRate
            let t1 = startTime + Double(end) / sampleRate
            let v0 = Float(max(0.0, min(2.0, KeyframeEvaluator.evaluate(track.volumeAutomation, at: t0, fallback: track.volume))))
            let v1 = Float(max(0.0, min(2.0, KeyframeEvaluator.evaluate(track.volumeAutomation, at: t1, fallback: track.volume))))
            let span = max(1, end - idx)
            for j in idx..<end {
                let frac = Float(j - idx) / Float(span)
                let vol = v0 + (v1 - v0) * frac
                masterL[j] += trackL[j] * vol * panL
                masterR[j] += trackR[j] * vol * panR
            }
            idx = end
        }
    }

    public static func readStereoSamples(from url: URL, targetSampleRate: Double) -> (left: [Float], right: [Float])? {
        if let file = try? AVAudioFile(forReading: url) {
            let frameCount = AVAudioFrameCount(file.length)
            if frameCount > 0,
               let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: file.fileFormat.sampleRate, channels: file.fileFormat.channelCount, interleaved: false),
               let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) {
                if (try? file.read(into: buffer)) != nil, let floatData = buffer.floatChannelData {
                    let n = Int(buffer.frameLength)
                    let ch0 = Array(UnsafeBufferPointer(start: floatData[0], count: n))
                    let ch1 = format.channelCount > 1 ? Array(UnsafeBufferPointer(start: floatData[1], count: n)) : ch0
                    return resampleIfNeeded(left: ch0, right: ch1, sourceRate: file.fileFormat.sampleRate, targetRate: targetSampleRate)
                }
            }
        }
        return readStereoSamplesViaAssetReader(from: url, targetSampleRate: targetSampleRate)
    }

    private static func resampleIfNeeded(
        left: [Float],
        right: [Float],
        sourceRate: Double,
        targetRate: Double
    ) -> (left: [Float], right: [Float]) {
        let n = left.count
        if n == 0 || abs(sourceRate - targetRate) < 1.0 {
            return (left, right)
        }
        let ratio = sourceRate / targetRate
        let newCount = max(1, Int(Double(n) / ratio))
        var outL = [Float](repeating: 0, count: newCount)
        var outR = [Float](repeating: 0, count: newCount)
        for i in 0..<newCount {
            let srcIdx = min(n - 1, Int(Double(i) * ratio))
            outL[i] = left[srcIdx]
            outR[i] = right[srcIdx]
        }
        return (outL, outR)
    }

    private static func readStereoSamplesViaAssetReader(from url: URL, targetSampleRate: Double) -> (left: [Float], right: [Float])? {
        let asset = AVURLAsset(url: url)
        let sem = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var audioTracks: [AVAssetTrack] = []
        Task.detached {
            audioTracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
            sem.signal()
        }
        sem.wait()

        guard !audioTracks.isEmpty, let reader = try? AVAssetReader(asset: asset) else {
            return nil
        }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: targetSampleRate,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false
        ]
        let output = AVAssetReaderAudioMixOutput(audioTracks: audioTracks, audioSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        guard reader.startReading() else { return nil }

        var left: [Float] = []
        var right: [Float] = []
        while let sample = output.copyNextSampleBuffer() {
            guard let blockBuffer = CMSampleBufferGetDataBuffer(sample) else { continue }
            let byteLen = CMBlockBufferGetDataLength(blockBuffer)
            let floatCount = byteLen / MemoryLayout<Float>.size
            guard floatCount >= 2 else { continue }
            var interleaved = [Float](repeating: 0, count: floatCount)
            CMBlockBufferCopyDataBytes(blockBuffer, atOffset: 0, dataLength: byteLen, destination: &interleaved)
            let frames = floatCount / 2
            left.reserveCapacity(left.count + frames)
            right.reserveCapacity(right.count + frames)
            for f in 0..<frames {
                left.append(interleaved[f * 2])
                right.append(interleaved[f * 2 + 1])
            }
        }
        reader.cancelReading()
        guard !left.isEmpty else { return nil }
        return (left, right)
    }
}

@Observable
@MainActor
public final class AudioEngineManager {
    public private(set) var isPlaying = false
    public private(set) var isRecording = false
    public private(set) var meterLevelLeft: Float = 0
    public private(set) var meterLevelRight: Float = 0

    private struct LiveTrackStrip {
        let trackID: UUID
        let playerNode: AVAudioPlayerNode
        let eqNode: AVAudioUnitEQ
        let auv3Units: [(insertID: UUID, unit: AVAudioUnit)]
        let mixerNode: AVAudioMixerNode
    }

    private var engine = AVAudioEngine()
    private var playerNode = AVAudioPlayerNode()
    private var masterEQ = AVAudioUnitEQ(numberOfBands: 3)
    private var masterReverb = AVAudioUnitReverb()
    private var liveTrackStrips: [UUID: LiveTrackStrip] = [:]
    private var recordingFile: AVAudioFile?
    private var recordingAssetURL: URL?
    private var playbackCompletion: (() -> Void)?
    private var streamingCursorSeconds: Double = 0
    private var streamingDurationSeconds: Double = 0
    private var playbackOriginSeconds: Double = 0
    private var playbackWallStart: CFTimeInterval = 0
    private var activeChunkRenderer: (@Sendable (Double, Double) -> (left: [Float], right: [Float]))?

    public var liveTrackStripCount: Int { liveTrackStrips.count }

    public init() {}

    /// Hardware-clock-accurate playback playhead position in seconds (zero A/V drift).
    public var currentPlaybackSeconds: Double? {
        guard isPlaying else { return nil }
        let activePlayer = liveTrackStrips.values.first?.playerNode ?? playerNode
        let elapsed: Double
        if let nodeTime = activePlayer.lastRenderTime,
           nodeTime.isSampleTimeValid,
           let playerTime = activePlayer.playerTime(forNodeTime: nodeTime),
           playerTime.sampleRate > 0 {
            elapsed = max(0, Double(playerTime.sampleTime) / playerTime.sampleRate)
        } else {
            elapsed = max(0, CACurrentMediaTime() - playbackWallStart)
        }
        return min(streamingDurationSeconds, playbackOriginSeconds + elapsed)
    }

    public func instantiateAUv3(componentDescription: AudioComponentDescription) async throws -> AVAudioUnit {
        try await AVAudioUnit.instantiate(with: componentDescription, options: [])
    }

    /// Builds a true per-track live `AVAudioEngine` node graph:
    /// `AVAudioPlayerNode -> AVAudioUnitEQ -> [AUv3 Insert Chain] -> AVAudioMixerNode -> mainMixerNode`.
    /// When `startHardwareEngine` is true, starts hardware playback from `fromSeconds` with zero-latency live fader/pan/EQ/AUv3 control.
    public func buildRealtimeGraph(
        document: AudioDocument,
        project: LumaProject?,
        packageURL: URL?,
        startHardwareEngine: Bool = true,
        fromSeconds startTime: Double = 0,
        onFinished: (@MainActor () -> Void)? = nil
    ) async {
        stopPlayback()
        let sr = max(22050, document.sampleRate)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2) else { return }

        engine = AVAudioEngine()
        playerNode = AVAudioPlayerNode()
        streamingDurationSeconds = max(1.0, document.durationSeconds)
        playbackOriginSeconds = max(0, min(streamingDurationSeconds, startTime))
        playbackWallStart = CACurrentMediaTime()
        playbackCompletion = onFinished

        let anySolo = document.tracks.contains { $0.isSolo }
        let totalFrames = Int(ceil(streamingDurationSeconds * sr))
        var scheduledStrips: [(LiveTrackStrip, AVAudioPCMBuffer)] = []

        for track in document.tracks where track.kind != .bus {
            let pNode = AVAudioPlayerNode()
            let eqNode = AVAudioUnitEQ(numberOfBands: 3)
            configureEQNode(eqNode, from: track.effects)

            let stripMixer = AVAudioMixerNode()
            let audible = !track.isMuted && (!anySolo || track.isSolo)
            stripMixer.outputVolume = audible ? Float(max(0, min(2.0, track.volume))) : 0
            stripMixer.pan = Float(max(-1.0, min(1.0, track.pan)))

            engine.attach(pNode)
            engine.attach(eqNode)
            engine.attach(stripMixer)

            var attachedAUs: [(insertID: UUID, unit: AVAudioUnit)] = []
            for ins in track.auv3Inserts {
                let desc = AudioComponentDescription(
                    componentType: ins.componentType,
                    componentSubType: ins.componentSubType,
                    componentManufacturer: ins.componentManufacturer,
                    componentFlags: 0,
                    componentFlagsMask: 0
                )
                if let au = try? await AVAudioUnit.instantiate(with: desc, options: []) {
                    if let b64 = ins.fullStateBase64 {
                        _ = AudioOfflineMixer.restoreFullState(b64, onto: au)
                    }
                    au.auAudioUnit.shouldBypassEffect = ins.isBypassed
                    engine.attach(au)
                    attachedAUs.append((ins.id, au))
                }
            }

            engine.connect(pNode, to: eqNode, format: format)
            var prev: AVAudioNode = eqNode
            for (_, au) in attachedAUs {
                engine.connect(prev, to: au, format: format)
                prev = au
            }
            engine.connect(prev, to: stripMixer, format: format)
            engine.connect(stripMixer, to: engine.mainMixerNode, format: format)

            let strip = LiveTrackStrip(
                trackID: track.id,
                playerNode: pNode,
                eqNode: eqNode,
                auv3Units: attachedAUs,
                mixerNode: stripMixer
            )
            liveTrackStrips[track.id] = strip

            if startHardwareEngine {
                let dry = AudioOfflineMixer.renderTrackDry(
                    track: track,
                    document: document,
                    project: project,
                    packageURL: packageURL,
                    totalFrames: totalFrames,
                    sampleRate: sr,
                    includeAUv3: false // Live graph processes AUv3 in real time!
                )
                let startSample = min(dry.left.count, max(0, Int(playbackOriginSeconds * sr)))
                let remFrames = max(1, dry.left.count - startSample)
                if let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(remFrames)),
                   let ch = pcm.floatChannelData {
                    pcm.frameLength = AVAudioFrameCount(remFrames)
                    for i in 0..<remFrames {
                        let sIdx = startSample + i
                        ch[0][i] = sIdx < dry.left.count ? dry.left[sIdx] : 0
                        ch[1][i] = sIdx < dry.right.count ? dry.right[sIdx] : 0
                    }
                    scheduledStrips.append((strip, pcm))
                }
            }
        }

        guard startHardwareEngine else { return }

        engine.mainMixerNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] tapBuffer, _ in
            guard let ch = tapBuffer.floatChannelData else { return }
            let frames = Int(tapBuffer.frameLength)
            var peakL: Float = 0, peakR: Float = 0
            for i in 0..<frames {
                peakL = max(peakL, abs(ch[0][i]))
                if tapBuffer.format.channelCount > 1 { peakR = max(peakR, abs(ch[1][i])) }
            }
            Task { @MainActor [weak self] in
                self?.meterLevelLeft = peakL
                self?.meterLevelRight = tapBuffer.format.channelCount > 1 ? peakR : peakL
            }
        }

        do {
            try engine.start()
            isPlaying = true
            for (idx, item) in scheduledStrips.enumerated() {
                let isPrimary = (idx == 0)
                item.0.playerNode.scheduleBuffer(item.1, at: nil, options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
                    guard isPrimary else { return }
                    Task { @MainActor [weak self] in
                        guard let self, self.isPlaying else { return }
                        self.stopPlayback()
                        self.playbackCompletion?()
                    }
                }
            }
            for item in scheduledStrips {
                item.0.playerNode.play()
            }
        } catch {
            isPlaying = false
            liveTrackStrips.removeAll()
        }
    }

    public func updateLiveTrackMix(trackID: UUID, volume: Double, pan: Double, isMuted: Bool, isSolo: Bool, allTracks: [AudioTrack]) {
        let anySolo = allTracks.contains { $0.isSolo || ($0.id == trackID && isSolo) }
        for (id, strip) in liveTrackStrips {
            if id == trackID {
                let audible = !isMuted && (!anySolo || isSolo)
                strip.mixerNode.outputVolume = audible ? Float(max(0, min(2.0, volume))) : 0
                strip.mixerNode.pan = Float(max(-1.0, min(1.0, pan)))
            } else if let tr = allTracks.first(where: { $0.id == id }) {
                let audible = !tr.isMuted && (!anySolo || tr.isSolo)
                strip.mixerNode.outputVolume = audible ? Float(max(0, min(2.0, tr.volume))) : 0
            }
        }
    }

    public func updateLiveTrackEQ(trackID: UUID, lowDB: Double, midDB: Double, highDB: Double) {
        guard let strip = liveTrackStrips[trackID], strip.eqNode.bands.count >= 3 else { return }
        strip.eqNode.bands[0].gain = Float(max(-24, min(24, lowDB)))
        strip.eqNode.bands[1].gain = Float(max(-24, min(24, midDB)))
        strip.eqNode.bands[2].gain = Float(max(-24, min(24, highDB)))
    }

    public func setLiveAUv3Bypass(trackID: UUID, insertID: UUID, isBypassed: Bool) {
        guard let strip = liveTrackStrips[trackID],
              let match = strip.auv3Units.first(where: { $0.insertID == insertID }) else { return }
        match.unit.auAudioUnit.shouldBypassEffect = isBypassed
    }

    public func liveAUv3Unit(trackID: UUID, insertID: UUID) -> AVAudioUnit? {
        liveTrackStrips[trackID]?.auv3Units.first(where: { $0.insertID == insertID })?.unit
    }

    private func configureEQNode(_ eqNode: AVAudioUnitEQ, from effects: [EffectInstance]) {
        let eqFX = effects.first { $0.effectID == "audio.eq10" && $0.isEnabled }
        let low = eqFX?.parameters["lowGainDB"]?.doubleValue ?? 0
        let mid = eqFX?.parameters["midGainDB"]?.doubleValue ?? 0
        let high = eqFX?.parameters["highGainDB"]?.doubleValue ?? 0
        if eqNode.bands.count >= 3 {
            eqNode.bands[0].filterType = .lowShelf
            eqNode.bands[0].frequency = 100
            eqNode.bands[0].gain = Float(low)
            eqNode.bands[0].bypass = false

            eqNode.bands[1].filterType = .parametric
            eqNode.bands[1].frequency = 1000
            eqNode.bands[1].bandwidth = 1.0
            eqNode.bands[1].gain = Float(mid)
            eqNode.bands[1].bypass = false

            eqNode.bands[2].filterType = .highShelf
            eqNode.bands[2].frequency = 8000
            eqNode.bands[2].gain = Float(high)
            eqNode.bands[2].bypass = false
        }
    }

    public nonisolated func renderOfflineMix(
        document: AudioDocument,
        project: LumaProject?,
        packageURL: URL?
    ) -> (left: [Float], right: [Float], sampleRate: Double) {
        AudioOfflineMixer.renderOfflineMix(document: document, project: project, packageURL: packageURL)
    }

    public nonisolated func renderChunk(
        document: AudioDocument,
        project: LumaProject?,
        packageURL: URL?,
        startTime: Double,
        chunkDuration: Double
    ) -> (left: [Float], right: [Float], sampleRate: Double) {
        AudioOfflineMixer.renderChunk(
            document: document,
            project: project,
            packageURL: packageURL,
            startTime: startTime,
            chunkDuration: chunkDuration
        )
    }

    public nonisolated func readStereoSamples(from url: URL, targetSampleRate: Double) -> (left: [Float], right: [Float])? {
        AudioOfflineMixer.readStereoSamples(from: url, targetSampleRate: targetSampleRate)
    }

    public func play(document: AudioDocument, project: LumaProject?, packageURL: URL?, fromSeconds startTime: Double = 0, onFinished: (@MainActor () -> Void)? = nil) {
        let usesRealtimeGraph = document.tracks.contains { $0.kind != .bus && (!$0.auv3Inserts.isEmpty || !$0.clips.isEmpty || !$0.midiNotes.isEmpty) }
        if usesRealtimeGraph && !document.metronomeEnabled && !document.tracks.contains(where: { $0.kind == .bus || $0.sidechainSourceTrackID != nil }) {
            Task { [weak self] in
                await self?.buildRealtimeGraph(
                    document: document,
                    project: project,
                    packageURL: packageURL,
                    startHardwareEngine: true,
                    fromSeconds: startTime,
                    onFinished: onFinished
                )
            }
            return
        }
        let sampleRate = max(22050, document.sampleRate)
        playStream(
            durationSeconds: max(1.0, document.durationSeconds),
            sampleRate: sampleRate,
            fromSeconds: startTime,
            chunkRenderer: { chunkStart, chunkDuration in
                let res = AudioOfflineMixer.renderChunk(
                    document: document,
                    project: project,
                    packageURL: packageURL,
                    startTime: chunkStart,
                    chunkDuration: chunkDuration
                )
                return (res.left, res.right)
            },
            onFinished: onFinished
        )
    }

    public func playStream(
        durationSeconds: Double,
        sampleRate: Double = 48000,
        fromSeconds startTime: Double = 0,
        chunkRenderer: @escaping @Sendable (Double, Double) -> (left: [Float], right: [Float]),
        onFinished: (@MainActor () -> Void)? = nil
    ) {
        stopPlayback()
        let sr = max(22050, sampleRate)
        streamingDurationSeconds = max(0.5, durationSeconds)
        streamingCursorSeconds = max(0, min(streamingDurationSeconds, startTime))
        playbackOriginSeconds = streamingCursorSeconds
        playbackWallStart = CACurrentMediaTime()
        activeChunkRenderer = chunkRenderer
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2) else { return }

        engine = AVAudioEngine()
        playerNode = AVAudioPlayerNode()
        masterEQ = AVAudioUnitEQ(numberOfBands: 3)
        masterReverb = AVAudioUnitReverb()
        masterReverb.wetDryMix = 0

        engine.attach(playerNode)
        engine.attach(masterEQ)
        engine.attach(masterReverb)
        engine.connect(playerNode, to: masterEQ, format: format)
        engine.connect(masterEQ, to: masterReverb, format: format)
        engine.connect(masterReverb, to: engine.mainMixerNode, format: format)

        engine.mainMixerNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] tapBuffer, _ in
            guard let ch = tapBuffer.floatChannelData else { return }
            let frames = Int(tapBuffer.frameLength)
            var peakL: Float = 0, peakR: Float = 0
            for i in 0..<frames {
                peakL = max(peakL, abs(ch[0][i]))
                if tapBuffer.format.channelCount > 1 {
                    peakR = max(peakR, abs(ch[1][i]))
                }
            }
            Task { @MainActor [weak self] in
                self?.meterLevelLeft = peakL
                self?.meterLevelRight = tapBuffer.format.channelCount > 1 ? peakR : peakL
            }
        }

        do {
            try engine.start()
            isPlaying = true
            playbackCompletion = onFinished
            scheduleNextStreamChunk(format: format)
            scheduleNextStreamChunk(format: format)
            playerNode.play()
        } catch {
            isPlaying = false
            activeChunkRenderer = nil
        }
    }

    private func scheduleNextStreamChunk(format: AVAudioFormat) {
        guard isPlaying,
              let chunkRenderer = activeChunkRenderer,
              streamingCursorSeconds < streamingDurationSeconds else { return }
        let chunkSize = min(2.0, streamingDurationSeconds - streamingCursorSeconds)
        guard chunkSize > 0.02 else { return }

        let chunkStart = streamingCursorSeconds
        streamingCursorSeconds += chunkSize
        let chunk = chunkRenderer(chunkStart, chunkSize)
        let frameCount = chunk.left.count
        guard frameCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount)),
              let channels = buffer.floatChannelData else { return }
        buffer.frameLength = AVAudioFrameCount(frameCount)
        for i in 0..<frameCount {
            channels[0][i] = chunk.left[i]
            channels[1][i] = chunk.right[i]
        }

        let isFinalChunk = streamingCursorSeconds >= streamingDurationSeconds - 0.01
        playerNode.scheduleBuffer(buffer) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isPlaying else { return }
                if isFinalChunk && self.streamingCursorSeconds >= self.streamingDurationSeconds - 0.01 {
                    self.stopPlayback()
                    self.playbackCompletion?()
                } else {
                    self.scheduleNextStreamChunk(format: format)
                }
            }
        }
    }

    public func stopPlayback() {
        isPlaying = false
        activeChunkRenderer = nil
        playerNode.stop()
        for strip in liveTrackStrips.values {
            strip.playerNode.stop()
        }
        liveTrackStrips.removeAll()
        engine.mainMixerNode.removeTap(onBus: 0)
        engine.stop()
        meterLevelLeft = 0
        meterLevelRight = 0
    }

    public func startRecording(to destinationURL: URL) throws {
        stopPlayback()
        engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        recordingFile = try AVAudioFile(forWriting: destinationURL, settings: format.settings)
        recordingAssetURL = destinationURL

        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            try? self?.recordingFile?.write(from: buffer)
            if let ch = buffer.floatChannelData {
                var peak: Float = 0
                for i in 0..<Int(buffer.frameLength) {
                    peak = max(peak, abs(ch[0][i]))
                }
                Task { @MainActor [weak self] in
                    self?.meterLevelLeft = peak
                    self?.meterLevelRight = peak
                }
            }
        }
        try engine.start()
        isRecording = true
    }

    public func stopRecording() -> URL? {
        guard isRecording else { return nil }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        recordingFile = nil
        isRecording = false
        meterLevelLeft = 0
        meterLevelRight = 0
        return recordingAssetURL
    }

    public nonisolated func writeWAV(left: [Float], right: [Float], sampleRate: Double, to url: URL) throws {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 2, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(left.count)),
              let ch = buffer.floatChannelData else {
            throw NSError(domain: "LumaAudio", code: 20, userInfo: [NSLocalizedDescriptionKey: "Failed to allocate audio buffer"])
        }
        buffer.frameLength = AVAudioFrameCount(left.count)
        for i in 0..<left.count {
            ch[0][i] = left[i]
            ch[1][i] = i < right.count ? right[i] : left[i]
        }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 24,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings)
        try file.write(from: buffer)
    }

    public nonisolated func exportAudio(
        document: AudioDocument,
        project: LumaProject?,
        packageURL: URL?,
        format: AudioExportFormat,
        targetLUFS: Double?,
        to destinationURL: URL
    ) throws {
        if format == .midi {
            try MIDIFileCodec.exportSMF(document: document, to: destinationURL)
            return
        }
        var mix = renderOfflineMix(document: document, project: project, packageURL: packageURL)
        if let targetLUFS {
            AudioDSPProcessor.normalizeLoudness(targetLUFS: Float(targetLUFS), left: &mix.left, right: &mix.right)
        }

        if format == .wav {
            try writeWAV(left: mix.left, right: mix.right, sampleRate: mix.sampleRate, to: destinationURL)
            return
        }

        guard let pcmFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: mix.sampleRate, channels: 2, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: AVAudioFrameCount(mix.left.count)),
              let ch = buffer.floatChannelData else {
            throw NSError(domain: "LumaAudio", code: 21, userInfo: [NSLocalizedDescriptionKey: "Buffer failure"])
        }
        buffer.frameLength = AVAudioFrameCount(mix.left.count)
        for i in 0..<mix.left.count {
            ch[0][i] = mix.left[i]
            ch[1][i] = mix.right[i]
        }

        let settings: [String: Any]
        switch format {
        case .wav, .midi:
            settings = [:]
        case .m4a:
            settings = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: mix.sampleRate,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 256_000
            ]
        case .alac:
            settings = [
                AVFormatIDKey: kAudioFormatAppleLossless,
                AVSampleRateKey: mix.sampleRate,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitDepthHintKey: 24
            ]
        case .aiff, .caf:
            settings = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: mix.sampleRate,
                AVNumberOfChannelsKey: 2,
                AVLinearPCMBitDepthKey: 24,
                AVLinearPCMIsBigEndianKey: format == .aiff,
                AVLinearPCMIsFloatKey: false
            ]
        case .flac:
            settings = [
                AVFormatIDKey: kAudioFormatFLAC,
                AVSampleRateKey: mix.sampleRate,
                AVNumberOfChannelsKey: 2
            ]
        }

        let outFile = try AVAudioFile(forWriting: destinationURL, settings: settings)
        try outFile.write(from: buffer)
    }
}
