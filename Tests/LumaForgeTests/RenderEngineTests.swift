@preconcurrency import CoreImage
import Foundation
import LumaCore
import LumaRender
import Testing

@Suite("Render Engine, 3D & Shader Tests")
struct RenderEngineTests {
    @Test("Offscreen GPU renders starter ImageDocument (shape + 3D torus + text + adjustment + blend modes)")
    func renderStarterImageDocument() throws {
        let project = LumaProject.makeStarterProject()
        let doc = project.imageDocuments[0]
        let engine = RenderEngine.shared

        let cgImage = engine.renderCGImage(document: doc, project: project, packageURL: nil, time: 0.5)
        #expect(cgImage != nil)
        #expect(cgImage?.width == doc.width)
        #expect(cgImage?.height == doc.height)

        // Export PNG and verify file exists and is non-empty
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("luma-test-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: outURL) }
        try engine.exportImage(document: doc, project: project, packageURL: nil, format: .png, to: outURL)
        let attrs = try FileManager.default.attributesOfItem(atPath: outURL.path)
        let size = (attrs[.size] as? NSNumber)?.intValue ?? 0
        #expect(size > 5_000)
    }

    @Test("All 30 built-in effects and 15 transitions execute cleanly")
    func catalogCoverage() {
        #expect(EffectCatalog.builtInEffects.count == 30)
        #expect(EffectCatalog.builtInTransitions.count == 15)

        let extent = CGRect(x: 0, y: 0, width: 256, height: 256)
        let src = CIImage(color: CIColor(red: 0.4, green: 0.6, blue: 0.8, alpha: 1)).cropped(to: extent)
        let other = CIImage(color: CIColor(red: 0.9, green: 0.3, blue: 0.2, alpha: 1)).cropped(to: extent)

        for desc in EffectCatalog.builtInEffects {
            let out = EffectCatalog.applyBuiltInEffect(desc.makeDefaultInstance(), to: src, canvasExtent: extent, time: 0.5)
            #expect(!out.extent.isEmpty)
        }
        for tr in EffectCatalog.builtInTransitions {
            let out = EffectCatalog.applyTransition(id: tr.id, progress: 0.5, incoming: src, outgoing: other, extent: extent)
            #expect(!out.extent.isEmpty)
        }
    }

    @Test("3D LUT .cube parser and application")
    func lutParsing() throws {
        var cube = "TITLE \"Identity\"\nLUT_3D_SIZE 2\n"
        for b in [0.0, 1.0] {
            for g in [0.0, 1.0] {
                for r in [0.0, 1.0] {
                    cube += "\(r) \(g) \(b)\n"
                }
            }
        }
        let parsed = try LUTParser.parseCube(string: cube)
        #expect(parsed.dimension == 2)
        #expect(parsed.cubeData.count == 8 * 4 * MemoryLayout<Float>.size)

        let src = CIImage(color: CIColor(red: 0.5, green: 0.25, blue: 0.75, alpha: 1)).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 64))
        let out = LUTParser.apply(lut: parsed, intensity: 1.0, to: src)
        #expect(out.extent.width == 64)
    }

    @Test("Runtime Metal compute shader compiles and executes on GPU")
    func runtimeMetalShader() throws {
        let metalSrc = """
        #include <metal_stdlib>
        using namespace metal;
        struct U { float p0; float p1; float p2; float p3; float t; float w; float h; float pad; };
        kernel void luma_test(texture2d<float, access::read> inT [[texture(0)]],
                              texture2d<float, access::write> outT [[texture(1)]],
                              constant U& u [[buffer(0)]],
                              uint2 gid [[thread_position_in_grid]]) {
            if (gid.x >= outT.get_width() || gid.y >= outT.get_height()) return;
            float4 c = inT.read(gid);
            outT.write(float4(1.0 - c.rgb * u.p0, c.a), gid);
        }
        """
        let engine = RenderEngine.shared
        let desc = try engine.shaderCompiler.compileAndRegister(
            effectID: "test.invert",
            nameKey: "test.invert",
            metalSource: metalSrc,
            functionName: "luma_test",
            parameters: [EffectParameterSchema(key: "amount", defaultValue: 1.0, minValue: 0, maxValue: 1)]
        )
        let extent = CGRect(x: 0, y: 0, width: 64, height: 64)
        let src = CIImage(color: CIColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 1)).cropped(to: extent)
        let out = engine.shaderCompiler.apply(instance: desc.makeDefaultInstance(), to: src, canvasExtent: extent, time: 0)
        #expect(out != nil)
        #expect(out?.extent.width == 64)
    }
}
