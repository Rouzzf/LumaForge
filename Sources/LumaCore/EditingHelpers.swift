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
}
