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

    private final class SequentialReaderSession {
        let asset: AVURLAsset
        let videoTrack: AVAssetTrack
        let preferredTransform: CGAffineTransform
        var reader: AVAssetReader
        var output: AVAssetReaderTrackOutput
        var lastDeliveredTime: Double

        init?(url: URL, initialStart: Double) {
            let asset = AVURLAsset(url: url)
            let sem = DispatchSemaphore(value: 0)
            nonisolated(unsafe) var foundTrack: AVAssetTrack?
            nonisolated(unsafe) var loadedTransform: CGAffineTransform = .identity
            Task.detached {
                let tracks = try? await asset.loadTracks(withMediaType: .video)
                foundTrack = tracks?.first
                if let t = foundTrack {
                    loadedTransform = (try? await t.load(.preferredTransform)) ?? .identity
                }
                sem.signal()
            }
            sem.wait()

            guard let track = foundTrack else { return nil }
            self.asset = asset
            self.videoTrack = track
            self.preferredTransform = loadedTransform
            self.lastDeliveredTime = -1000
            guard let pair = Self.makeReader(asset: asset, track: track, startSeconds: initialStart) else {
                return nil
            }
            self.reader = pair.0
            self.output = pair.1
        }

        static func makeReader(asset: AVURLAsset, track: AVAssetTrack, startSeconds: Double) -> (AVAssetReader, AVAssetReaderTrackOutput)? {
            guard let reader = try? AVAssetReader(asset: asset) else { return nil }
            reader.timeRange = CMTimeRange(
                start: CMTime(seconds: max(0, startSeconds), preferredTimescale: 600),
                duration: .positiveInfinity
            )
            let settings: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
            ]
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
            output.alwaysCopiesSampleData = false
            guard reader.canAdd(output) else { return nil }
            reader.add(output)
            guard reader.startReading() else { return nil }
            return (reader, output)
        }

        func reset(to startSeconds: Double) -> Bool {
            reader.cancelReading()
            guard let pair = Self.makeReader(asset: asset, track: videoTrack, startSeconds: startSeconds) else {
                return false
            }
            reader = pair.0
            output = pair.1
            lastDeliveredTime = -1000
            return true
        }
    }

    private let frameCache = NSCache<NSString, CachedFrame>()
    private var generators: [URL: AVAssetImageGenerator] = [:]
    private var readerSessions: [URL: SequentialReaderSession] = [:]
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
        let clamped = max(0, seconds)
        let quantized = Int((clamped * 30.0).rounded())
        let key = "\(url.path)#\(quantized)" as NSString
        if let hit = frameCache.object(forKey: key) {
            return hit.image
        }

        if let ci = decodeFrameViaAssetReader(url: url, targetSeconds: clamped) {
            frameCache.setObject(CachedFrame(image: ci), forKey: key)
            return ci
        }

        let generator = imageGenerator(for: url)
        let targetTime = CMTime(seconds: clamped, preferredTimescale: 600)
        var actualTime = CMTime.zero
        guard let cgImg = try? generator.copyCGImage(at: targetTime, actualTime: &actualTime) else {
            return nil
        }
        let ci = CIImage(cgImage: cgImg)
        frameCache.setObject(CachedFrame(image: ci), forKey: key)
        return ci
    }

    /// Decodes a burst of up to `maxFrames` sequential frames using hardware `AVAssetReader`.
    public func sequentialDecodeBurst(url: URL, from startSeconds: Double = 0, maxFrames: Int = 10) -> [CIImage] {
        guard let session = SequentialReaderSession(url: url, initialStart: max(0, startSeconds)) else {
            return []
        }
        var frames: [CIImage] = []
        let limit = max(1, maxFrames)
        while frames.count < limit, let sample = session.output.copyNextSampleBuffer() {
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sample) else { continue }
            let pts = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample))
            let ci = makeCIImage(from: pixelBuffer, preferredTransform: session.preferredTransform)
            let q = Int((max(0, pts) * 30.0).rounded())
            frameCache.setObject(CachedFrame(image: ci), forKey: "\(url.path)#\(q)" as NSString)
            frames.append(ci)
        }
        session.reader.cancelReading()
        return frames
    }

    private func decodeFrameViaAssetReader(url: URL, targetSeconds: Double) -> CIImage? {
        lock.lock()
        defer { lock.unlock() }

        let session: SequentialReaderSession
        if let existing = readerSessions[url] {
            session = existing
        } else {
            guard let created = SequentialReaderSession(url: url, initialStart: max(0, targetSeconds - 0.04)) else {
                return nil
            }
            readerSessions[url] = created
            session = created
        }

        let delta = targetSeconds - session.lastDeliveredTime
        if delta < -0.04 || delta > 0.65 || session.reader.status != .reading {
            guard session.reset(to: max(0, targetSeconds - 0.04)) else {
                readerSessions.removeValue(forKey: url)
                return nil
            }
        }

        var latestImage: CIImage?
        for _ in 0..<24 {
            guard let sample = session.output.copyNextSampleBuffer() else { break }
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sample) else { continue }
            let pts = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample))
            let ci = makeCIImage(from: pixelBuffer, preferredTransform: session.preferredTransform)
            session.lastDeliveredTime = pts
            let q = Int((max(0, pts) * 30.0).rounded())
            frameCache.setObject(CachedFrame(image: ci), forKey: "\(url.path)#\(q)" as NSString)
            latestImage = ci
            if pts >= targetSeconds - 0.025 {
                return ci
            }
        }
        return latestImage
    }

    private func makeCIImage(from pixelBuffer: CVPixelBuffer, preferredTransform: CGAffineTransform) -> CIImage {
        var ci = CIImage(cvPixelBuffer: pixelBuffer)
        if !preferredTransform.isIdentity {
            ci = ci.transformed(by: preferredTransform)
        }
        let ext = ci.extent
        if abs(ext.minX) > 0.5 || abs(ext.minY) > 0.5 {
            ci = ci.transformed(by: CGAffineTransform(translationX: -ext.minX, y: -ext.minY))
        }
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
