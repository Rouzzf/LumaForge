@preconcurrency import CoreImage
import Foundation
import LumaCore
@preconcurrency import Vision

public enum SmartVisualAnalyzer {
    /// Inspects average pixel luminance & color balance using CIAreaAverage to compute balanced ColorAdjustments.
    public static func analyzeAutoColor(image: CIImage, context: CIContext) -> ColorAdjustments {
        let extent = image.extent
        guard !extent.isInfinite, extent.width > 1, extent.height > 1 else {
            return ColorAdjustments(contrast: 1.08, vibrance: 0.2)
        }

        guard let avgFilter = CIFilter(name: "CIAreaAverage", parameters: [
            kCIInputImageKey: image,
            kCIInputExtentKey: CIVector(cgRect: extent)
        ]), let output = avgFilter.outputImage else {
            return ColorAdjustments(contrast: 1.08, vibrance: 0.2)
        }

        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(
            output,
            toBitmap: &pixel,
            rowBytes: 4,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBA8,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        )

        let r = Double(pixel[0]) / 255.0
        let g = Double(pixel[1]) / 255.0
        let b = Double(pixel[2]) / 255.0
        let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b

        // Aim toward balanced midtone ~0.46 without blowing highlights
        var exposure = (0.46 - luma) * 1.4
        exposure = max(-1.2, min(1.2, exposure))

        // Mild white-balance correction toward neutral gray
        let tempShift = max(-900.0, min(900.0, (b - r) * 1800.0))
        let tintShift = max(-40.0, min(40.0, (g - (r + b) * 0.5) * 90.0))

        return ColorAdjustments(
            exposure: exposure,
            contrast: 1.08,
            highlights: luma > 0.65 ? -0.18 : 0.0,
            shadows: luma < 0.35 ? 0.24 : 0.08,
            temperature: tempShift,
            tint: tintShift,
            saturation: 1.04,
            vibrance: 0.22
        )
    }

    /// Uses Apple Vision attention saliency to find a normalized focal point (0..1, 0..1) for Smart Reframe.
    public static func detectFocalPoint(image: CIImage) -> CGPoint {
        let request = VNGenerateAttentionBasedSaliencyImageRequest()
        let handler = VNImageRequestHandler(ciImage: image, options: [:])
        do {
            try handler.perform([request])
            if let obs = request.results?.first, let box = obs.salientObjects?.first?.boundingBox {
                return CGPoint(x: box.midX, y: box.midY)
            }
        } catch {
            // Fall through to centered focal point on headless/unsupported runs
        }
        return CGPoint(x: 0.5, y: 0.5)
    }

    /// Compares consecutive frame RGB averages to detect scene cuts.
    public static func detectSceneCuts(
        frames: [CIImage],
        timestamps: [Double],
        context: CIContext,
        threshold: Double = 0.22
    ) -> [Double] {
        guard frames.count == timestamps.count, frames.count >= 2 else { return [] }
        var cuts: [Double] = []
        var prevRGB: (Double, Double, Double)?

        for (idx, frame) in frames.enumerated() {
            let ext = frame.extent
            guard !ext.isInfinite,
                  let f = CIFilter(name: "CIAreaAverage", parameters: [
                      kCIInputImageKey: frame,
                      kCIInputExtentKey: CIVector(cgRect: ext)
                  ]),
                  let out = f.outputImage else { continue }
            var px = [UInt8](repeating: 0, count: 4)
            context.render(out, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
            let cur = (Double(px[0]) / 255.0, Double(px[1]) / 255.0, Double(px[2]) / 255.0)
            if let p = prevRGB {
                let delta = abs(cur.0 - p.0) + abs(cur.1 - p.1) + abs(cur.2 - p.2)
                if delta >= threshold {
                    cuts.append(timestamps[idx])
                }
            }
            prevRGB = cur
        }
        return cuts
    }
}
