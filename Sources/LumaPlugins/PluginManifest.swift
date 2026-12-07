import Foundation
import LumaRender

public enum PluginKind: String, Codable, Sendable {
    case metalShader
    case javascript
    case presets
}

public struct PluginParameterManifest: Codable, Equatable, Sendable {
    public var key: String
    public var defaultValue: Double
    public var minValue: Double
    public var maxValue: Double

    public init(key: String, defaultValue: Double, minValue: Double, maxValue: Double) {
        self.key = key
        self.defaultValue = defaultValue
        self.minValue = minValue
        self.maxValue = maxValue
    }

    public func toSchema() -> EffectParameterSchema {
        EffectParameterSchema(key: key, defaultValue: defaultValue, minValue: minValue, maxValue: maxValue)
    }
}

public struct PluginManifest: Codable, Equatable, Sendable {
    public var id: String
    public var nameKey: String
    public var descriptionKey: String?
    public var version: String
    public var author: String
    public var kind: PluginKind
    public var entryFile: String
    public var functionName: String?
    public var parameters: [PluginParameterManifest]?

    public init(
        id: String,
        nameKey: String,
        descriptionKey: String? = nil,
        version: String = "1.0.0",
        author: String = "Community",
        kind: PluginKind,
        entryFile: String,
        functionName: String? = nil,
        parameters: [PluginParameterManifest]? = nil
    ) {
        self.id = id
        self.nameKey = nameKey
        self.descriptionKey = descriptionKey
        self.version = version
        self.author = author
        self.kind = kind
        self.entryFile = entryFile
        self.functionName = functionName
        self.parameters = parameters
    }
}

public struct LoadedPlugin: Identifiable, Sendable {
    public var id: String { manifest.id }
    public let manifest: PluginManifest
    public let directoryURL: URL
    public let entryURL: URL
    public let isCompiledOrReady: Bool
    public let errorMessage: String?

    public init(
        manifest: PluginManifest,
        directoryURL: URL,
        entryURL: URL,
        isCompiledOrReady: Bool,
        errorMessage: String? = nil
    ) {
        self.manifest = manifest
        self.directoryURL = directoryURL
        self.entryURL = entryURL
        self.isCompiledOrReady = isCompiledOrReady
        self.errorMessage = errorMessage
    }
}
