import AppKit
@preconcurrency import CoreImage
import CoreImage.CIFilterBuiltins
@preconcurrency import CoreText
import Foundation
import ImageIO
import LumaCore
@preconcurrency import Metal
import UniformTypeIdentifiers

public struct RGBHistogramData: Equatable, Sendable {
    public let red: [Float]
    public let green: [Float]
    public let blue: [Float]
    public let luma: [Float]

    public init(red: [Float], green: [Float], blue: [Float], luma: [Float]) {
        self.red = red
        self.green = green
        self.blue = blue
        self.luma = luma
    }

    public static let empty = RGBHistogramData(
        red: [Float](repeating: 0, count: 64),
        green: [Float](repeating: 0, count: 64),
        blue: [Float](repeating: 0, count: 64),
        luma: [Float](repeating: 0, count: 64)
    )
}

public struct VideoScopesData: Equatable, Sendable {
    public let columns: Int
    public let bins: Int
    public let luma: [[Float]]
    public let red: [[Float]]
    public let green: [[Float]]
    public let blue: [[Float]]
    public let vectorscope: [[Float]]

    public init(
        columns: Int,
        bins: Int,
        luma: [[Float]],
        red: [[Float]],
        green: [[Float]],
        blue: [[Float]],
        vectorscope: [[Float]] = []
    ) {
        self.columns = columns
        self.bins = bins
        self.luma = luma
        self.red = red
        self.green = green
        self.blue = blue
        self.vectorscope = vectorscope
    }

    public static let empty = VideoScopesData(columns: 48, bins: 24, luma: [], red: [], green: [], blue: [], vectorscope: [])
}

public enum ImageExportFormat: String, CaseIterable, Sendable, Identifiable {
    case png
    case jpeg
    case tiff
    case heic
    case webp
    case bmp
    case pdf

    public var id: String { rawValue }
    public var fileExtension: String { rawValue }

    public var utType: UTType {
        switch self {
        case .png: return .png
        case .jpeg: return .jpeg
        case .tiff: return .tiff
        case .heic: return .heic
        case .webp: return .webP
        case .bmp: return .bmp
        case .pdf: return .pdf
        }
    }
}

public final class RenderEngine: @unchecked Sendable {
    public static let shared = RenderEngine()

    public let device: MTLDevice?
    public let commandQueue: MTLCommandQueue?
    public var hasMetalGPU: Bool { device != nil && commandQueue != nil }
    public let ciContext: CIContext
    public let scene3DRenderer: Scene3DRenderer
    public let shaderCompiler: RuntimeMetalShaderCompiler

    private final class CachedCIImage: NSObject {
        let image: CIImage
        init(image: CIImage) { self.image = image }
    }

    private final class CachedPaintSurface: NSObject {
        let cgImage: CGImage
        let baseSignature: Int
        let strokeIDs: [UUID]
        let lastStrokePointCount: Int
        init(cgImage: CGImage, baseSignature: Int, strokeIDs: [UUID], lastStrokePointCount: Int) {
            self.cgImage = cgImage
            self.baseSignature = baseSignature
            self.strokeIDs = strokeIDs
            self.lastStrokePointCount = lastStrokePointCount
        }
    }

    private let imageCache = NSCache<NSURL, CachedCIImage>()
    private let paintCache = NSCache<NSString, CachedPaintSurface>()
    public var cachedImageCountLimit: Int { imageCache.countLimit }
    private var lutCache: [UUID: ParsedLUT] = [:]
    private let cacheLock = NSLock()
    private let paintStatsLock = NSLock()
    private var _paintCacheHitCount: Int = 0
    public var paintCacheHitCount: Int {
        paintStatsLock.withLock { _paintCacheHitCount }
    }

    public init() {
        imageCache.countLimit = 48
        paintCache.countLimit = 24
        let dev = MTLCreateSystemDefaultDevice()
        let queue = dev?.makeCommandQueue()
        self.device = dev
        self.commandQueue = queue
        let workingSpace = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        if let dev, queue != nil {
            self.ciContext = CIContext(mtlDevice: dev, options: [
                .workingColorSpace: workingSpace,
                .cacheIntermediates: true
            ])
        } else {
            self.ciContext = CIContext(options: [
                .workingColorSpace: workingSpace,
                .useSoftwareRenderer: true
            ])
        }
        self.scene3DRenderer = Scene3DRenderer(device: dev, commandQueue: queue)
        self.shaderCompiler = RuntimeMetalShaderCompiler(device: dev, commandQueue: queue, ciContext: self.ciContext)
    }

    public func allAvailableEffects() -> [VisualEffectDescriptor] {
        EffectCatalog.builtInEffects + shaderCompiler.registeredDescriptors()
    }

    public func render(
        document: ImageDocument,
        project: LumaProject? = nil,
        packageURL: URL? = nil,
        time: Double = 0,
        visitedDocIDs: Set<UUID> = []
    ) -> CIImage {
        let extent = CGRect(x: 0, y: 0, width: max(1, document.width), height: max(1, document.height))
        let bg = document.backgroundColor
        var composite = CIImage(color: CIColor(red: bg.r, green: bg.g, blue: bg.b, alpha: bg.a)).cropped(to: extent)

        var nextVisited = visitedDocIDs
        nextVisited.insert(document.id)

        for layer in document.layers where layer.isVisible {
            if layer.kind == .adjustment {
                composite = applyAdjustmentLayer(layer, to: composite, extent: extent, project: project, packageURL: packageURL, time: time)
                continue
            }

            guard var layerImage = renderLayerContent(
                layer,
                canvasExtent: extent,
                project: project,
                packageURL: packageURL,
                time: time,
                visitedDocIDs: nextVisited
            ) else { continue }

            // Paint & Eraser strokes on this layer (O(1) incremental surface cache)
            if !layer.paintStrokes.isEmpty {
                layerImage = applyPaintStrokes(layer.paintStrokes, onto: layerImage, canvasExtent: extent, layer: layer)
            }

            // Non-destructive GPU Liquify mesh warps
            if !layer.liquifyWarps.isEmpty {
                layerImage = applyLiquifyWarps(layer.liquifyWarps, to: layerImage, canvasExtent: extent)
            }

            // Color grading (non-RAW color adjustments)
            if !layer.colorAdjustments.isNeutral {
                layerImage = applyColorAdjustments(layer.colorAdjustments, to: layerImage, project: project, packageURL: packageURL)
            }

            // Visual Effects stack (built-in 30 + runtime Metal plugins)
            for effect in layer.effects where effect.isEnabled {
                layerImage = applyEffect(effect, to: layerImage, canvasExtent: extent, time: time)
            }

            // Transform & 2.5D perspective
            layerImage = applyTransform(layer.transform, to: layerImage, canvasExtent: extent)

            // Mask
            if layer.mask.kind != .none {
                layerImage = applyMask(layer.mask, to: layerImage, canvasExtent: extent)
            }

            // Opacity
            if layer.opacity < 0.999 {
                let alpha = max(0, min(1, layer.opacity))
                layerImage = layerImage.applyingFilter("CIColorMatrix", parameters: [
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: alpha)
                ])
            }

            // Composite with BlendMode
            composite = compositeLayer(layerImage, over: composite, blendMode: layer.blendMode, extent: extent)
        }

        return composite.cropped(to: extent)
    }

    public func renderCGImage(
        document: ImageDocument,
        project: LumaProject? = nil,
        packageURL: URL? = nil,
        time: Double = 0,
        scale: Double = 1.0,
        bitDepth: ExportBitDepth = .bit8,
        colorProfile: ExportColorProfile? = nil
    ) -> CGImage? {
        var ciImage = render(document: document, project: project, packageURL: packageURL, time: time)
        if abs(scale - 1.0) > 0.01 {
            ciImage = ciImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }
        let resolvedProfile = colorProfile ?? (document.colorSpace == .displayP3 ? .displayP3 : .sRGB)
        let rgbSpace = (resolvedProfile == .displayP3
            ? CGColorSpace(name: CGColorSpace.displayP3)
            : CGColorSpace(name: CGColorSpace.sRGB)) ?? CGColorSpaceCreateDeviceRGB()

        let format: CIFormat = (bitDepth == .bit16) ? .RGBA16 : .RGBA8
        guard let cg = ciContext.createCGImage(ciImage, from: ciImage.extent, format: format, colorSpace: rgbSpace) else {
            return nil
        }
        if resolvedProfile == .cmyk, let cmykSpace = CGColorSpace(name: CGColorSpace.genericCMYK) {
            return convertCGImage(cg, to: cmykSpace, alphaInfo: .none) ?? cg
        }
        return cg
    }

    public func applyLiquifyWarps(_ warps: [LiquifyWarpSpec], to image: CIImage, canvasExtent: CGRect) -> CIImage {
        var current = image
        let minSide = max(16.0, min(canvasExtent.width, canvasExtent.height))
        for warp in warps {
            let cx = canvasExtent.minX + warp.centerX * canvasExtent.width
            let cy = canvasExtent.minY + (1.0 - warp.centerY) * canvasExtent.height
            let radius = max(12.0, warp.radius * minSide)
            let center = CIVector(x: cx, y: cy)
            switch warp.kind {
            case .bloat:
                if let f = CIFilter(name: "CIBumpDistortion", parameters: [
                    kCIInputImageKey: current,
                    kCIInputCenterKey: center,
                    kCIInputRadiusKey: radius,
                    kCIInputScaleKey: max(0.05, min(1.0, warp.strength))
                ])?.outputImage {
                    current = f.cropped(to: canvasExtent)
                }
            case .pinch:
                if let f = CIFilter(name: "CIBumpDistortion", parameters: [
                    kCIInputImageKey: current,
                    kCIInputCenterKey: center,
                    kCIInputRadiusKey: radius,
                    kCIInputScaleKey: -max(0.05, min(1.0, warp.strength))
                ])?.outputImage {
                    current = f.cropped(to: canvasExtent)
                }
            case .twirl:
                if let f = CIFilter(name: "CITwirlDistortion", parameters: [
                    kCIInputImageKey: current,
                    kCIInputCenterKey: center,
                    kCIInputRadiusKey: radius,
                    kCIInputAngleKey: warp.strength * Double.pi
                ])?.outputImage {
                    current = f.cropped(to: canvasExtent)
                }
            case .push:
                let angle = (abs(warp.deltaX) > 0.0001 || abs(warp.deltaY) > 0.0001)
                    ? atan2(-warp.deltaY, warp.deltaX)
                    : 0
                if let f = CIFilter(name: "CIBumpDistortionLinear", parameters: [
                    kCIInputImageKey: current,
                    kCIInputCenterKey: center,
                    kCIInputRadiusKey: radius,
                    kCIInputAngleKey: angle,
                    kCIInputScaleKey: max(0.05, min(1.0, warp.strength))
                ])?.outputImage {
                    current = f.cropped(to: canvasExtent)
                }
            }
        }
        return current.cropped(to: canvasExtent)
    }

    /// Harmonic Poisson boundary-diffusion inpainting for Content-Aware Fill inside `maskRect`.
    public static func contentAwareInpaint(
        rgba: inout [UInt8],
        width: Int,
        height: Int,
        maskRect: CGRect,
        iterations: Int = 24
    ) {
        guard width > 4, height > 4, rgba.count >= width * height * 4 else { return }
        let x0 = max(1, min(width - 2, Int(floor(maskRect.minX))))
        let x1 = max(x0 + 1, min(width - 1, Int(ceil(maskRect.maxX))))
        let y0 = max(1, min(height - 2, Int(floor(maskRect.minY))))
        let y1 = max(y0 + 1, min(height - 1, Int(ceil(maskRect.maxY))))
        let spanX = max(1.0, Float(x1 - x0))
        let spanY = max(1.0, Float(y1 - y0))

        // Work in Float RGB buffers for smooth convergence without quantization banding
        var rBuf = [Float](repeating: 0, count: width * height)
        var gBuf = [Float](repeating: 0, count: width * height)
        var bBuf = [Float](repeating: 0, count: width * height)
        for p in 0..<(width * height) {
            rBuf[p] = Float(rgba[p * 4])
            gBuf[p] = Float(rgba[p * 4 + 1])
            bBuf[p] = Float(rgba[p * 4 + 2])
        }

        // Initialize mask interior by bilinear interpolation of the 4 surrounding perimeter edges
        for y in y0..<y1 {
            let ty = Float(y - y0) / spanY
            let topIdx = (y0 - 1) * width
            let botIdx = y1 * width
            let rowLeft = y * width + (x0 - 1)
            let rowRight = y * width + x1
            for x in x0..<x1 {
                let tx = Float(x - x0) / spanX
                let p = y * width + x
                let rH = rBuf[rowLeft] * (1 - tx) + rBuf[rowRight] * tx
                let gH = gBuf[rowLeft] * (1 - tx) + gBuf[rowRight] * tx
                let bH = bBuf[rowLeft] * (1 - tx) + bBuf[rowRight] * tx
                let rV = rBuf[topIdx + x] * (1 - ty) + rBuf[botIdx + x] * ty
                let gV = gBuf[topIdx + x] * (1 - ty) + gBuf[botIdx + x] * ty
                let bV = bBuf[topIdx + x] * (1 - ty) + bBuf[botIdx + x] * ty
                rBuf[p] = 0.5 * (rH + rV)
                gBuf[p] = 0.5 * (gH + gV)
                bBuf[p] = 0.5 * (bH + bV)
                rgba[p * 4 + 3] = 255
            }
        }

        for _ in 0..<max(4, iterations) {
            for y in y0..<y1 {
                for x in x0..<x1 {
                    let p = y * width + x
                    rBuf[p] = 0.25 * (rBuf[p - 1] + rBuf[p + 1] + rBuf[p - width] + rBuf[p + width])
                    gBuf[p] = 0.25 * (gBuf[p - 1] + gBuf[p + 1] + gBuf[p - width] + gBuf[p + width])
                    bBuf[p] = 0.25 * (bBuf[p - 1] + bBuf[p + 1] + bBuf[p - width] + bBuf[p + width])
                }
            }
        }

        for y in y0..<y1 {
            for x in x0..<x1 {
                let p = y * width + x
                rgba[p * 4] = UInt8(clamping: Int(rBuf[p].rounded()))
                rgba[p * 4 + 1] = UInt8(clamping: Int(gBuf[p].rounded()))
                rgba[p * 4 + 2] = UInt8(clamping: Int(bBuf[p].rounded()))
            }
        }
    }

    /// Runs Content-Aware Fill on the specified layer (or full composite if layer has no raster pixels) inside `normalizedRect`.
    public func renderContentAwareFill(
        document: ImageDocument,
        layerID: UUID,
        normalizedRect: Rect2D,
        project: LumaProject? = nil,
        packageURL: URL? = nil
    ) -> CGImage? {
        let w = max(8, document.width)
        let h = max(8, document.height)
        let extent = CGRect(x: 0, y: 0, width: w, height: h)
        let srcCI: CIImage
        if let layer = document.layers.first(where: { $0.id == layerID }),
           let lCI = renderLayerContent(layer, canvasExtent: extent, project: project, packageURL: packageURL, time: 0, visitedDocIDs: [document.id]) {
            srcCI = applyTransform(layer.transform, to: lCI, canvasExtent: extent).cropped(to: extent)
        } else {
            srcCI = render(document: document, project: project, packageURL: packageURL)
        }

        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let cg = ciContext.createCGImage(srcCI, from: extent, format: .RGBA8, colorSpace: cs) else { return nil }
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(
            data: &rgba,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(cg, in: extent)

        let pxRect = CGRect(
            x: normalizedRect.x * Double(w),
            y: normalizedRect.y * Double(h),
            width: normalizedRect.width * Double(w),
            height: normalizedRect.height * Double(h)
        )
        Self.contentAwareInpaint(rgba: &rgba, width: w, height: h, maskRect: pxRect)
        return ctx.makeImage()
    }

    /// Tiled/Level-of-Detail viewport renderer: crops to the visible `viewportNormalizedRect` in lazy CoreImage graph space before rasterizing,
    /// keeping 8K/16K canvases fluid even at 1:1 pixel zoom.
    public func renderViewportTile(
        document: ImageDocument,
        project: LumaProject? = nil,
        packageURL: URL? = nil,
        viewportNormalizedRect: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1),
        maxOutputDimension: Int = 2048
    ) -> CGImage? {
        let fullW = max(2, CGFloat(document.width))
        let fullH = max(2, CGFloat(document.height))
        let fullExtent = CGRect(x: 0, y: 0, width: fullW, height: fullH)
        let fullCI = render(document: document, project: project, packageURL: packageURL)

        let vx = max(0, min(0.99, viewportNormalizedRect.minX))
        let vy = max(0, min(0.99, viewportNormalizedRect.minY))
        let vw = max(0.01, min(1.0 - vx, viewportNormalizedRect.width))
        let vh = max(0.01, min(1.0 - vy, viewportNormalizedRect.height))
        let cropRect = CGRect(
            x: (vx * fullW).rounded(.down),
            y: (vy * fullH).rounded(.down),
            width: max(2, (vw * fullW).rounded(.up)),
            height: max(2, (vh * fullH).rounded(.up))
        ).intersection(fullExtent)

        var tileCI = fullCI.cropped(to: cropRect)
            .transformed(by: CGAffineTransform(translationX: -cropRect.minX, y: -cropRect.minY))
        let maxDim = CGFloat(max(64, maxOutputDimension))
        let longest = max(cropRect.width, cropRect.height)
        if longest > maxDim {
            let s = maxDim / longest
            tileCI = tileCI.transformed(by: CGAffineTransform(scaleX: s, y: s))
        }
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return ciContext.createCGImage(tileCI, from: tileCI.extent.integral, format: .RGBA8, colorSpace: cs)
    }

    /// Exports an `ImageDocument` as a multi-layer Adobe Photoshop `.psd` file preserving layer names, blend modes, visibility, and opacity.
    public func exportPSD(
        document: ImageDocument,
        project: LumaProject? = nil,
        packageURL: URL? = nil,
        to url: URL
    ) throws {
        let w = max(2, document.width)
        let h = max(2, document.height)
        let extent = CGRect(x: 0, y: 0, width: w, height: h)
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

        func extractStraightRGBA(_ ci: CIImage) -> [UInt8] {
            var buf = [UInt8](repeating: 0, count: w * h * 4)
            if let cg = ciContext.createCGImage(ci.cropped(to: extent), from: extent, format: .RGBA8, colorSpace: cs),
               let ctx = CGContext(
                data: &buf,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: w * 4,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
               ) {
                ctx.draw(cg, in: extent)
                for p in 0..<(w * h) {
                    let a = buf[p * 4 + 3]
                    if a > 0 && a < 255 {
                        let inv = 255.0 / Double(a)
                        buf[p * 4] = UInt8(clamping: Int((Double(buf[p * 4]) * inv).rounded()))
                        buf[p * 4 + 1] = UInt8(clamping: Int((Double(buf[p * 4 + 1]) * inv).rounded()))
                        buf[p * 4 + 2] = UInt8(clamping: Int((Double(buf[p * 4 + 2]) * inv).rounded()))
                    }
                }
            }
            return buf
        }

        var exportInputs: [PSDImporter.PSDExportLayerInput] = []
        for layer in document.layers where layer.kind != .adjustment {
            guard var lImg = renderLayerContent(layer, canvasExtent: extent, project: project, packageURL: packageURL, time: 0, visitedDocIDs: [document.id]) else {
                continue
            }
            if !layer.paintStrokes.isEmpty {
                lImg = applyPaintStrokes(layer.paintStrokes, onto: lImg, canvasExtent: extent, layer: layer)
            }
            if !layer.liquifyWarps.isEmpty {
                lImg = applyLiquifyWarps(layer.liquifyWarps, to: lImg, canvasExtent: extent)
            }
            if !layer.colorAdjustments.isNeutral {
                lImg = applyColorAdjustments(layer.colorAdjustments, to: lImg, project: project, packageURL: packageURL)
            }
            for fx in layer.effects where fx.isEnabled {
                lImg = applyEffect(fx, to: lImg, canvasExtent: extent, time: 0)
            }
            lImg = applyTransform(layer.transform, to: lImg, canvasExtent: extent)
            if layer.mask.kind != .none {
                lImg = applyMask(layer.mask, to: lImg, canvasExtent: extent)
            }
            exportInputs.append(PSDImporter.PSDExportLayerInput(
                name: layer.name,
                rgba: extractStraightRGBA(lImg),
                opacity: layer.opacity,
                isVisible: layer.isVisible,
                blendMode: layer.blendMode
            ))
        }

        let mergedCI = render(document: document, project: project, packageURL: packageURL)
        let mergedRGBA = extractStraightRGBA(mergedCI)
        try PSDImporter.exportPSD(width: w, height: h, layers: exportInputs, mergedRGBA: mergedRGBA, to: url)
    }

    private func convertCGImage(_ cg: CGImage, to space: CGColorSpace, alphaInfo: CGImageAlphaInfo) -> CGImage? {
        guard let ctx = CGContext(
            data: nil,
            width: cg.width,
            height: cg.height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: alphaInfo.rawValue
        ) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        return ctx.makeImage()
    }

    /// Simulates print CMYK gamut mapping inside an RGB CIImage for real-time Soft Proofing.
    public func applyCMYKSoftProof(to image: CIImage) -> CIImage {
        let extent = image.extent
        guard !extent.isInfinite, extent.width >= 1, extent.height >= 1,
              let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let cmyk = CGColorSpace(name: CGColorSpace.genericCMYK),
              let rgbCG = ciContext.createCGImage(image, from: extent, format: .RGBA8, colorSpace: srgb),
              let cmykCG = convertCGImage(rgbCG, to: cmyk, alphaInfo: .none),
              let backRGB = convertCGImage(cmykCG, to: srgb, alphaInfo: .premultipliedLast) else {
            return image
        }
        return CIImage(cgImage: backRGB).cropped(to: extent)
    }

    /// Four-connected flood-fill Magic Wand selection on rendered canvas returning top-left normalized bounds + hull polygon.
    public func magicWandSelection(
        atNormalizedPoint normalizedPoint: CGPoint,
        tolerance: Double = 0.14,
        in document: ImageDocument,
        project: LumaProject? = nil,
        packageURL: URL? = nil,
        time: Double = 0
    ) -> (rect: Rect2D, contour: [CurvePoint])? {
        let gridSize = 144
        let ci = render(document: document, project: project, packageURL: packageURL, time: time)
        let extent = ci.extent
        guard extent.width > 0, extent.height > 0 else { return nil }
        let scaled = ci
            .transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            .transformed(by: CGAffineTransform(scaleX: CGFloat(gridSize) / extent.width, y: CGFloat(gridSize) / extent.height))
        var pixels = [UInt8](repeating: 0, count: gridSize * gridSize * 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        ciContext.render(scaled, toBitmap: &pixels, rowBytes: gridSize * 4, bounds: CGRect(x: 0, y: 0, width: gridSize, height: gridSize), format: .RGBA8, colorSpace: cs)

        // normalizedPoint is bottom-left `[0, 1]`, matching bitmap rows bottom-to-top
        let seedX = min(gridSize - 1, max(0, Int((normalizedPoint.x * CGFloat(gridSize)).rounded())))
        let seedY = min(gridSize - 1, max(0, Int((normalizedPoint.y * CGFloat(gridSize)).rounded())))
        let seedIdx = (seedY * gridSize + seedX) * 4
        let sr = Int(pixels[seedIdx]), sg = Int(pixels[seedIdx + 1]), sb = Int(pixels[seedIdx + 2]), sa = Int(pixels[seedIdx + 3])
        let maxDiff = Int(max(6.0, tolerance * 4.0 * 255.0))

        var visited = [Bool](repeating: false, count: gridSize * gridSize)
        var queue: [(Int, Int)] = [(seedX, seedY)]
        visited[seedY * gridSize + seedX] = true
        var qHead = 0

        var minX = seedX, maxX = seedX, minY = seedY, maxY = seedY
        var topYByCol = [Int: (minTopY: Int, maxTopY: Int)]()

        while qHead < queue.count {
            let (cx, cy) = queue[qHead]
            qHead += 1
            minX = min(minX, cx); maxX = max(maxX, cx)
            minY = min(minY, cy); maxY = max(maxY, cy)

            let topY = (gridSize - 1) - cy
            if let existing = topYByCol[cx] {
                topYByCol[cx] = (min(existing.minTopY, topY), max(existing.maxTopY, topY))
            } else {
                topYByCol[cx] = (topY, topY)
            }

            let neighbors = [(cx + 1, cy), (cx - 1, cy), (cx, cy + 1), (cx, cy - 1)]
            for (nx, ny) in neighbors where nx >= 0 && nx < gridSize && ny >= 0 && ny < gridSize {
                let linear = ny * gridSize + nx
                if visited[linear] { continue }
                let p = linear * 4
                let diff = abs(Int(pixels[p]) - sr) + abs(Int(pixels[p + 1]) - sg) + abs(Int(pixels[p + 2]) - sb) + abs(Int(pixels[p + 3]) - sa)
                if diff <= maxDiff {
                    visited[linear] = true
                    queue.append((nx, ny))
                }
            }
        }

        let normW = Double(gridSize - 1)
        let topLeftYMin = Double(gridSize - 1 - maxY) / normW
        let topLeftYMax = Double(gridSize - 1 - minY) / normW
        let rect = Rect2D(
            x: Double(minX) / normW,
            y: topLeftYMin,
            width: max(0.02, Double(maxX - minX + 1) / Double(gridSize)),
            height: max(0.02, topLeftYMax - topLeftYMin + 1.0 / Double(gridSize))
        )

        var upper: [CurvePoint] = []
        var lower: [CurvePoint] = []
        for col in minX...maxX {
            if let span = topYByCol[col] {
                let nx = Double(col) / normW
                upper.append(CurvePoint(x: nx, y: Double(span.minTopY) / normW))
                lower.append(CurvePoint(x: nx, y: Double(span.maxTopY) / normW))
            }
        }
        let contour = upper + lower.reversed()
        return (rect, contour)
    }

    /// Samples the rendered pixel RGBA color at a bottom-left normalized `[0, 1]` point on the canvas (Eyedropper tool).
    public func sampleColor(
        atNormalizedPoint normalizedPoint: CGPoint,
        in document: ImageDocument,
        project: LumaProject? = nil,
        packageURL: URL? = nil,
        time: Double = 0
    ) -> ColorRGBA? {
        let w = max(1, document.width)
        let h = max(1, document.height)
        let ci = render(document: document, project: project, packageURL: packageURL, time: time)
        let nx = max(0, min(1, normalizedPoint.x))
        let ny = max(0, min(1, normalizedPoint.y))
        let px = min(w - 1, max(0, Int(floor(nx * CGFloat(w)))))
        let py = min(h - 1, max(0, Int(floor(ny * CGFloat(h)))))

        var pixel = [UInt8](repeating: 0, count: 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        ciContext.render(
            ci,
            toBitmap: &pixel,
            rowBytes: 4,
            bounds: CGRect(x: px, y: py, width: 1, height: 1),
            format: .RGBA8,
            colorSpace: cs
        )
        return ColorRGBA(
            r: Double(pixel[0]) / 255.0,
            g: Double(pixel[1]) / 255.0,
            b: Double(pixel[2]) / 255.0,
            a: Double(pixel[3]) / 255.0
        )
    }

    public func exportImage(
        document: ImageDocument,
        project: LumaProject? = nil,
        packageURL: URL? = nil,
        format: ImageExportFormat,
        quality: Double = 0.92,
        bitDepth: ExportBitDepth = .bit8,
        colorProfile: ExportColorProfile? = nil,
        to destinationURL: URL
    ) throws {
        guard let cgImage = renderCGImage(
            document: document,
            project: project,
            packageURL: packageURL,
            bitDepth: bitDepth,
            colorProfile: colorProfile
        ) else {
            throw NSError(domain: "LumaRender", code: 10, userInfo: [NSLocalizedDescriptionKey: "Failed to render image"])
        }
        if format == .pdf {
            var mediaBox = CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height)
            guard let consumer = CGDataConsumer(url: destinationURL as CFURL),
                  let pdfCtx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
                throw NSError(domain: "LumaRender", code: 13, userInfo: [NSLocalizedDescriptionKey: "Failed to create PDF context"])
            }
            pdfCtx.beginPDFPage(nil)
            pdfCtx.draw(cgImage, in: mediaBox)
            pdfCtx.endPDFPage()
            pdfCtx.closePDF()
            return
        }

        let targetIdentifier = format.utType.identifier as CFString
        let dest = CGImageDestinationCreateWithURL(destinationURL as CFURL, targetIdentifier, 1, nil)
            ?? (format == .webp ? CGImageDestinationCreateWithURL(destinationURL as CFURL, UTType.png.identifier as CFString, 1, nil) : nil)
        guard let dest else {
            throw NSError(domain: "LumaRender", code: 11, userInfo: [NSLocalizedDescriptionKey: "Failed to create image destination"])
        }
        let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: max(0.1, min(1.0, quality))]
        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "LumaRender", code: 12, userInfo: [NSLocalizedDescriptionKey: "Failed to finalize image file"])
        }
    }

    /// Exports `@1x`, `@2x`, `@3x` UI asset slices (`name.png`, `name@2x.png`, `name@3x.png`).
    @discardableResult
    public func exportMultiScaleAssets(
        document: ImageDocument,
        project: LumaProject? = nil,
        packageURL: URL? = nil,
        scales: [Int] = [1, 2, 3],
        toBaseURL baseURL: URL
    ) throws -> [URL] {
        let dir = baseURL.deletingLastPathComponent()
        let stem = baseURL.deletingPathExtension().lastPathComponent
        let ext = baseURL.pathExtension.isEmpty ? "png" : baseURL.pathExtension
        var exported: [URL] = []

        for scale in scales where scale >= 1 {
            let suffix = scale == 1 ? "" : "@\(scale)x"
            let outURL = dir.appendingPathComponent("\(stem)\(suffix).\(ext)")
            guard let cg = renderCGImage(document: document, project: project, packageURL: packageURL, scale: Double(scale)) else {
                throw NSError(domain: "LumaRender", code: 14, userInfo: [NSLocalizedDescriptionKey: "Failed to render @\(scale)x image"])
            }
            guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
                throw NSError(domain: "LumaRender", code: 15, userInfo: [NSLocalizedDescriptionKey: "Failed to create @\(scale)x destination"])
            }
            CGImageDestinationAddImage(dest, cg, nil)
            guard CGImageDestinationFinalize(dest) else {
                throw NSError(domain: "LumaRender", code: 16, userInfo: [NSLocalizedDescriptionKey: "Failed to finalize @\(scale)x file"])
            }
            exported.append(outURL)
        }
        return exported
    }

    /// Computes broadcast Luma Waveform & RGB Parade scope columns for color grading.
    public func computeVideoScopes(for image: CIImage, columns: Int = 48, bins: Int = 24) -> VideoScopesData {
        let extent = image.extent
        guard !extent.isInfinite, extent.width >= 1, extent.height >= 1 else {
            return .empty
        }
        let cols = max(16, columns)
        let numBins = max(12, bins)
        let sx = CGFloat(cols) / max(1, extent.width)
        let sy = CGFloat(cols) / max(1, extent.height)
        let sampled = image
            .transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            .transformed(by: CGAffineTransform(scaleX: sx, y: sy))

        var pixels = [UInt8](repeating: 0, count: cols * cols * 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        ciContext.render(sampled, toBitmap: &pixels, rowBytes: cols * 4, bounds: CGRect(x: 0, y: 0, width: cols, height: cols), format: .RGBA8, colorSpace: cs)

        var lumaGrid = Array(repeating: [Float](repeating: 0, count: numBins), count: cols)
        var redGrid = Array(repeating: [Float](repeating: 0, count: numBins), count: cols)
        var greenGrid = Array(repeating: [Float](repeating: 0, count: numBins), count: cols)
        var blueGrid = Array(repeating: [Float](repeating: 0, count: numBins), count: cols)
        let vecBins = 24
        var vectorGrid = Array(repeating: [Float](repeating: 0, count: vecBins), count: vecBins)

        let scale = Float(numBins - 1) / 255.0
        for row in 0..<cols {
            for col in 0..<cols {
                let idx = (row * cols + col) * 4
                let rf = Float(pixels[idx]) / 255.0
                let gf = Float(pixels[idx + 1]) / 255.0
                let bf = Float(pixels[idx + 2]) / 255.0
                let r = Int((Float(pixels[idx]) * scale).rounded())
                let g = Int((Float(pixels[idx + 1]) * scale).rounded())
                let b = Int((Float(pixels[idx + 2]) * scale).rounded())
                let y = Int(((0.2126 * Float(pixels[idx]) + 0.7152 * Float(pixels[idx + 1]) + 0.0722 * Float(pixels[idx + 2])) * scale).rounded())
                redGrid[col][max(0, min(numBins - 1, r))] += 1
                greenGrid[col][max(0, min(numBins - 1, g))] += 1
                blueGrid[col][max(0, min(numBins - 1, b))] += 1
                lumaGrid[col][max(0, min(numBins - 1, y))] += 1

                // Rec.709 Cb (U) & Cr (V) for broadcast Vectorscope
                let cb = -0.1146 * rf - 0.3854 * gf + 0.5000 * bf
                let cr = 0.5000 * rf - 0.4542 * gf - 0.0458 * bf
                let vx = max(0, min(vecBins - 1, Int(((cb + 0.5) * Float(vecBins - 1)).rounded())))
                let vy = max(0, min(vecBins - 1, Int(((cr + 0.5) * Float(vecBins - 1)).rounded())))
                vectorGrid[vx][vy] += 1
            }
        }

        let norm = Float(max(4, cols / 4))
        for col in 0..<cols {
            for bin in 0..<numBins {
                lumaGrid[col][bin] = min(1.0, lumaGrid[col][bin] / norm)
                redGrid[col][bin] = min(1.0, redGrid[col][bin] / norm)
                greenGrid[col][bin] = min(1.0, greenGrid[col][bin] / norm)
                blueGrid[col][bin] = min(1.0, blueGrid[col][bin] / norm)
            }
        }
        let vMax = max(1.0, vectorGrid.flatMap { $0 }.max() ?? 1.0)
        for vx in 0..<vecBins {
            for vy in 0..<vecBins {
                vectorGrid[vx][vy] = min(1.0, vectorGrid[vx][vy] / max(2.0, vMax * 0.45))
            }
        }
        return VideoScopesData(columns: cols, bins: numBins, luma: lumaGrid, red: redGrid, green: greenGrid, blue: blueGrid, vectorscope: vectorGrid)
    }

    /// Generates a normalized 64-bin RGB + Luminance histogram for real-time color scopes.
    public func computeHistogram(for image: CIImage, bins: Int = 64) -> RGBHistogramData {
        let extent = image.extent
        guard !extent.isInfinite, extent.width >= 1, extent.height >= 1 else {
            return .empty
        }

        // Fast GPU downsample to 96x96 then read RGBA8 pixels deterministically
        let sampleSize = 96
        let sx = CGFloat(sampleSize) / max(1, extent.width)
        let sy = CGFloat(sampleSize) / max(1, extent.height)
        let downsampled = image
            .transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            .transformed(by: CGAffineTransform(scaleX: sx, y: sy))

        var pixels = [UInt8](repeating: 0, count: sampleSize * sampleSize * 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        ciContext.render(
            downsampled,
            toBitmap: &pixels,
            rowBytes: sampleSize * 4,
            bounds: CGRect(x: 0, y: 0, width: sampleSize, height: sampleSize),
            format: .RGBA8,
            colorSpace: cs
        )

        var rBins = [Float](repeating: 0, count: bins)
        var gBins = [Float](repeating: 0, count: bins)
        var bBins = [Float](repeating: 0, count: bins)
        var lBins = [Float](repeating: 0, count: bins)
        let scale = Float(bins - 1) / 255.0

        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Int((Float(pixels[i]) * scale).rounded())
            let g = Int((Float(pixels[i + 1]) * scale).rounded())
            let b = Int((Float(pixels[i + 2]) * scale).rounded())
            let lumaF = 0.2126 * Float(pixels[i]) + 0.7152 * Float(pixels[i + 1]) + 0.0722 * Float(pixels[i + 2])
            let l = Int((lumaF * scale).rounded())
            rBins[max(0, min(bins - 1, r))] += 1
            gBins[max(0, min(bins - 1, g))] += 1
            bBins[max(0, min(bins - 1, b))] += 1
            lBins[max(0, min(bins - 1, l))] += 1
        }

        let maxVal = max(
            1.0,
            max(rBins.max() ?? 1, max(gBins.max() ?? 1, max(bBins.max() ?? 1, lBins.max() ?? 1)))
        )
        return RGBHistogramData(
            red: rBins.map { $0 / maxVal },
            green: gBins.map { $0 / maxVal },
            blue: bBins.map { $0 / maxVal },
            luma: lBins.map { $0 / maxVal }
        )
    }

    public func makeCheckerboard(extent: CGRect, tileSize: CGFloat = 18) -> CIImage {
        let f = CIFilter.checkerboardGenerator()
        f.center = CGPoint(x: 0, y: 0)
        f.color0 = CIColor(red: 0.16, green: 0.17, blue: 0.20, alpha: 1)
        f.color1 = CIColor(red: 0.22, green: 0.23, blue: 0.27, alpha: 1)
        f.width = Float(tileSize)
        f.sharpness = 1.0
        return (f.outputImage ?? CIImage(color: .gray)).cropped(to: extent)
    }

    // MARK: - Layer Content Renderers

    private func renderLayerContent(
        _ layer: ImageLayer,
        canvasExtent: CGRect,
        project: LumaProject?,
        packageURL: URL?,
        time: Double,
        visitedDocIDs: Set<UUID>
    ) -> CIImage? {
        switch layer.kind {
        case .raster:
            guard let assetID = layer.assetID, let url = resolveAssetURL(assetID, project: project, packageURL: packageURL) else {
                return nil
            }
            return loadCachedRaster(url: url, canvasExtent: canvasExtent)

        case .rawImage:
            guard let assetID = layer.assetID, let url = resolveAssetURL(assetID, project: project, packageURL: packageURL) else {
                return nil
            }
            let raw = RAWDevelopEngine.loadAndDevelop(url: url, settings: layer.rawSettings ?? RAWDevelopSettings())
            return raw.map { fitImage($0, in: canvasExtent) }

        case .shape:
            return renderShape(layer.shapeSpec ?? ShapeSpec(), canvasExtent: canvasExtent)

        case .text:
            return renderText(layer.textSpec ?? TextStyleSpec(), canvasExtent: canvasExtent)

        case .model3D:
            let spec = layer.model3DSpec ?? Model3DSpec()
            let assetURL = spec.assetID.flatMap { resolveAssetURL($0, project: project, packageURL: packageURL) }
            return scene3DRenderer.render(
                spec: spec,
                transform: layer.transform,
                assetURL: assetURL,
                canvasSize: canvasExtent.size,
                time: time
            )

        case .group:
            var groupImg = CIImage.empty()
            for child in layer.children where child.isVisible {
                if var childImg = renderLayerContent(
                    child,
                    canvasExtent: canvasExtent,
                    project: project,
                    packageURL: packageURL,
                    time: time,
                    visitedDocIDs: visitedDocIDs
                ) {
                    if !child.paintStrokes.isEmpty {
                        childImg = applyPaintStrokes(child.paintStrokes, onto: childImg, canvasExtent: canvasExtent, layer: child)
                    }
                    if !child.colorAdjustments.isNeutral {
                        childImg = applyColorAdjustments(child.colorAdjustments, to: childImg, project: project, packageURL: packageURL)
                    }
                    for effect in child.effects where effect.isEnabled {
                        childImg = applyEffect(effect, to: childImg, canvasExtent: canvasExtent, time: time)
                    }
                    childImg = applyTransform(child.transform, to: childImg, canvasExtent: canvasExtent)
                    if child.mask.kind != .none {
                        childImg = applyMask(child.mask, to: childImg, canvasExtent: canvasExtent)
                    }
                    if child.opacity < 0.999 {
                        let alpha = max(0, min(1, child.opacity))
                        childImg = childImg.applyingFilter("CIColorMatrix", parameters: [
                            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: alpha)
                        ])
                    }
                    groupImg = compositeLayer(childImg, over: groupImg, blendMode: child.blendMode, extent: canvasExtent)
                }
            }
            return groupImg

        case .nestedComp:
            guard let docID = layer.nestedImageDocID,
                  !visitedDocIDs.contains(docID),
                  let nestedDoc = project?.imageDocument(id: docID) else {
                return nil
            }
            let nested = render(
                document: nestedDoc,
                project: project,
                packageURL: packageURL,
                time: time,
                visitedDocIDs: visitedDocIDs
            )
            return fitImage(nested, in: canvasExtent)

        case .adjustment:
            return nil
        }
    }

    private func loadCachedRaster(url: URL, canvasExtent: CGRect) -> CIImage? {
        let nsURL = url as NSURL
        if let cached = imageCache.object(forKey: nsURL) {
            return fitImage(cached.image, in: canvasExtent)
        }
        guard let loaded = CIImage(contentsOf: url) else { return nil }
        imageCache.setObject(CachedCIImage(image: loaded), forKey: nsURL)
        return fitImage(loaded, in: canvasExtent)
    }

    public func layerBounds(for layer: ImageLayer, in document: ImageDocument) -> CGRect {
        let w = CGFloat(document.width)
        let h = CGFloat(document.height)
        var baseW = w * 0.65
        var baseH = h * 0.55

        switch layer.kind {
        case .shape:
            if let s = layer.shapeSpec {
                baseW = CGFloat(s.width)
                baseH = CGFloat(s.height)
            }
        case .text:
            if let t = layer.textSpec {
                let lines = max(1, t.text.split(separator: "\n").count)
                let maxChars = t.text.split(separator: "\n").map(\.count).max() ?? 6
                baseW = min(w * 0.9, max(180, CGFloat(maxChars) * CGFloat(t.fontSize) * 0.62))
                baseH = min(h * 0.9, max(80, CGFloat(lines) * CGFloat(t.fontSize) * 1.35))
            }
        case .model3D:
            baseW = min(w, h) * 0.52
            baseH = baseW
        case .raster, .rawImage, .nestedComp, .group:
            baseW = w * 0.72
            baseH = h * 0.72
        case .adjustment:
            baseW = w
            baseH = h
        }

        let scaledW = baseW * CGFloat(max(0.1, abs(layer.transform.scaleX)))
        let scaledH = baseH * CGFloat(max(0.1, abs(layer.transform.scaleY)))
        let cx = w * 0.5 + CGFloat(layer.transform.x)
        let cy = h * 0.5 + CGFloat(layer.transform.y)
        return CGRect(x: cx - scaledW * 0.5, y: cy - scaledH * 0.5, width: scaledW, height: scaledH)
    }

    /// Computes collective union bounding box across multiple selected unlocked layers in bottom-left coordinates.
    public func unionLayerBounds(for ids: Set<UUID>, in document: ImageDocument) -> CGRect? {
        var union: CGRect?
        for layer in document.layers where ids.contains(layer.id) && !layer.isLocked && layer.kind != .adjustment {
            let b = layerBounds(for: layer, in: document)
            union = union.map { $0.union(b) } ?? b
        }
        return union
    }

    /// Top-down layer hit testing in canvas coordinates (origin bottom-left, matching CoreImage).
    public func hitTestLayer(at canvasPoint: CGPoint, in document: ImageDocument) -> UUID? {
        for layer in document.layers.reversed() where layer.isVisible && !layer.isLocked && layer.kind != .adjustment {
            let bounds = layerBounds(for: layer, in: document)
            if bounds.contains(canvasPoint) {
                return layer.id
            }
        }
        return nil
    }

    private func baseContentSignature(for layer: ImageLayer) -> Int {
        var hasher = Hasher()
        hasher.combine(layer.kind)
        hasher.combine(layer.assetID)
        hasher.combine(layer.nestedImageDocID)
        hasher.combine(layer.shapeSpec)
        hasher.combine(layer.textSpec)
        hasher.combine(layer.model3DSpec)
        hasher.combine(layer.rawSettings)
        return hasher.finalize()
    }

    private func applyPaintStrokes(_ strokes: [PaintStroke], onto baseImage: CIImage, canvasExtent: CGRect, layer: ImageLayer) -> CIImage {
        let w = max(1, Int(canvasExtent.width))
        let h = max(1, Int(canvasExtent.height))
        guard let ctx = makeBitmapContext(width: w, height: h) else { return baseImage }

        let cacheKey = "\(layer.id.uuidString)#\(w)x\(h)" as NSString
        let baseSig = baseContentSignature(for: layer)
        let incomingIDs = strokes.map(\.id)

        var startStrokeIdx = 0
        var resumeFromPointIdx = 0
        let baseRenderedCG: CGImage? = ciContext.createCGImage(baseImage.cropped(to: canvasExtent), from: canvasExtent)

        if let cached = paintCache.object(forKey: cacheKey),
           cached.baseSignature == baseSig,
           !cached.strokeIDs.isEmpty,
           cached.strokeIDs.count <= incomingIDs.count,
           cached.strokeIDs == Array(incomingIDs.prefix(cached.strokeIDs.count)) {
            let lastCachedIdx = cached.strokeIDs.count - 1
            let currentLastPts = strokes[lastCachedIdx].points.count
            if currentLastPts >= cached.lastStrokePointCount {
                ctx.draw(cached.cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
                startStrokeIdx = lastCachedIdx
                resumeFromPointIdx = cached.lastStrokePointCount
                paintStatsLock.withLock { _paintCacheHitCount += 1 }
            } else if let baseCG = baseRenderedCG {
                ctx.draw(baseCG, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
        } else if let baseCG = baseRenderedCG {
            ctx.draw(baseCG, in: CGRect(x: 0, y: 0, width: w, height: h))
        }

        let hasHeal = strokes.contains { $0.mode == .spotHeal }
        let healedSourceCG: CGImage? = hasHeal
            ? ciContext.createCGImage(baseImage.clampedToExtent().applyingGaussianBlur(sigma: 14).cropped(to: canvasExtent), from: canvasExtent)
            : nil

        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        for sIdx in startStrokeIdx..<strokes.count {
            let stroke = strokes[sIdx]
            let firstIdx = (sIdx == startStrokeIdx) ? resumeFromPointIdx : 0
            drawPaintStroke(
                stroke,
                startingAtPointIndex: firstIdx,
                in: ctx,
                width: w,
                height: h,
                colorSpace: cs,
                cloneSourceCG: baseRenderedCG,
                healSourceCG: healedSourceCG
            )
        }

        guard let outCG = ctx.makeImage() else { return baseImage }
        paintCache.setObject(
            CachedPaintSurface(
                cgImage: outCG,
                baseSignature: baseSig,
                strokeIDs: incomingIDs,
                lastStrokePointCount: strokes.last?.points.count ?? 0
            ),
            forKey: cacheKey
        )
        return CIImage(cgImage: outCG)
    }

    private func drawPaintStroke(
        _ stroke: PaintStroke,
        startingAtPointIndex firstIdx: Int,
        in ctx: CGContext,
        width w: Int,
        height h: Int,
        colorSpace cs: CGColorSpace,
        cloneSourceCG: CGImage? = nil,
        healSourceCG: CGImage? = nil
    ) {
        guard !stroke.points.isEmpty, firstIdx < stroke.points.count else { return }
        ctx.saveGState()

        let effectiveMode: PaintStrokeMode = stroke.isEraser ? .eraser : stroke.mode
        switch effectiveMode {
        case .eraser: ctx.setBlendMode(.clear)
        case .dodge: ctx.setBlendMode(.screen)
        case .burn: ctx.setBlendMode(.multiply)
        case .brush, .cloneStamp, .spotHeal: ctx.setBlendMode(.normal)
        }

        let c = stroke.color
        let alpha = effectiveMode == .eraser ? 1.0 : stroke.opacity * c.a
        let baseRadius = max(2.0, CGFloat(stroke.size) * 0.5)

        for idx in firstIdx..<stroke.points.count {
            let pt = stroke.points[idx]
            let px = CGFloat(pt.x) * CGFloat(w)
            let py = CGFloat(pt.y) * CGFloat(h)
            let prev = idx > 0 ? stroke.points[idx - 1] : pt
            let prevX = CGFloat(prev.x) * CGFloat(w)
            let prevY = CGFloat(prev.y) * CGFloat(h)

            let pressureScale = CGFloat(max(0.2, min(1.6, pt.pressure)))
            let radius = baseRadius * pressureScale
            let dist = hypot(px - prevX, py - prevY)
            let step = max(2.0, radius * 0.35)
            let steps = max(1, Int(ceil(dist / step)))

            for s in 0...steps {
                let frac = steps == 0 ? 1.0 : CGFloat(s) / CGFloat(steps)
                let ix = prevX + (px - prevX) * frac
                let iy = prevY + (py - prevY) * frac
                let stampRect = CGRect(x: ix - radius, y: iy - radius, width: radius * 2, height: radius * 2)

                switch effectiveMode {
                case .cloneStamp:
                    if let srcCG = cloneSourceCG {
                        ctx.saveGState()
                        ctx.addEllipse(in: stampRect)
                        ctx.clip()
                        ctx.setAlpha(CGFloat(stroke.opacity))
                        let shiftX = CGFloat(stroke.sourceOffsetX) * CGFloat(w)
                        let shiftY = CGFloat(stroke.sourceOffsetY) * CGFloat(h)
                        ctx.draw(srcCG, in: CGRect(x: -shiftX, y: -shiftY, width: CGFloat(w), height: CGFloat(h)))
                        ctx.restoreGState()
                    }
                case .spotHeal:
                    if let healCG = healSourceCG {
                        ctx.saveGState()
                        ctx.addEllipse(in: stampRect)
                        ctx.clip()
                        ctx.setAlpha(CGFloat(min(1.0, stroke.opacity * 0.85)))
                        ctx.draw(healCG, in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
                        ctx.restoreGState()
                    }
                case .dodge:
                    if let grad = CGGradient(colorsSpace: cs, colors: [
                        CGColor(red: 1, green: 1, blue: 1, alpha: 0.16 * stroke.opacity),
                        CGColor(red: 1, green: 1, blue: 1, alpha: 0)
                    ] as CFArray, locations: [0, 1]) {
                        let center = CGPoint(x: ix, y: iy)
                        ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
                    }
                case .burn:
                    if let grad = CGGradient(colorsSpace: cs, colors: [
                        CGColor(red: 0.35, green: 0.35, blue: 0.35, alpha: 1.0),
                        CGColor(red: 1, green: 1, blue: 1, alpha: 1.0)
                    ] as CFArray, locations: [0, 1]) {
                        let center = CGPoint(x: ix, y: iy)
                        ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
                    }
                case .brush, .eraser:
                    let center = CGPoint(x: ix, y: iy)
                    let centerColor = CGColor(red: c.r, green: c.g, blue: c.b, alpha: alpha)
                    let edgeColor = CGColor(red: c.r, green: c.g, blue: c.b, alpha: alpha * max(0.0, stroke.hardness * 0.85))
                    if stroke.hardness >= 0.92 {
                        ctx.setFillColor(centerColor)
                        ctx.fillEllipse(in: stampRect)
                    } else if let grad = CGGradient(colorsSpace: cs, colors: [centerColor, edgeColor, CGColor(red: c.r, green: c.g, blue: c.b, alpha: 0)] as CFArray, locations: [0.0, CGFloat(max(0.05, stroke.hardness)), 1.0]) {
                        ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
                    }
                }
            }
        }
        ctx.restoreGState()
    }

    private func fitImage(_ image: CIImage, in canvasExtent: CGRect) -> CIImage {
        let imgExtent = image.extent
        guard imgExtent.width > 0, imgExtent.height > 0 else { return image }
        let scale = min(canvasExtent.width / imgExtent.width, canvasExtent.height / imgExtent.height, 1.0)
        let scaled = image
            .transformed(by: CGAffineTransform(translationX: -imgExtent.minX, y: -imgExtent.minY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let dx = (canvasExtent.width - scaled.extent.width) * 0.5
        let dy = (canvasExtent.height - scaled.extent.height) * 0.5
        return scaled.transformed(by: CGAffineTransform(translationX: dx, y: dy))
    }

    private func applyAdjustmentLayer(
        _ layer: ImageLayer,
        to image: CIImage,
        extent: CGRect,
        project: LumaProject?,
        packageURL: URL?,
        time: Double
    ) -> CIImage {
        var adjusted = applyColorAdjustments(layer.colorAdjustments, to: image, project: project, packageURL: packageURL)
        for effect in layer.effects where effect.isEnabled {
            adjusted = applyEffect(effect, to: adjusted, canvasExtent: extent, time: time)
        }
        if layer.opacity < 0.999 {
            let faded = adjusted.applyingFilter("CIColorMatrix", parameters: [
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: layer.opacity)
            ])
            return faded.composited(over: image).cropped(to: extent)
        }
        return adjusted.cropped(to: extent)
    }

    // MARK: - Shape & CoreText Renderers

    private func renderShape(_ spec: ShapeSpec, canvasExtent: CGRect) -> CIImage? {
        let w = Int(canvasExtent.width)
        let h = Int(canvasExtent.height)
        guard let ctx = makeBitmapContext(width: w, height: h) else { return nil }

        let shapeW = CGFloat(spec.width)
        let shapeH = CGFloat(spec.height)
        let rect = CGRect(
            x: (CGFloat(w) - shapeW) * 0.5,
            y: (CGFloat(h) - shapeH) * 0.5,
            width: shapeW,
            height: shapeH
        )

        let path = CGMutablePath()
        switch spec.kind {
        case .rectangle:
            path.addRect(rect)
        case .roundedRectangle:
            let cr = min(CGFloat(spec.cornerRadius), min(rect.width, rect.height) * 0.5)
            path.addRoundedRect(in: rect, cornerWidth: cr, cornerHeight: cr)
        case .ellipse:
            path.addEllipse(in: rect)
        case .polygon:
            let sides = 6
            let r = min(rect.width, rect.height) * 0.5
            for i in 0..<sides {
                let angle = CGFloat(i) * (2.0 * .pi / CGFloat(sides)) - .pi * 0.5
                let pt = CGPoint(x: rect.midX + cos(angle) * r, y: rect.midY + sin(angle) * r)
                if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            path.closeSubpath()
        case .line:
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        case .arrow:
            let head = min(40.0, rect.height * 0.4)
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX - head, y: rect.midY))
            path.move(to: CGPoint(x: rect.maxX - head, y: rect.midY + head))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX - head, y: rect.midY - head))
        case .bezierPath:
            let pts = spec.pathPoints
            if !pts.isEmpty {
                let toPt: (Double, Double) -> CGPoint = { nx, ny in
                    CGPoint(x: nx * CGFloat(w), y: ny * CGFloat(h))
                }
                path.move(to: toPt(pts[0].anchorX, pts[0].anchorY))
                for i in 1..<pts.count {
                    let prev = pts[i - 1]
                    let cur = pts[i]
                    path.addCurve(
                        to: toPt(cur.anchorX, cur.anchorY),
                        control1: toPt(prev.outX, prev.outY),
                        control2: toPt(cur.inX, cur.inY)
                    )
                }
                if spec.isClosedPath && pts.count >= 2 {
                    let last = pts[pts.count - 1]
                    let first = pts[0]
                    path.addCurve(
                        to: toPt(first.anchorX, first.anchorY),
                        control1: toPt(last.outX, last.outY),
                        control2: toPt(first.inX, first.inY)
                    )
                    path.closeSubpath()
                }
            }
        }

        if spec.kind == .line || spec.kind == .arrow || (spec.kind == .bezierPath && !spec.isClosedPath) {
            ctx.addPath(path)
            ctx.setStrokeColor(cgColor(spec.fillColor))
            ctx.setLineWidth(max(4.0, CGFloat(spec.strokeWidth)))
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.strokePath()
        } else {
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            if spec.useGradient, let sec = spec.secondaryColor {
                let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
                if let gradient = CGGradient(
                    colorsSpace: cs,
                    colors: [cgColor(spec.fillColor), cgColor(sec)] as CFArray,
                    locations: [0.0, 1.0]
                ) {
                    ctx.drawLinearGradient(
                        gradient,
                        start: CGPoint(x: rect.minX, y: rect.maxY),
                        end: CGPoint(x: rect.maxX, y: rect.minY),
                        options: []
                    )
                }
            } else {
                ctx.setFillColor(cgColor(spec.fillColor))
                ctx.fill(rect)
            }
            ctx.restoreGState()

            if spec.strokeWidth > 0.1 {
                ctx.addPath(path)
                ctx.setStrokeColor(cgColor(spec.strokeColor))
                ctx.setLineWidth(CGFloat(spec.strokeWidth))
                ctx.strokePath()
            }
        }

        return ctx.makeImage().map { CIImage(cgImage: $0) }
    }

    public func renderText(_ spec: TextStyleSpec, canvasExtent: CGRect) -> CIImage? {
        let w = Int(canvasExtent.width)
        let h = Int(canvasExtent.height)
        guard let ctx = makeBitmapContext(width: w, height: h) else { return nil }

        let nsFont = NSFont(name: spec.fontName, size: CGFloat(spec.fontSize))
            ?? NSFont.systemFont(ofSize: CGFloat(spec.fontSize), weight: .bold)

        let paragraph = NSMutableParagraphStyle()
        switch spec.alignment {
        case "left": paragraph.alignment = .left
        case "right": paragraph.alignment = .right
        default: paragraph.alignment = .center
        }
        paragraph.lineSpacing = CGFloat(spec.lineSpacing)

        var attrs: [NSAttributedString.Key: Any] = [
            .font: nsFont,
            .foregroundColor: NSColor(calibratedRed: spec.color.r, green: spec.color.g, blue: spec.color.b, alpha: spec.color.a),
            .paragraphStyle: paragraph,
            .kern: CGFloat(spec.letterSpacing)
        ]
        if spec.strokeWidth > 0.1 {
            attrs[.strokeColor] = NSColor(calibratedRed: spec.strokeColor.r, green: spec.strokeColor.g, blue: spec.strokeColor.b, alpha: spec.strokeColor.a)
            attrs[.strokeWidth] = -abs(CGFloat(spec.strokeWidth))
        }

        let attrString = NSAttributedString(string: spec.text, attributes: attrs)
        let framesetter = CTFramesetterCreateWithAttributedString(attrString as CFAttributedString)
        let constraint = CGSize(width: CGFloat(w) * 0.88, height: CGFloat(h) * 0.88)
        let fitSize = CTFramesetterSuggestFrameSizeWithConstraints(framesetter, CFRange(), nil, constraint, nil)

        let boxRect = CGRect(
            x: (CGFloat(w) - fitSize.width) * 0.5,
            y: (CGFloat(h) - fitSize.height) * 0.5,
            width: max(20, fitSize.width + 8),
            height: max(20, fitSize.height + 8)
        )

        if spec.backgroundColor.a > 0.01 {
            let padRect = boxRect.insetBy(dx: -24, dy: -14)
            let bgPath = CGPath(roundedRect: padRect, cornerWidth: 14, cornerHeight: 14, transform: nil)
            ctx.setFillColor(cgColor(spec.backgroundColor))
            ctx.addPath(bgPath)
            ctx.fillPath()
        }

        let textPath = CGPath(rect: boxRect, transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: attrString.length), textPath, nil)
        CTFrameDraw(frame, ctx)

        return ctx.makeImage().map { CIImage(cgImage: $0) }
    }

    // MARK: - Color Grading (10 Controls + 3D LUT)

    public func applyColorAdjustments(
        _ adj: ColorAdjustments,
        to input: CIImage,
        project: LumaProject?,
        packageURL: URL?
    ) -> CIImage {
        var img = input
        let extent = input.extent

        // Color Space Transform (Log-to-Rec.709 / ACES Filmic S-Curve & gamut expansion)
        switch adj.colorSpaceTransform {
        case .none:
            break
        case .appleLogToRec709:
            let f = CIFilter.toneCurve()
            f.inputImage = img
            f.point0 = CGPoint(x: 0.0, y: 0.0)
            f.point1 = CGPoint(x: 0.22, y: 0.12)
            f.point2 = CGPoint(x: 0.48, y: 0.50)
            f.point3 = CGPoint(x: 0.76, y: 0.88)
            f.point4 = CGPoint(x: 1.0, y: 1.0)
            img = (f.outputImage ?? img).applyingFilter("CIColorControls", parameters: ["inputSaturation": 1.24, "inputContrast": 1.12])
        case .sLog3ToRec709:
            let f = CIFilter.toneCurve()
            f.inputImage = img
            f.point0 = CGPoint(x: 0.0, y: 0.0)
            f.point1 = CGPoint(x: 0.25, y: 0.14)
            f.point2 = CGPoint(x: 0.50, y: 0.52)
            f.point3 = CGPoint(x: 0.78, y: 0.90)
            f.point4 = CGPoint(x: 1.0, y: 1.0)
            img = (f.outputImage ?? img).applyingFilter("CIColorControls", parameters: ["inputSaturation": 1.32, "inputContrast": 1.16])
        case .vLogToRec709:
            let f = CIFilter.toneCurve()
            f.inputImage = img
            f.point0 = CGPoint(x: 0.0, y: 0.0)
            f.point1 = CGPoint(x: 0.24, y: 0.15)
            f.point2 = CGPoint(x: 0.50, y: 0.51)
            f.point3 = CGPoint(x: 0.75, y: 0.87)
            f.point4 = CGPoint(x: 1.0, y: 1.0)
            img = (f.outputImage ?? img).applyingFilter("CIColorControls", parameters: ["inputSaturation": 1.28, "inputContrast": 1.14])
        case .rec709ToACESFilmic:
            let f = CIFilter.toneCurve()
            f.inputImage = img
            f.point0 = CGPoint(x: 0.0, y: 0.0)
            f.point1 = CGPoint(x: 0.22, y: 0.16)
            f.point2 = CGPoint(x: 0.50, y: 0.52)
            f.point3 = CGPoint(x: 0.78, y: 0.86)
            f.point4 = CGPoint(x: 1.0, y: 0.96)
            img = (f.outputImage ?? img).applyingFilter("CIColorControls", parameters: ["inputSaturation": 1.10, "inputContrast": 1.08])
        }

        if abs(adj.exposure) > 0.001 {
            let f = CIFilter.exposureAdjust()
            f.inputImage = img
            f.ev = Float(adj.exposure)
            img = f.outputImage ?? img
        }

        if abs(adj.contrast - 1.0) > 0.001 || abs(adj.saturation - 1.0) > 0.001 {
            let f = CIFilter.colorControls()
            f.inputImage = img
            f.contrast = Float(adj.contrast)
            f.saturation = Float(adj.saturation)
            img = f.outputImage ?? img
        }

        if abs(adj.highlights) > 0.001 || abs(adj.shadows) > 0.001 {
            img = img.applyingFilter("CIHighlightShadowAdjust", parameters: [
                "inputHighlightAmount": max(0.0, 1.0 - adj.highlights * 0.7),
                "inputShadowAmount": adj.shadows
            ])
        }

        if abs(adj.temperature) > 0.5 || abs(adj.tint) > 0.5 {
            let f = CIFilter.temperatureAndTint()
            f.inputImage = img
            f.neutral = CIVector(x: 6500, y: 0)
            f.targetNeutral = CIVector(x: 6500 - adj.temperature, y: adj.tint)
            img = f.outputImage ?? img
        }

        if abs(adj.vibrance) > 0.001 {
            let f = CIFilter.vibrance()
            f.inputImage = img
            f.amount = Float(adj.vibrance)
            img = f.outputImage ?? img
        }

        if abs(adj.levelsGamma - 1.0) > 0.001 {
            let f = CIFilter.gammaAdjust()
            f.inputImage = img
            f.power = Float(max(0.2, adj.levelsGamma))
            img = f.outputImage ?? img
        }

        if adj.toneCurvePoints.count >= 3 {
            let sorted = adj.toneCurvePoints.sorted { $0.x < $1.x }
            let mid = sorted[sorted.count / 2]
            if abs(mid.y - 0.5) > 0.005 || abs(sorted.first!.y) > 0.005 || abs(sorted.last!.y - 1.0) > 0.005 {
                let f = CIFilter.toneCurve()
                f.inputImage = img
                f.point0 = CGPoint(x: sorted[0].x, y: sorted[0].y)
                f.point1 = CGPoint(x: 0.25, y: (sorted[0].y + mid.y) * 0.5)
                f.point2 = CGPoint(x: mid.x, y: mid.y)
                f.point3 = CGPoint(x: 0.75, y: (mid.y + sorted.last!.y) * 0.5)
                f.point4 = CGPoint(x: sorted.last!.x, y: sorted.last!.y)
                img = f.outputImage ?? img
            }
        }

        // 3-Way Color Wheels: Lift (Shadows) & Gain (Highlights) via CIColorMatrix, Gamma (Midtones) via CIColorPolynomial
        let lift = adj.colorBalanceShadowTint
        let gamma = adj.colorBalanceMidtoneTint
        let gain = adj.colorBalanceHighlightTint

        if lift.a > 0.005 || gain.a > 0.005 {
            let lr = (lift.r - 0.5) * lift.a * 0.45
            let lg = (lift.g - 0.5) * lift.a * 0.45
            let lb = (lift.b - 0.5) * lift.a * 0.45

            let gr = 1.0 + (gain.r - 0.5) * gain.a * 0.85
            let gg = 1.0 + (gain.g - 0.5) * gain.a * 0.85
            let gb = 1.0 + (gain.b - 0.5) * gain.a * 0.85

            img = img.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: gr, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: gg, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: gb, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputBiasVector": CIVector(x: lr, y: lg, z: lb, w: 0)
            ])
        }

        if gamma.a > 0.005 {
            func midCoeffs(_ ch: Double) -> CIVector {
                let d = (ch - 0.5) * gamma.a * 0.9
                return CIVector(x: 0, y: 1.0 + d, z: -d, w: 0)
            }
            img = img.applyingFilter("CIColorPolynomial", parameters: [
                "inputRedCoefficients": midCoeffs(gamma.r),
                "inputGreenCoefficients": midCoeffs(gamma.g),
                "inputBlueCoefficients": midCoeffs(gamma.b),
                "inputAlphaCoefficients": CIVector(x: 0, y: 1, z: 0, w: 0)
            ])
        }

        if let lutID = adj.lutAssetID, let lut = loadLUT(assetID: lutID, project: project, packageURL: packageURL) {
            img = LUTParser.apply(lut: lut, intensity: adj.lutIntensity, to: img)
        }

        // Selective 6-Band HSL Shifts ("red", "yellow", "green", "cyan", "blue", "magenta")
        if !adj.hslShifts.isEmpty {
            let channelWeights: [String: (r: Double, g: Double, b: Double)] = [
                "red": (1, 0, 0),
                "yellow": (0.5, 0.5, 0),
                "green": (0, 1, 0),
                "cyan": (0, 0.5, 0.5),
                "blue": (0, 0, 1),
                "magenta": (0.5, 0, 0.5)
            ]
            var biasR = 0.0, biasG = 0.0, biasB = 0.0
            var satBoost = 1.0
            var hueDeg = 0.0
            var activeCount = 0.0
            for (band, shift) in adj.hslShifts {
                let w = channelWeights[band] ?? (0.33, 0.33, 0.33)
                let hasChange = abs(shift.hueShift) > 0.005 || abs(shift.saturationScale - 1.0) > 0.01 || abs(shift.lightnessOffset) > 0.005
                guard hasChange else { continue }
                activeCount += 1
                hueDeg += shift.hueShift
                satBoost += (shift.saturationScale - 1.0) * 0.5
                biasR += w.r * (shift.lightnessOffset * 0.4 + shift.hueShift * 0.002)
                biasG += w.g * (shift.lightnessOffset * 0.4 - abs(shift.hueShift) * 0.001)
                biasB += w.b * (shift.lightnessOffset * 0.4 + shift.hueShift * 0.002)
            }
            if activeCount > 0 {
                if abs(hueDeg) > 0.5 {
                    let hf = CIFilter.hueAdjust()
                    hf.inputImage = img
                    hf.angle = Float((hueDeg / activeCount) * .pi / 180.0)
                    img = hf.outputImage ?? img
                }
                img = img.applyingFilter("CIColorMatrix", parameters: [
                    "inputBiasVector": CIVector(x: biasR, y: biasG, z: biasB, w: 0)
                ])
                if abs(satBoost - 1.0) > 0.01 {
                    img = img.applyingFilter("CIColorControls", parameters: ["inputSaturation": max(0.0, min(2.0, satBoost))])
                }
            }
        }

        return extent.isInfinite ? img : img.cropped(to: extent)
    }

    // MARK: - Effects, Transform, Mask, Blend

    public func applyEffect(_ instance: EffectInstance, to image: CIImage, canvasExtent: CGRect, time: Double) -> CIImage {
        if shaderCompiler.hasPlugin(id: instance.effectID),
           let pluginOut = shaderCompiler.apply(instance: instance, to: image, canvasExtent: canvasExtent, time: time) {
            return pluginOut
        }
        return EffectCatalog.applyBuiltInEffect(instance, to: image, canvasExtent: canvasExtent, time: time)
    }

    public func applyTransform(_ t: Transform3D, to image: CIImage, canvasExtent: CGRect) -> CIImage {
        let isIdentity = abs(t.x) < 0.01 && abs(t.y) < 0.01 && abs(t.z) < 0.01 &&
            abs(t.scaleX - 1) < 0.001 && abs(t.scaleY - 1) < 0.001 &&
            abs(t.rotationX) < 0.01 && abs(t.rotationY) < 0.01 && abs(t.rotationZ) < 0.01
        if isIdentity { return image }

        let cx = canvasExtent.midX
        let cy = canvasExtent.midY
        let depthScale = max(0.2, 1.0 + t.z / max(200.0, t.perspective))

        var affine = CGAffineTransform.identity
        affine = affine.translatedBy(x: cx + t.x, y: cy + t.y)
        affine = affine.rotated(by: t.rotationZ * .pi / 180.0)
        affine = affine.scaledBy(x: t.scaleX * depthScale, y: t.scaleY * depthScale)
        affine = affine.translatedBy(x: -cx, y: -cy)

        var result = image.transformed(by: affine)

        // 2.5D X/Y tilt via perspective corner pinch
        if abs(t.rotationX) > 0.2 || abs(t.rotationY) > 0.2 {
            let ext = result.extent.isInfinite ? canvasExtent : result.extent
            let tiltX = sin(t.rotationY * .pi / 180.0) * ext.height * 0.14
            let tiltY = sin(t.rotationX * .pi / 180.0) * ext.width * 0.14
            result = result.applyingFilter("CIPerspectiveTransform", parameters: [
                "inputTopLeft": CIVector(x: ext.minX + max(0, tiltY), y: ext.maxY - max(0, tiltX)),
                "inputTopRight": CIVector(x: ext.maxX - max(0, tiltY), y: ext.maxY - max(0, -tiltX)),
                "inputBottomRight": CIVector(x: ext.maxX - max(0, -tiltY), y: ext.minY + max(0, -tiltX)),
                "inputBottomLeft": CIVector(x: ext.minX + max(0, -tiltY), y: ext.minY + max(0, tiltX))
            ])
        }

        return result
    }

    private func applyMask(_ mask: MaskSpec, to image: CIImage, canvasExtent: CGRect) -> CIImage {
        let w = Int(canvasExtent.width)
        let h = Int(canvasExtent.height)
        guard let ctx = makeBitmapContext(width: w, height: h) else { return image }

        let maskRect = CGRect(
            x: mask.bounds.x * CGFloat(w),
            y: mask.bounds.y * CGFloat(h),
            width: mask.bounds.width * CGFloat(w),
            height: mask.bounds.height * CGFloat(h)
        )

        if mask.inverted {
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        } else {
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        }

        switch mask.kind {
        case .none:
            return image
        case .rectangle:
            ctx.fill(maskRect)
        case .ellipse:
            ctx.fillEllipse(in: maskRect)
        case .linearGradient:
            let cs = CGColorSpaceCreateDeviceRGB()
            let c0 = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
            let c1 = CGColor(red: 0, green: 0, blue: 0, alpha: 1)
            if let grad = CGGradient(colorsSpace: cs, colors: (mask.inverted ? [c1, c0] : [c0, c1]) as CFArray, locations: [0, 1]) {
                ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: CGFloat(h)), end: CGPoint(x: 0, y: 0), options: [])
            }
        case .radialGradient:
            let cs = CGColorSpaceCreateDeviceRGB()
            let c0 = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
            let c1 = CGColor(red: 0, green: 0, blue: 0, alpha: 1)
            if let grad = CGGradient(colorsSpace: cs, colors: (mask.inverted ? [c1, c0] : [c0, c1]) as CFArray, locations: [0, 1]) {
                let center = CGPoint(x: maskRect.midX, y: maskRect.midY)
                ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0, endCenter: center, endRadius: max(maskRect.width, maskRect.height) * 0.5, options: [.drawsAfterEndLocation])
            }
        case .brush:
            for pt in mask.brushPoints {
                let r = CGFloat(pt.radius)
                let bx = CGFloat(pt.x) * CGFloat(w)
                let by = CGFloat(pt.y) * CGFloat(h)
                ctx.fillEllipse(in: CGRect(x: bx - r, y: by - r, width: r * 2, height: r * 2))
            }
        case .polygon:
            let pts = mask.polygonPoints
            if pts.count >= 3 {
                ctx.beginPath()
                let first = pts[0]
                ctx.move(to: CGPoint(x: first.x * Double(w), y: (1.0 - first.y) * Double(h)))
                for p in pts.dropFirst() {
                    ctx.addLine(to: CGPoint(x: p.x * Double(w), y: (1.0 - p.y) * Double(h)))
                }
                ctx.closePath()
                ctx.fillPath()
            } else {
                ctx.fill(maskRect)
            }
        }

        guard let maskCG = ctx.makeImage() else { return image }
        var maskCI = CIImage(cgImage: maskCG)
        if mask.feather > 0.5 {
            maskCI = maskCI.clampedToExtent().applyingGaussianBlur(sigma: mask.feather * 0.5).cropped(to: canvasExtent)
        }

        return image.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: CIImage.empty(),
            kCIInputMaskImageKey: maskCI
        ]).cropped(to: canvasExtent)
    }

    public func compositeLayer(_ foreground: CIImage, over background: CIImage, blendMode: BlendMode, extent: CGRect) -> CIImage {
        let filterName: String?
        switch blendMode {
        case .normal, .dissolve: filterName = nil
        case .darken, .darkerColor: filterName = "CIDarkenBlendMode"
        case .multiply: filterName = "CIMultiplyBlendMode"
        case .colorBurn: filterName = "CIColorBurnBlendMode"
        case .linearBurn: filterName = "CILinearBurnBlendMode"
        case .lighten, .lighterColor: filterName = "CILightenBlendMode"
        case .screen: filterName = "CIScreenBlendMode"
        case .colorDodge: filterName = "CIColorDodgeBlendMode"
        case .linearDodge: filterName = "CILinearDodgeBlendMode"
        case .overlay: filterName = "CIOverlayBlendMode"
        case .softLight: filterName = "CISoftLightBlendMode"
        case .hardLight: filterName = "CIHardLightBlendMode"
        case .vividLight: filterName = "CIVividLightBlendMode"
        case .linearLight: filterName = "CILinearLightBlendMode"
        case .pinLight: filterName = "CIPinLightBlendMode"
        case .hardMix: filterName = "CIHardMixBlendMode"
        case .difference: filterName = "CIDifferenceBlendMode"
        case .exclusion: filterName = "CIExclusionBlendMode"
        case .subtract: filterName = "CISubtractBlendMode"
        case .divide: filterName = "CIDivideBlendMode"
        case .hue: filterName = "CIHueBlendMode"
        case .saturation: filterName = "CISaturationBlendMode"
        case .color: filterName = "CIColorBlendMode"
        case .luminosity: filterName = "CILuminosityBlendMode"
        }

        guard let filterName else {
            return foreground.composited(over: background).cropped(to: extent)
        }
        return foreground.applyingFilter(filterName, parameters: [
            kCIInputBackgroundImageKey: background
        ]).cropped(to: extent)
    }

    // MARK: - Helpers

    private func resolveAssetURL(_ id: UUID, project: LumaProject?, packageURL: URL?) -> URL? {
        guard let project, let packageURL, let entry = project.asset(id: id) else { return nil }
        return ProjectPackageStore().resolveAssetURL(entry, in: packageURL)
    }

    private func loadLUT(assetID: UUID, project: LumaProject?, packageURL: URL?) -> ParsedLUT? {
        cacheLock.lock()
        let cached = lutCache[assetID]
        cacheLock.unlock()
        if let cached { return cached }

        guard let url = resolveAssetURL(assetID, project: project, packageURL: packageURL),
              let parsed = try? LUTParser.parseCube(at: url) else {
            return nil
        }
        cacheLock.lock()
        lutCache[assetID] = parsed
        cacheLock.unlock()
        return parsed
    }

    private func makeBitmapContext(width: Int, height: Int) -> CGContext? {
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return CGContext(
            data: nil,
            width: max(1, width),
            height: max(1, height),
            bitsPerComponent: 8,
            bytesPerRow: max(1, width) * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    }

    private func cgColor(_ c: ColorRGBA) -> CGColor {
        CGColor(red: c.r, green: c.g, blue: c.b, alpha: c.a)
    }
}
