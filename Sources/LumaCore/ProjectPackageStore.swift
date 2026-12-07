import Foundation

public enum ProjectStoreError: Error, LocalizedError, Sendable {
    case invalidPackage(String)
    case assetNotFound(UUID)

    public var errorDescription: String? {
        switch self {
        case .invalidPackage(let msg): return "Invalid .luma package: \(msg)"
        case .assetNotFound(let id): return "Missing asset \(id.uuidString)"
        }
    }
}

public struct ProjectPackageStore: Sendable {
    public static let manifestFilename = "manifest.json"
    public static let assetsDirectoryName = "assets"
    public static let lutsDirectoryName = "luts"

    public init() {}

    public func ensureStructure(at packageURL: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: packageURL, withIntermediateDirectories: true)
        try fm.createDirectory(at: packageURL.appendingPathComponent(Self.assetsDirectoryName, isDirectory: true), withIntermediateDirectories: true)
        try fm.createDirectory(at: packageURL.appendingPathComponent(Self.lutsDirectoryName, isDirectory: true), withIntermediateDirectories: true)
    }

    /// Atomic save: writes manifest to a temporary sibling file and replaces manifest.json atomically.
    public func save(project: LumaProject, to packageURL: URL) throws {
        try ensureStructure(at: packageURL)
        var stamped = project
        stamped.updatedAt = Date()

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(stamped)

        let manifestURL = packageURL.appendingPathComponent(Self.manifestFilename)
        let tempURL = packageURL.appendingPathComponent(".manifest.\(UUID().uuidString).tmp")
        try data.write(to: tempURL, options: .atomic)

        let fm = FileManager.default
        if fm.fileExists(atPath: manifestURL.path) {
            _ = try fm.replaceItemAt(manifestURL, withItemAt: tempURL)
        } else {
            try fm.moveItem(at: tempURL, to: manifestURL)
        }
    }

    public func load(from packageURL: URL) throws -> LumaProject {
        let manifestURL = packageURL.appendingPathComponent(Self.manifestFilename)
        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            throw ProjectStoreError.invalidPackage("Missing \(Self.manifestFilename)")
        }
        let data = try Data(contentsOf: manifestURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(LumaProject.self, from: data)
    }

    /// Copies an external file into assets/ or luts/ with UUID naming and returns the new AssetEntry.
    public func importAsset(
        from sourceURL: URL,
        mediaKind: AssetMediaKind,
        into packageURL: URL
    ) throws -> AssetEntry {
        try ensureStructure(at: packageURL)
        let assetID = UUID()
        let ext = sourceURL.pathExtension.isEmpty ? "dat" : sourceURL.pathExtension.lowercased()
        let folderName = mediaKind == .lut ? Self.lutsDirectoryName : Self.assetsDirectoryName
        let relativePath = "\(folderName)/\(assetID.uuidString).\(ext)"
        let destinationURL = packageURL.appendingPathComponent(relativePath)

        let fm = FileManager.default
        if fm.fileExists(atPath: destinationURL.path) {
            try fm.removeItem(at: destinationURL)
        }
        try fm.copyItem(at: sourceURL, to: destinationURL)

        return AssetEntry(
            id: assetID,
            relativePath: relativePath,
            mediaKind: mediaKind,
            originalFilename: sourceURL.lastPathComponent
        )
    }

    public func resolveAssetURL(_ asset: AssetEntry, in packageURL: URL) -> URL {
        packageURL.appendingPathComponent(asset.relativePath)
    }
}
