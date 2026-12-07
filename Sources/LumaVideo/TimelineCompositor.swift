@preconcurrency import CoreImage
import Foundation
import LumaCore
import LumaRender

public final class TimelineCompositor: @unchecked Sendable {
    private let renderEngine: RenderEngine
    private let mediaStore: VideoMediaStore

    public init(renderEngine: RenderEngine = .shared, mediaStore: VideoMediaStore = .shared) {
        self.renderEngine = renderEngine
        self.mediaStore = mediaStore
    }

    public func renderFrame(
        document: VideoDocument,
        project: LumaProject?,
        packageURL: URL?,
        at time: Double,
        useProxyMedia: Bool = false
    ) -> CIImage {
        let extent = CGRect(x: 0, y: 0, width: max(2, document.width), height: max(2, document.height))
        let bg = document.backgroundColor
        var composite = CIImage(color: CIColor(red: bg.r, green: bg.g, blue: bg.b, alpha: bg.a)).cropped(to: extent)

        for track in document.tracks where !track.isHidden {
            if track.kind == .audio || track.kind == .midi { continue }

            let activeClips = track.clips.filter { time >= $0.startTime && time < ($0.startTime + $0.duration) }
            for clip in activeClips {
                if case .adjustment = clip.sourceKind {
                    composite = renderEngine.applyColorAdjustments(clip.colorAdjustments, to: composite, project: project, packageURL: packageURL)
                    for fx in clip.effects where fx.isEnabled {
                        composite = renderEngine.applyEffect(fx, to: composite, canvasExtent: extent, time: time)
                    }
                    continue
                }

                guard var clipImg = renderClipSource(
                    clip,
                    extent: extent,
                    project: project,
                    packageURL: packageURL,
                    timelineTime: time,
                    useProxyMedia: useProxyMedia
                ) else { continue }

                if !clip.colorAdjustments.isNeutral {
                    clipImg = renderEngine.applyColorAdjustments(clip.colorAdjustments, to: clipImg, project: project, packageURL: packageURL)
                }

                for fx in clip.effects where fx.isEnabled {
                    clipImg = renderEngine.applyEffect(fx, to: clipImg, canvasExtent: extent, time: time)
                }

                let localTime = time - clip.startTime
                let animatedTransform = clip.keyframes.evaluatedTransform(base: clip.transform, at: localTime)
                let animatedOpacity = clip.keyframes.evaluatedOpacity(base: clip.opacity, at: localTime)

                var fadeEnvelope = 1.0
                if clip.fadeIn > 0.005 && localTime < clip.fadeIn {
                    fadeEnvelope *= max(0.0, min(1.0, localTime / clip.fadeIn))
                }
                if clip.fadeOut > 0.005 && localTime > (clip.duration - clip.fadeOut) {
                    fadeEnvelope *= max(0.0, min(1.0, (clip.duration - localTime) / clip.fadeOut))
                }
                let finalOpacity = animatedOpacity * fadeEnvelope

                clipImg = renderEngine.applyTransform(animatedTransform, to: clipImg, canvasExtent: extent)

                if finalOpacity < 0.999 {
                    clipImg = clipImg.applyingFilter("CIColorMatrix", parameters: [
                        "inputAVector": CIVector(x: 0, y: 0, z: 0, w: max(0, finalOpacity))
                    ])
                }

                if let transIn = clip.transitionIn, transIn.duration > 0.01, localTime < transIn.duration {
                    let progress = localTime / transIn.duration
                    composite = EffectCatalog.applyTransition(
                        id: transIn.transitionID,
                        progress: progress,
                        incoming: clipImg,
                        outgoing: composite,
                        extent: extent
                    )
                } else if let transOut = clip.transitionOut, transOut.duration > 0.01, localTime > (clip.duration - transOut.duration) {
                    let remaining = clip.duration - localTime
                    let progress = max(0, min(1, remaining / transOut.duration))
                    composite = EffectCatalog.applyTransition(
                        id: transOut.transitionID,
                        progress: progress,
                        incoming: clipImg,
                        outgoing: composite,
                        extent: extent
                    )
                } else {
                    composite = renderEngine.compositeLayer(clipImg, over: composite, blendMode: clip.blendMode, extent: extent)
                }
            }
        }

        // Render active subtitle cues
        if let activeSub = document.subtitles.first(where: { time >= $0.startTime && time <= $0.endTime }) {
            var style = document.subtitleStyle
            style.text = activeSub.text
            if let subImg = renderEngine.renderText(style, canvasExtent: extent) {
                let lowered = subImg.transformed(by: CGAffineTransform(translationX: 0, y: -extent.height * 0.36))
                composite = lowered.composited(over: composite).cropped(to: extent)
            }
        }

        return composite.cropped(to: extent)
    }

    public func renderCGFrame(
        document: VideoDocument,
        project: LumaProject?,
        packageURL: URL?,
        at time: Double,
        useProxyMedia: Bool = false
    ) -> CGImage? {
        let ci = renderFrame(document: document, project: project, packageURL: packageURL, at: time, useProxyMedia: useProxyMedia)
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return renderEngine.ciContext.createCGImage(ci, from: ci.extent, format: .RGBA8, colorSpace: cs)
    }

    private func renderClipSource(
        _ clip: VideoClip,
        extent: CGRect,
        project: LumaProject?,
        packageURL: URL?,
        timelineTime: Double,
        useProxyMedia: Bool
    ) -> CIImage? {
        let localTime = max(0, timelineTime - clip.startTime)
        let effectiveLocal = clip.isReversed ? max(0, clip.duration - localTime) : localTime
        let sourceTime = clip.trimIn + ClipSpeedMath.sourceTime(
            forLocalTime: effectiveLocal,
            baseSpeed: clip.speed,
            speedRamp: clip.speedRamp
        )

        switch clip.sourceKind {
        case .videoAsset(let assetID):
            guard let project, let pkgURL = packageURL, let entry = project.asset(id: assetID) else { return nil }
            let url = ProxyMediaManager.shared.resolvePlaybackURL(
                assetID: assetID,
                entry: entry,
                in: pkgURL,
                preferProxy: useProxyMedia
            )
            guard let frame = mediaStore.frameImage(url: url, atSeconds: sourceTime) else { return nil }
            return fitToCanvas(frame, extent: extent)

        case .imageDocument(let docID):
            guard let imgDoc = project?.imageDocument(id: docID) else { return nil }
            let rendered = renderEngine.render(document: imgDoc, project: project, packageURL: packageURL, time: timelineTime)
            return fitToCanvas(rendered, extent: extent)

        case .textTitle(let style):
            return renderEngine.renderText(style, canvasExtent: extent)

        case .model3D(let spec):
            let assetURL = spec.assetID.flatMap { id -> URL? in
                guard let project, let pkgURL = packageURL, let entry = project.asset(id: id) else { return nil }
                return ProjectPackageStore().resolveAssetURL(entry, in: pkgURL)
            }
            return renderEngine.scene3DRenderer.render(
                spec: spec,
                transform: clip.transform,
                assetURL: assetURL,
                canvasSize: extent.size,
                time: timelineTime
            )

        case .audioAsset, .audioDocument, .adjustment:
            return nil

        case .compound(let subClips):
            let subDoc = VideoDocument(
                name: clip.name,
                width: Int(extent.width),
                height: Int(extent.height),
                fps: 30.0,
                backgroundColor: .clear,
                tracks: [TimelineTrack(name: "Compound", kind: .video, clips: subClips)]
            )
            return renderFrame(
                document: subDoc,
                project: project,
                packageURL: packageURL,
                at: sourceTime,
                useProxyMedia: useProxyMedia
            )
        }
    }

    private func fitToCanvas(_ image: CIImage, extent: CGRect) -> CIImage {
        let src = image.extent
        guard src.width > 0, src.height > 0 else { return image }
        let scale = min(extent.width / src.width, extent.height / src.height)
        let scaled = image
            .transformed(by: CGAffineTransform(translationX: -src.minX, y: -src.minY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let dx = (extent.width - scaled.extent.width) * 0.5
        let dy = (extent.height - scaled.extent.height) * 0.5
        return scaled.transformed(by: CGAffineTransform(translationX: dx, y: dy)).cropped(to: extent)
    }
}
