@preconcurrency import AVFoundation
@preconcurrency import CoreImage
import CoreMedia
import Foundation
import ImageIO
import LumaAudio
import LumaCore
import LumaRender
import UniformTypeIdentifiers

public enum VideoExportCodec: String, CaseIterable, Sendable, Identifiable {
    case h264
    case hevc
    case proRes422
    case proRes4444
    case animatedGIF
    case pngSequence
    case fcpxml
    case edl

    public var id: String { rawValue }

    public var fileExtension: String {
        switch self {
        case .h264, .hevc: return "mp4"
        case .proRes422, .proRes4444: return "mov"
        case .animatedGIF: return "gif"
        case .pngSequence: return "frames"
        case .fcpxml: return "fcpxml"
        case .edl: return "edl"
        }
    }

    public var avFileType: AVFileType {
        switch self {
        case .proRes422, .proRes4444: return .mov
        default: return .mp4
        }
    }

    public var avCodec: AVVideoCodecType {
        switch self {
        case .hevc: return .hevc
        case .proRes422: return .proRes422
        case .proRes4444: return .proRes4444
        default: return .h264
        }
    }
}

public enum VideoExporterError: Error, LocalizedError, Sendable {
    case writerSetupFailed(String)
    case pixelBufferFailed

    public var errorDescription: String? {
        switch self {
        case .writerSetupFailed(let msg): return "Video export setup failed: \(msg)"
        case .pixelBufferFailed: return "Failed to allocate pixel buffer"
        }
    }
}

public final class VideoExporter: @unchecked Sendable {
    private let compositor: TimelineCompositor
    private let renderEngine: RenderEngine

    public init(compositor: TimelineCompositor = TimelineCompositor(), renderEngine: RenderEngine = .shared) {
        self.compositor = compositor
        self.renderEngine = renderEngine
    }

    public func exportVideo(
        document: VideoDocument,
        project: LumaProject?,
        packageURL: URL?,
        codec: VideoExportCodec,
        to destinationURL: URL,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws {
        try Task.checkCancellation()
        if codec == .fcpxml {
            try FCPXMLExporter.export(document: document, to: destinationURL)
            progress?(1.0)
            return
        }
        if codec == .edl {
            try EDLExporter.export(document: document, to: destinationURL)
            progress?(1.0)
            return
        }
        if codec == .animatedGIF {
            try exportAnimatedGIF(document: document, project: project, packageURL: packageURL, to: destinationURL, progress: progress)
            return
        }
        if codec == .pngSequence {
            try exportPNGSequence(document: document, project: project, packageURL: packageURL, toDirectory: destinationURL, progress: progress)
            return
        }

        try Task.checkCancellation()

        let fm = FileManager.default
        if fm.fileExists(atPath: destinationURL.path) {
            try fm.removeItem(at: destinationURL)
        }

        let writer = try AVAssetWriter(outputURL: destinationURL, fileType: codec.avFileType)
        let width = max(16, document.width)
        let height = max(16, document.height)
        let fps = max(12.0, min(120.0, document.fps))

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: codec.avCodec,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ]
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = false

        let pixelAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: videoInput,
            sourcePixelBufferAttributes: pixelAttrs
        )

        guard writer.canAdd(videoInput) else {
            throw VideoExporterError.writerSetupFailed("Cannot add video input")
        }
        writer.add(videoInput)

        // Mix audio from timeline audio tracks (including nested AudioDocuments and audio assets)
        let sampleRate = 48000.0
        let duration = max(0.5, document.durationSeconds)
        let mixedAudio = mixTimelineAudio(document: document, project: project, packageURL: packageURL, sampleRate: sampleRate, duration: duration)
        let hasAudio = mixedAudio.hasContent

        var audioInput: AVAssetWriterInput?
        if hasAudio {
            let audioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 192_000
            ]
            let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            aInput.expectsMediaDataInRealTime = false
            if writer.canAdd(aInput) {
                writer.add(aInput)
                audioInput = aInput
            }
        }

        guard writer.startWriting() else {
            throw VideoExporterError.writerSetupFailed(writer.error?.localizedDescription ?? "Unknown writer error")
        }
        writer.startSession(atSourceTime: .zero)

        let totalFrames = max(1, Int((duration * fps).rounded()))
        let timescale = CMTimeScale(600)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

        var audioFormatDesc: CMAudioFormatDescription?
        if audioInput != nil {
            var asbd = AudioStreamBasicDescription(
                mSampleRate: sampleRate,
                mFormatID: kAudioFormatLinearPCM,
                mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                mBytesPerPacket: 8,
                mFramesPerPacket: 1,
                mBytesPerFrame: 8,
                mChannelsPerFrame: 2,
                mBitsPerChannel: 32,
                mReserved: 0
            )
            CMAudioFormatDescriptionCreate(
                allocator: kCFAllocatorDefault,
                asbd: &asbd,
                layoutSize: 0,
                layout: nil,
                magicCookieSize: 0,
                magicCookie: nil,
                extensions: nil,
                formatDescriptionOut: &audioFormatDesc
            )
        }

        // Feed video and audio on dedicated queues using Apple's requestMediaDataWhenReady pattern
        let group = DispatchGroup()
        let videoQueue = DispatchQueue(label: "dev.lumaforge.videoExport")
        let audioQueue = DispatchQueue(label: "dev.lumaforge.audioExport")
        let errorLock = NSLock()
        nonisolated(unsafe) var exportError: Error?
        @Sendable func recordError(_ err: Error) {
            errorLock.withLock {
                if exportError == nil { exportError = err }
            }
        }
        nonisolated(unsafe) let wRef = writer
        nonisolated(unsafe) let vRef = videoInput
        nonisolated(unsafe) let adRef = adaptor
        nonisolated(unsafe) let aRef = audioInput
        let fmtRef = audioFormatDesc

        let cancelledLock = NSLock()
        nonisolated(unsafe) var isCancelled = false
        let checkCancelled: @Sendable () -> Bool = { cancelledLock.withLock { isCancelled } }

        nonisolated(unsafe) var frameIdx = 0
        nonisolated(unsafe) var videoDone = false
        group.enter()
        vRef.requestMediaDataWhenReady(on: videoQueue) {
            while vRef.isReadyForMoreMediaData && !videoDone {
                if Task.isCancelled || checkCancelled() {
                    recordError(CancellationError())
                    videoDone = true
                    vRef.markAsFinished()
                    group.leave()
                    return
                }
                if wRef.status != .writing {
                    recordError(wRef.error ?? VideoExporterError.writerSetupFailed("Writer status \(wRef.status.rawValue)"))
                    videoDone = true
                    vRef.markAsFinished()
                    group.leave()
                    return
                }
                if frameIdx >= totalFrames {
                    videoDone = true
                    vRef.markAsFinished()
                    group.leave()
                    return
                }
                autoreleasepool {
                    let currentIdx = frameIdx
                    frameIdx += 1
                    let t = Double(currentIdx) / fps
                    let ciImage = self.compositor.renderFrame(document: document, project: project, packageURL: packageURL, at: t)

                    var pbOut: CVPixelBuffer?
                    guard let pool = adRef.pixelBufferPool else {
                        recordError(VideoExporterError.pixelBufferFailed)
                        videoDone = true
                        vRef.markAsFinished()
                        group.leave()
                        return
                    }
                    CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pbOut)
                    guard let pixelBuffer = pbOut else {
                        recordError(VideoExporterError.pixelBufferFailed)
                        videoDone = true
                        vRef.markAsFinished()
                        group.leave()
                        return
                    }

                    self.renderEngine.ciContext.render(
                        ciImage,
                        to: pixelBuffer,
                        bounds: CGRect(x: 0, y: 0, width: width, height: height),
                        colorSpace: colorSpace
                    )
                    let pts = CMTime(seconds: t, preferredTimescale: timescale)
                    if !adRef.append(pixelBuffer, withPresentationTime: pts) {
                        recordError(wRef.error ?? VideoExporterError.writerSetupFailed("Failed appending video frame \(currentIdx)"))
                        videoDone = true
                        vRef.markAsFinished()
                        group.leave()
                        return
                    }
                    if currentIdx % 5 == 0 {
                        progress?(Double(currentIdx) / Double(totalFrames) * 0.9)
                    }
                }
            }
        }

        if let aInput = aRef, let fmt = fmtRef {
            nonisolated(unsafe) let audioWriterInput = aInput
            let totalAudioFrames = mixedAudio.left.count
            nonisolated(unsafe) var audioOffset = 0
            nonisolated(unsafe) var audioDone = false
            group.enter()
            audioWriterInput.requestMediaDataWhenReady(on: audioQueue) {
                while audioWriterInput.isReadyForMoreMediaData && !audioDone {
                    if wRef.status != .writing {
                        audioDone = true
                        audioWriterInput.markAsFinished()
                        group.leave()
                        return
                    }
                    if audioOffset >= totalAudioFrames {
                        audioDone = true
                        audioWriterInput.markAsFinished()
                        group.leave()
                        return
                    }
                    autoreleasepool {
                        let count = min(4096, totalAudioFrames - audioOffset)
                        let ok = self.appendAudioChunk(
                            left: mixedAudio.left,
                            right: mixedAudio.right,
                            offset: audioOffset,
                            count: count,
                            sampleRate: sampleRate,
                            formatDesc: fmt,
                            to: audioWriterInput
                        )
                        if !ok {
                            recordError(wRef.error ?? VideoExporterError.writerSetupFailed("Failed appending audio at \(audioOffset)"))
                            audioDone = true
                            audioWriterInput.markAsFinished()
                            group.leave()
                            return
                        }
                        audioOffset += count
                    }
                }
            }
        }

        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                group.notify(queue: DispatchQueue.global(qos: .userInitiated)) {
                    continuation.resume()
                }
            }
        } onCancel: {
            cancelledLock.withLock { isCancelled = true }
            wRef.cancelWriting()
        }

        if Task.isCancelled || checkCancelled() {
            writer.cancelWriting()
            try? fm.removeItem(at: destinationURL)
            throw CancellationError()
        }

        let capturedError = errorLock.withLock { exportError }
        if let capturedError {
            writer.cancelWriting()
            if capturedError is CancellationError {
                try? fm.removeItem(at: destinationURL)
            }
            throw capturedError
        }

        await withCheckedContinuation { continuation in
            writer.finishWriting {
                continuation.resume()
            }
        }

        if writer.status == .failed, let err = writer.error {
            throw err
        }
        progress?(1.0)
    }

    private func mixTimelineAudio(
        document: VideoDocument,
        project: LumaProject?,
        packageURL: URL?,
        sampleRate: Double,
        duration: Double
    ) -> (left: [Float], right: [Float], hasContent: Bool) {
        let totalFrames = max(1, Int(ceil(duration * sampleRate)))
        var outL = [Float](repeating: 0, count: totalFrames)
        var outR = [Float](repeating: 0, count: totalFrames)
        var hasContent = false
        let store = ProjectPackageStore()

        for track in document.tracks where !track.isMuted {
            for clip in track.clips {
                let startIdx = max(0, Int(clip.startTime * sampleRate))
                let clipFrames = Int(clip.duration * sampleRate)

                switch clip.sourceKind {
                case .audioDocument(let docID):
                    guard let audioDoc = project?.audioDocument(id: docID) else { continue }
                    let rendered = AudioOfflineMixer.renderOfflineMix(document: audioDoc, project: project, packageURL: packageURL)
                    let gain = Float(pow(10.0, clip.audioGainDB / 20.0))
                    hasContent = true
                    for i in 0..<clipFrames {
                        let dst = startIdx + i
                        if dst >= totalFrames || i >= rendered.left.count { break }
                        outL[dst] += rendered.left[i] * gain
                        outR[dst] += rendered.right[i] * gain
                    }

                case .audioAsset(let assetID), .videoAsset(let assetID):
                    guard let project, let pkgURL = packageURL, let entry = project.asset(id: assetID) else { continue }
                    let url = store.resolveAssetURL(entry, in: pkgURL)
                    guard let samples = AudioOfflineMixer.readStereoSamples(from: url, targetSampleRate: sampleRate) else { continue }
                    let trimIdx = max(0, Int(clip.trimIn * sampleRate))
                    let gain = Float(pow(10.0, clip.audioGainDB / 20.0))
                    hasContent = true
                    for i in 0..<clipFrames {
                        let dst = startIdx + i
                        let src = trimIdx + i
                        if dst >= totalFrames || src >= samples.left.count { break }
                        outL[dst] += samples.left[src] * gain
                        outR[dst] += samples.right[src] * gain
                    }

                default:
                    break
                }
            }
        }
        return (outL, outR, hasContent)
    }

    @discardableResult
    private func appendAudioChunk(
        left: [Float],
        right: [Float],
        offset: Int,
        count: Int,
        sampleRate: Double,
        formatDesc fmt: CMAudioFormatDescription,
        to input: AVAssetWriterInput
    ) -> Bool {
        guard count > 0 else { return true }
        var interleaved = [Float](repeating: 0, count: count * 2)
        for i in 0..<count {
            interleaved[i * 2] = max(-0.99, min(0.99, left[offset + i]))
            interleaved[i * 2 + 1] = max(-0.99, min(0.99, right[offset + i]))
        }

        let byteCount = interleaved.count * MemoryLayout<Float>.size
        var blockBuffer: CMBlockBuffer?
        let bbStatus = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: byteCount,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: byteCount,
            flags: kCMBlockBufferAssureMemoryNowFlag,
            blockBufferOut: &blockBuffer
        )
        guard bbStatus == noErr, let bb = blockBuffer else { return false }

        interleaved.withUnsafeBytes { ptr in
            if let base = ptr.baseAddress {
                CMBlockBufferReplaceDataBytes(with: base, blockBuffer: bb, offsetIntoDestination: 0, dataLength: byteCount)
            }
        }
        let pts = CMTime(value: CMTimeValue(offset), timescale: CMTimeScale(sampleRate))
        var sampleBuffer: CMSampleBuffer?
        let sbStatus = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault,
            dataBuffer: bb,
            formatDescription: fmt,
            sampleCount: count,
            presentationTimeStamp: pts,
            packetDescriptions: nil,
            sampleBufferOut: &sampleBuffer
        )
        guard sbStatus == noErr, let sb = sampleBuffer else { return false }
        return input.append(sb)
    }

    private func exportAnimatedGIF(
        document: VideoDocument,
        project: LumaProject?,
        packageURL: URL?,
        to destinationURL: URL,
        progress: (@Sendable (Double) -> Void)?
    ) throws {
        let gifFPS = 10.0
        let duration = max(0.4, min(15.0, document.durationSeconds))
        let count = max(1, Int((duration * gifFPS).rounded()))
        guard let dest = CGImageDestinationCreateWithURL(destinationURL as CFURL, UTType.gif.identifier as CFString, count, nil) else {
            throw VideoExporterError.writerSetupFailed("Could not create GIF destination")
        }
        let fileProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
        ]
        CGImageDestinationSetProperties(dest, fileProps as CFDictionary)
        let frameProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1.0 / gifFPS]
        ]
        for idx in 0..<count {
            autoreleasepool {
                let t = Double(idx) / gifFPS
                if let cg = compositor.renderCGFrame(document: document, project: project, packageURL: packageURL, at: t) {
                    CGImageDestinationAddImage(dest, cg, frameProps as CFDictionary)
                }
            }
            progress?(Double(idx + 1) / Double(count))
        }
        guard CGImageDestinationFinalize(dest) else {
            throw VideoExporterError.writerSetupFailed("Failed finalizing GIF")
        }
    }

    private func exportPNGSequence(
        document: VideoDocument,
        project: LumaProject?,
        packageURL: URL?,
        toDirectory dirURL: URL,
        progress: (@Sendable (Double) -> Void)?
    ) throws {
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        let fps = max(12.0, min(60.0, document.fps))
        let count = max(1, Int((document.durationSeconds * fps).rounded()))
        for idx in 0..<count {
            autoreleasepool {
                let t = Double(idx) / fps
                if let cg = compositor.renderCGFrame(document: document, project: project, packageURL: packageURL, at: t) {
                    let frameURL = dirURL.appendingPathComponent(String(format: "frame_%05d.png", idx))
                    if let dest = CGImageDestinationCreateWithURL(frameURL as CFURL, UTType.png.identifier as CFString, 1, nil) {
                        CGImageDestinationAddImage(dest, cg, nil)
                        CGImageDestinationFinalize(dest)
                    }
                }
            }
            progress?(Double(idx + 1) / Double(count))
        }
    }
}
