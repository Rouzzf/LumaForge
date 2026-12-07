import Foundation

public enum DroppedFileRoute: String, Equatable, Sendable {
    case image
    case rawImage
    case model3D
    case lut
    case audio
    case midi
    case video
    case subtitle
    case psd
    case lumaProject
    case unknown
}

public enum MediaFileRouter {
    private static let imageExts: Set<String> = ["png", "jpg", "jpeg", "webp", "heic", "tiff", "tif", "bmp", "gif"]
    private static let rawExts: Set<String> = ["dng", "cr2", "cr3", "nef", "arw", "raf", "orf", "rw2", "pef"]
    private static let model3DExts: Set<String> = ["usdz", "usda", "usdc", "obj", "scn", "dae"]
    private static let lutExts: Set<String> = ["cube"]
    private static let audioExts: Set<String> = ["wav", "mp3", "m4a", "aac", "flac", "aiff", "aif", "caf", "ogg", "opus"]
    private static let midiExts: Set<String> = ["mid", "midi"]
    private static let videoExts: Set<String> = ["mp4", "mov", "m4v", "mkv", "mxf", "webm", "avi", "ts"]
    private static let subtitleExts: Set<String> = ["srt", "vtt"]

    public static func classify(url: URL) -> DroppedFileRoute {
        let ext = url.pathExtension.lowercased()
        if ext == "luma" { return .lumaProject }
        if ext == "psd" { return .psd }
        if imageExts.contains(ext) { return .image }
        if rawExts.contains(ext) { return .rawImage }
        if model3DExts.contains(ext) { return .model3D }
        if lutExts.contains(ext) { return .lut }
        if audioExts.contains(ext) { return .audio }
        if midiExts.contains(ext) { return .midi }
        if videoExts.contains(ext) { return .video }
        if subtitleExts.contains(ext) { return .subtitle }
        return .unknown
    }
}

public enum TimelineMath {
    /// Snaps a candidate timestamp to the nearest snap target if within `thresholdSeconds`.
    public static func snap(
        time: Double,
        candidates: [Double],
        thresholdSeconds: Double = 0.14
    ) -> (snapped: Double, didSnap: Bool) {
        let clamped = max(0, time)
        var bestDist = thresholdSeconds
        var bestTarget = clamped
        var found = false

        for target in candidates {
            let d = abs(clamped - target)
            if d < bestDist {
                bestDist = d
                bestTarget = max(0, target)
                found = true
            }
        }
        return (bestTarget, found)
    }

    public static func snapTargets(in document: VideoDocument, excludingClipID: UUID?, playhead: Double) -> [Double] {
        var targets: [Double] = [0.0, playhead]
        for marker in document.markers {
            targets.append(marker.time)
        }
        for track in document.tracks {
            for clip in track.clips where clip.id != excludingClipID {
                targets.append(clip.startTime)
                targets.append(clip.startTime + clip.duration)
            }
        }
        return targets
    }

    public static func moveClip(
        _ clip: inout VideoClip,
        toStartTime newStart: Double,
        snapCandidates: [Double],
        snappingEnabled: Bool,
        thresholdSeconds: Double = 0.14
    ) {
        let rawStart = max(0, newStart)
        guard snappingEnabled else {
            clip.startTime = rawStart
            return
        }
        let startSnap = snap(time: rawStart, candidates: snapCandidates, thresholdSeconds: thresholdSeconds)
        let endSnap = snap(time: rawStart + clip.duration, candidates: snapCandidates, thresholdSeconds: thresholdSeconds)

        if startSnap.didSnap && (!endSnap.didSnap || abs(startSnap.snapped - rawStart) <= abs(endSnap.snapped - (rawStart + clip.duration))) {
            clip.startTime = startSnap.snapped
        } else if endSnap.didSnap {
            clip.startTime = max(0, endSnap.snapped - clip.duration)
        } else {
            clip.startTime = rawStart
        }
    }

    public static func trimLeading(_ clip: inout VideoClip, deltaSeconds: Double, minDuration: Double = 0.2) {
        let maxShift = clip.duration - minDuration
        let minShift = -min(clip.startTime, clip.trimIn)
        let clamped = max(minShift, min(maxShift, deltaSeconds))
        clip.startTime += clamped
        clip.trimIn = max(0, clip.trimIn + clamped * max(0.1, clip.speed))
        clip.duration = max(minDuration, clip.duration - clamped)
    }

    public static func trimTrailing(_ clip: inout VideoClip, deltaSeconds: Double, minDuration: Double = 0.2) {
        clip.duration = max(minDuration, clip.duration + deltaSeconds)
    }

    /// Removes the target clip from its track and shifts subsequent clips left by the removed clip's duration.
    @discardableResult
    public static func rippleDeleteClip(id clipID: UUID, in track: inout TimelineTrack) -> Bool {
        guard let idx = track.clips.firstIndex(where: { $0.id == clipID }) else { return false }
        let removed = track.clips.remove(at: idx)
        for i in track.clips.indices where track.clips[i].startTime > removed.startTime {
            track.clips[i].startTime = max(0, track.clips[i].startTime - removed.duration)
        }
        return true
    }

    /// Moves a clip to a potentially different track while optionally snapping its startTime.
    @discardableResult
    public static func moveClipAcrossTracks(
        clipID: UUID,
        toTrackID targetTrackID: UUID,
        newStartTime: Double,
        in document: inout VideoDocument,
        snappingEnabled: Bool,
        playhead: Double
    ) -> Bool {
        guard let sourceTrackIdx = document.tracks.firstIndex(where: { $0.clips.contains(where: { $0.id == clipID }) }),
              let clipIdx = document.tracks[sourceTrackIdx].clips.firstIndex(where: { $0.id == clipID }),
              !document.tracks[sourceTrackIdx].isLocked else {
            return false
        }
        guard let targetTrackIdx = document.tracks.firstIndex(where: { $0.id == targetTrackID }),
              !document.tracks[targetTrackIdx].isLocked else {
            return false
        }

        let candidates = snapTargets(in: document, excludingClipID: clipID, playhead: playhead)
        var clip = document.tracks[sourceTrackIdx].clips[clipIdx]
        moveClip(&clip, toStartTime: newStartTime, snapCandidates: candidates, snappingEnabled: snappingEnabled)

        if sourceTrackIdx == targetTrackIdx {
            document.tracks[sourceTrackIdx].clips[clipIdx] = clip
        } else {
            document.tracks[sourceTrackIdx].clips.remove(at: clipIdx)
            document.tracks[targetTrackIdx].clips.append(clip)
        }
        return true
    }

    /// Shifts a batch of unlocked clips horizontally while preserving their relative offsets and clamping at 0s.
    @discardableResult
    public static func shiftClips(
        ids: Set<UUID>,
        deltaSeconds: Double,
        in document: inout VideoDocument
    ) -> Bool {
        guard !ids.isEmpty else { return false }
        var targets: [(trackIdx: Int, clipIdx: Int)] = []
        var minStart = Double.greatestFiniteMagnitude
        for tIdx in document.tracks.indices where !document.tracks[tIdx].isLocked {
            for cIdx in document.tracks[tIdx].clips.indices {
                let clip = document.tracks[tIdx].clips[cIdx]
                if ids.contains(clip.id) {
                    targets.append((tIdx, cIdx))
                    minStart = min(minStart, clip.startTime)
                }
            }
        }
        guard !targets.isEmpty else { return false }
        let effectiveDelta = max(-minStart, deltaSeconds)
        var touchedTracks: Set<Int> = []
        for target in targets {
            document.tracks[target.trackIdx].clips[target.clipIdx].startTime += effectiveDelta
            touchedTracks.insert(target.trackIdx)
        }
        for tIdx in touchedTracks {
            document.tracks[tIdx].clips.sort { $0.startTime < $1.startTime }
        }
        return true
    }

    /// Formats seconds as a broadcast SMPTE timecode string `HH:MM:SS:FF`.
    public static func formatSMPTE(seconds: Double, fps: Double) -> String {
        let safeFPS = max(1, Int(fps.rounded()))
        let totalFrames = max(0, Int(floor(max(0, seconds) * Double(safeFPS) + 0.0001)))
        let ff = totalFrames % safeFPS
        let totalSecs = totalFrames / safeFPS
        let ss = totalSecs % 60
        let mm = (totalSecs / 60) % 60
        let hh = totalSecs / 3600
        return String(format: "%02d:%02d:%02d:%02d", hh, mm, ss, ff)
    }

    /// Three-point In-to-Out range extraction across all unlocked tracks, trimming overlaps and rippling subsequent clips left.
    @discardableResult
    public static func extractRange(inTime: Double, outTime: Double, in document: inout VideoDocument) -> Bool {
        let start = max(0, inTime)
        let end = max(start, outTime)
        let span = end - start
        guard span > 0.05 else { return false }

        var touched = false
        for tIdx in document.tracks.indices where !document.tracks[tIdx].isLocked {
            var nextClips: [VideoClip] = []
            for clip in document.tracks[tIdx].clips {
                let cStart = clip.startTime
                let cEnd = clip.startTime + clip.duration
                if cEnd <= start {
                    nextClips.append(clip)
                } else if cStart >= end {
                    var shifted = clip
                    shifted.startTime = max(0, cStart - span)
                    nextClips.append(shifted)
                    touched = true
                } else if cStart >= start && cEnd <= end {
                    touched = true
                    // completely removed
                } else if cStart < start && cEnd > end {
                    var left = clip
                    left.duration = max(0.1, start - cStart)
                    nextClips.append(left)

                    var right = clip
                    right.id = UUID()
                    right.startTime = start
                    right.trimIn = clip.trimIn + (end - cStart) * max(0.1, clip.speed)
                    right.duration = max(0.1, cEnd - end)
                    nextClips.append(right)
                    touched = true
                } else if cStart < start {
                    var left = clip
                    left.duration = max(0.1, start - cStart)
                    nextClips.append(left)
                    touched = true
                } else {
                    var right = clip
                    right.startTime = start
                    right.trimIn = clip.trimIn + (end - cStart) * max(0.1, clip.speed)
                    right.duration = max(0.1, cEnd - end)
                    nextClips.append(right)
                    touched = true
                }
            }
            document.tracks[tIdx].clips = nextClips.sorted { $0.startTime < $1.startTime }
        }
        return touched
    }

    /// Ripple-trims a clip's duration and shifts all subsequent clips on the same track cleanly.
    @discardableResult
    public static func rippleTrim(clipID: UUID, newDuration: Double, in track: inout TimelineTrack) -> Bool {
        guard let idx = track.clips.firstIndex(where: { $0.id == clipID }) else { return false }
        let oldDuration = track.clips[idx].duration
        let oldEnd = track.clips[idx].startTime + oldDuration
        let clampedDuration = max(0.1, newDuration)
        let delta = clampedDuration - oldDuration
        guard abs(delta) > 0.0001 else { return false }

        track.clips[idx].duration = clampedDuration
        for cIdx in track.clips.indices where cIdx != idx {
            if track.clips[cIdx].startTime >= oldEnd - 0.001 {
                track.clips[cIdx].startTime = max(0, track.clips[cIdx].startTime + delta)
            }
        }
        track.clips.sort { $0.startTime < $1.startTime }
        return true
    }

    /// Rolls the edit boundary between two adjacent clips without changing total timeline duration.
    @discardableResult
    public static func rollEdit(leftClipID: UUID, rightClipID: UUID, deltaSeconds: Double, in track: inout TimelineTrack) -> Bool {
        guard let lIdx = track.clips.firstIndex(where: { $0.id == leftClipID }),
              let rIdx = track.clips.firstIndex(where: { $0.id == rightClipID }) else { return false }
        let left = track.clips[lIdx]
        let right = track.clips[rIdx]
        let minDelta = max(-(left.duration - 0.1), -right.trimIn)
        let maxDelta = right.duration - 0.1
        let d = max(minDelta, min(maxDelta, deltaSeconds))
        guard abs(d) > 0.0001 else { return false }

        track.clips[lIdx].duration += d
        track.clips[rIdx].startTime += d
        track.clips[rIdx].trimIn = max(0, track.clips[rIdx].trimIn + d)
        track.clips[rIdx].duration -= d
        return true
    }

    /// Slips a clip's internal source `trimIn` without moving its timeline position or duration.
    @discardableResult
    public static func slipClip(clipID: UUID, deltaSeconds: Double, in track: inout TimelineTrack) -> Bool {
        guard let idx = track.clips.firstIndex(where: { $0.id == clipID }) else { return false }
        let nextTrim = max(0, track.clips[idx].trimIn + deltaSeconds)
        guard abs(nextTrim - track.clips[idx].trimIn) > 0.0001 else { return false }
        track.clips[idx].trimIn = nextTrim
        return true
    }

    /// Slides a clip between its neighbors while compensating neighbor durations/trimIn.
    @discardableResult
    public static func slideClip(clipID: UUID, deltaSeconds: Double, in track: inout TimelineTrack) -> Bool {
        track.clips.sort { $0.startTime < $1.startTime }
        guard let idx = track.clips.firstIndex(where: { $0.id == clipID }) else { return false }
        var minDelta = -track.clips[idx].startTime
        var maxDelta = Double.greatestFiniteMagnitude
        if idx > 0 {
            minDelta = max(minDelta, -(track.clips[idx - 1].duration - 0.1))
        }
        if idx + 1 < track.clips.count {
            let next = track.clips[idx + 1]
            minDelta = max(minDelta, -next.trimIn)
            maxDelta = min(maxDelta, next.duration - 0.1)
        }
        let d = max(minDelta, min(maxDelta, deltaSeconds))
        guard abs(d) > 0.0001 else { return false }

        track.clips[idx].startTime += d
        if idx > 0 {
            track.clips[idx - 1].duration = max(0.1, track.clips[idx - 1].duration + d)
        }
        if idx + 1 < track.clips.count {
            track.clips[idx + 1].startTime += d
            track.clips[idx + 1].trimIn = max(0, track.clips[idx + 1].trimIn + d)
            track.clips[idx + 1].duration = max(0.1, track.clips[idx + 1].duration - d)
        }
        return true
    }
}

public enum MIDIMath {
    /// Quantizes MIDI note start times to the nearest grid beat division (e.g., 0.25 = 1/16, 0.5 = 1/8, 1.0 = 1/4).
    public static func quantize(notes: [MIDINote], gridBeats: Double) -> [MIDINote] {
        let step = max(0.0625, gridBeats)
        return notes.map { note in
            var copy = note
            let snappedBeat = (note.startBeat / step).rounded() * step
            copy.startBeat = max(0, snappedBeat)
            copy.durationBeats = max(step * 0.5, note.durationBeats)
            return copy
        }
    }
}

public enum AudioClipMath {
    public static func moveAudioClip(id clipID: UUID, toStartTime newStart: Double, in track: inout AudioTrack) {
        guard let idx = track.clips.firstIndex(where: { $0.id == clipID }) else { return }
        track.clips[idx].startTime = max(0, newStart)
        track.clips.sort { $0.startTime < $1.startTime }
    }

    public static func trimAudioClip(id clipID: UUID, leadingDelta: Double, trailingDelta: Double, in track: inout AudioTrack) {
        guard let idx = track.clips.firstIndex(where: { $0.id == clipID }) else { return }
        var clip = track.clips[idx]
        if abs(leadingDelta) > 0.0001 {
            let maxLead = clip.duration - 0.15
            let clamped = max(-clip.startTime, min(maxLead, leadingDelta))
            let newStart = max(0, clip.startTime + clamped)
            let actualDelta = newStart - clip.startTime
            clip.startTime = newStart
            clip.trimIn = max(0, clip.trimIn + actualDelta * max(0.1, clip.speed))
            clip.duration = max(0.15, clip.duration - actualDelta)
        }
        if abs(trailingDelta) > 0.0001 {
            clip.duration = max(0.15, clip.duration + trailingDelta)
        }
        track.clips[idx] = clip
    }

    @discardableResult
    public static func splitAudioClip(id clipID: UUID, at time: Double, in track: inout AudioTrack) -> Bool {
        guard let idx = track.clips.firstIndex(where: { $0.id == clipID }) else { return false }
        let clip = track.clips[idx]
        guard time > clip.startTime + 0.08 && time < clip.startTime + clip.duration - 0.08 else {
            return false
        }
        let offset = time - clip.startTime
        var left = clip
        left.duration = offset
        var right = clip
        right.id = UUID()
        right.startTime = time
        right.duration = clip.duration - offset
        right.trimIn = clip.trimIn + offset * max(0.1, clip.speed)
        track.clips[idx] = left
        track.clips.insert(right, at: idx + 1)
        return true
    }
}

public enum LayerAlignment: String, CaseIterable, Sendable {
    case left
    case centerH
    case right
    case top
    case centerV
    case bottom

    public var localizationKey: String { "align.\(rawValue)" }
}

public enum ImageMath {
    /// Non-destructively crops an ImageDocument to a normalized `[0, 1]` top-left rect, updating canvas size and recentering layers.
    public static func cropDocument(_ document: inout ImageDocument, toNormalizedRect rect: Rect2D) {
        let oldW = max(16, document.width)
        let oldH = max(16, document.height)
        let nx = max(0.0, min(0.95, rect.x))
        let ny = max(0.0, min(0.95, rect.y))
        let nw = max(0.05, min(1.0 - nx, rect.width))
        let nh = max(0.05, min(1.0 - ny, rect.height))

        let shiftX = ((nx + nw * 0.5) - 0.5) * Double(oldW)
        let shiftY = (0.5 - (ny + nh * 0.5)) * Double(oldH)

        document.width = max(16, Int((Double(oldW) * nw).rounded()))
        document.height = max(16, Int((Double(oldH) * nh).rounded()))

        for idx in document.layers.indices {
            document.layers[idx].transform.x -= shiftX
            document.layers[idx].transform.y -= shiftY
        }
    }

    /// Aligns one layer relative to canvas bounds, or multiple selected layers relative to their collective union bounding box.
    public static func alignLayers(
        ids: Set<UUID>,
        alignment: LayerAlignment,
        in document: inout ImageDocument
    ) {
        let targetIndices = document.layers.indices.filter { idx in
            let l = document.layers[idx]
            return ids.contains(l.id) && !l.isLocked && l.kind != .adjustment
        }
        guard !targetIndices.isEmpty else { return }

        let docW = Double(max(1, document.width))
        let docH = Double(max(1, document.height))

        func box(for layer: ImageLayer) -> (cx: Double, cy: Double, w: Double, h: Double) {
            var baseW = docW * 0.72
            var baseH = docH * 0.72
            switch layer.kind {
            case .shape:
                if let s = layer.shapeSpec { baseW = s.width; baseH = s.height }
            case .text:
                if let t = layer.textSpec {
                    let lines = max(1, t.text.split(separator: "\n").count)
                    let maxChars = t.text.split(separator: "\n").map(\.count).max() ?? 6
                    baseW = min(docW * 0.9, max(180, Double(maxChars) * t.fontSize * 0.62))
                    baseH = min(docH * 0.9, max(80, Double(lines) * t.fontSize * 1.35))
                }
            case .model3D:
                let side = min(docW, docH) * 0.52
                baseW = side
                baseH = side
            default:
                break
            }
            let w = baseW * max(0.1, layer.transform.scaleX)
            let h = baseH * max(0.1, layer.transform.scaleY)
            return (docW * 0.5 + layer.transform.x, docH * 0.5 + layer.transform.y, w, h)
        }

        let boxes = targetIndices.map { box(for: document.layers[$0]) }
        let refMinX: Double
        let refMaxX: Double
        let refMinY: Double
        let refMaxY: Double

        if targetIndices.count == 1 {
            refMinX = 0
            refMaxX = docW
            refMinY = 0
            refMaxY = docH
        } else {
            refMinX = boxes.map { $0.cx - $0.w * 0.5 }.min() ?? 0
            refMaxX = boxes.map { $0.cx + $0.w * 0.5 }.max() ?? docW
            refMinY = boxes.map { $0.cy - $0.h * 0.5 }.min() ?? 0
            refMaxY = boxes.map { $0.cy + $0.h * 0.5 }.max() ?? docH
        }

        for (pos, layerIdx) in targetIndices.enumerated() {
            let b = boxes[pos]
            switch alignment {
            case .left:
                document.layers[layerIdx].transform.x = (refMinX + b.w * 0.5) - docW * 0.5
            case .centerH:
                document.layers[layerIdx].transform.x = ((refMinX + refMaxX) * 0.5) - docW * 0.5
            case .right:
                document.layers[layerIdx].transform.x = (refMaxX - b.w * 0.5) - docW * 0.5
            case .top:
                document.layers[layerIdx].transform.y = (refMaxY - b.h * 0.5) - docH * 0.5
            case .centerV:
                document.layers[layerIdx].transform.y = ((refMinY + refMaxY) * 0.5) - docH * 0.5
            case .bottom:
                document.layers[layerIdx].transform.y = (refMinY + b.h * 0.5) - docH * 0.5
            }
        }
    }

    /// Evenly distributes 3 or more selected unlocked layers along the horizontal or vertical axis.
    public static func distributeLayers(
        ids: Set<UUID>,
        horizontal: Bool,
        in document: inout ImageDocument
    ) {
        let targetIndices = document.layers.indices.filter { idx in
            let l = document.layers[idx]
            return ids.contains(l.id) && !l.isLocked && l.kind != .adjustment
        }
        guard targetIndices.count >= 3 else { return }

        let sorted = targetIndices.sorted { a, b in
            horizontal
                ? (document.layers[a].transform.x < document.layers[b].transform.x)
                : (document.layers[a].transform.y < document.layers[b].transform.y)
        }
        let firstVal = horizontal ? document.layers[sorted[0]].transform.x : document.layers[sorted[0]].transform.y
        let lastVal = horizontal ? document.layers[sorted[sorted.count - 1]].transform.x : document.layers[sorted[sorted.count - 1]].transform.y
        let step = (lastVal - firstVal) / Double(sorted.count - 1)

        for (i, idx) in sorted.enumerated() {
            let pos = firstVal + Double(i) * step
            if horizontal {
                document.layers[idx].transform.x = pos
            } else {
                document.layers[idx].transform.y = pos
            }
        }
    }

    /// Wraps selected unlocked layers into a `.group` layer preserving their original z-order.
    @discardableResult
    public static func groupLayers(
        ids: Set<UUID>,
        groupName: String = "Group",
        in document: inout ImageDocument
    ) -> UUID? {
        let matchedIndices = document.layers.indices.filter { idx in
            let l = document.layers[idx]
            return ids.contains(l.id) && !l.isLocked
        }
        guard let insertAt = matchedIndices.first else { return nil }
        let children = matchedIndices.map { document.layers[$0] }
        let matchedSet = Set(matchedIndices)
        document.layers = document.layers.enumerated().compactMap { matchedSet.contains($0.offset) ? nil : $0.element }
        let group = ImageLayer(name: groupName, kind: .group, children: children)
        let boundedIdx = min(insertAt, document.layers.count)
        document.layers.insert(group, at: boundedIdx)
        return group.id
    }

    /// Ungroups a `.group` layer back into top-level layers while propagating group offset and opacity.
    @discardableResult
    public static func ungroupLayer(id groupID: UUID, in document: inout ImageDocument) -> [UUID] {
        guard let idx = document.layers.firstIndex(where: { $0.id == groupID }),
              document.layers[idx].kind == .group else {
            return []
        }
        let group = document.layers.remove(at: idx)
        let restored: [ImageLayer] = group.children.map { child in
            var copy = child
            copy.transform.x += group.transform.x
            copy.transform.y += group.transform.y
            copy.opacity = max(0, min(1, copy.opacity * group.opacity))
            return copy
        }
        document.layers.insert(contentsOf: restored, at: idx)
        return restored.map(\.id)
    }
}

public enum DesignHandoffGenerator {
    public static func swiftUISnippet(for layer: ImageLayer) -> String {
        switch layer.kind {
        case .shape:
            let s = layer.shapeSpec ?? ShapeSpec()
            let fc = s.fillColor
            let fillStr = String(format: "Color(red: %.3f, green: %.3f, blue: %.3f, opacity: %.2f)", fc.r, fc.g, fc.b, fc.a)
            let cr = s.kind == .ellipse ? "Circle()" : String(format: "RoundedRectangle(cornerRadius: %.0f)", s.kind == .rectangle ? 0 : s.cornerRadius)
            return """
            // \(layer.name)
            \(cr)
                .fill(\(fillStr))
                .frame(width: \(Int(s.width)), height: \(Int(s.height)))
                .opacity(\(String(format: "%.2f", layer.opacity)))
            """
        case .text:
            let t = layer.textSpec ?? TextStyleSpec()
            let tc = t.color
            return """
            // \(layer.name)
            Text("\(t.text.replacingOccurrences(of: "\n", with: "\\n"))")
                .font(.system(size: \(Int(t.fontSize)), weight: .bold))
                .foregroundStyle(Color(red: \(String(format: "%.3f", tc.r)), green: \(String(format: "%.3f", tc.g)), blue: \(String(format: "%.3f", tc.b))))
                .opacity(\(String(format: "%.2f", layer.opacity)))
            """
        default:
            return """
            // \(layer.name)
            Image("\(layer.name)")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .opacity(\(String(format: "%.2f", layer.opacity)))
            """
        }
    }

    public static func cssSnippet(for layer: ImageLayer) -> String {
        switch layer.kind {
        case .shape:
            let s = layer.shapeSpec ?? ShapeSpec()
            return """
            /* \(layer.name) */
            .layer {
              width: \(Int(s.width))px;
              height: \(Int(s.height))px;
              border-radius: \(s.kind == .ellipse ? "50%" : "\(Int(s.kind == .rectangle ? 0 : s.cornerRadius))px");
              background: \(rgbaCSS(s.fillColor));
              opacity: \(String(format: "%.2f", layer.opacity));
            }
            """
        case .text:
            let t = layer.textSpec ?? TextStyleSpec()
            return """
            /* \(layer.name) */
            .text-layer {
              font-size: \(Int(t.fontSize))px;
              color: \(rgbaCSS(t.color));
              letter-spacing: \(String(format: "%.1f", t.letterSpacing))px;
              opacity: \(String(format: "%.2f", layer.opacity));
            }
            """
        default:
            return """
            /* \(layer.name) */
            .layer {
              opacity: \(String(format: "%.2f", layer.opacity));
              transform: translate(\(Int(layer.transform.x))px, \(Int(-layer.transform.y))px) rotate(\(String(format: "%.1f", layer.transform.rotationZ))deg);
            }
            """
        }
    }

    private static func rgbaCSS(_ c: ColorRGBA) -> String {
        let r = Int((c.r * 255).rounded())
        let g = Int((c.g * 255).rounded())
        let b = Int((c.b * 255).rounded())
        return String(format: "rgba(%d, %d, %d, %.2f)", r, g, b, c.a)
    }
}

public enum DesignSystemEngine {
    /// Applies a light/dark design theme across all token-bound layers in an `ImageDocument`.
    public static func applyTheme(_ theme: DesignThemeMode, tokens: DesignTokenLibrary, to document: inout ImageDocument) {
        let lookup = Dictionary(uniqueKeysWithValues: tokens.colors.map { ($0.id, $0.resolvedColor(for: theme)) })
        for idx in document.layers.indices {
            applyThemeRecursively(lookup: lookup, to: &document.layers[idx])
        }
    }

    private static func applyThemeRecursively(lookup: [UUID: ColorRGBA], to layer: inout ImageLayer) {
        if let tokenID = layer.designTokenID, let resolved = lookup[tokenID] {
            if var shape = layer.shapeSpec {
                shape.fillColor = resolved
                layer.shapeSpec = shape
            }
            if var text = layer.textSpec {
                text.color = resolved
                layer.textSpec = text
            }
        }
        for cIdx in layer.children.indices {
            applyThemeRecursively(lookup: lookup, to: &layer.children[cIdx])
        }
    }

    /// Propagates changes from a master `ComponentDefinition` to all linked instances while preserving instance overrides.
    @discardableResult
    public static func propagateMasterComponent(_ master: ComponentDefinition, to document: inout ImageDocument) -> Int {
        var count = 0
        for idx in document.layers.indices {
            count += propagateRecursively(master: master, to: &document.layers[idx])
        }
        return count
    }

    private static func propagateRecursively(master: ComponentDefinition, to layer: inout ImageLayer) -> Int {
        var count = 0
        if layer.componentMasterID == master.id {
            let tpl = master.templateLayer
            layer.kind = tpl.kind
            layer.shapeSpec = tpl.shapeSpec
            layer.textSpec = tpl.textSpec
            layer.colorAdjustments = tpl.colorAdjustments
            layer.effects = tpl.effects
            layer.blendMode = tpl.blendMode
            layer.opacity = tpl.opacity
            layer.liquifyWarps = tpl.liquifyWarps
            layer.children = tpl.children

            if let ov = layer.componentOverrides {
                if let ovText = ov.text, var txt = layer.textSpec {
                    txt.text = ovText
                    layer.textSpec = txt
                }
                if let ovFill = ov.fillColor, var shape = layer.shapeSpec {
                    shape.fillColor = ovFill
                    layer.shapeSpec = shape
                }
                if let ovOpacity = ov.opacity {
                    layer.opacity = max(0, min(1, ovOpacity))
                }
            }
            count += 1
        }
        for cIdx in layer.children.indices {
            count += propagateRecursively(master: master, to: &layer.children[cIdx])
        }
        return count
    }
}
