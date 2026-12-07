@preconcurrency import CoreImage
import Foundation
@preconcurrency import Vision

public enum VisionCutoutEngine {
    /// Generates a foreground subject cutout mask on macOS 14+ using Apple Vision.
    public static func generateSubjectCutout(from image: CIImage, context: CIContext) -> CIImage? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(ciImage: image, options: [:])
        do {
            try handler.perform([request])
            guard let observation = request.results?.first else { return nil }
            let maskBuffer = try observation.generateScaledMaskForImage(
                forInstances: observation.allInstances,
                from: handler
            )
            let maskImage = CIImage(cvPixelBuffer: maskBuffer)
            return image.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: CIImage.empty(),
                kCIInputMaskImageKey: maskImage
            ]).cropped(to: image.extent)
        } catch {
            return nil
        }
    }
}
