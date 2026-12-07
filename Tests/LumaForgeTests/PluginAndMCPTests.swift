import Foundation
import LumaCore
import LumaLocalization
import LumaPlugins
import LumaRender
import Testing

@Suite("Plugin Ecosystem & MCP Server Tests")
struct PluginAndMCPTests {
    @Test("Loads example Metal shader, JS script, and Preset plugins with bilingual locales")
    @MainActor
    func loadAndExecuteExamplePlugins() throws {
        let manager = PluginManager()
        let l10n = LocalizationManager(initialLanguage: .zhHans)
        let renderEngine = RenderEngine.shared

        let examplesRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Plugins/Examples", isDirectory: true)
        manager.reloadAll(extraRoots: [examplesRoot], renderEngine: renderEngine, localization: l10n)

        #expect(manager.loadedPlugins.count >= 3)
        let metalPlugin = manager.loadedPlugins.first { $0.id == "plugin.warmFilmGlow" }
        #expect(metalPlugin?.isCompiledOrReady == true)
        #expect(l10n.t("plugin.warmFilmGlow.name").contains("Metal"))

        // Execute JS Watermark script on starter project
        let starter = LumaProject.makeStarterProject()
        let initialCount = starter.imageDocuments[0].layers.count
        let res = try manager.runScriptPlugin(id: "plugin.batchWatermark", on: starter)
        #expect(res.project.imageDocuments[0].layers.count == initialCount + 1)
        #expect(res.logs.count >= 1)
    }

    @Test("MCP Server handles initialize, tools/list, and tools/call JSON-RPC 2.0")
    func mcpJsonRPCHandshakeAndTools() throws {
        let server = LumaMCPServer()

        let initResp = server.handleRequestLine(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}"#)
        #expect(initResp?.contains("LumaForge") == true)

        let listResp = server.handleRequestLine(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#)
        #expect(listResp?.contains("add_text_layer") == true)
        #expect(listResp?.contains("add_midi_note") == true)

        let callResp = server.handleRequestLine(#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"add_text_layer","arguments":{"text":"AI Title"}}}"#)
        #expect(callResp?.contains("AI Title") == true)
        #expect(server.project.imageDocuments[0].layers.last?.textSpec?.text == "AI Title")
    }
}
