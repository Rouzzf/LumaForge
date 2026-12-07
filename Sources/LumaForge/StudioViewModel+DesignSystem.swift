import Foundation
import LumaCore

extension StudioViewModel {
    /// Flips the project's Light/Dark Design Token theme and immediately updates all token-bound layers.
    public func toggleDesignTheme() {
        let nextTheme: DesignThemeMode = (project.designTokens.activeTheme == .dark) ? .light : .dark
        mutateProject(actionKey: "image.toggleTheme") { proj in
            proj.designTokens.activeTheme = nextTheme
            let dIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            guard dIdx < proj.imageDocuments.count else { return }
            DesignSystemEngine.applyTheme(nextTheme, tokens: proj.designTokens, to: &proj.imageDocuments[dIdx])
        }
        statusMessage = l10n.t(nextTheme.localizationKey)
    }

    /// Binds the selected shape or text layer to a semantic `ColorToken` so it dynamically tracks theme switches.
    public func bindSelectedLayerToToken(_ tokenID: UUID) {
        guard let layerID = selectedLayerID,
              let token = project.designTokens.colors.first(where: { $0.id == tokenID }) else { return }
        let resolved = token.resolvedColor(for: project.designTokens.activeTheme)
        mutateProject(actionKey: "design.bindToken") { proj in
            updateLayerInProject(&proj, layerID: layerID) { layer in
                layer.designTokenID = tokenID
                if var s = layer.shapeSpec {
                    s.fillColor = resolved
                    layer.shapeSpec = s
                }
                if var t = layer.textSpec {
                    t.color = resolved
                    layer.textSpec = t
                }
            }
        }
    }

    /// Promotes the selected layer into a reusable Master `ComponentDefinition` stored on the project.
    public func createComponentFromSelectedLayer() {
        guard let layer = selectedLayer else { return }
        let comp = ComponentDefinition(
            name: layer.name,
            variantName: "Default",
            templateLayer: layer
        )
        mutateProject(actionKey: "image.createComponent") { proj in
            proj.components.append(comp)
            updateLayerInProject(&proj, layerID: layer.id) { l in
                l.componentMasterID = comp.id
                l.componentVariantName = comp.variantName
            }
        }
        statusMessage = "\(comp.name) · Component"
    }

    /// Inserts a linked instance of a `ComponentDefinition` onto the active Image document.
    public func instantiateComponent(_ componentID: UUID) {
        guard let master = project.components.first(where: { $0.id == componentID }) else { return }
        var instance = master.templateLayer
        instance.id = UUID()
        instance.name = "\(master.name) Instance"
        instance.transform.x += 40
        instance.transform.y -= 40
        instance.componentMasterID = master.id
        instance.componentVariantName = master.variantName
        mutateProject(actionKey: "design.placeInstance") { proj in
            let dIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            guard dIdx < proj.imageDocuments.count else { return }
            proj.imageDocuments[dIdx].layers.append(instance)
        }
        selectedLayerID = instance.id
        selectedLayerIDs = [instance.id]
    }

    /// Pushes visual changes from the selected layer back into the Component master and syncs all instances while keeping their overrides.
    public func propagateComponentMaster(_ componentID: UUID) {
        guard let masterIdx = project.components.firstIndex(where: { $0.id == componentID }) else { return }
        var updatedCount = 0
        mutateProject(actionKey: "design.syncMaster") { proj in
            if let source = selectedLayer, source.componentMasterID == componentID {
                proj.components[masterIdx].templateLayer = source
            }
            let updatedMaster = proj.components[masterIdx]
            for dIdx in proj.imageDocuments.indices {
                updatedCount += DesignSystemEngine.propagateMasterComponent(updatedMaster, to: &proj.imageDocuments[dIdx])
            }
        }
        statusMessage = "Synced \(updatedCount) instances"
    }

    public func setSelectedInstanceOverride(text: String? = nil, fillColor: ColorRGBA? = nil, opacity: Double? = nil) {
        guard let layerID = selectedLayerID else { return }
        mutateProject(actionKey: "design.syncMaster") { proj in
            updateLayerInProject(&proj, layerID: layerID) { layer in
                var ov = layer.componentOverrides ?? ComponentOverride()
                if let text {
                    ov.text = text
                    layer.textSpec?.text = text
                }
                if let fillColor {
                    ov.fillColor = fillColor
                    layer.shapeSpec?.fillColor = fillColor
                }
                if let opacity {
                    ov.opacity = opacity
                    layer.opacity = opacity
                }
                layer.componentOverrides = ov
            }
        }
    }
}
