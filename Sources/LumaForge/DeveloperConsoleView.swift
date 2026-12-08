import LumaCore
import LumaPlugins
import LumaRender
import SwiftUI

struct DeveloperConsoleView: View {
    @Bindable var vm: StudioViewModel
    @State private var selectedTab: Int = 0
    @State private var jsonBuffer: String = ""
    @State private var jsCode: String = "var s = luma.getProjectSummary();\nluma.log('Project: ' + s.name + ' mode=' + s.activeMode);\nluma.addTextLayer('Dev Overlay', 'BUILT IN CODE');\n'done';"
    @State private var jsOutput: String = ""
    @State private var metalCode: String = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { float p0; float p1; float p2; float p3; float t; float w; float h; float pad; };
    kernel void luma_effect(texture2d<float, access::read> inT [[texture(0)]],
                            texture2d<float, access::write> outT [[texture(1)]],
                            constant U& u [[buffer(0)]],
                            uint2 gid [[thread_position_in_grid]]) {
        if (gid.x >= outT.get_width() || gid.y >= outT.get_height()) return;
        float4 c = inT.read(gid);
        float3 cyber = float3(c.r * (1.0 + u.p0 * 0.6), c.g * 0.9, c.b * (1.0 + u.p0 * 0.8));
        outT.write(float4(clamp(cyber, 0.0, 1.0), c.a), gid);
    }
    """
    @State private var metalStatus: String = ""
    @State private var mcpRequest: String = #"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#
    @State private var mcpResponse: String = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "terminal")
                    .foregroundStyle(.green)
                Text(vm.l10n.t("dev.console"))
                    .font(.system(size: 12, weight: .bold))

                Picker("", selection: $selectedTab) {
                    Text(vm.l10n.t("dev.json")).tag(0)
                    Text(vm.l10n.t("dev.jsRepl")).tag(1)
                    Text(vm.l10n.t("dev.metal")).tag(2)
                    Text(vm.l10n.t("dev.mcp")).tag(3)
                }
                .pickerStyle(.segmented)
                .frame(width: 440)

                Spacer()
                Button {
                    vm.showDevConsole = false
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.bar)

            Divider()

            Group {
                switch selectedTab {
                case 0:
                    jsonTab
                case 1:
                    jsTab
                case 2:
                    metalTab
                default:
                    mcpTab
                }
            }
            .frame(height: 185)
        }
        .onAppear { syncJSONFromProject() }
        .onChange(of: vm.imageRenderVersion) { _, _ in syncJSONFromProject() }
    }

    private var jsonTab: some View {
        VStack(spacing: 6) {
            TextEditor(text: $jsonBuffer)
                .font(.system(size: 11, design: .monospaced))
            HStack {
                Button(vm.l10n.t("common.refresh")) { syncJSONFromProject() }.controlSize(.small)
                Button(vm.l10n.t("dev.applyJson")) { applyJSONToProject() }.controlSize(.small)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 6)
        }
    }

    private var jsTab: some View {
        HStack(spacing: 8) {
            VStack(spacing: 6) {
                TextEditor(text: $jsCode)
                    .font(.system(size: 11, design: .monospaced))
                HStack {
                    Button(vm.l10n.t("plugins.runScript")) { runJS() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    Spacer()
                }
            }
            TextEditor(text: .constant(jsOutput))
                .font(.system(size: 11, design: .monospaced))
                .frame(width: 300)
        }
        .padding(8)
    }

    private var metalTab: some View {
        HStack(spacing: 8) {
            TextEditor(text: $metalCode)
                .font(.system(size: 11, design: .monospaced))
            VStack(alignment: .leading, spacing: 8) {
                Button(vm.l10n.t("dev.compileApply")) { compileAndApplyMetal() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                Text(metalStatus)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .frame(width: 240)
        }
        .padding(8)
    }

    private var mcpTab: some View {
        HStack(spacing: 8) {
            VStack(spacing: 6) {
                TextEditor(text: $mcpRequest)
                    .font(.system(size: 11, design: .monospaced))
                HStack {
                    Button(vm.l10n.t("dev.sendJSONRPC")) { sendMCP() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    Spacer()
                }
            }
            TextEditor(text: .constant(mcpResponse))
                .font(.system(size: 11, design: .monospaced))
                .frame(width: 420)
        }
        .padding(8)
    }

    private func syncJSONFromProject() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(vm.project), let str = String(data: data, encoding: .utf8) {
            jsonBuffer = str
        }
    }

    private func applyJSONToProject() {
        guard let data = jsonBuffer.data(using: .utf8) else { return }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        if let decoded = try? dec.decode(LumaProject.self, from: data) {
            vm.mutateProject(actionKey: "dev.applyJson") { proj in
                proj = decoded
            }
            vm.statusMessage = "Manifest applied"
        } else {
            vm.statusMessage = "Invalid JSON manifest"
        }
    }

    private func runJS() {
        do {
            let res = try JavaScriptPluginHost().execute(scriptSource: jsCode, on: vm.project)
            vm.mutateProject(actionKey: "dev.jsRepl") { proj in
                proj = res.project
            }
            jsOutput = (res.logs + ["=> \(res.returnValue)"]).joined(separator: "\n")
        } catch {
            jsOutput = "Error: \(error.localizedDescription)"
        }
    }

    private func compileAndApplyMetal() {
        do {
            let desc = try vm.renderEngine.shaderCompiler.compileAndRegister(
                effectID: "dev.liveShader",
                nameKey: "dev.metal",
                metalSource: metalCode,
                functionName: "luma_effect",
                parameters: [EffectParameterSchema(key: "intensity", defaultValue: 0.6, minValue: 0, maxValue: 1)]
            )
            vm.updateSelectedLayer { layer in
                layer.effects.removeAll { $0.effectID == "dev.liveShader" }
                layer.effects.append(desc.makeDefaultInstance())
            }
            metalStatus = "Compiled & applied to selected layer!"
        } catch {
            metalStatus = "Compile error: \(error.localizedDescription)"
        }
    }

    private func sendMCP() {
        let srv = LumaMCPServer(project: vm.project, packageURL: vm.packageURL)
        mcpResponse = srv.handleRequestLine(mcpRequest) ?? "(no response)"
        vm.mutateProject(actionKey: "dev.mcp") { proj in
            proj = srv.project
        }
    }
}
