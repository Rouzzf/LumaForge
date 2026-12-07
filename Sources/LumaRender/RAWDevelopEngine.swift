@preconcurrency import CoreImage
import Foundation
import LumaCore

public enum RAWDevelopEngine {
    public static func loadAndDevelop(url: URL, settings: RAWDevelopSettings) -> CIImage? {
        guard let rawFilter = CIRAWFilter(imageURL: url) else {
            return CIImage(contentsOf: url)
        }
        rawFilter.exposure = Float(settings.exposureEV)
        rawFilter.neutralTemperature = Float(settings.temperature)
        rawFilter.neutralTint = Float(settings.tint)
        rawFilter.shadowBias = Float(settings.shadowBoost)
        rawFilter.luminanceNoiseReductionAmount = Float(settings.luminanceNoiseReduction)
        rawFilter.colorNoiseReductionAmount = Float(settings.colorNoiseReduction)
        rawFilter.sharpnessAmount = Float(settings.sharpness)

        guard var image = rawFilter.outputImage else { return nil }
        if settings.highlightRecovery > 0.001 || settings.shadowBoost > 0.001 {
            image = image.applyingFilter("CIHighlightShadowAdjust", parameters: [
                "inputHighlightAmount": max(0.0, 1.0 - settings.highlightRecovery * 0.65),
                "inputShadowAmount": settings.shadowBoost * 0.5
            ])
        }
        return image
    }
}
