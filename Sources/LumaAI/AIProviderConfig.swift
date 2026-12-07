import Foundation

public enum AIBackendKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case builtInLocal
    case openAICompatible
    case ollamaLocal
    case anthropicCompatible

    public var id: String { rawValue }
    public var titleKey: String { "ai.backend.\(rawValue)" }
}

public struct AIProviderSettings: Codable, Equatable, Sendable {
    public var backend: AIBackendKind
    public var endpointURL: String
    public var modelName: String
    public var apiKey: String

    public init(
        backend: AIBackendKind = .builtInLocal,
        endpointURL: String = "http://localhost:11434/v1/chat/completions",
        modelName: String = "qwen2.5:7b",
        apiKey: String = ""
    ) {
        self.backend = backend
        self.endpointURL = endpointURL
        self.modelName = modelName
        self.apiKey = apiKey
    }

    private static let defaultsKey = "LumaForge.AIProviderSettings"

    public static func load() -> AIProviderSettings {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode(AIProviderSettings.self, from: data) else {
            return AIProviderSettings()
        }
        return decoded
    }

    public func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }
}

public enum AIChatRole: String, Codable, Sendable {
    case user
    case assistant
    case system
}

public struct AIChatMessage: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var role: AIChatRole
    public var text: String
    public var appliedActions: [String]
    public var timestamp: Date

    public init(
        id: UUID = UUID(),
        role: AIChatRole,
        text: String,
        appliedActions: [String] = [],
        timestamp: Date = Date()
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.appliedActions = appliedActions
        self.timestamp = timestamp
    }
}
