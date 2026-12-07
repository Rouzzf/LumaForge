import CoreGraphics
import Foundation
import LumaCore

public enum VectorBooleanOp: String, CaseIterable, Sendable, Identifiable {
    case union
    case subtract
    case intersect
    case exclude

    public var id: String { rawValue }
    public var localizationKey: String { "boolean.\(rawValue)" }
}

public enum VectorBooleanEngine {
    /// Builds a transformed CoreGraphics `CGPath` in bottom-left canvas pixel coordinates (`0...canvasSize`).
    public static func cgPath(for shape: ShapeSpec, transform: Transform3D, canvasSize: CGSize) -> CGPath {
        let w = max(1, canvasSize.width)
        let h = max(1, canvasSize.height)
        let shapeW = CGFloat(shape.width)
        let shapeH = CGFloat(shape.height)
        let rect = CGRect(
            x: (w - shapeW) * 0.5,
            y: (h - shapeH) * 0.5,
            width: shapeW,
            height: shapeH
        )

        let rawPath = CGMutablePath()
        switch shape.kind {
        case .rectangle:
            rawPath.addRect(rect)
        case .roundedRectangle:
            let cr = min(CGFloat(shape.cornerRadius), min(rect.width, rect.height) * 0.5)
            rawPath.addRoundedRect(in: rect, cornerWidth: cr, cornerHeight: cr)
        case .ellipse:
            rawPath.addEllipse(in: rect)
        case .polygon:
            let sides = 6
            let r = min(rect.width, rect.height) * 0.5
            for i in 0..<sides {
                let angle = CGFloat(i) * (2.0 * .pi / CGFloat(sides)) - .pi * 0.5
                let pt = CGPoint(x: rect.midX + cos(angle) * r, y: rect.midY + sin(angle) * r)
                if i == 0 { rawPath.move(to: pt) } else { rawPath.addLine(to: pt) }
            }
            rawPath.closeSubpath()
        case .line:
            rawPath.move(to: CGPoint(x: rect.minX, y: rect.midY))
            rawPath.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        case .arrow:
            let head = min(40.0, rect.height * 0.4)
            rawPath.move(to: CGPoint(x: rect.minX, y: rect.midY))
            rawPath.addLine(to: CGPoint(x: rect.maxX - head, y: rect.midY))
            rawPath.line(to: CGPoint(x: rect.maxX - head, y: rect.midY + head))
            rawPath.line(to: CGPoint(x: rect.maxX, y: rect.midY))
            rawPath.line(to: CGPoint(x: rect.maxX - head, y: rect.midY - head))
            rawPath.closeSubpath()
        case .bezierPath:
            let pts = shape.pathPoints
            if !pts.isEmpty {
                let toPt: (Double, Double) -> CGPoint = { nx, ny in
                    CGPoint(x: nx * w, y: ny * h)
                }
                rawPath.move(to: toPt(pts[0].anchorX, pts[0].anchorY))
                for i in 1..<pts.count {
                    let prev = pts[i - 1]
                    let cur = pts[i]
                    rawPath.addCurve(
                        to: toPt(cur.anchorX, cur.anchorY),
                        control1: toPt(prev.outX, prev.outY),
                        control2: toPt(cur.inX, cur.inY)
                    )
                }
                if shape.isClosedPath && pts.count >= 2 {
                    let last = pts[pts.count - 1]
                    let first = pts[0]
                    rawPath.addCurve(
                        to: toPt(first.anchorX, first.anchorY),
                        control1: toPt(last.outX, last.outY),
                        control2: toPt(first.inX, first.inY)
                    )
                    rawPath.closeSubpath()
                }
            }
        }

        let cx = w * 0.5
        let cy = h * 0.5
        var affine = CGAffineTransform.identity
        affine = affine.translatedBy(x: cx + CGFloat(transform.x), y: cy + CGFloat(transform.y))
        affine = affine.rotated(by: CGFloat(transform.rotationZ) * .pi / 180.0)
        affine = affine.scaledBy(x: CGFloat(transform.scaleX), y: CGFloat(transform.scaleY))
        affine = affine.translatedBy(x: -cx, y: -cy)
        return rawPath.copy(using: &affine) ?? rawPath
    }

    /// Performs an exact CoreGraphics boolean combination on two shape layers and returns a `.bezierPath` `ShapeSpec`.
    public static func combine(
        layerA: ImageLayer,
        layerB: ImageLayer,
        operation: VectorBooleanOp,
        canvasSize: CGSize
    ) -> ShapeSpec? {
        guard let shapeA = layerA.shapeSpec, let shapeB = layerB.shapeSpec else { return nil }
        let pathA = cgPath(for: shapeA, transform: layerA.transform, canvasSize: canvasSize)
        let pathB = cgPath(for: shapeB, transform: layerB.transform, canvasSize: canvasSize)

        let combined: CGPath
        switch operation {
        case .union:
            combined = pathA.union(pathB)
        case .subtract:
            combined = pathA.subtracting(pathB)
        case .intersect:
            combined = pathA.intersection(pathB)
        case .exclude:
            combined = pathA.symmetricDifference(pathB)
        }

        let pts = extractNormalizedPoints(from: combined, canvasSize: canvasSize)
        guard pts.count >= 2 else { return nil }
        let box = combined.boundingBoxOfPath
        return ShapeSpec(
            kind: .bezierPath,
            fillColor: shapeA.fillColor,
            secondaryColor: shapeA.secondaryColor,
            useGradient: shapeA.useGradient,
            strokeColor: shapeA.strokeColor,
            strokeWidth: shapeA.strokeWidth,
            cornerRadius: 0,
            width: max(8, Double(box.width)),
            height: max(8, Double(box.height)),
            pathPoints: pts,
            isClosedPath: true
        )
    }

    private static func extractNormalizedPoints(from path: CGPath, canvasSize: CGSize) -> [VectorPathPoint] {
        let w = max(1.0, Double(canvasSize.width))
        let h = max(1.0, Double(canvasSize.height))
        var result: [VectorPathPoint] = []
        var prevEnd = CGPoint.zero

        path.applyWithBlock { elemPtr in
            let el = elemPtr.pointee
            switch el.type {
            case .moveToPoint:
                let p = el.points[0]
                if result.isEmpty {
                    result.append(VectorPathPoint(anchorX: Double(p.x) / w, anchorY: Double(p.y) / h))
                } else {
                    result.append(VectorPathPoint(anchorX: Double(p.x) / w, anchorY: Double(p.y) / h))
                }
                prevEnd = p
            case .addLineToPoint:
                let p = el.points[0]
                result.append(VectorPathPoint(anchorX: Double(p.x) / w, anchorY: Double(p.y) / h))
                prevEnd = p
            case .addQuadCurveToPoint:
                let qCtrl = el.points[0]
                let qEnd = el.points[1]
                let c1 = CGPoint(x: prevEnd.x + (2.0 / 3.0) * (qCtrl.x - prevEnd.x), y: prevEnd.y + (2.0 / 3.0) * (qCtrl.y - prevEnd.y))
                let c2 = CGPoint(x: qEnd.x + (2.0 / 3.0) * (qCtrl.x - qEnd.x), y: qEnd.y + (2.0 / 3.0) * (qCtrl.y - qEnd.y))
                if !result.isEmpty {
                    result[result.count - 1].outX = Double(c1.x) / w
                    result[result.count - 1].outY = Double(c1.y) / h
                }
                result.append(VectorPathPoint(
                    anchorX: Double(qEnd.x) / w,
                    anchorY: Double(qEnd.y) / h,
                    inX: Double(c2.x) / w,
                    inY: Double(c2.y) / h
                ))
                prevEnd = qEnd
            case .addCurveToPoint:
                let c1 = el.points[0]
                let c2 = el.points[1]
                let end = el.points[2]
                if !result.isEmpty {
                    result[result.count - 1].outX = Double(c1.x) / w
                    result[result.count - 1].outY = Double(c1.y) / h
                }
                result.append(VectorPathPoint(
                    anchorX: Double(end.x) / w,
                    anchorY: Double(end.y) / h,
                    inX: Double(c2.x) / w,
                    inY: Double(c2.y) / h
                ))
                prevEnd = end
            case .closeSubpath:
                break
            @unknown default:
                break
            }
        }
        return result
    }
}

private extension CGMutablePath {
    func line(to point: CGPoint) {
        addLine(to: point)
    }
}
