@preconcurrency import AVFoundation
@preconcurrency import CoreImage
import CoreMedia
import Foundation

public struct ProbedVideoInfo: Sendable {
    public let durationSeconds: Double
    public let width: Int
    public let height: Int
    public let fps: Double
    public let hasAudio: Bool

    public init(durationSeconds: Double, width: Int, height: Int, fps: Double, hasAudio: Bool) {
        self.durationSeconds = durationSeconds
        self.width = width
        self.height = height
        self.fps = fps
        self.hasAudio = hasAudio
    }
}

public enum FFmpegDetector {
    public static func findFFmpegURL() -> URL? {
        if let bundled = Bundle.main.url(forResource: "ffmpeg", withExtension: nil) {
            return bundled
        }
        let candidates = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/usr/bin/ffmpeg"]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }
}

public enum FFmpegBridge {
    /// If the input is MKV/MXF/WebM/AVI and `ffmpeg` is present, remuxes/transcodes to a native .mp4 for AVFoundation.
    public static func remuxToMP4IfNeeded(sourceURL: URL) -> URL {
        let nonNativeExts = Set(["mkv", "mxf", "webm", "avi", "flv", "ts"])
        guard nonNativeExts.contains(sourceURL.pathExtension.lowercased()),
              let ffmpegURL = FFmpegDetector.findFFmpegURL() else {
            return sourceURL
        }
        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("luma-remux-\(UUID().uuidString).mp4")
        let proc = Process()
        proc.executableURL = ffmpegURL
        proc.arguments = ["-y", "-i", sourceURL.path, "-c:v", "copy", "-c:a", "aac", outURL.path]
        do {
            try proc.run()
            proc.waitUntilExit()
            if proc.terminationStatus == 0 && FileManager.default.fileExists(atPath: outURL.path) {
                return outURL
            }
        } catch {
            // Fall through to original URL
        }
        return sourceURL
    }
}

public final class VideoMediaStore: @unchecked Sendable {
    public static let shared = VideoMediaStore()

    private final class CachedFrame: NSObject {
        let image: CIImage
        init(image: CIImage) { self.image = image }
    }

    private let frameCache = NSCache<NSString, CachedFrame>()
    private var generators: [URL: AVAssetImageGenerator] = [:]
    private let lock = NSLock()

    public init() {
        frameCache.countLimit = 120
    }

    public func probe(url: URL) async -> ProbedVideoInfo {
        let asset = AVURLAsset(url: url)
        let duration = (try? await asset.load(.duration)) ?? .zero
        let videoTracks = (try? await asset.loadTracks(withMediaType: .video)) ?? []
        let audioTracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []

        var width = 1920
        var height = 1080
        var fps = 30.0
        if let vTrack = videoTracks.first {
            if let size = try? await vTrack.load(.naturalSize) {
                width = max(1, Int(abs(size.width)))
                height = max(1, Int(abs(size.height)))
            }
            if let rate = try? await vTrack.load(.nominalFrameRate), rate > 0 {
                fps = Double(rate)
            }
        }
        return ProbedVideoInfo(
            durationSeconds: max(0.5, CMTimeGetSeconds(duration)),
            width: width,
            height: height,
            fps: fps,
            hasAudio: !audioTracks.isEmpty
        )
    }

    public func frameImage(url: URL, atSeconds seconds: Double) -> CIImage? {
        let quantized = Int((max(0, seconds) * 30.0).rounded())
        let key = "\(url.path)#\(quantized)" as NSString
        if let hit = frameCache.object(forKey: key) {
            return hit.image
        }

        let generator = imageGenerator(for: url)
        let targetTime = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        var actualTime = CMTime.zero
        guard let cgImg = try? generator.copyCGImage(at: targetTime, actualTime: &actualTime) else {
            return nil
        }
        let ci = CIImage(cgImage: cgImg)
        frameCache.setObject(CachedFrame(image: ci), forKey: key)
        return ci
    }

    /// Generates an evenly spaced array of thumbnail images for timeline filmstrips.
    public func generateThumbnails(url: URL, count: Int = 8, maxHeight: CGFloat = 44) async -> [CGImage] {
        let info = await probe(url: url)
        let asset = AVURLAsset(url: url)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: maxHeight * 2.2, height: maxHeight)
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.25, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 0.25, preferredTimescale: 600)

        let total = max(1, count)
        var images: [CGImage] = []
        for i in 0..<total {
            let t = info.durationSeconds * (Double(i) + 0.5) / Double(total)
            var actual = CMTime.zero
            if let cg = try? gen.copyCGImage(at: CMTime(seconds: t, preferredTimescale: 600), actualTime: &actual) {
                images.append(cg)
            }
        }
        return images
    }

    private func imageGenerator(for url: URL) -> AVAssetImageGenerator {
        lock.lock()
        defer { lock.unlock() }
        if let existing = generators[url] {
            return existing
        }
        let asset = AVURLAsset(url: url)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.04, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 0.04, preferredTimescale: 600)
        generators[url] = gen
        return gen
    }
}
