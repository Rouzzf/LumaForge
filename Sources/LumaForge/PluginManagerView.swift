import AppKit
import LumaPlugins
import SwiftUI

struct PluginManagerView: View {
    @Bindable var vm: StudioViewModel
    @State private var copiedFeedback = false

    private var mcpConfig: String {
        let exe = Bundle.main.executablePath ?? "/Applications/LumaForge.app/Contents/MacOS/LumaForge"
        return LumaMCPServer.sampleClientConfigJSON(executablePath: exe)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(vm.l10n.t("plugins.title"))
                    .font(.system(size: 16, weight: .bold))
                Spacer()
                Button(vm.l10n.t("plugins.reload")) {
                    vm.pluginManager.reloadAll(projectURL: vm.packageURL, renderEngine: vm.renderEngine, localization: vm.l10n)
                }
                .controlSize(.small)

                Button(vm.l10n.t("common.done")) {
                    vm.showPluginManager = false
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Loaded Metal / JS / Preset Plugins
                    Text("\(vm.l10n.t("plugins.shaders")) & \(vm.l10n.t("plugins.scripts")) (\(vm.pluginManager.loadedPlugins.count))")
                        .font(.system(size: 13, weight: .semibold))

                    ForEach(vm.pluginManager.loadedPlugins) { plugin in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(vm.l10n.t(plugin.manifest.nameKey))
                                    .font(.system(size: 12, weight: .semibold))
                                Text("\(plugin.manifest.kind.rawValue) · v\(plugin.manifest.version) · \(plugin.manifest.author)")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if plugin.manifest.kind == .javascript {
                                Button(vm.l10n.t("plugins.runScript")) {
                                    if let res = try? vm.pluginManager.runScriptPlugin(id: plugin.id, on: vm.project) {
                                        vm.mutateProject(actionKey: "plugins.runScript") { proj in
                                            proj = res.project
                                        }
                                    }
                                }
                                .controlSize(.small)
                            } else {
                                Image(systemName: plugin.isCompiledOrReady ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                    .foregroundStyle(plugin.isCompiledOrReady ? .green : .orange)
                            }
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
                    }

                    if !vm.pluginManager.scriptLogs.isEmpty {
                        Text(vm.pluginManager.scriptLogs.suffix(5).joined(separator: "\n"))
                            .font(.system(size: 10, design: .monospaced))
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.25)))
                    }

                    // System AUv3 Plugins
                    Text("\(vm.l10n.t("plugins.auv3")) (\(vm.pluginManager.discoveredAUv3.count))")
                        .font(.system(size: 13, weight: .semibold))
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(vm.pluginManager.discoveredAUv3.prefix(12)) { au in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(au.name).font(.system(size: 11, weight: .medium)).lineLimit(1)
                                    Text("\(au.manufacturer) · \(au.typeDescription)")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.secondary)
                                    Button(vm.l10n.t("audio.openAUv3")) {
                                        vm.openAUv3PluginUI(au)
                                    }
                                    .controlSize(.mini)
                                }
                                .padding(8)
                                .frame(width: 170, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
                            }
                        }
                    }

                    // MCP Server Config
                    HStack {
                        Text(vm.l10n.t("plugins.mcp"))
                            .font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Button(copiedFeedback ? vm.l10n.t("common.copied") : vm.l10n.t("plugins.copyMCP")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(mcpConfig, forType: .string)
                            copiedFeedback = true
                        }
                        .controlSize(.small)
                    }
                    Text(mcpConfig)
                        .font(.system(size: 11, design: .monospaced))
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.25)))
                }
            }
        }
        .padding(20)
        .frame(width: 600, height: 540)
    }
}
