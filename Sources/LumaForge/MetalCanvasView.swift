import AppKit
@preconcurrency import CoreImage
import LumaCore
import LumaRender
@preconcurrency import MetalKit
import SwiftUI

struct MetalCanvasView: NSViewRepresentable {
    var ciImage: CIImage
    var beforeImage: CIImage? = nil
    var splitRatio: Double = 0.5
    var showCheckerboard: Bool = true
    var zoom: Double
    var pan: CGSize
    var renderVersion: Int
    var onZoomDelta: ((Double) -> Void)? = nil
    var onPanDelta: ((CGSize) -> Void)? = nil
    var onDragBegin: (() -> Void)? = nil
    var onDragDelta: (CGSize) -> Void
    var onDragEnd: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> InteractiveMTKView {
        let mtk = InteractiveMTKView()
        mtk.device = RenderEngine.shared.device
        mtk.framebufferOnly = false
        mtk.enableSetNeedsDisplay = true
        mtk.isPaused = true
        mtk.colorPixelFormat = .bgra8Unorm
        mtk.clearColor = MTLClearColor(red: 0.09, green: 0.10, blue: 0.12, alpha: 1.0)
        mtk.delegate = context.coordinator
        wireCallbacks(mtk, coordinator: context.coordinator)
        return mtk
    }

    func updateNSView(_ nsView: InteractiveMTKView, context: Context) {
        wireCallbacks(nsView, coordinator: context.coordinator)
        nsView.needsDisplay = true
    }

    private func wireCallbacks(_ nsView: InteractiveMTKView, coordinator: Coordinator) {
        nsView.onZoomDelta = onZoomDelta
        nsView.onPanDelta = onPanDelta
        nsView.onDragBegin = onDragBegin
        nsView.onDragDelta = onDragDelta
        nsView.onDragEnd = onDragEnd
        coordinator.update(
            image: ciImage,
            beforeImage: beforeImage,
            splitRatio: splitRatio,
            showCheckerboard: showCheckerboard,
            zoom: zoom,
            pan: pan
        )
    }

    final class InteractiveMTKView: MTKView {
        var onZoomDelta: ((Double) -> Void)?
        var onPanDelta: ((CGSize) -> Void)?
        var onDragBegin: (() -> Void)?
        var onDragDelta: ((CGSize) -> Void)?
        var onDragEnd: (() -> Void)?

        private var lastPoint: NSPoint?
        private var isPanning = false

        override var acceptsFirstResponder: Bool { true }

        override func mouseDown(with event: NSEvent) {
            lastPoint = convert(event.locationInWindow, from: nil)
            isPanning = event.modifierFlags.contains(.option) || event.buttonNumber == 2
            if !isPanning {
                onDragBegin?()
            }
        }

        override func mouseDragged(with event: NSEvent) {
            let cur = convert(event.locationInWindow, from: nil)
            if let prev = lastPoint {
                let delta = CGSize(width: cur.x - prev.x, height: cur.y - prev.y)
                if isPanning {
                    onPanDelta?(delta)
                } else {
                    onDragDelta?(delta)
                }
            }
            lastPoint = cur
        }

        override func mouseUp(with event: NSEvent) {
            if !isPanning {
                onDragEnd?()
            }
            lastPoint = nil
            isPanning = false
        }

        override func scrollWheel(with event: NSEvent) {
            if event.modifierFlags.contains(.command) || event.modifierFlags.contains(.option) {
                onZoomDelta?(Double(event.scrollingDeltaY) * 0.008)
            } else {
                onPanDelta?(CGSize(width: event.scrollingDeltaX, height: -event.scrollingDeltaY))
            }
        }

        override func magnify(with event: NSEvent) {
            onZoomDelta?(Double(event.magnification))
        }
    }

    final class Coordinator: NSObject, MTKViewDelegate {
        private var currentImage: CIImage?
        private var beforeImage: CIImage?
        private var splitRatio: Double = 0.5
        private var showCheckerboard: Bool = true
        private var zoom: Double = 1.0
        private var pan: CGSize = .zero

        func update(
            image: CIImage,
            beforeImage: CIImage?,
            splitRatio: Double,
            showCheckerboard: Bool,
            zoom: Double,
            pan: CGSize
        ) {
            self.currentImage = image
            self.beforeImage = beforeImage
            self.splitRatio = splitRatio
            self.showCheckerboard = showCheckerboard
            self.zoom = zoom
            self.pan = pan
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard let drawable = view.currentDrawable,
                  let cmdBuf = RenderEngine.shared.commandQueue?.makeCommandBuffer(),
                  let img = currentImage else {
                return
            }

            let viewW = CGFloat(drawable.texture.width)
            let viewH = CGFloat(drawable.texture.height)
            let targetExtent = CGRect(x: 0, y: 0, width: viewW, height: viewH)

            var composedDoc = img
            if let beforeImg = beforeImage {
                let clamped = max(0.02, min(0.98, splitRatio))
                let splitW = img.extent.width * clamped
                let leftRect = CGRect(x: img.extent.minX, y: img.extent.minY, width: splitW, height: img.extent.height)
                let leftCrop = beforeImg.cropped(to: leftRect)
                composedDoc = leftCrop.composited(over: img).cropped(to: img.extent)
            }

            if showCheckerboard {
                let checker = RenderEngine.shared.makeCheckerboard(extent: composedDoc.extent, tileSize: 22)
                composedDoc = composedDoc.composited(over: checker).cropped(to: composedDoc.extent)
            }

            // Fit document inside MTKView with zoom & pan
            let src = composedDoc.extent
            let baseScale = min(viewW / max(1, src.width), viewH / max(1, src.height)) * 0.90 * zoom
            let drawW = src.width * baseScale
            let drawH = src.height * baseScale
            let dx = (viewW - drawW) * 0.5 + pan.width * view.windowBackingScale
            let dy = (viewH - drawH) * 0.5 - pan.height * view.windowBackingScale

            let transformed = composedDoc
                .transformed(by: CGAffineTransform(translationX: -src.minX, y: -src.minY))
                .transformed(by: CGAffineTransform(scaleX: baseScale, y: baseScale))
                .transformed(by: CGAffineTransform(translationX: dx, y: dy))

            let backdrop = CIImage(color: CIColor(red: 0.08, green: 0.09, blue: 0.11, alpha: 1)).cropped(to: targetExtent)
            let finalCI = transformed.composited(over: backdrop).cropped(to: targetExtent)

            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            RenderEngine.shared.ciContext.render(
                finalCI,
                to: drawable.texture,
                commandBuffer: cmdBuf,
                bounds: targetExtent,
                colorSpace: colorSpace
            )
            cmdBuf.present(drawable)
            cmdBuf.commit()
        }
    }
}

private extension NSView {
    var windowBackingScale: CGFloat {
        window?.backingScaleFactor ?? 2.0
    }
}
