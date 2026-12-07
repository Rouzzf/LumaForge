@preconcurrency import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import LumaCore

public struct EffectParameterSchema: Sendable, Hashable, Identifiable {
    public var id: String { key }
    public let key: String
    public let defaultValue: Double
    public let minValue: Double
    public let maxValue: Double

    public init(key: String, defaultValue: Double, minValue: Double, maxValue: Double) {
        self.key = key
        self.defaultValue = defaultValue
        self.minValue = minValue
        self.maxValue = maxValue
    }
}

public enum EffectCategory: String, CaseIterable, Sendable {
    case blurSharpen
    case lightStyle
    case keying
    case lensDistort
    case layerStyle
    case plugin
}

public struct VisualEffectDescriptor: Sendable, Identifiable, Hashable {
    public let id: String
    public let nameKey: String
    public let category: EffectCategory
    public let parameters: [EffectParameterSchema]

    public init(id: String, nameKey: String, category: EffectCategory, parameters: [EffectParameterSchema]) {
        self.id = id
        self.nameKey = nameKey
        self.category = category
        self.parameters = parameters
    }

    public func makeDefaultInstance() -> EffectInstance {
        var params: [String: EffectParamValue] = [:]
        for p in parameters {
            params[p.key] = .number(p.defaultValue)
        }
        return EffectInstance(effectID: id, displayNameKey: nameKey, isEnabled: true, parameters: params)
    }
}

public struct TransitionDescriptor: Sendable, Identifiable, Hashable {
    public let id: String
    public let nameKey: String

    public init(id: String, nameKey: String) {
        self.id = id
        self.nameKey = nameKey
    }
}

public enum EffectCatalog {
    /// 30 Built-in GPU Visual Effects
    public static let builtInEffects: [VisualEffectDescriptor] = [
        // 1. Blur & Sharpen (6)
        VisualEffectDescriptor(id: "gaussianBlur", nameKey: "effect.gaussianBlur", category: .blurSharpen, parameters: [
            EffectParameterSchema(key: "radius", defaultValue: 12, minValue: 0, maxValue: 80)
        ]),
        VisualEffectDescriptor(id: "motionBlur", nameKey: "effect.motionBlur", category: .blurSharpen, parameters: [
            EffectParameterSchema(key: "radius", defaultValue: 16, minValue: 0, maxValue: 60),
            EffectParameterSchema(key: "angle", defaultValue: 0, minValue: 0, maxValue: 360)
        ]),
        VisualEffectDescriptor(id: "radialBlur", nameKey: "effect.radialBlur", category: .blurSharpen, parameters: [
            EffectParameterSchema(key: "amount", defaultValue: 14, minValue: 0, maxValue: 50)
        ]),
        VisualEffectDescriptor(id: "bokehBlur", nameKey: "effect.bokehBlur", category: .blurSharpen, parameters: [
            EffectParameterSchema(key: "radius", defaultValue: 10, minValue: 0, maxValue: 40)
        ]),
        VisualEffectDescriptor(id: "sharpen", nameKey: "effect.sharpen", category: .blurSharpen, parameters: [
            EffectParameterSchema(key: "intensity", defaultValue: 0.6, minValue: 0, maxValue: 2.5),
            EffectParameterSchema(key: "radius", defaultValue: 2.0, minValue: 0.4, maxValue: 10)
        ]),
        VisualEffectDescriptor(id: "noiseReduction", nameKey: "effect.noiseReduction", category: .blurSharpen, parameters: [
            EffectParameterSchema(key: "noiseLevel", defaultValue: 0.03, minValue: 0, maxValue: 0.15),
            EffectParameterSchema(key: "sharpness", defaultValue: 0.4, minValue: 0, maxValue: 2)
        ]),

        // 2. Light & Style (8)
        VisualEffectDescriptor(id: "vignette", nameKey: "effect.vignette", category: .lightStyle, parameters: [
            EffectParameterSchema(key: "intensity", defaultValue: 1.0, minValue: 0, maxValue: 3.0),
            EffectParameterSchema(key: "radius", defaultValue: 1.4, minValue: 0.2, maxValue: 3.0)
        ]),
        VisualEffectDescriptor(id: "filmGrain", nameKey: "effect.filmGrain", category: .lightStyle, parameters: [
            EffectParameterSchema(key: "amount", defaultValue: 0.18, minValue: 0, maxValue: 0.6)
        ]),
        VisualEffectDescriptor(id: "bloom", nameKey: "effect.bloom", category: .lightStyle, parameters: [
            EffectParameterSchema(key: "intensity", defaultValue: 0.65, minValue: 0, maxValue: 2.0),
            EffectParameterSchema(key: "radius", defaultValue: 16, minValue: 1, maxValue: 60)
        ]),
        VisualEffectDescriptor(id: "halation", nameKey: "effect.halation", category: .lightStyle, parameters: [
            EffectParameterSchema(key: "intensity", defaultValue: 0.45, minValue: 0, maxValue: 1.5),
            EffectParameterSchema(key: "radius", defaultValue: 20, minValue: 2, maxValue: 60)
        ]),
        VisualEffectDescriptor(id: "rgbSplit", nameKey: "effect.rgbSplit", category: .lightStyle, parameters: [
            EffectParameterSchema(key: "offset", defaultValue: 8, minValue: 0, maxValue: 40)
        ]),
        VisualEffectDescriptor(id: "glitch", nameKey: "effect.glitch", category: .lightStyle, parameters: [
            EffectParameterSchema(key: "amount", defaultValue: 0.35, minValue: 0, maxValue: 1.0)
        ]),
        VisualEffectDescriptor(id: "pixellate", nameKey: "effect.pixellate", category: .lightStyle, parameters: [
            EffectParameterSchema(key: "scale", defaultValue: 18, minValue: 2, maxValue: 80)
        ]),
        VisualEffectDescriptor(id: "gradientMap", nameKey: "effect.gradientMap", category: .lightStyle, parameters: [
            EffectParameterSchema(key: "mix", defaultValue: 0.8, minValue: 0, maxValue: 1)
        ]),

        // 3. Keying & Composite (4)
        VisualEffectDescriptor(id: "chromaKey", nameKey: "effect.chromaKey", category: .keying, parameters: [
            EffectParameterSchema(key: "hueCenter", defaultValue: 0.33, minValue: 0, maxValue: 1),
            EffectParameterSchema(key: "tolerance", defaultValue: 0.14, minValue: 0.02, maxValue: 0.4)
        ]),
        VisualEffectDescriptor(id: "lumaKey", nameKey: "effect.lumaKey", category: .keying, parameters: [
            EffectParameterSchema(key: "threshold", defaultValue: 0.15, minValue: 0, maxValue: 1)
        ]),
        VisualEffectDescriptor(id: "despill", nameKey: "effect.despill", category: .keying, parameters: [
            EffectParameterSchema(key: "strength", defaultValue: 0.6, minValue: 0, maxValue: 1)
        ]),
        VisualEffectDescriptor(id: "edgeFeather", nameKey: "effect.edgeFeather", category: .keying, parameters: [
            EffectParameterSchema(key: "radius", defaultValue: 6, minValue: 0, maxValue: 30)
        ]),

        // 4. Lens & Distortion (5)
        VisualEffectDescriptor(id: "lensDistortion", nameKey: "effect.lensDistortion", category: .lensDistort, parameters: [
            EffectParameterSchema(key: "strength", defaultValue: 0.25, minValue: -1.0, maxValue: 1.0)
        ]),
        VisualEffectDescriptor(id: "fisheye", nameKey: "effect.fisheye", category: .lensDistort, parameters: [
            EffectParameterSchema(key: "scale", defaultValue: 0.45, minValue: -1.0, maxValue: 1.0)
        ]),
        VisualEffectDescriptor(id: "ripple", nameKey: "effect.ripple", category: .lensDistort, parameters: [
            EffectParameterSchema(key: "radius", defaultValue: 240, minValue: 20, maxValue: 600),
            EffectParameterSchema(key: "scale", defaultValue: 30, minValue: 1, maxValue: 100)
        ]),
        VisualEffectDescriptor(id: "perspectiveTilt", nameKey: "effect.perspectiveTilt", category: .lensDistort, parameters: [
            EffectParameterSchema(key: "tilt", defaultValue: 0.12, minValue: -0.45, maxValue: 0.45)
        ]),
        VisualEffectDescriptor(id: "mirror", nameKey: "effect.mirror", category: .lensDistort, parameters: [
            EffectParameterSchema(key: "angle", defaultValue: 0, minValue: 0, maxValue: 360)
        ]),

        // 5. Layer Styles (7)
        VisualEffectDescriptor(id: "dropShadow", nameKey: "effect.dropShadow", category: .layerStyle, parameters: [
            EffectParameterSchema(key: "radius", defaultValue: 18, minValue: 0, maxValue: 60),
            EffectParameterSchema(key: "opacity", defaultValue: 0.65, minValue: 0, maxValue: 1),
            EffectParameterSchema(key: "offsetY", defaultValue: -10, minValue: -60, maxValue: 60)
        ]),
        VisualEffectDescriptor(id: "innerShadow", nameKey: "effect.innerShadow", category: .layerStyle, parameters: [
            EffectParameterSchema(key: "radius", defaultValue: 10, minValue: 0, maxValue: 40),
            EffectParameterSchema(key: "opacity", defaultValue: 0.5, minValue: 0, maxValue: 1)
        ]),
        VisualEffectDescriptor(id: "outerGlow", nameKey: "effect.outerGlow", category: .layerStyle, parameters: [
            EffectParameterSchema(key: "radius", defaultValue: 20, minValue: 1, maxValue: 60),
            EffectParameterSchema(key: "opacity", defaultValue: 0.75, minValue: 0, maxValue: 1)
        ]),
        VisualEffectDescriptor(id: "innerGlow", nameKey: "effect.innerGlow", category: .layerStyle, parameters: [
            EffectParameterSchema(key: "radius", defaultValue: 14, minValue: 1, maxValue: 50),
            EffectParameterSchema(key: "opacity", defaultValue: 0.55, minValue: 0, maxValue: 1)
        ]),
        VisualEffectDescriptor(id: "strokeOutline", nameKey: "effect.strokeOutline", category: .layerStyle, parameters: [
            EffectParameterSchema(key: "width", defaultValue: 6, minValue: 1, maxValue: 30)
        ]),
        VisualEffectDescriptor(id: "colorOverlay", nameKey: "effect.colorOverlay", category: .layerStyle, parameters: [
            EffectParameterSchema(key: "opacity", defaultValue: 0.45, minValue: 0, maxValue: 1)
        ]),
        VisualEffectDescriptor(id: "gradientOverlay", nameKey: "effect.gradientOverlay", category: .layerStyle, parameters: [
            EffectParameterSchema(key: "opacity", defaultValue: 0.5, minValue: 0, maxValue: 1)
        ])
    ]

    /// 15 Built-in GPU Video Transitions
    public static let builtInTransitions: [TransitionDescriptor] = [
        TransitionDescriptor(id: "crossDissolve", nameKey: "transition.crossDissolve"),
        TransitionDescriptor(id: "flashBlack", nameKey: "transition.flashBlack"),
        TransitionDescriptor(id: "flashWhite", nameKey: "transition.flashWhite"),
        TransitionDescriptor(id: "slideLeft", nameKey: "transition.slideLeft"),
        TransitionDescriptor(id: "slideRight", nameKey: "transition.slideRight"),
        TransitionDescriptor(id: "slideUp", nameKey: "transition.slideUp"),
        TransitionDescriptor(id: "slideDown", nameKey: "transition.slideDown"),
        TransitionDescriptor(id: "pushZoom", nameKey: "transition.pushZoom"),
        TransitionDescriptor(id: "zoomBlur", nameKey: "transition.zoomBlur"),
        TransitionDescriptor(id: "spinBlur", nameKey: "transition.spinBlur"),
        TransitionDescriptor(id: "glowFlash", nameKey: "transition.glowFlash"),
        TransitionDescriptor(id: "glitchCut", nameKey: "transition.glitchCut"),
        TransitionDescriptor(id: "blinds", nameKey: "transition.blinds"),
        TransitionDescriptor(id: "linearWipe", nameKey: "transition.linearWipe"),
        TransitionDescriptor(id: "circleIris", nameKey: "transition.circleIris")
    ]

    public static func descriptor(for id: String) -> VisualEffectDescriptor? {
        builtInEffects.first { $0.id == id }
    }

    public static func applyBuiltInEffect(
        _ instance: EffectInstance,
        to image: CIImage,
        canvasExtent: CGRect,
        time: Double = 0
    ) -> CIImage {
        let extent = image.extent.isInfinite ? canvasExtent : image.extent
        let center = CIVector(x: extent.midX, y: extent.midY)

        func num(_ key: String, fallback: Double) -> Double {
            instance.parameters[key]?.doubleValue ?? fallback
        }

        switch instance.effectID {
        case "gaussianBlur":
            let r = num("radius", fallback: 12)
            return image.clampedToExtent().applyingGaussianBlur(sigma: r).cropped(to: extent)

        case "motionBlur":
            let filter = CIFilter.motionBlur()
            filter.inputImage = image.clampedToExtent()
            filter.radius = Float(num("radius", fallback: 16))
            filter.angle = Float(num("angle", fallback: 0) * .pi / 180.0)
            return filter.outputImage?.cropped(to: extent) ?? image

        case "radialBlur":
            let filter = CIFilter.zoomBlur()
            filter.inputImage = image.clampedToExtent()
            filter.center = CGPoint(x: extent.midX, y: extent.midY)
            filter.amount = Float(num("amount", fallback: 14))
            return filter.outputImage?.cropped(to: extent) ?? image

        case "bokehBlur":
            let filter = CIFilter.discBlur()
            filter.inputImage = image.clampedToExtent()
            filter.radius = Float(num("radius", fallback: 10))
            return filter.outputImage?.cropped(to: extent) ?? image

        case "sharpen":
            let filter = CIFilter.unsharpMask()
            filter.inputImage = image.clampedToExtent()
            filter.intensity = Float(num("intensity", fallback: 0.6))
            filter.radius = Float(num("radius", fallback: 2.0))
            return filter.outputImage?.cropped(to: extent) ?? image

        case "noiseReduction":
            let filter = CIFilter.noiseReduction()
            filter.inputImage = image.clampedToExtent()
            filter.noiseLevel = Float(num("noiseLevel", fallback: 0.03))
            filter.sharpness = Float(num("sharpness", fallback: 0.4))
            return filter.outputImage?.cropped(to: extent) ?? image

        case "vignette":
            let filter = CIFilter.vignette()
            filter.inputImage = image
            filter.intensity = Float(num("intensity", fallback: 1.0))
            filter.radius = Float(num("radius", fallback: 1.4))
            return filter.outputImage?.cropped(to: extent) ?? image

        case "filmGrain":
            let amount = num("amount", fallback: 0.18)
            guard let noise = CIFilter.randomGenerator().outputImage?.cropped(to: extent) else { return image }
            let mono = noise.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0.33, y: 0.33, z: 0.33, w: 0),
                "inputGVector": CIVector(x: 0.33, y: 0.33, z: 0.33, w: 0),
                "inputBVector": CIVector(x: 0.33, y: 0.33, z: 0.33, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: amount * 0.45)
            ])
            return mono.applyingFilter("CISoftLightBlendMode", parameters: [kCIInputBackgroundImageKey: image]).cropped(to: extent)

        case "bloom":
            let filter = CIFilter.bloom()
            filter.inputImage = image.clampedToExtent()
            filter.intensity = Float(num("intensity", fallback: 0.65))
            filter.radius = Float(num("radius", fallback: 16))
            return filter.outputImage?.cropped(to: extent) ?? image

        case "halation":
            let intensity = num("intensity", fallback: 0.45)
            let radius = num("radius", fallback: 20)
            let warmGlow = image.clampedToExtent()
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: 1.2 * intensity, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: 0.38 * intensity, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: 0.12 * intensity, w: 0),
                    "inputBiasVector": CIVector(x: -0.35, y: -0.35, z: -0.35, w: 0)
                ])
                .applyingGaussianBlur(sigma: radius)
                .cropped(to: extent)
            return warmGlow.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: image]).cropped(to: extent)

        case "rgbSplit":
            let offset = num("offset", fallback: 8)
            let rImg = image.transformed(by: CGAffineTransform(translationX: offset, y: 0))
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0)
                ]).cropped(to: extent)
            let gImg = image.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0)
            ]).cropped(to: extent)
            let bImg = image.transformed(by: CGAffineTransform(translationX: -offset, y: 0))
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0)
                ]).cropped(to: extent)
            let rg = rImg.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: gImg])
            return bImg.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: rg]).cropped(to: extent)

        case "glitch":
            let amt = num("amount", fallback: 0.35)
            let shift = amt * 24.0 * sin(time * 18.0 + 1.2)
            let shifted = image.transformed(by: CGAffineTransform(translationX: shift, y: 0)).cropped(to: extent)
            return applyBuiltInEffect(
                EffectInstance(effectID: "rgbSplit", displayNameKey: "", parameters: ["offset": .number(amt * 18)]),
                to: shifted,
                canvasExtent: canvasExtent,
                time: time
            )

        case "pixellate":
            let filter = CIFilter.pixellate()
            filter.inputImage = image.clampedToExtent()
            filter.scale = Float(num("scale", fallback: 18))
            filter.center = CGPoint(x: extent.midX, y: extent.midY)
            return filter.outputImage?.cropped(to: extent) ?? image

        case "gradientMap":
            let mix = num("mix", fallback: 0.8)
            let mono = image.applyingFilter("CIPhotoEffectMono")
            let mapped = mono.applyingFilter("CIFalseColor", parameters: [
                "inputColor0": CIColor(red: 0.08, green: 0.12, blue: 0.34, alpha: 1),
                "inputColor1": CIColor(red: 1.0, green: 0.62, blue: 0.25, alpha: 1)
            ])
            return blend(overlay: mapped, over: image, alpha: mix, extent: extent)

        case "chromaKey":
            // Desaturate green-dominant pixels into transparency via ColorMatrix alpha subtraction approximation
            let tolerance = num("tolerance", fallback: 0.14)
            let thresh = max(0.05, 1.0 - tolerance * 2.0)
            return image.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 1, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: thresh, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 1, w: 0),
                "inputAVector": CIVector(x: 0.45, y: -1.1, z: 0.45, w: 1.0)
            ]).cropped(to: extent)

        case "lumaKey":
            let threshold = num("threshold", fallback: 0.15)
            return image.applyingFilter("CIColorMatrix", parameters: [
                "inputAVector": CIVector(x: 0.33, y: 0.59, z: 0.11, w: 0),
                "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: -threshold)
            ]).cropped(to: extent)

        case "despill":
            let strength = num("strength", fallback: 0.6)
            return image.applyingFilter("CIColorMatrix", parameters: [
                "inputGVector": CIVector(x: 0.2 * strength, y: 1.0 - 0.35 * strength, z: 0.15 * strength, w: 0)
            ]).cropped(to: extent)

        case "edgeFeather":
            let radius = num("radius", fallback: 6)
            return image.applyingGaussianBlur(sigma: radius * 0.35).cropped(to: extent)

        case "lensDistortion":
            let strength = num("strength", fallback: 0.25)
            let f = CIFilter.bumpDistortion()
            f.inputImage = image.clampedToExtent()
            f.center = CGPoint(x: extent.midX, y: extent.midY)
            f.radius = Float(max(extent.width, extent.height) * 0.65)
            f.scale = Float(strength)
            return f.outputImage?.cropped(to: extent) ?? image

        case "fisheye":
            let f = CIFilter.bumpDistortion()
            f.inputImage = image.clampedToExtent()
            f.center = CGPoint(x: extent.midX, y: extent.midY)
            f.radius = Float(min(extent.width, extent.height) * 0.5)
            f.scale = Float(num("scale", fallback: 0.45))
            return f.outputImage?.cropped(to: extent) ?? image

        case "ripple":
            return image.clampedToExtent().applyingFilter("CIBumpDistortionLinear", parameters: [
                kCIInputCenterKey: center,
                kCIInputRadiusKey: num("radius", fallback: 240),
                kCIInputScaleKey: num("scale", fallback: 30) * 0.015
            ]).cropped(to: extent)

        case "perspectiveTilt":
            let tilt = num("tilt", fallback: 0.12) * extent.width * 0.25
            return image.applyingFilter("CIPerspectiveTransform", parameters: [
                "inputTopLeft": CIVector(x: extent.minX + tilt, y: extent.maxY),
                "inputTopRight": CIVector(x: extent.maxX - tilt, y: extent.maxY),
                "inputBottomRight": CIVector(x: extent.maxX, y: extent.minY),
                "inputBottomLeft": CIVector(x: extent.minX, y: extent.minY)
            ]).cropped(to: extent)

        case "mirror":
            let angle = num("angle", fallback: 0) * .pi / 180.0
            return image.clampedToExtent().applyingFilter("CIKaleidoscope", parameters: [
                "inputCount": 2,
                kCIInputCenterKey: center,
                kCIInputAngleKey: angle
            ]).cropped(to: extent)

        case "dropShadow":
            let radius = num("radius", fallback: 18)
            let opacity = num("opacity", fallback: 0.65)
            let offsetY = num("offsetY", fallback: -10)
            let shadow = image.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: opacity)
            ])
            .transformed(by: CGAffineTransform(translationX: 0, y: offsetY))
            .applyingGaussianBlur(sigma: radius * 0.5)
            return image.composited(over: shadow)

        case "innerShadow":
            let opacity = num("opacity", fallback: 0.5)
            let vignette = image.applyingFilter("CIVignette", parameters: [
                kCIInputIntensityKey: opacity * 1.4,
                kCIInputRadiusKey: 1.0
            ])
            return vignette.cropped(to: extent)

        case "outerGlow":
            let radius = num("radius", fallback: 20)
            let opacity = num("opacity", fallback: 0.75)
            let glow = image.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0.35, y: 0.35, z: 0.35, w: 0),
                "inputGVector": CIVector(x: 0.5, y: 0.5, z: 0.5, w: 0),
                "inputBVector": CIVector(x: 0.9, y: 0.9, z: 0.9, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: opacity)
            ]).applyingGaussianBlur(sigma: radius * 0.6)
            return image.composited(over: glow)

        case "innerGlow":
            let opacity = num("opacity", fallback: 0.55)
            let f = CIFilter.bloom()
            f.inputImage = image.clampedToExtent()
            f.intensity = Float(opacity)
            f.radius = Float(num("radius", fallback: 14))
            return f.outputImage?.cropped(to: extent) ?? image

        case "strokeOutline":
            let width = num("width", fallback: 6)
            let outline = image.applyingFilter("CIMorphologyMaximum", parameters: [
                kCIInputRadiusKey: width
            ]).applyingFilter("CIColorMatrix", parameters: [
                "inputBiasVector": CIVector(x: 1, y: 1, z: 1, w: 0)
            ])
            return image.composited(over: outline)

        case "colorOverlay":
            let opacity = num("opacity", fallback: 0.45)
            let tint = CIImage(color: CIColor(red: 0.25, green: 0.58, blue: 1.0, alpha: opacity)).cropped(to: extent)
            let masked = tint.applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: image])
            return masked.composited(over: image)

        case "gradientOverlay":
            let opacity = num("opacity", fallback: 0.5)
            let grad = CIFilter.linearGradient()
            grad.point0 = CGPoint(x: extent.minX, y: extent.maxY)
            grad.point1 = CGPoint(x: extent.maxX, y: extent.minY)
            grad.color0 = CIColor(red: 0.22, green: 0.56, blue: 1.0, alpha: opacity)
            grad.color1 = CIColor(red: 0.72, green: 0.26, blue: 0.96, alpha: opacity)
            guard let gImg = grad.outputImage?.cropped(to: extent) else { return image }
            let masked = gImg.applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: image])
            return masked.composited(over: image)

        default:
            return image
        }
    }

    public static func applyTransition(
        id: String,
        progress p: Double,
        incoming: CIImage,
        outgoing: CIImage?,
        extent: CGRect
    ) -> CIImage {
        let t = max(0, min(1, p))
        let base = outgoing ?? CIImage(color: .black).cropped(to: extent)

        switch id {
        case "crossDissolve":
            return blend(overlay: incoming, over: base, alpha: t, extent: extent)

        case "flashBlack":
            if t < 0.5 {
                return blend(overlay: CIImage(color: .black).cropped(to: extent), over: base, alpha: t * 2, extent: extent)
            } else {
                return blend(overlay: incoming, over: CIImage(color: .black).cropped(to: extent), alpha: (t - 0.5) * 2, extent: extent)
            }

        case "flashWhite", "glowFlash":
            if t < 0.5 {
                return blend(overlay: CIImage(color: .white).cropped(to: extent), over: base, alpha: t * 2, extent: extent)
            } else {
                return blend(overlay: incoming, over: CIImage(color: .white).cropped(to: extent), alpha: (t - 0.5) * 2, extent: extent)
            }

        case "slideLeft":
            let dx = (1.0 - t) * extent.width
            return incoming.transformed(by: CGAffineTransform(translationX: dx, y: 0)).composited(over: base).cropped(to: extent)

        case "slideRight":
            let dx = -(1.0 - t) * extent.width
            return incoming.transformed(by: CGAffineTransform(translationX: dx, y: 0)).composited(over: base).cropped(to: extent)

        case "slideUp":
            let dy = -(1.0 - t) * extent.height
            return incoming.transformed(by: CGAffineTransform(translationX: 0, y: dy)).composited(over: base).cropped(to: extent)

        case "slideDown":
            let dy = (1.0 - t) * extent.height
            return incoming.transformed(by: CGAffineTransform(translationX: 0, y: dy)).composited(over: base).cropped(to: extent)

        case "pushZoom", "zoomBlur":
            let scale = 0.85 + 0.15 * t
            let cx = extent.midX
            let cy = extent.midY
            let tf = CGAffineTransform(translationX: cx, y: cy)
                .scaledBy(x: scale, y: scale)
                .translatedBy(x: -cx, y: -cy)
            let blurred = incoming.transformed(by: tf)
                .clampedToExtent()
                .applyingGaussianBlur(sigma: (1.0 - t) * 18.0)
                .cropped(to: extent)
            return blend(overlay: blurred, over: base, alpha: t, extent: extent)

        case "spinBlur":
            let angle = (1.0 - t) * 0.45
            let cx = extent.midX
            let cy = extent.midY
            let tf = CGAffineTransform(translationX: cx, y: cy)
                .rotated(by: angle)
                .translatedBy(x: -cx, y: -cy)
            let spun = incoming.transformed(by: tf).cropped(to: extent)
            return blend(overlay: spun, over: base, alpha: t, extent: extent)

        case "glitchCut":
            let offset = (1.0 - t) * 35.0
            let split = applyBuiltInEffect(
                EffectInstance(effectID: "rgbSplit", displayNameKey: "", parameters: ["offset": .number(offset)]),
                to: incoming,
                canvasExtent: extent
            )
            return blend(overlay: split, over: base, alpha: t, extent: extent)

        case "blinds":
            let f = CIFilter.barsSwipeTransition()
            f.inputImage = base
            f.targetImage = incoming
            f.time = Float(t)
            f.width = 48
            return f.outputImage?.cropped(to: extent) ?? incoming

        case "linearWipe":
            let cropRect = CGRect(x: extent.minX, y: extent.minY, width: extent.width * t, height: extent.height)
            return incoming.cropped(to: cropRect).composited(over: base).cropped(to: extent)

        case "circleIris":
            let maxR = hypot(extent.width, extent.height) * 0.55
            let mask = CIFilter.radialGradient()
            mask.center = CGPoint(x: extent.midX, y: extent.midY)
            mask.radius0 = Float(maxR * t * 0.92)
            mask.radius1 = Float(maxR * t + 2.0)
            mask.color0 = .white
            mask.color1 = .clear
            guard let maskImg = mask.outputImage?.cropped(to: extent) else { return incoming }
            return incoming.applyingFilter("CIBlendWithAlphaMask", parameters: [
                kCIInputBackgroundImageKey: base,
                kCIInputMaskImageKey: maskImg
            ]).cropped(to: extent)

        default:
            return blend(overlay: incoming, over: base, alpha: t, extent: extent)
        }
    }

    private static func blend(overlay: CIImage, over base: CIImage, alpha: Double, extent: CGRect) -> CIImage {
        let faded = overlay.applyingFilter("CIColorMatrix", parameters: [
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: max(0, min(1, alpha)))
        ])
        return faded.composited(over: base).cropped(to: extent)
    }
}
