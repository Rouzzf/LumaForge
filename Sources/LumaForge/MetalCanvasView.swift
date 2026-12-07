import AppKit
@preconcurrency import CoreImage
import LumaCore
import LumaRender
@preconcurrency import MetalKit
import SwiftUI

struct MetalCanvasView: NSViewRepresentable {
    var ciImage: CIImage
    var zoom: Double
    var pan: CGSize
    var renderVersion: Int
    var onDragDelta: (CGSize) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onDragDelta: onDragDelta)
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
        mtk.onDragDelta = onDragDelta
        context.coordinator.update(image: ciImage, zoom: zoom, pan: pan)
        return mtk
    }

    func updateNSView(_ nsView: InteractiveMTKView, context: Context) {
        nsView.onDragDelta = onDragDelta
        context.coordinator.update(image: ciImage, zoom: zoom, pan: pan)
        nsView.needsDisplay = true
    }

    final class InteractiveMTKView: MTKView {
        var onDragDelta: ((CGSize) -> Void)?
        private var lastPoint: NSPoint?

        override func mouseDown(with event: NSEvent) {
            lastPoint = convert(event.locationInWindow, from: nil)
        }

        override func mouseDragged(with event: NSEvent) {
            let cur = convert(event.locationInWindow, from: nil)
            if let prev = lastPoint {
                onDragDelta?(CGSize(width: cur.x - prev.x, height: cur.y - prev.y))
            }
            lastPoint = cur
        }

        override func mouseUp(with event: NSEvent) {
            lastPoint = nil
        }
    }

    final class Coordinator: NSObject, MTKViewDelegate {
        private var currentImage: CIImage?
        private var zoom: Double = 1.0
        private var pan: CGSize = .zero
        private let onDragDelta: (CGSize) -> Void

        init(onDragDelta: @escaping (CGSize) -> Void) {
            self.onDragDelta = onDragDelta
        }

        func update(image: CIImage, zoom: Double, pan: CGSize) {
            self.currentImage = image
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

            // Fit document inside MTKView with zoom & pan
            let src = img.extent
            let baseScale = min(viewW / max(1, src.width), viewH / max(1, src.height)) * 0.92 * zoom
            let drawW = src.width * baseScale
            let drawH = src.height * baseScale
            let dx = (viewW - drawW) * 0.5 + pan.width * view.windowBackingScale
            let dy = (viewH - drawH) * 0.5 - pan.height * view.windowBackingScale

            let transformed = img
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
