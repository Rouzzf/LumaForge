import AppKit
@preconcurrency import CoreImage
import LumaCore
import LumaRender
@preconcurrency import MetalKit
import SwiftUI

enum CanvasCursorMode: Equatable {
    case arrow
    case crosshair
    case eyedropper
}

struct MetalCanvasView: NSViewRepresentable {
    var ciImage: CIImage
    var beforeImage: CIImage? = nil
    var splitRatio: Double = 0.5
    var showCheckerboard: Bool = true
    var zoom: Double
    var pan: CGSize
    var renderVersion: Int
    var docSize: CGSize = CGSize(width: 1920, height: 1080)
    var isPaintMode: Bool = false
    var isTapOnlyMode: Bool = false
    var cursorMode: CanvasCursorMode = .arrow
    var onZoomDelta: ((Double) -> Void)? = nil
    var onPanDelta: ((CGSize) -> Void)? = nil
    var onTapNormalized: ((CGPoint) -> Void)? = nil
    var onDoubleTapNormalized: ((CGPoint) -> Void)? = nil
    var onPaintBegin: ((CGPoint, Double, Bool) -> Void)? = nil
    var onPaintMove: ((CGPoint, Double) -> Void)? = nil
    var onPaintEnd: (() -> Void)? = nil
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
        nsView.docSize = docSize
        nsView.zoom = zoom
        nsView.pan = pan
        nsView.isPaintMode = isPaintMode
        nsView.isTapOnlyMode = isTapOnlyMode
        if nsView.cursorMode != cursorMode {
            nsView.cursorMode = cursorMode
            nsView.window?.invalidateCursorRects(for: nsView)
        }
        nsView.onZoomDelta = onZoomDelta
        nsView.onPanDelta = onPanDelta
        nsView.onTapNormalized = onTapNormalized
        nsView.onDoubleTapNormalized = onDoubleTapNormalized
        nsView.onPaintBegin = onPaintBegin
        nsView.onPaintMove = onPaintMove
        nsView.onPaintEnd = onPaintEnd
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
        var docSize: CGSize = CGSize(width: 1920, height: 1080)
        var zoom: Double = 1.0
        var pan: CGSize = .zero
        var isPaintMode: Bool = false
        var isTapOnlyMode: Bool = false
        var cursorMode: CanvasCursorMode = .arrow

        var onZoomDelta: ((Double) -> Void)?
        var onPanDelta: ((CGSize) -> Void)?
        var onTapNormalized: ((CGPoint) -> Void)?
        var onDoubleTapNormalized: ((CGPoint) -> Void)?
        var onPaintBegin: ((CGPoint, Double, Bool) -> Void)?
        var onPaintMove: ((CGPoint, Double) -> Void)?
        var onPaintEnd: (() -> Void)?
        var onDragBegin: (() -> Void)?
        var onDragDelta: ((CGSize) -> Void)?
        var onDragEnd: (() -> Void)?

        private var lastPoint: NSPoint?
        private var isPanning = false

        override var acceptsFirstResponder: Bool { true }

        override func resetCursorRects() {
            super.resetCursorRects()
            let cursor: NSCursor = switch cursorMode {
            case .arrow: .arrow
            case .crosshair, .eyedropper: .crosshair
            }
            addCursorRect(bounds, cursor: cursor)
        }

        private func normalizedPoint(for viewPoint: NSPoint) -> CGPoint {
            let w = max(1, bounds.width)
            let h = max(1, bounds.height)
            let srcW = max(1, docSize.width)
            let srcH = max(1, docSize.height)
            let baseScale = min(w / srcW, h / srcH) * 0.90 * zoom
            let drawW = srcW * baseScale
            let drawH = srcH * baseScale
            let dx = (w - drawW) * 0.5 + pan.width
            let dy = (h - drawH) * 0.5 - pan.height
            let nx = (viewPoint.x - dx) / max(1, drawW)
            let ny = (viewPoint.y - dy) / max(1, drawH)
            return CGPoint(x: max(0, min(1, nx)), y: max(0, min(1, ny)))
        }

        override func mouseDown(with event: NSEvent) {
            let cur = convert(event.locationInWindow, from: nil)
            lastPoint = cur
            let altDown = event.modifierFlags.contains(.option)
            isPanning = (!isPaintMode && altDown) || event.buttonNumber == 2
            if isPanning {
                NSCursor.closedHand.push()
                return
            }

            let pressure = event.pressure > 0.01 ? Double(event.pressure) : 1.0
            let norm = normalizedPoint(for: cur)
            if isTapOnlyMode {
                onTapNormalized?(norm)
            } else if isPaintMode {
                onPaintBegin?(norm, pressure, altDown)
            } else {
                onTapNormalized?(norm)
                if event.clickCount >= 2 {
                    onDoubleTapNormalized?(norm)
                }
                onDragBegin?()
            }
        }

        override func mouseDragged(with event: NSEvent) {
            let cur = convert(event.locationInWindow, from: nil)
            let pressure = event.pressure > 0.01 ? Double(event.pressure) : 1.0
            if isPanning {
                if let prev = lastPoint {
                    let delta = CGSize(width: cur.x - prev.x, height: -(cur.y - prev.y))
                    onPanDelta?(delta)
                }
            } else if isTapOnlyMode {
                onTapNormalized?(normalizedPoint(for: cur))
            } else if isPaintMode {
                onPaintMove?(normalizedPoint(for: cur), pressure)
            } else if let prev = lastPoint {
                let delta = CGSize(width: cur.x - prev.x, height: cur.y - prev.y)
                onDragDelta?(delta)
            }
            lastPoint = cur
        }

        override func mouseUp(with event: NSEvent) {
            if isPanning {
                NSCursor.pop()
            } else if isPaintMode {
                onPaintEnd?()
            } else if !isTapOnlyMode {
                onDragEnd?()
            }
            lastPoint = nil
            isPanning = false
        }

        override func scrollWheel(with event: NSEvent) {
            if event.modifierFlags.contains(.command) || event.modifierFlags.contains(.option) {
                onZoomDelta?(Double(event.scrollingDeltaY) * 0.008)
            } else {
                onPanDelta?(CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY))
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
