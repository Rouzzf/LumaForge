@preconcurrency import CoreImage
import Foundation
import LumaCore
@preconcurrency import Metal

public struct CompiledShaderPlugin: @unchecked Sendable {
    public let effectID: String
    public let descriptor: VisualEffectDescriptor
    public let pipelineState: MTLComputePipelineState
    public let parameterOrder: [String]

    public init(
        effectID: String,
        descriptor: VisualEffectDescriptor,
        pipelineState: MTLComputePipelineState,
        parameterOrder: [String]
    ) {
        self.effectID = effectID
        self.descriptor = descriptor
        self.pipelineState = pipelineState
        self.parameterOrder = parameterOrder
    }
}

public struct LumaShaderUniforms {
    public var param0: Float
    public var param1: Float
    public var param2: Float
    public var param3: Float
    public var time: Float
    public var width: Float
    public var height: Float
    public var padding: Float
}

public enum ShaderCompilerError: Error, LocalizedError, Sendable {
    case metalUnavailable
    case missingKernelFunction(String)

    public var errorDescription: String? {
        switch self {
        case .metalUnavailable:
            return "Metal GPU device is unavailable in this environment"
        case .missingKernelFunction(let fn):
            return "Missing kernel function '\(fn)'"
        }
    }
}

public final class RuntimeMetalShaderCompiler: @unchecked Sendable {
    private let device: MTLDevice?
    private let commandQueue: MTLCommandQueue?
    private let ciContext: CIContext
    private var plugins: [String: CompiledShaderPlugin] = [:]
    private let lock = NSLock()

    public init(device: MTLDevice?, commandQueue: MTLCommandQueue?, ciContext: CIContext) {
        self.device = device
        self.commandQueue = commandQueue
        self.ciContext = ciContext
    }

    public func compileAndRegister(
        effectID: String,
        nameKey: String,
        metalSource: String,
        functionName: String = "luma_effect",
        parameters: [EffectParameterSchema]
    ) throws -> VisualEffectDescriptor {
        guard let device else {
            throw ShaderCompilerError.metalUnavailable
        }
        let library = try device.makeLibrary(source: metalSource, options: nil)
        guard let fn = library.makeFunction(name: functionName) else {
            throw ShaderCompilerError.missingKernelFunction(functionName)
        }
        let pipeline = try device.makeComputePipelineState(function: fn)
        let descriptor = VisualEffectDescriptor(
            id: effectID,
            nameKey: nameKey,
            category: .plugin,
            parameters: parameters
        )
        let compiled = CompiledShaderPlugin(
            effectID: effectID,
            descriptor: descriptor,
            pipelineState: pipeline,
            parameterOrder: parameters.map(\.key)
        )
        lock.lock()
        plugins[effectID] = compiled
        lock.unlock()
        return descriptor
    }

    public func registeredDescriptors() -> [VisualEffectDescriptor] {
        lock.lock()
        let list = plugins.values.map(\.descriptor).sorted { $0.id < $1.id }
        lock.unlock()
        return list
    }

    public func hasPlugin(id: String) -> Bool {
        lock.lock()
        let exists = plugins[id] != nil
        lock.unlock()
        return exists
    }

    public func clearPlugins() {
        lock.lock()
        plugins.removeAll()
        lock.unlock()
    }

    public func apply(
        instance: EffectInstance,
        to image: CIImage,
        canvasExtent: CGRect,
        time: Double
    ) -> CIImage? {
        lock.lock()
        let compiled = plugins[instance.effectID]
        lock.unlock()
        guard let compiled, let device, let commandQueue else { return nil }

        let extent = image.extent.isInfinite ? canvasExtent : image.extent
        let width = max(1, Int(extent.width))
        let height = max(1, Int(extent.height))

        let texDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        texDesc.usage = [.shaderRead, .shaderWrite, .renderTarget]
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let inTex = device.makeTexture(descriptor: texDesc),
              let outTex = device.makeTexture(descriptor: texDesc),
              let prepBuf = commandQueue.makeCommandBuffer() else {
            return nil
        }

        ciContext.render(
            image,
            to: inTex,
            commandBuffer: prepBuf,
            bounds: extent,
            colorSpace: colorSpace
        )
        prepBuf.commit()
        prepBuf.waitUntilCompleted()

        guard let cmdBuf = commandQueue.makeCommandBuffer(),
              let encoder = cmdBuf.makeComputeCommandEncoder() else {
            return nil
        }

        func paramAt(_ idx: Int) -> Float {
            guard idx < compiled.parameterOrder.count else { return 0 }
            let key = compiled.parameterOrder[idx]
            if let v = instance.parameters[key]?.doubleValue {
                return Float(v)
            }
            return Float(compiled.descriptor.parameters[idx].defaultValue)
        }

        var uniforms = LumaShaderUniforms(
            param0: paramAt(0),
            param1: paramAt(1),
            param2: paramAt(2),
            param3: paramAt(3),
            time: Float(time),
            width: Float(width),
            height: Float(height),
            padding: 0
        )

        encoder.setComputePipelineState(compiled.pipelineState)
        encoder.setTexture(inTex, index: 0)
        encoder.setTexture(outTex, index: 1)
        encoder.setBytes(&uniforms, length: MemoryLayout<LumaShaderUniforms>.stride, index: 0)

        let w = compiled.pipelineState.threadExecutionWidth
        let h = max(1, compiled.pipelineState.maxTotalThreadsPerThreadgroup / w)
        let threadsPerGroup = MTLSize(width: w, height: h, depth: 1)
        let threadgroups = MTLSize(
            width: (width + w - 1) / w,
            height: (height + h - 1) / h,
            depth: 1
        )
        encoder.dispatchThreadgroups(threadgroups, threadsPerThreadgroup: threadsPerGroup)
        encoder.endEncoding()
        cmdBuf.commit()
        cmdBuf.waitUntilCompleted()

        return CIImage(mtlTexture: outTex, options: [.colorSpace: colorSpace])?
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
            .cropped(to: extent)
    }
}
