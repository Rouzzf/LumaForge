import Foundation
import LumaCore

public enum FCPXMLExporter {
    public static func serialize(document: VideoDocument) -> String {
        let fps = max(1, Int(document.fps.rounded()))
        let totalDur = String(format: "%.3fs", document.durationSeconds)
        var assetClipsXML = ""

        for (tIdx, track) in document.tracks.enumerated() {
            let lane = tIdx == 0 ? 0 : tIdx
            for clip in track.clips {
                let offset = String(format: "%.3fs", clip.startTime)
                let dur = String(format: "%.3fs", clip.duration)
                let start = String(format: "%.3fs", clip.trimIn)
                let escapedName = escapeXML(clip.name)
                if lane == 0 {
                    assetClipsXML += "            <gap name=\"\(escapedName)\" offset=\"\(offset)\" duration=\"\(dur)\" start=\"\(start)\"/>\n"
                } else {
                    assetClipsXML += "            <title name=\"\(escapedName)\" lane=\"\(lane)\" offset=\"\(offset)\" duration=\"\(dur)\" start=\"\(start)\"/>\n"
                }
            }
        }

        var markersXML = ""
        for marker in document.markers {
            let start = String(format: "%.3fs", marker.time)
            markersXML += "            <marker start=\"\(start)\" duration=\"1/\(fps)s\" value=\"\(escapeXML(marker.label))\"/>\n"
        }

        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE fcpxml>
        <fcpxml version="1.10">
            <resources>
                <format id="r1" name="FFVideoFormat\(document.height)p\(fps)" frameDuration="1/\(fps)s" width="\(document.width)" height="\(document.height)"/>
            </resources>
            <library>
                <event name="LumaForge Export">
                    <project name="\(escapeXML(document.name))">
                        <sequence format="r1" duration="\(totalDur)" tcStart="0s">
                            <spine>
        \(assetClipsXML)\(markersXML)                    </spine>
                        </sequence>
                    </project>
                </event>
            </library>
        </fcpxml>
        """
    }

    public static func export(document: VideoDocument, to url: URL) throws {
        let xml = serialize(document: document)
        try xml.write(to: url, atomically: true, encoding: .utf8)
    }

    private static func escapeXML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
