import AppKit
import Foundation
import LumaCore
import UniformTypeIdentifiers

extension StudioViewModel {
    /// Applies a GPU non-destructive Liquify mesh warp (`push`, `bloat`, `pinch`, `twirl`) to the selected layer.
    public func applyLiquifyStroke(normalizedCenter: CGPoint, delta: CGSize) {
        guard let layerID = selectedLayerID else { return }
        let warp = LiquifyWarpSpec(
            kind: liquifyKind,
            centerX: max(0, min(1, normalizedCenter.x)),
            centerY: max(0, min(1, normalizedCenter.y)),
            radius: liquifyRadius,
            strength: liquifyStrength,
            deltaX: delta.width,
            deltaY: delta.height
        )
        mutateProject(actionKey: "image.tool.liquify") { proj in
            updateLayerInProject(&proj, layerID: layerID) { layer in
                layer.liquifyWarps.append(warp)
            }
        }
    }

    /// Runs harmonic Poisson Content-Aware Fill over the current marquee selection (or center box) on the selected layer.
    public func applyContentAwareFillToSelectedLayer() {
        guard let doc = activeImageDocument, let layerID = selectedLayerID else { return }
        let rect = activeSelectionRect ?? Rect2D(x: 0.3, y: 0.3, width: 0.4, height: 0.4)
        guard let healedCG = renderEngine.renderContentAwareFill(
            document: doc,
            layerID: layerID,
            normalizedRect: rect,
            project: project,
            packageURL: packageURL
        ) else { return }

        do {
            let pkg = try ensureTemporaryPackageIfNeeded()
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("inpaint-\(UUID().uuidString).png")
            defer { try? FileManager.default.removeItem(at: tmp) }
            guard let dest = CGImageDestinationCreateWithURL(tmp as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
            CGImageDestinationAddImage(dest, healedCG, nil)
            guard CGImageDestinationFinalize(dest) else { return }
            let entry = try ProjectPackageStore().importAsset(from: tmp, mediaKind: .image, into: pkg)

            mutateProject(actionKey: "image.contentAwareFill") { proj in
                proj.assets.append(entry)
                updateLayerInProject(&proj, layerID: layerID) { layer in
                    layer.kind = .raster
                    layer.assetID = entry.id
                    layer.transform = .identity
                }
            }
            activeSelectionRect = nil
            statusMessage = l10n.t("image.contentAwareFill")
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    public func exportPSDPanel() {
        guard let doc = activeImageDocument else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "psd") ?? .data]
        panel.nameFieldStringValue = "\(doc.name).psd"
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        do {
            try renderEngine.exportPSD(document: doc, project: project, packageURL: packageURL, to: dest)
            statusMessage = "\(l10n.t("export.success")): \(dest.lastPathComponent)"
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}
