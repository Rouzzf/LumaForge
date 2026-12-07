import AppKit
import CoreGraphics
import Foundation
import ImageIO
import LumaCore
import UniformTypeIdentifiers

public enum PSDImportError: Error, LocalizedError, Sendable {
    case invalidHeader
    case unsupportedColorMode(Int)
    case corruptedSection
    case emptyImage

    public var errorDescription: String? {
        switch self {
        case .invalidHeader: return "Not a valid Adobe Photoshop (.psd) file (missing 8BPS signature)"
        case .unsupportedColorMode(let mode): return "Unsupported PSD color mode (\(mode)); convert to RGB or Grayscale"
        case .corruptedSection: return "PSD binary structure is corrupted or truncated"
        case .emptyImage: return "No decodable image or layers found inside PSD"
        }
    }
}

/// Standards-compliant Adobe Photoshop (.psd) binary multi-layer parser supporting Raw (0) & PackBits RLE (1) channels.
public enum PSDImporter {
    private struct BinaryReader {
        let data: Data
        var offset: Int = 0

        var remaining: Int { max(0, data.count - offset) }

        mutating func readBytes(_ count: Int) throws -> Data {
            guard count >= 0, offset + count <= data.count else {
                throw PSDImportError.corruptedSection
            }
            let slice = data.subdata(in: offset..<(offset + count))
            offset += count
            return slice
        }

        mutating func readUInt8() throws -> UInt8 {
            guard offset + 1 <= data.count else { throw PSDImportError.corruptedSection }
            let val = data[offset]
            offset += 1
            return val
        }

        mutating func readUInt16() throws -> UInt16 {
            guard offset + 2 <= data.count else { throw PSDImportError.corruptedSection }
            let v = (UInt16(data[offset]) << 8) | UInt16(data[offset + 1])
            offset += 2
            return v
        }

        mutating func readInt16() throws -> Int16 {
            Int16(bitPattern: try readUInt16())
        }

        mutating func readUInt32() throws -> UInt32 {
            guard offset + 4 <= data.count else { throw PSDImportError.corruptedSection }
            let v = (UInt32(data[offset]) << 24)
                | (UInt32(data[offset + 1]) << 16)
                | (UInt32(data[offset + 2]) << 8)
                | UInt32(data[offset + 3])
            offset += 4
            return v
        }

        mutating func readInt32() throws -> Int32 {
            Int32(bitPattern: try readUInt32())
        }

        mutating func skip(_ count: Int) throws {
            guard count >= 0, offset + count <= data.count else {
                throw PSDImportError.corruptedSection
            }
            offset += count
        }
    }

    private struct PSDLayerMeta {
        let top: Int
        let left: Int
        let bottom: Int
        let right: Int
        let channels: [(id: Int16, byteLength: Int)]
        let opacity: UInt8
        let isVisible: Bool
        let name: String

        var width: Int { max(0, right - left) }
        var height: Int { max(0, bottom - top) }
    }

    public static func importPSD(from url: URL, into packageURL: URL) throws -> (document: ImageDocument, assets: [AssetEntry]) {
        let data = try Data(contentsOf: url)
        var reader = BinaryReader(data: data)

        // 1. File Header Section (26 bytes)
        let sig = String(data: try reader.readBytes(4), encoding: .ascii)
        guard sig == "8BPS" else { throw PSDImportError.invalidHeader }
        let version = try reader.readUInt16()
        guard version == 1 else { throw PSDImportError.invalidHeader }
        try reader.skip(6) // reserved
        let numChannels = Int(try reader.readUInt16())
        let docHeight = Int(try reader.readUInt32())
        let docWidth = Int(try reader.readUInt32())
        let bitDepth = Int(try reader.readUInt16())
        let colorMode = Int(try reader.readUInt16())
        guard colorMode == 1 || colorMode == 3 else {
            throw PSDImportError.unsupportedColorMode(colorMode)
        }
        guard docWidth > 0, docHeight > 0 else { throw PSDImportError.emptyImage }

        // 2. Color Mode Data Section
        let colorModeLen = Int(try reader.readUInt32())
        try reader.skip(colorModeLen)

        // 3. Image Resources Section
        let imgResourcesLen = Int(try reader.readUInt32())
        try reader.skip(imgResourcesLen)

        // 4. Layer & Mask Information Section
        let layerAndMaskLen = Int(try reader.readUInt32())
        let layerAndMaskEnd = reader.offset + layerAndMaskLen

        var importedLayers: [ImageLayer] = []
        var importedAssets: [AssetEntry] = []
        let store = ProjectPackageStore()

        if layerAndMaskLen > 4 {
            let layerInfoLen = Int(try reader.readUInt32())
            if layerInfoLen > 2 {
                let rawLayerCount = try reader.readInt16()
                let layerCount = abs(Int(rawLayerCount))
                var metas: [PSDLayerMeta] = []

                for idx in 0..<layerCount {
                    let top = Int(try reader.readInt32())
                    let left = Int(try reader.readInt32())
                    let bottom = Int(try reader.readInt32())
                    let right = Int(try reader.readInt32())
                    let chanCount = Int(try reader.readUInt16())
                    var chans: [(Int16, Int)] = []
                    for _ in 0..<chanCount {
                        let cid = try reader.readInt16()
                        let cLen = Int(try reader.readUInt32())
                        chans.append((cid, cLen))
                    }
                    _ = try reader.readBytes(4) // 8BIM
                    _ = try reader.readBytes(4) // blend mode key
                    let opacity = try reader.readUInt8()
                    _ = try reader.readUInt8() // clipping
                    let flags = try reader.readUInt8()
                    _ = try reader.readUInt8() // filler
                    let extraLen = Int(try reader.readUInt32())
                    let extraEnd = reader.offset + extraLen

                    // Layer mask + blending ranges + Pascal name
                    var layerName = "Layer \(idx + 1)"
                    if extraLen >= 8 {
                        let maskDataLen = Int(try reader.readUInt32())
                        try reader.skip(maskDataLen)
                        if reader.offset + 4 <= extraEnd {
                            let blendRangeLen = Int(try reader.readUInt32())
                            try reader.skip(blendRangeLen)
                        }
                        if reader.offset < extraEnd {
                            let nameLen = Int(try reader.readUInt8())
                            if nameLen > 0 && reader.offset + nameLen <= extraEnd {
                                let nameBytes = try reader.readBytes(nameLen)
                                if let parsed = String(data: nameBytes, encoding: .utf8) ?? String(data: nameBytes, encoding: .macOSRoman) {
                                    layerName = parsed
                                }
                            }
                        }
                    }
                    reader.offset = extraEnd
                    let isVisible = (flags & 0x02) == 0
                    metas.append(PSDLayerMeta(top: top, left: left, bottom: bottom, right: right, channels: chans, opacity: opacity, isVisible: isVisible, name: layerName))
                }

                // Channel image data follows in exact meta order
                for meta in metas {
                    var chanPlanes: [Int16: [UInt8]] = [:]
                    let lw = meta.width
                    let lh = meta.height
                    for ch in meta.channels {
                        guard ch.byteLength >= 2 else {
                            try reader.skip(max(0, ch.byteLength))
                            continue
                        }
                        let compression = try reader.readUInt16()
                        let payloadBytes = try reader.readBytes(ch.byteLength - 2)
                        if lw > 0 && lh > 0 {
                            let decoded = decodeChannelBytes(payloadBytes, compression: compression, width: lw, height: lh, bitDepth: bitDepth)
                            chanPlanes[ch.id] = decoded
                        }
                    }
                    if lw > 0 && lh > 0, let cg = buildCGImage(width: lw, height: lh, colorMode: colorMode, planes: chanPlanes) {
                        if let (layer, asset) = try saveLayerPNG(
                            cgImage: cg,
                            name: meta.name,
                            left: meta.left,
                            top: meta.top,
                            layerW: lw,
                            layerH: lh,
                            docW: docWidth,
                            docH: docHeight,
                            opacity: Double(meta.opacity) / 255.0,
                            isVisible: meta.isVisible,
                            store: store,
                            packageURL: packageURL
                        ) {
                            importedLayers.append(layer)
                            importedAssets.append(asset)
                        }
                    }
                }
            }
        }

        // Jump to Image Data section if no layers were present
        reader.offset = min(data.count, layerAndMaskEnd)
        if importedLayers.isEmpty && reader.remaining >= 2 {
            let compression = try reader.readUInt16()
            let remainingPayload = try reader.readBytes(reader.remaining)
            let decodedAll = decodeMergedChannelBytes(remainingPayload, compression: compression, channels: numChannels, width: docWidth, height: docHeight, bitDepth: bitDepth)
            var planes: [Int16: [UInt8]] = [:]
            let planeSize = docWidth * docHeight
            for c in 0..<min(4, numChannels) {
                let start = c * planeSize
                let end = min(decodedAll.count, start + planeSize)
                if start < end {
                    let id: Int16 = (colorMode == 1 && c == 1) ? -1 : ((c == 3) ? -1 : Int16(c))
                    planes[id] = Array(decodedAll[start..<end])
                }
            }
            if let cg = buildCGImage(width: docWidth, height: docHeight, colorMode: colorMode, planes: planes),
               let (layer, asset) = try saveLayerPNG(
                   cgImage: cg,
                   name: url.deletingPathExtension().lastPathComponent,
                   left: 0,
                   top: 0,
                   layerW: docWidth,
                   layerH: docHeight,
                   docW: docWidth,
                   docH: docHeight,
                   opacity: 1.0,
                   isVisible: true,
                   store: store,
                   packageURL: packageURL
               ) {
                importedLayers.append(layer)
                importedAssets.append(asset)
            }
        }

        guard !importedLayers.isEmpty else {
            throw PSDImportError.emptyImage
        }

        let doc = ImageDocument(
            name: url.deletingPathExtension().lastPathComponent,
            width: docWidth,
            height: docHeight,
            colorSpace: .sRGB,
            backgroundColor: .clear,
            layers: importedLayers
        )
        return (doc, importedAssets)
    }

    private static func decodeChannelBytes(_ payload: Data, compression: UInt16, width: Int, height: Int, bitDepth: Int) -> [UInt8] {
        let pixelCount = width * height
        let bytesPerSample = bitDepth == 16 ? 2 : 1
        let expected = pixelCount * bytesPerSample
        let raw: [UInt8]

        if compression == 0 {
            raw = Array(payload.prefix(expected))
        } else if compression == 1 {
            // 2-byte big-endian row counts per scanline followed by PackBits RLE scanlines
            let headerBytes = height * 2
            let body = payload.count > headerBytes ? payload.subdata(in: headerBytes..<payload.count) : Data()
            raw = decodePackBits(body, expectedLength: expected)
        } else {
            raw = [UInt8](repeating: 0, count: expected)
        }

        if bitDepth == 16 && raw.count >= expected {
            var down8 = [UInt8](repeating: 0, count: pixelCount)
            for i in 0..<pixelCount {
                down8[i] = raw[i * 2]
            }
            return down8
        }
        return raw.count >= pixelCount ? Array(raw.prefix(pixelCount)) : (raw + [UInt8](repeating: 0, count: pixelCount - raw.count))
    }

    private static func decodeMergedChannelBytes(_ payload: Data, compression: UInt16, channels: Int, width: Int, height: Int, bitDepth: Int) -> [UInt8] {
        let bytesPerSample = bitDepth == 16 ? 2 : 1
        let totalPixels = channels * width * height
        let expected = totalPixels * bytesPerSample
        let raw: [UInt8]
        if compression == 0 {
            raw = Array(payload.prefix(expected))
        } else if compression == 1 {
            let headerBytes = channels * height * 2
            let body = payload.count > headerBytes ? payload.subdata(in: headerBytes..<payload.count) : Data()
            raw = decodePackBits(body, expectedLength: expected)
        } else {
            raw = []
        }
        if bitDepth == 16 {
            var down8 = [UInt8](repeating: 0, count: min(totalPixels, raw.count / 2))
            for i in 0..<down8.count {
                down8[i] = raw[i * 2]
            }
            return down8
        }
        return raw
    }

    private static func decodePackBits(_ data: Data, expectedLength: Int) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(expectedLength)
        var idx = 0
        while idx < data.count && out.count < expectedLength {
            let n = Int(Int8(bitPattern: data[idx]))
            idx += 1
            if n >= 0 {
                let count = n + 1
                let avail = min(count, data.count - idx)
                if avail > 0 {
                    out.append(contentsOf: data[idx..<(idx + avail)])
                    idx += avail
                }
            } else if n != -128 {
                let repeatCount = 1 - n
                guard idx < data.count else { break }
                let byte = data[idx]
                idx += 1
                for _ in 0..<repeatCount where out.count < expectedLength {
                    out.append(byte)
                }
            }
        }
        return out
    }

    private static func buildCGImage(width: Int, height: Int, colorMode: Int, planes: [Int16: [UInt8]]) -> CGImage? {
        let count = width * height
        guard count > 0 else { return nil }
        let r = planes[0] ?? [UInt8](repeating: 0, count: count)
        let g = (colorMode == 1 ? planes[0] : planes[1]) ?? r
        let b = (colorMode == 1 ? planes[0] : planes[2]) ?? r
        let a = planes[-1] ?? [UInt8](repeating: 255, count: count)

        var rgba = [UInt8](repeating: 0, count: count * 4)
        for i in 0..<count {
            let rv = i < r.count ? Int(r[i]) : 0
            let gv = i < g.count ? Int(g[i]) : 0
            let bv = i < b.count ? Int(b[i]) : 0
            let av = i < a.count ? Int(a[i]) : 255
            rgba[i * 4] = UInt8((rv * av + 127) / 255)
            rgba[i * 4 + 1] = UInt8((gv * av + 127) / 255)
            rgba[i * 4 + 2] = UInt8((bv * av + 127) / 255)
            rgba[i * 4 + 3] = UInt8(av)
        }

        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return rgba.withUnsafeMutableBytes { ptr -> CGImage? in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: width * 4,
                      space: cs,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return nil }
            return ctx.makeImage()
        }
    }

    private static func saveLayerPNG(
        cgImage: CGImage,
        name: String,
        left: Int,
        top: Int,
        layerW: Int,
        layerH: Int,
        docW: Int,
        docH: Int,
        opacity: Double,
        isVisible: Bool,
        store: ProjectPackageStore,
        packageURL: URL
    ) throws -> (ImageLayer, AssetEntry)? {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("psd-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: tmp) }
        guard let dest = CGImageDestinationCreateWithURL(tmp as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }

        let entry = try store.importAsset(from: tmp, mediaKind: .image, into: packageURL)
        let layerCenterX = Double(left) + Double(layerW) * 0.5
        let layerCenterY = Double(top) + Double(layerH) * 0.5
        let tx = layerCenterX - Double(docW) * 0.5
        let ty = Double(docH) * 0.5 - layerCenterY

        let layer = ImageLayer(
            name: name,
            kind: .raster,
            assetID: entry.id,
            transform: Transform3D(x: tx, y: ty),
            opacity: max(0, min(1, opacity)),
            isVisible: isVisible
        )
        return (layer, entry)
    }

    /// Writes a minimal standards-compliant uncompressed RGB PSD with named layers (useful for export/testing).
    public static func writeUncompressedPSD(
        width: Int,
        height: Int,
        layers: [(name: String, rgba: [UInt8])],
        to url: URL
    ) throws {
        var out = Data()
        func appendUInt16(_ v: UInt16) {
            out.append(UInt8((v >> 8) & 0xff))
            out.append(UInt8(v & 0xff))
        }
        func appendUInt32(_ v: UInt32) {
            out.append(UInt8((v >> 24) & 0xff))
            out.append(UInt8((v >> 16) & 0xff))
            out.append(UInt8((v >> 8) & 0xff))
            out.append(UInt8(v & 0xff))
        }
        func appendInt32(_ v: Int32) { appendUInt32(UInt32(bitPattern: v)) }

        // Header
        out.append(contentsOf: "8BPS".utf8)
        appendUInt16(1)
        out.append(Data(repeating: 0, count: 6))
        appendUInt16(4) // RGBA
        appendUInt32(UInt32(height))
        appendUInt32(UInt32(width))
        appendUInt16(8)
        appendUInt16(3) // RGB

        // Color Mode Data (0) & Image Resources (0)
        appendUInt32(0)
        appendUInt32(0)

        // Layer & Mask Information section
        var layerInfo = Data()
        func lAppend16(_ v: UInt16) { layerInfo.append(UInt8((v >> 8) & 0xff)); layerInfo.append(UInt8(v & 0xff)) }
        func lAppend32(_ v: UInt32) {
            layerInfo.append(UInt8((v >> 24) & 0xff))
            layerInfo.append(UInt8((v >> 16) & 0xff))
            layerInfo.append(UInt8((v >> 8) & 0xff))
            layerInfo.append(UInt8(v & 0xff))
        }

        lAppend16(UInt16(layers.count))
        let planeBytes = width * height
        let channelRecordLen = UInt32(2 + planeBytes)
        for layer in layers {
            lAppend32(0); lAppend32(0)
            lAppend32(UInt32(height)); lAppend32(UInt32(width))
            lAppend16(4)
            for cid: Int16 in [0, 1, 2, -1] {
                lAppend16(UInt16(bitPattern: cid))
                lAppend32(channelRecordLen)
            }
            layerInfo.append(contentsOf: "8BIMnorm".utf8)
            layerInfo.append(255) // opacity
            layerInfo.append(0) // clipping
            layerInfo.append(0) // flags (visible)
            layerInfo.append(0) // filler

            let nameBytes = Array(layer.name.utf8.prefix(250))
            let paddedNameLen = 1 + nameBytes.count + ((4 - ((1 + nameBytes.count) % 4)) % 4)
            let extraLen = UInt32(4 + 4 + paddedNameLen)
            lAppend32(extraLen)
            lAppend32(0) // mask len
            lAppend32(0) // blending ranges len
            layerInfo.append(UInt8(nameBytes.count))
            layerInfo.append(contentsOf: nameBytes)
            let pad = paddedNameLen - (1 + nameBytes.count)
            if pad > 0 { layerInfo.append(Data(repeating: 0, count: pad)) }
        }

        for layer in layers {
            for cIdx in [0, 1, 2, 3] {
                lAppend16(0) // raw
                for p in 0..<planeBytes {
                    let byte = (p * 4 + cIdx < layer.rgba.count) ? layer.rgba[p * 4 + cIdx] : (cIdx == 3 ? 255 : 0)
                    layerInfo.append(byte)
                }
            }
        }

        appendUInt32(UInt32(4 + layerInfo.count))
        appendUInt32(UInt32(layerInfo.count))
        out.append(layerInfo)

        // Merged Image Data (raw transparent)
        appendUInt16(0)
        out.append(Data(repeating: 0, count: 4 * planeBytes))
        try out.write(to: url, options: .atomic)
    }
}
