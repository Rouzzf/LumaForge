import Foundation

public enum StudioMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case image
    case audio
    case video

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .image: return "studio.image"
        case .audio: return "studio.audio"
        case .video: return "studio.video"
        }
    }

    public var iconName: String {
        switch self {
        case .image: return "photo.on.rectangle.angled"
        case .audio: return "waveform.path.ecg"
        case .video: return "film.stack"
        }
    }
}

public enum BlendMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case normal
    case dissolve
    case darken
    case multiply
    case colorBurn
    case linearBurn
    case darkerColor
    case lighten
    case screen
    case colorDodge
    case linearDodge
    case lighterColor
    case overlay
    case softLight
    case hardLight
    case vividLight
    case linearLight
    case pinLight
    case hardMix
    case difference
    case exclusion
    case subtract
    case divide
    case hue
    case saturation
    case color
    case luminosity

    public var id: String { rawValue }

    public var localizationKey: String { "blend.\(rawValue)" }
}

public struct ColorRGBA: Codable, Equatable, Hashable, Sendable {
    public var r: Double
    public var g: Double
    public var b: Double
    public var a: Double

    public init(r: Double, g: Double, b: Double, a: Double = 1.0) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public static let clear = ColorRGBA(r: 0, g: 0, b: 0, a: 0)
    public static let black = ColorRGBA(r: 0, g: 0, b: 0, a: 1)
    public static let white = ColorRGBA(r: 1, g: 1, b: 1, a: 1)
    public static let accentBlue = ColorRGBA(r: 0.22, g: 0.54, b: 0.98, a: 1)
    public static let accentPurple = ColorRGBA(r: 0.56, g: 0.34, b: 0.96, a: 1)
    public static let slateDark = ColorRGBA(r: 0.08, g: 0.09, b: 0.12, a: 1)
}

public struct Size2D: Codable, Equatable, Hashable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public struct Rect2D: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public struct Transform3D: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double
    public var scaleX: Double
    public var scaleY: Double
    public var scaleZ: Double
    public var rotationX: Double
    public var rotationY: Double
    public var rotationZ: Double
    public var anchorX: Double
    public var anchorY: Double
    public var perspective: Double

    public init(
        x: Double = 0,
        y: Double = 0,
        z: Double = 0,
        scaleX: Double = 1,
        scaleY: Double = 1,
        scaleZ: Double = 1,
        rotationX: Double = 0,
        rotationY: Double = 0,
        rotationZ: Double = 0,
        anchorX: Double = 0.5,
        anchorY: Double = 0.5,
        perspective: Double = 900
    ) {
        self.x = x
        self.y = y
        self.z = z
        self.scaleX = scaleX
        self.scaleY = scaleY
        self.scaleZ = scaleZ
        self.rotationX = rotationX
        self.rotationY = rotationY
        self.rotationZ = rotationZ
        self.anchorX = anchorX
        self.anchorY = anchorY
        self.perspective = perspective
    }

    public static let identity = Transform3D()
}

public enum EasingPreset: String, Codable, CaseIterable, Sendable {
    case linear
    case easeIn
    case easeOut
    case easeInOut
    case spring
    case hold
    case customBezier
}

public struct EasingCurve: Codable, Equatable, Hashable, Sendable {
    public var preset: EasingPreset
    public var cp1x: Double
    public var cp1y: Double
    public var cp2x: Double
    public var cp2y: Double

    public init(
        preset: EasingPreset = .easeInOut,
        cp1x: Double = 0.42,
        cp1y: Double = 0.0,
        cp2x: Double = 0.58,
        cp2y: Double = 1.0
    ) {
        self.preset = preset
        self.cp1x = cp1x
        self.cp1y = cp1y
        self.cp2x = cp2x
        self.cp2y = cp2y
    }

    public func evaluate(progress t: Double) -> Double {
        let clamped = max(0, min(1, t))
        switch preset {
        case .linear:
            return clamped
        case .hold:
            return clamped >= 1.0 ? 1.0 : 0.0
        case .easeIn:
            return clamped * clamped
        case .easeOut:
            return 1.0 - (1.0 - clamped) * (1.0 - clamped)
        case .easeInOut:
            return clamped < 0.5
                ? 2.0 * clamped * clamped
                : 1.0 - pow(-2.0 * clamped + 2.0, 2.0) / 2.0
        case .spring:
            let p = clamped
            return 1.0 - cos(p * .pi * 2.5) * exp(-4.5 * p)
        case .customBezier:
            // Newton-Raphson solver for cubic Bézier x(u) = clamped, then evaluate y(u)
            let x1 = max(0, min(1, cp1x))
            let x2 = max(0, min(1, cp2x))
            var u = clamped
            for _ in 0..<6 {
                let inv = 1.0 - u
                let bx = 3.0 * inv * inv * u * x1 + 3.0 * inv * u * u * x2 + u * u * u
                let dbx = 3.0 * inv * inv * x1 + 6.0 * inv * u * (x2 - x1) + 3.0 * u * u * (1.0 - x2)
                if abs(dbx) < 1e-5 { break }
                u = max(0.0, min(1.0, u - (bx - clamped) / dbx))
            }
            let inv = 1.0 - u
            return 3.0 * inv * inv * u * cp1y + 3.0 * inv * u * u * cp2y + u * u * u
        }
    }
}

public struct Keyframe<Value: Codable & Hashable & Sendable>: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var time: Double
    public var value: Value
    public var easing: EasingCurve

    public init(id: UUID = UUID(), time: Double, value: Value, easing: EasingCurve = EasingCurve()) {
        self.id = id
        self.time = time
        self.value = value
        self.easing = easing
    }
}

public struct HSLRangeShift: Codable, Equatable, Hashable, Sendable {
    public var hueShift: Double
    public var saturationScale: Double
    public var lightnessOffset: Double

    public init(hueShift: Double = 0, saturationScale: Double = 1, lightnessOffset: Double = 0) {
        self.hueShift = hueShift
        self.saturationScale = saturationScale
        self.lightnessOffset = lightnessOffset
    }
}

public struct CurvePoint: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public enum ColorSpaceTransformPreset: String, Codable, CaseIterable, Sendable, Identifiable {
    case none
    case appleLogToRec709
    case sLog3ToRec709
    case vLogToRec709
    case rec709ToACESFilmic

    public var id: String { rawValue }
    public var localizationKey: String { "cst.\(rawValue)" }
}

public enum ExportBitDepth: String, Codable, CaseIterable, Sendable, Identifiable {
    case bit8
    case bit16

    public var id: String { rawValue }
}

public enum ExportColorProfile: String, Codable, CaseIterable, Sendable, Identifiable {
    case displayP3
    case sRGB
    case cmyk

    public var id: String { rawValue }
}

public struct ColorAdjustments: Codable, Equatable, Hashable, Sendable {
    public var exposure: Double
    public var contrast: Double
    public var highlights: Double
    public var shadows: Double
    public var temperature: Double
    public var tint: Double
    public var saturation: Double
    public var vibrance: Double
    public var hslShifts: [String: HSLRangeShift]
    public var levelsBlack: Double
    public var levelsGamma: Double
    public var levelsWhite: Double
    public var toneCurvePoints: [CurvePoint]
    public var colorBalanceShadowTint: ColorRGBA
    public var colorBalanceMidtoneTint: ColorRGBA
    public var colorBalanceHighlightTint: ColorRGBA
    public var lutAssetID: UUID?
    public var lutIntensity: Double
    public var colorSpaceTransform: ColorSpaceTransformPreset

    public init(
        exposure: Double = 0,
        contrast: Double = 1,
        highlights: Double = 0,
        shadows: Double = 0,
        temperature: Double = 0,
        tint: Double = 0,
        saturation: Double = 1,
        vibrance: Double = 0,
        hslShifts: [String: HSLRangeShift] = [:],
        levelsBlack: Double = 0,
        levelsGamma: Double = 1,
        levelsWhite: Double = 1,
        toneCurvePoints: [CurvePoint] = [CurvePoint(x: 0, y: 0), CurvePoint(x: 0.5, y: 0.5), CurvePoint(x: 1, y: 1)],
        colorBalanceShadowTint: ColorRGBA = .clear,
        colorBalanceMidtoneTint: ColorRGBA = .clear,
        colorBalanceHighlightTint: ColorRGBA = .clear,
        lutAssetID: UUID? = nil,
        lutIntensity: Double = 1,
        colorSpaceTransform: ColorSpaceTransformPreset = .none
    ) {
        self.exposure = exposure
        self.contrast = contrast
        self.highlights = highlights
        self.shadows = shadows
        self.temperature = temperature
        self.tint = tint
        self.saturation = saturation
        self.vibrance = vibrance
        self.hslShifts = hslShifts
        self.levelsBlack = levelsBlack
        self.levelsGamma = levelsGamma
        self.levelsWhite = levelsWhite
        self.toneCurvePoints = toneCurvePoints
        self.colorBalanceShadowTint = colorBalanceShadowTint
        self.colorBalanceMidtoneTint = colorBalanceMidtoneTint
        self.colorBalanceHighlightTint = colorBalanceHighlightTint
        self.lutAssetID = lutAssetID
        self.lutIntensity = lutIntensity
        self.colorSpaceTransform = colorSpaceTransform
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        exposure = try c.decodeIfPresent(Double.self, forKey: .exposure) ?? 0
        contrast = try c.decodeIfPresent(Double.self, forKey: .contrast) ?? 1
        highlights = try c.decodeIfPresent(Double.self, forKey: .highlights) ?? 0
        shadows = try c.decodeIfPresent(Double.self, forKey: .shadows) ?? 0
        temperature = try c.decodeIfPresent(Double.self, forKey: .temperature) ?? 0
        tint = try c.decodeIfPresent(Double.self, forKey: .tint) ?? 0
        saturation = try c.decodeIfPresent(Double.self, forKey: .saturation) ?? 1
        vibrance = try c.decodeIfPresent(Double.self, forKey: .vibrance) ?? 0
        hslShifts = try c.decodeIfPresent([String: HSLRangeShift].self, forKey: .hslShifts) ?? [:]
        levelsBlack = try c.decodeIfPresent(Double.self, forKey: .levelsBlack) ?? 0
        levelsGamma = try c.decodeIfPresent(Double.self, forKey: .levelsGamma) ?? 1
        levelsWhite = try c.decodeIfPresent(Double.self, forKey: .levelsWhite) ?? 1
        toneCurvePoints = try c.decodeIfPresent([CurvePoint].self, forKey: .toneCurvePoints)
            ?? [CurvePoint(x: 0, y: 0), CurvePoint(x: 0.5, y: 0.5), CurvePoint(x: 1, y: 1)]
        colorBalanceShadowTint = try c.decodeIfPresent(ColorRGBA.self, forKey: .colorBalanceShadowTint) ?? .clear
        colorBalanceMidtoneTint = try c.decodeIfPresent(ColorRGBA.self, forKey: .colorBalanceMidtoneTint) ?? .clear
        colorBalanceHighlightTint = try c.decodeIfPresent(ColorRGBA.self, forKey: .colorBalanceHighlightTint) ?? .clear
        lutAssetID = try c.decodeIfPresent(UUID.self, forKey: .lutAssetID)
        lutIntensity = try c.decodeIfPresent(Double.self, forKey: .lutIntensity) ?? 1
        colorSpaceTransform = try c.decodeIfPresent(ColorSpaceTransformPreset.self, forKey: .colorSpaceTransform) ?? .none
    }

    public static let neutral = ColorAdjustments()

    public var isNeutral: Bool {
        self == .neutral
    }
}

public struct RAWDevelopSettings: Codable, Equatable, Hashable, Sendable {
    public var exposureEV: Double
    public var temperature: Double
    public var tint: Double
    public var shadowBoost: Double
    public var highlightRecovery: Double
    public var luminanceNoiseReduction: Double
    public var colorNoiseReduction: Double
    public var sharpness: Double

    public init(
        exposureEV: Double = 0,
        temperature: Double = 5500,
        tint: Double = 0,
        shadowBoost: Double = 0.25,
        highlightRecovery: Double = 0.2,
        luminanceNoiseReduction: Double = 0.1,
        colorNoiseReduction: Double = 0.2,
        sharpness: Double = 0.35
    ) {
        self.exposureEV = exposureEV
        self.temperature = temperature
        self.tint = tint
        self.shadowBoost = shadowBoost
        self.highlightRecovery = highlightRecovery
        self.luminanceNoiseReduction = luminanceNoiseReduction
        self.colorNoiseReduction = colorNoiseReduction
        self.sharpness = sharpness
    }
}

public enum EffectParamValue: Codable, Equatable, Hashable, Sendable {
    case number(Double)
    case bool(Bool)
    case color(ColorRGBA)
    case text(String)

    public var doubleValue: Double {
        if case .number(let v) = self { return v }
        return 0
    }

    public var boolValue: Bool {
        if case .bool(let v) = self { return v }
        return false
    }

    public var colorValue: ColorRGBA {
        if case .color(let c) = self { return c }
        return .white
    }

    public var textValue: String {
        if case .text(let s) = self { return s }
        return ""
    }
}

public struct EffectInstance: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var effectID: String
    public var displayNameKey: String
    public var isEnabled: Bool
    public var parameters: [String: EffectParamValue]

    public init(
        id: UUID = UUID(),
        effectID: String,
        displayNameKey: String,
        isEnabled: Bool = true,
        parameters: [String: EffectParamValue] = [:]
    ) {
        self.id = id
        self.effectID = effectID
        self.displayNameKey = displayNameKey
        self.isEnabled = isEnabled
        self.parameters = parameters
    }
}

public enum MaskKind: String, Codable, CaseIterable, Sendable {
    case none
    case rectangle
    case ellipse
    case linearGradient
    case radialGradient
    case brush
    case polygon

    public var localizationKey: String { "mask.\(rawValue)" }
}

public enum PaintStrokeMode: String, Codable, CaseIterable, Sendable {
    case brush
    case eraser
    case cloneStamp
    case spotHeal
    case dodge
    case burn
}

public struct BrushStrokePoint: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var radius: Double
    public var pressure: Double

    public init(x: Double, y: Double, radius: Double = 24, pressure: Double = 1.0) {
        self.x = x
        self.y = y
        self.radius = radius
        self.pressure = pressure
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        x = try c.decode(Double.self, forKey: .x)
        y = try c.decode(Double.self, forKey: .y)
        radius = try c.decodeIfPresent(Double.self, forKey: .radius) ?? 24
        pressure = try c.decodeIfPresent(Double.self, forKey: .pressure) ?? 1.0
    }
}

public struct PaintStroke: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var points: [BrushStrokePoint]
    public var color: ColorRGBA
    public var size: Double
    public var hardness: Double
    public var opacity: Double
    public var isEraser: Bool
    public var mode: PaintStrokeMode
    public var sourceOffsetX: Double
    public var sourceOffsetY: Double

    public init(
        id: UUID = UUID(),
        points: [BrushStrokePoint] = [],
        color: ColorRGBA = .white,
        size: Double = 28,
        hardness: Double = 0.7,
        opacity: Double = 1.0,
        isEraser: Bool = false,
        mode: PaintStrokeMode? = nil,
        sourceOffsetX: Double = 0,
        sourceOffsetY: Double = 0
    ) {
        self.id = id
        self.points = points
        self.color = color
        self.size = size
        self.hardness = hardness
        self.opacity = opacity
        let resolvedMode = mode ?? (isEraser ? .eraser : .brush)
        self.mode = resolvedMode
        self.isEraser = isEraser || resolvedMode == .eraser
        self.sourceOffsetX = sourceOffsetX
        self.sourceOffsetY = sourceOffsetY
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        points = try c.decodeIfPresent([BrushStrokePoint].self, forKey: .points) ?? []
        color = try c.decodeIfPresent(ColorRGBA.self, forKey: .color) ?? .white
        size = try c.decodeIfPresent(Double.self, forKey: .size) ?? 28
        hardness = try c.decodeIfPresent(Double.self, forKey: .hardness) ?? 0.7
        opacity = try c.decodeIfPresent(Double.self, forKey: .opacity) ?? 1.0
        let decodedEraser = try c.decodeIfPresent(Bool.self, forKey: .isEraser) ?? false
        let decodedMode = try c.decodeIfPresent(PaintStrokeMode.self, forKey: .mode) ?? (decodedEraser ? .eraser : .brush)
        isEraser = decodedEraser || decodedMode == .eraser
        mode = decodedMode
        sourceOffsetX = try c.decodeIfPresent(Double.self, forKey: .sourceOffsetX) ?? 0
        sourceOffsetY = try c.decodeIfPresent(Double.self, forKey: .sourceOffsetY) ?? 0
    }
}

public struct MaskSpec: Codable, Equatable, Hashable, Sendable {
    public var kind: MaskKind
    public var inverted: Bool
    public var feather: Double
    public var bounds: Rect2D
    public var brushPoints: [BrushStrokePoint]
    public var polygonPoints: [CurvePoint]

    public init(
        kind: MaskKind = .none,
        inverted: Bool = false,
        feather: Double = 12,
        bounds: Rect2D = Rect2D(x: 0.15, y: 0.15, width: 0.7, height: 0.7),
        brushPoints: [BrushStrokePoint] = [],
        polygonPoints: [CurvePoint] = []
    ) {
        self.kind = kind
        self.inverted = inverted
        self.feather = feather
        self.bounds = bounds
        self.brushPoints = brushPoints
        self.polygonPoints = polygonPoints
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decodeIfPresent(MaskKind.self, forKey: .kind) ?? .none
        inverted = try c.decodeIfPresent(Bool.self, forKey: .inverted) ?? false
        feather = try c.decodeIfPresent(Double.self, forKey: .feather) ?? 12
        bounds = try c.decodeIfPresent(Rect2D.self, forKey: .bounds) ?? Rect2D(x: 0.15, y: 0.15, width: 0.7, height: 0.7)
        brushPoints = try c.decodeIfPresent([BrushStrokePoint].self, forKey: .brushPoints) ?? []
        polygonPoints = try c.decodeIfPresent([CurvePoint].self, forKey: .polygonPoints) ?? []
    }
}
