@preconcurrency import CoreImage
import Foundation

public struct ParsedLUT: Sendable {
    public let dimension: Int
    public let cubeData: Data

    public init(dimension: Int, cubeData: Data) {
        self.dimension = dimension
        self.cubeData = cubeData
    }
}

public enum LUTParserError: Error, LocalizedError, Sendable {
    case invalidHeader
    case insufficientData(expected: Int, actual: Int)

    public var errorDescription: String? {
        switch self {
        case .invalidHeader:
            return "Missing LUT_3D_SIZE in .cube file"
        case .insufficientData(let expected, let actual):
            return "Expected \(expected) RGB entries in .cube file, found \(actual)"
        }
    }
}

public enum LUTParser {
    public static func parseCube(at url: URL) throws -> ParsedLUT {
        let content = try String(contentsOf: url, encoding: .utf8)
        return try parseCube(string: content)
    }

    public static func parseCube(string: String) throws -> ParsedLUT {
        var dimension = 0
        var floats: [Float] = []

        for rawLine in string.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix("TITLE") || line.hasPrefix("DOMAIN_MIN") || line.hasPrefix("DOMAIN_MAX") {
                continue
            }
            if line.hasPrefix("LUT_3D_SIZE") {
                let parts = line.split(whereSeparator: \.isWhitespace)
                if parts.count >= 2, let dim = Int(parts[1]) {
                    dimension = dim
                }
                continue
            }
            let parts = line.split(whereSeparator: \.isWhitespace)
            if parts.count >= 3,
               let r = Float(parts[0]),
               let g = Float(parts[1]),
               let b = Float(parts[2]) {
                floats.append(r)
                floats.append(g)
                floats.append(b)
                floats.append(1.0)
            }
        }

        guard dimension >= 2 else { throw LUTParserError.invalidHeader }
        let expectedEntries = dimension * dimension * dimension
        let actualEntries = floats.count / 4
        guard actualEntries >= expectedEntries else {
            throw LUTParserError.insufficientData(expected: expectedEntries, actual: actualEntries)
        }

        let trimmed = Array(floats.prefix(expectedEntries * 4))
        let data = trimmed.withUnsafeBufferPointer { Data(buffer: $0) }
        return ParsedLUT(dimension: dimension, cubeData: data)
    }

    public static func apply(lut: ParsedLUT, intensity: Double, to image: CIImage) -> CIImage {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let filter = CIFilter(
            name: "CIColorCubeWithColorSpace",
            parameters: [
                kCIInputImageKey: image,
                "inputCubeDimension": lut.dimension,
                "inputCubeData": lut.cubeData,
                "inputColorSpace": colorSpace
            ]
        ), let lutOutput = filter.outputImage else {
            return image
        }

        let mix = max(0, min(1, intensity))
        if mix >= 0.999 { return lutOutput }
        if mix <= 0.001 { return image }

        let blended = lutOutput.applyingFilter("CIColorMatrix", parameters: [
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: mix)
        ])
        return blended.composited(over: image).cropped(to: image.extent)
    }
}
