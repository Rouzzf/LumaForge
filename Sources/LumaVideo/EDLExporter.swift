import Foundation
import LumaCore

public enum EDLExporter {
    /// Serializes a `VideoDocument` into industry-standard CMX 3600 Edit Decision List (EDL) text.
    public static func serializeCMX3600(document: VideoDocument) -> String {
        let fps = max(1.0, document.fps)
        var lines: [String] = [
            "TITLE: \(document.name)",
            "FCM: NON-DROP FRAME",
            ""
        ]

        let sortedClips = document.tracks
            .flatMap { track -> [(trackKind: TimelineTrackKind, clip: VideoClip)] in
                track.clips.map { (track.kind, $0) }
            }
            .sorted { $0.clip.startTime < $1.clip.startTime }

        for (idx, item) in sortedClips.enumerated() {
            let editNum = String(format: "%03d", idx + 1)
            let channel: String
            switch item.trackKind {
            case .audio, .midi: channel = "A "
            case .subtitle, .adjustment: channel = "V2"
            case .video: channel = "V "
            }
            let srcIn = TimelineMath.formatSMPTE(seconds: item.clip.trimIn, fps: fps)
            let srcOut = TimelineMath.formatSMPTE(seconds: item.clip.trimIn + item.clip.duration * max(0.1, item.clip.speed), fps: fps)
            let recIn = TimelineMath.formatSMPTE(seconds: item.clip.startTime, fps: fps)
            let recOut = TimelineMath.formatSMPTE(seconds: item.clip.startTime + item.clip.duration, fps: fps)
            let reel = "AX      "
            lines.append("\(editNum)  \(reel) \(channel)    C        \(srcIn) \(srcOut) \(recIn) \(recOut)")
            lines.append("* FROM CLIP NAME: \(item.clip.name)")
        }

        return lines.joined(separator: "\n") + "\n"
    }

    public static func export(document: VideoDocument, to url: URL) throws {
        let edl = serializeCMX3600(document: document)
        try edl.write(to: url, atomically: true, encoding: .utf8)
    }
}
