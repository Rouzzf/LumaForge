@preconcurrency import CoreImage
import Foundation
import LumaCore

public final class VideoPlaybackPipeline: @unchecked Sendable {
    private final class CachedCompositeFrame: NSObject {
        let image: CIImage
        init(image: CIImage) { self.image = image }
    }

    private let compositor: TimelineCompositor
    private let frameCache = NSCache<NSString, CachedCompositeFrame>()
    private var prefetchTask: Task<Void, Never>?

    public init(compositor: TimelineCompositor = TimelineCompositor()) {
        self.compositor = compositor
        self.frameCache.countLimit = 180
    }

    public func invalidateCache() {
        prefetchTask?.cancel()
        prefetchTask = nil
        frameCache.removeAllObjects()
    }

    public func frame(
        document: VideoDocument,
        project: LumaProject?,
        packageURL: URL?,
        at time: Double,
        useProxyMedia: Bool = false
    ) -> CIImage {
        let fps = max(12.0, min(60.0, document.fps))
        let quantizedIdx = Int((max(0, time) * fps).rounded())
        let key = "\(document.id.uuidString)#\(quantizedIdx)#\(useProxyMedia ? 1 : 0)" as NSString

        if let cached = frameCache.object(forKey: key) {
            return cached.image
        }

        let quantizedTime = Double(quantizedIdx) / fps
        let rendered = compositor.renderFrame(
            document: document,
            project: project,
            packageURL: packageURL,
            at: quantizedTime,
            useProxyMedia: useProxyMedia
        )
        frameCache.setObject(CachedCompositeFrame(image: rendered), forKey: key)
        return rendered
    }

    /// Asynchronously pre-renders upcoming frames ahead of the playhead so playback stays smooth.
    public func prefetchAhead(
        document: VideoDocument,
        project: LumaProject?,
        packageURL: URL?,
        from startTime: Double,
        frameCount: Int = 12,
        useProxyMedia: Bool = false
    ) {
        prefetchTask?.cancel()
        let fps = max(12.0, min(60.0, document.fps))
        let docDuration = document.durationSeconds
        prefetchTask = Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            for offset in 1...max(1, frameCount) {
                if Task.isCancelled { return }
                let t = startTime + Double(offset) / fps
                if t > docDuration { return }
                _ = self.frame(document: document, project: project, packageURL: packageURL, at: t, useProxyMedia: useProxyMedia)
            }
        }
    }
}
