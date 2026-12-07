import Foundation

public struct AutosaveManager: Sendable {
    public let directoryURL: URL

    public init(directoryURL: URL? = nil) {
        if let directoryURL {
            self.directoryURL = directoryURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.directoryURL = appSupport.appendingPathComponent("LumaForge/Autosave", isDirectory: true)
        }
    }

    public func recoveryURL(for projectID: UUID) -> URL {
        directoryURL.appendingPathComponent("\(projectID.uuidString).luma.recovery.json")
    }

    public func saveRecoverySnapshot(project: LumaProject) throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(project)
        let target = recoveryURL(for: project.id)
        try data.write(to: target, options: .atomic)
    }

    public func availableRecoveries() -> [URL] {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.contentModificationDateKey]
        ) else {
            return []
        }
        return files.filter { $0.lastPathComponent.hasSuffix(".luma.recovery.json") }
    }

    public func loadRecovery(at url: URL) throws -> LumaProject {
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(LumaProject.self, from: data)
    }

    public func clearRecovery(for projectID: UUID) {
        let url = recoveryURL(for: projectID)
        try? FileManager.default.removeItem(at: url)
    }
}
