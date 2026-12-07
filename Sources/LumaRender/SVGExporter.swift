import Foundation
import LumaCore

public enum SVGExporter {
    public static func generateSVG(document: ImageDocument) -> String {
        let w = max(1, document.width)
        let h = max(1, document.height)
        var lines: [String] = []
        lines.append(#"<?xml version="1.0" encoding="UTF-8"?>"#)
        lines.append(#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \#(w) \#(h)" width="\#(w)" height="\#(h)">"#)
        lines.append(#"  <rect x="0" y="0" width="\#(w)" height="\#(h)" fill="\#(hexColor(document.backgroundColor))" fill-opacity="\#(String(format: "%.2f", document.backgroundColor.a))"/>"#)

        for layer in document.layers where layer.isVisible {
            let cx = Double(w) * 0.5 + layer.transform.x
            let cy = Double(h) * 0.5 - layer.transform.y
            let opacity = String(format: "%.2f", layer.opacity)

            switch layer.kind {
            case .shape:
                let s = layer.shapeSpec ?? ShapeSpec()
                let rx = cx - s.width * 0.5
                let ry = cy - s.height * 0.5
                let fill = hexColor(s.fillColor)
                let strokeAttr = s.strokeWidth > 0.1
                    ? #" stroke="\#(hexColor(s.strokeColor))" stroke-width="\#(String(format: "%.1f", s.strokeWidth))""#
                    : ""
                switch s.kind {
                case .rectangle, .roundedRectangle:
                    let cr = s.kind == .rectangle ? 0.0 : min(s.cornerRadius, min(s.width, s.height) * 0.5)
                    lines.append(#"  <rect x="\#(Int(rx))" y="\#(Int(ry))" width="\#(Int(s.width))" height="\#(Int(s.height))" rx="\#(Int(cr))" fill="\#(fill)" opacity="\#(opacity)"\#(strokeAttr)/>"#)
                case .ellipse:
                    lines.append(#"  <ellipse cx="\#(Int(cx))" cy="\#(Int(cy))" rx="\#(Int(s.width * 0.5))" ry="\#(Int(s.height * 0.5))" fill="\#(fill)" opacity="\#(opacity)"\#(strokeAttr)/>"#)
                case .bezierPath:
                    if !s.pathPoints.isEmpty {
                        let d = buildSVGPathData(points: s.pathPoints, closed: s.isClosedPath, width: Double(w), height: Double(h))
                        let fillVal = s.isClosedPath ? fill : "none"
                        let stroke = s.isClosedPath ? strokeAttr : #" stroke="\#(fill)" stroke-width="\#(max(2.0, s.strokeWidth))""#
                        lines.append(#"  <path d="\#(d)" fill="\#(fillVal)" opacity="\#(opacity)"\#(stroke)/>"#)
                    }
                default:
                    lines.append(#"  <rect x="\#(Int(rx))" y="\#(Int(ry))" width="\#(Int(s.width))" height="\#(Int(s.height))" fill="\#(fill)" opacity="\#(opacity)"\#(strokeAttr)/>"#)
                }

            case .text:
                let t = layer.textSpec ?? TextStyleSpec()
                let escaped = t.text
                    .replacingOccurrences(of: "&", with: "&amp;")
                    .replacingOccurrences(of: "<", with: "&lt;")
                    .replacingOccurrences(of: ">", with: "&gt;")
                    .replacingOccurrences(of: "\n", with: " ")
                lines.append(#"  <text x="\#(Int(cx))" y="\#(Int(cy))" fill="\#(hexColor(t.color))" font-size="\#(Int(t.fontSize))" font-family="sans-serif" text-anchor="middle" dominant-baseline="central" opacity="\#(opacity)">\#(escaped)</text>"#)

            default:
                break
            }
        }

        lines.append("</svg>")
        return lines.joined(separator: "\n")
    }

    public static func export(document: ImageDocument, to url: URL) throws {
        let svg = generateSVG(document: document)
        try svg.write(to: url, atomically: true, encoding: .utf8)
    }

    private static func buildSVGPathData(points: [VectorPathPoint], closed: Bool, width: Double, height: Double) -> String {
        func pt(_ nx: Double, _ ny: Double) -> String {
            String(format: "%.1f %.1f", nx * width, (1.0 - ny) * height)
        }
        var parts: [String] = ["M \(pt(points[0].anchorX, points[0].anchorY))"]
        for i in 1..<points.count {
            let prev = points[i - 1]
            let cur = points[i]
            parts.append("C \(pt(prev.outX, prev.outY)), \(pt(cur.inX, cur.inY)), \(pt(cur.anchorX, cur.anchorY))")
        }
        if closed && points.count >= 2 {
            let last = points[points.count - 1]
            let first = points[0]
            parts.append("C \(pt(last.outX, last.outY)), \(pt(first.inX, first.inY)), \(pt(first.anchorX, first.anchorY)) Z")
        }
        return parts.joined(separator: " ")
    }

    private static func hexColor(_ c: ColorRGBA) -> String {
        let r = max(0, min(255, Int((c.r * 255).rounded())))
        let g = max(0, min(255, Int((c.g * 255).rounded())))
        let b = max(0, min(255, Int((c.b * 255).rounded())))
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
