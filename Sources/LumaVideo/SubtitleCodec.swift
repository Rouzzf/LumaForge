import Foundation
import LumaCore

public enum SubtitleCodec {
    public static func parseSRT(_ content: String) -> [SubtitleCue] {
        let normalized = content.replacingOccurrences(of: "\r\n", with: "\n")
        let blocks = normalized.components(separatedBy: "\n\n")
        var cues: [SubtitleCue] = []

        for block in blocks {
            let lines = block.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            guard lines.count >= 2 else { continue }
            let timeLineIndex = lines[0].contains("-->") ? 0 : (lines.count > 1 && lines[1].contains("-->") ? 1 : -1)
            guard timeLineIndex >= 0 else { continue }

            let parts = lines[timeLineIndex].components(separatedBy: "-->")
            guard parts.count == 2,
                  let start = parseTimestamp(parts[0]),
                  let end = parseTimestamp(parts[1]) else {
                continue
            }
            let textLines = lines.dropFirst(timeLineIndex + 1).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            let text = textLines.joined(separator: "\n")
            if !text.isEmpty {
                cues.append(SubtitleCue(startTime: start, endTime: max(start + 0.2, end), text: text))
            }
        }
        return cues
    }

    public static func serializeSRT(_ cues: [SubtitleCue]) -> String {
        let sorted = cues.sorted { $0.startTime < $1.startTime }
        return sorted.enumerated().map { idx, cue in
            "\(idx + 1)\n\(formatSRTTime(cue.startTime)) --> \(formatSRTTime(cue.endTime))\n\(cue.text)"
        }.joined(separator: "\n\n") + (sorted.isEmpty ? "" : "\n")
    }

    public static func parseVTT(_ content: String) -> [SubtitleCue] {
        let stripped = content.replacingOccurrences(of: "WEBVTT", with: "")
        return parseSRT(stripped)
    }

    public static func serializeVTT(_ cues: [SubtitleCue]) -> String {
        let sorted = cues.sorted { $0.startTime < $1.startTime }
        let body = sorted.map { cue in
            "\(formatVTTTime(cue.startTime)) --> \(formatVTTTime(cue.endTime))\n\(cue.text)"
        }.joined(separator: "\n\n")
        return "WEBVTT\n\n" + body + (sorted.isEmpty ? "" : "\n")
    }

    private static func parseTimestamp(_ raw: String) -> Double? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        let parts = cleaned.split(separator: ":")
        if parts.count == 3,
           let h = Double(parts[0]),
           let m = Double(parts[1]),
           let s = Double(parts[2]) {
            return h * 3600.0 + m * 60.0 + s
        } else if parts.count == 2,
                  let m = Double(parts[0]),
                  let s = Double(parts[1]) {
            return m * 60.0 + s
        }
        return nil
    }

    private static func formatSRTTime(_ seconds: Double) -> String {
        formatTime(seconds, separator: ",")
    }

    private static func formatVTTTime(_ seconds: Double) -> String {
        formatTime(seconds, separator: ".")
    }

    private static func formatTime(_ seconds: Double, separator: String) -> String {
        let msTotal = max(0, Int((seconds * 1000.0).rounded()))
        let hours = msTotal / 3_600_000
        let minutes = (msTotal % 3_600_000) / 60_000
        let secs = (msTotal % 60_000) / 1000
        let ms = msTotal % 1000
        return String(format: "%02d:%02d:%02d%@%03d", hours, minutes, secs, separator, ms)
    }
}
