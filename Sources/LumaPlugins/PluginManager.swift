import Foundation
import LumaAudio
import LumaCore
import LumaLocalization
import LumaRender
import Observation

@Observable
@MainActor
public final class PluginManager {
    public static let shared = PluginManager()

    public private(set) var loadedPlugins: [LoadedPlugin] = []
    public private(set) var discoveredAUv3: [DiscoveredAUv3Plugin] = []
    public private(set) var scriptLogs: [String] = []

    private let jsHost = JavaScriptPluginHost()

    public init() {}

    public static func defaultSearchRoots(projectURL: URL? = nil) -> [URL] {
        var roots: [URL] = []
        if let resURL = Bundle.main.resourceURL?.appendingPathComponent("Plugins/Examples", isDirectory: true) {
            roots.append(resURL)
        }
        let cwdPlugins = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Plugins/Examples", isDirectory: true)
        roots.append(cwdPlugins)

        if let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            roots.append(appSupport.appendingPathComponent("LumaForge/Plugins", isDirectory: true))
        }
        if let projectURL {
            roots.append(projectURL.appendingPathComponent("plugins", isDirectory: true))
        }
        return roots
    }

    public func reloadAll(extraRoots: [URL] = [], projectURL: URL? = nil, renderEngine: RenderEngine = .shared, localization: LocalizationManager = .shared) {
        loadedPlugins.removeAll()
        renderEngine.shaderCompiler.clearPlugins()

        let roots = Self.defaultSearchRoots(projectURL: projectURL) + extraRoots
        var seenIDs: Set<String> = []
        let fm = FileManager.default

        for root in roots where fm.fileExists(atPath: root.path) {
            guard let children = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey]) else {
                continue
            }
            for dir in children {
                let manifestURL = dir.appendingPathComponent("plugin.json")
                guard fm.fileExists(atPath: manifestURL.path),
                      let data = try? Data(contentsOf: manifestURL),
                      let manifest = try? JSONDecoder().decode(PluginManifest.self, from: data),
                      !seenIDs.contains(manifest.id) else {
                    continue
                }
                seenIDs.insert(manifest.id)
                loadPluginLocales(dir: dir, localization: localization)

                let entryURL = dir.appendingPathComponent(manifest.entryFile)
                switch manifest.kind {
                case .metalShader:
                    do {
                        let source = try String(contentsOf: entryURL, encoding: .utf8)
                        let schemas = (manifest.parameters ?? []).map { $0.toSchema() }
                        _ = try renderEngine.shaderCompiler.compileAndRegister(
                            effectID: manifest.id,
                            nameKey: manifest.nameKey,
                            metalSource: source,
                            functionName: manifest.functionName ?? "luma_effect",
                            parameters: schemas
                        )
                        loadedPlugins.append(LoadedPlugin(manifest: manifest, directoryURL: dir, entryURL: entryURL, isCompiledOrReady: true))
                    } catch {
                        loadedPlugins.append(LoadedPlugin(manifest: manifest, directoryURL: dir, entryURL: entryURL, isCompiledOrReady: false, errorMessage: error.localizedDescription))
                    }

                case .javascript, .presets:
                    let exists = fm.fileExists(atPath: entryURL.path)
                    loadedPlugins.append(LoadedPlugin(manifest: manifest, directoryURL: dir, entryURL: entryURL, isCompiledOrReady: exists, errorMessage: exists ? nil : "Missing entry file"))
                }
            }
        }

        discoveredAUv3 = AudioEffectCatalog.discoverSystemAUv3Plugins()
    }

    public func runScriptPlugin(id: String, on project: LumaProject) throws -> JSPluginExecutionResult {
        guard let plugin = loadedPlugins.first(where: { $0.id == id && $0.manifest.kind == .javascript }) else {
            throw NSError(domain: "LumaPlugins", code: 404, userInfo: [NSLocalizedDescriptionKey: "Script plugin \(id) not found"])
        }
        let source = try String(contentsOf: plugin.entryURL, encoding: .utf8)
        let result = try jsHost.execute(scriptSource: source, on: project)
        scriptLogs.append(contentsOf: result.logs)
        return result
    }

    private func loadPluginLocales(dir: URL, localization: LocalizationManager) {
        let localesDir = dir.appendingPathComponent("locales", isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(at: localesDir, includingPropertiesForKeys: nil) else {
            return
        }
        var bundleLocales: [String: [String: String]] = [:]
        for file in files where file.pathExtension == "json" {
            let lang = file.deletingPathExtension().lastPathComponent
            if let data = try? Data(contentsOf: file),
               let dict = try? JSONDecoder().decode([String: String].self, from: data) {
                bundleLocales[lang] = dict
            }
        }
        if !bundleLocales.isEmpty {
            localization.registerPluginLocales(locales: bundleLocales)
        }
    }
}
