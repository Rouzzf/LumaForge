@preconcurrency import AVFoundation
import Foundation
import LumaCore

public enum ProxyMediaError: Error, LocalizedError, Sendable {
    case sessionCreationFailed
    case exportFailed(String)

    public var errorDescription: String? {
        switch self {
        case .sessionCreationFailed:
            return "Could not create AVAssetExportSession for proxy transcoding."
        case .exportFailed(let reason):
            return "Proxy export failed: \(reason)"
        }
    }
}

public final class ProxyMediaManager: @unchecked Sendable {
    public static let shared = ProxyMediaManager()

    private let packageStore = ProjectPackageStore()

    public init() {}

    public func proxyURL(for assetID: UUID, in packageURL: URL) -> URL {
        packageURL
            .appendingPathComponent("Proxies", isDirectory: true)
            .appendingPathComponent("\(assetID.uuidString).proxy.mp4")
    }

    public func hasProxy(for assetID: UUID, in packageURL: URL) -> Bool {
        FileManager.default.fileExists(atPath: proxyURL(for: assetID, in: packageURL).path)
    }

    public func resolvePlaybackURL(
        assetID: UUID,
        entry: AssetEntry,
        in packageURL: URL,
        preferProxy: Bool
    ) -> URL {
        if preferProxy, hasProxy(for: assetID, in: packageURL) {
            return proxyURL(for: assetID, in: packageURL)
        }
        return packageStore.resolveAssetURL(entry, in: packageURL)
    }

    /// Transcodes a full-res video asset into a lightweight 720p H.264 `.mp4` proxy using hardware acceleration.
    @discardableResult
    public func generateProxy(sourceURL: URL, destinationURL: URL) async throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: destinationURL.path) {
            try fm.removeItem(at: destinationURL)
        }

        let asset = AVURLAsset(url: sourceURL)
        let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1280x720)
            ?? AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetMediumQuality)
        guard let session else {
            throw ProxyMediaError.sessionCreationFailed
        }
        session.shouldOptimizeForNetworkUse = true

        if #available(macOS 15.0, *) {
            try await session.export(to: destinationURL, as: .mp4)
            return destinationURL
        } else {
            session.outputURL = destinationURL
            session.outputFileType = .mp4
            await session.export()
            guard session.status == .completed else {
                throw ProxyMediaError.exportFailed(session.error?.localizedDescription ?? "Unknown export failure")
            }
            return destinationURL
        }
    }
}
