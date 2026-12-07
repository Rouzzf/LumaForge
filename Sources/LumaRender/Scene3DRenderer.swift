@preconcurrency import CoreImage
import Foundation
import LumaCore
@preconcurrency import Metal
@preconcurrency import SceneKit

public final class Scene3DRenderer: @unchecked Sendable {
    private let device: MTLDevice?
    private let commandQueue: MTLCommandQueue?
    private let sharedRenderer: SCNRenderer?
    private let renderLock = NSLock()

    public init(device: MTLDevice?, commandQueue: MTLCommandQueue?) {
        self.device = device
        self.commandQueue = commandQueue
        if let device {
            self.sharedRenderer = SCNRenderer(device: device, options: nil)
        } else {
            self.sharedRenderer = nil
        }
    }

    public func render(
        spec: Model3DSpec,
        transform: Transform3D,
        assetURL: URL?,
        canvasSize: CGSize,
        time: Double
    ) -> CIImage? {
        let width = max(64, Int(canvasSize.width))
        let height = max(64, Int(canvasSize.height))

        guard let device, let commandQueue, let renderer = sharedRenderer else {
            return renderFallbackPrimitive(spec: spec, transform: transform, width: width, height: height, time: time)
        }

        let scene = SCNScene()

        // Camera
        let cameraNode = SCNNode()
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.fieldOfView = 42
        cameraNode.position = SCNVector3(0, 0, 4.6)
        scene.rootNode.addChildNode(cameraNode)

        // Key + Fill + Rim Lighting
        let keyLight = SCNNode()
        keyLight.light = SCNLight()
        keyLight.light?.type = .directional
        keyLight.light?.intensity = CGFloat(1100.0 * spec.lightIntensity)
        keyLight.eulerAngles = SCNVector3(-0.6, 0.7, 0)
        scene.rootNode.addChildNode(keyLight)

        let ambientLight = SCNNode()
        ambientLight.light = SCNLight()
        ambientLight.light?.type = .ambient
        ambientLight.light?.intensity = CGFloat(350.0 * spec.lightIntensity)
        ambientLight.light?.color = NSColor(white: 0.78, alpha: 1.0)
        scene.rootNode.addChildNode(ambientLight)

        let modelNode = buildNode(for: spec, assetURL: assetURL)
        let spinRadians = (spec.spinSpeed * time) * .pi / 180.0
        modelNode.eulerAngles = SCNVector3(
            CGFloat(transform.rotationX * .pi / 180.0),
            CGFloat(transform.rotationY * .pi / 180.0 + spinRadians),
            CGFloat(transform.rotationZ * .pi / 180.0)
        )
        let scale = CGFloat(max(0.1, (transform.scaleX + transform.scaleY) * 0.5))
        modelNode.scale = SCNVector3(scale, scale, scale)
        modelNode.position = SCNVector3(
            CGFloat(transform.x / max(1.0, canvasSize.width) * 4.0),
            CGFloat(transform.y / max(1.0, canvasSize.height) * 2.5),
            CGFloat(transform.z / 300.0)
        )
        scene.rootNode.addChildNode(modelNode)

        // Render offscreen via Metal texture
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        desc.usage = [.renderTarget, .shaderRead]
        guard let colorTex = device.makeTexture(descriptor: desc) else { return nil }

        let renderPass = MTLRenderPassDescriptor()
        renderPass.colorAttachments[0].texture = colorTex
        renderPass.colorAttachments[0].loadAction = .clear
        renderPass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        renderPass.colorAttachments[0].storeAction = .store

        renderLock.lock()
        defer { renderLock.unlock() }
        renderer.scene = scene
        renderer.pointOfView = cameraNode

        guard let cmdBuf = commandQueue.makeCommandBuffer() else { return nil }
        renderer.render(atTime: time, viewport: CGRect(x: 0, y: 0, width: width, height: height), commandBuffer: cmdBuf, passDescriptor: renderPass)
        cmdBuf.commit()
        cmdBuf.waitUntilCompleted()

        return CIImage(mtlTexture: colorTex, options: [
            .colorSpace: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        ])?.oriented(.downMirrored)
    }

    private func buildNode(for spec: Model3DSpec, assetURL: URL?) -> SCNNode {
        if spec.primitive == .externalAsset, let url = assetURL,
           let loadedScene = try? SCNScene(url: url, options: nil) {
            let wrapper = SCNNode()
            for child in loadedScene.rootNode.childNodes {
                wrapper.addChildNode(child)
            }
            // Normalize bounding box to fit view nicely
            let (minB, maxB) = wrapper.boundingBox
            let maxDim = max(0.001, max(maxB.x - minB.x, max(maxB.y - minB.y, maxB.z - minB.z)))
            let normScale = 2.0 / CGFloat(maxDim)
            wrapper.scale = SCNVector3(normScale, normScale, normScale)
            return wrapper
        }

        let geometry: SCNGeometry
        switch spec.primitive {
        case .cube, .externalAsset:
            let box = SCNBox(width: 1.45, height: 1.45, length: 1.45, chamferRadius: 0.14)
            geometry = box
        case .sphere:
            geometry = SCNSphere(radius: 0.95)
        case .torus:
            geometry = SCNTorus(ringRadius: 0.88, pipeRadius: 0.28)
        case .pyramid:
            geometry = SCNPyramid(width: 1.5, height: 1.65, length: 1.5)
        case .cylinder:
            geometry = SCNCylinder(radius: 0.72, height: 1.6)
        }

        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = NSColor(
            calibratedRed: spec.tintColor.r,
            green: spec.tintColor.g,
            blue: spec.tintColor.b,
            alpha: spec.tintColor.a
        )
        material.metalness.contents = spec.metalness
        material.roughness.contents = spec.roughness
        geometry.materials = [material]

        return SCNNode(geometry: geometry)
    }

    private func renderFallbackPrimitive(
        spec: Model3DSpec,
        transform: Transform3D,
        width: Int,
        height: Int,
        time: Double
    ) -> CIImage? {
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        let dim = min(CGFloat(width), CGFloat(height)) * 0.42
        let cx = CGFloat(width) * 0.5 + CGFloat(transform.x) * 0.25
        let cy = CGFloat(height) * 0.5 + CGFloat(transform.y) * 0.25
        let rect = CGRect(x: cx - dim * 0.5, y: cy - dim * 0.5, width: dim, height: dim)

        let baseColor = CGColor(red: spec.tintColor.r, green: spec.tintColor.g, blue: spec.tintColor.b, alpha: spec.tintColor.a)
        let highlight = CGColor(red: min(1, spec.tintColor.r + 0.35), green: min(1, spec.tintColor.g + 0.35), blue: min(1, spec.tintColor.b + 0.35), alpha: spec.tintColor.a)
        if let grad = CGGradient(colorsSpace: cs, colors: [highlight, baseColor] as CFArray, locations: [0, 1]) {
            ctx.saveGState()
            switch spec.primitive {
            case .sphere, .torus:
                ctx.addEllipse(in: rect)
            case .cube, .cylinder, .pyramid, .externalAsset:
                let angle = CGFloat((transform.rotationZ + spec.spinSpeed * time) * .pi / 180.0)
                ctx.translateBy(x: cx, y: cy)
                ctx.rotate(by: angle)
                ctx.translateBy(x: -cx, y: -cy)
                ctx.addPath(CGPath(roundedRect: rect, cornerWidth: dim * 0.16, cornerHeight: dim * 0.16, transform: nil))
            }
            ctx.clip()
            ctx.drawRadialGradient(
                grad,
                startCenter: CGPoint(x: rect.minX + dim * 0.35, y: rect.maxY - dim * 0.35),
                startRadius: 2,
                endCenter: CGPoint(x: rect.midX, y: rect.midY),
                endRadius: dim * 0.65,
                options: [.drawsAfterEndLocation]
            )
            ctx.restoreGState()
        }
        return ctx.makeImage().map { CIImage(cgImage: $0) }
    }
}
