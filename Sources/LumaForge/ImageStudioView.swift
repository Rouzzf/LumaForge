import LumaCore
import SwiftUI
import UniformTypeIdentifiers

struct ImageStudioView: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        HSplitView {
            // Left: Compact Tool Strip + Layer Tree
            VStack(spacing: 0) {
                toolStrip
                Divider()
                layersPanel
            }
            .frame(minWidth: 235, idealWidth: 265, maxWidth: 330)

            // Center: Metal GPU Canvas + Snap Guides + Draggable Before/After Wipe + Bottom Zoom Bar
            VStack(spacing: 0) {
                if vm.persona.showsQuickMagicBar {
                    HStack(spacing: 8) {
                        Label(vm.l10n.t("ai.magicBar"), systemImage: "sparkles")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.purple)
                        Button(vm.l10n.t("ai.autoColor")) { vm.runAIAutoColor() }.controlSize(.small)
                        Button(vm.l10n.t("action.visionCutout")) { vm.applyVisionCutoutToSelectedLayer() }.controlSize(.small)
                        Button(vm.l10n.t("ai.smartReframe")) { vm.runAISmartReframe() }.controlSize(.small)
                        Button(vm.l10n.t("action.addTextLayer")) { vm.addTextLayer() }.controlSize(.small)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.purple.opacity(0.08))
                    Divider()
                }

                GeometryReader { geo in
                    ZStack {
                        MetalCanvasView(
                            ciImage: vm.currentImageCI(),
                            beforeImage: vm.showBeforeAfter ? vm.ungradedImageCI() : nil,
                            splitRatio: vm.beforeAfterSplitRatio,
                            showCheckerboard: vm.showCheckerboard,
                            zoom: vm.canvasZoom,
                            pan: vm.canvasPan,
                            renderVersion: vm.imageRenderVersion,
                            onZoomDelta: { delta in
                                vm.canvasZoom = max(0.2, min(4.0, vm.canvasZoom + delta))
                            },
                            onPanDelta: { delta in
                                vm.canvasPan = CGSize(width: vm.canvasPan.width + delta.width, height: vm.canvasPan.height + delta.height)
                            },
                            onDragBegin: {
                                vm.beginInteractiveEdit(actionKey: "transform.section")
                            },
                            onDragDelta: { delta in
                                let scaled = CGSize(
                                    width: delta.width / max(0.2, vm.canvasZoom),
                                    height: delta.height / max(0.2, vm.canvasZoom)
                                )
                                vm.dragSelectedLayer(deltaCanvas: scaled)
                            },
                            onDragEnd: {
                                vm.clearCanvasSnapGuides()
                                vm.commitInteractiveEdit()
                            }
                        )

                        if vm.showCanvasGrid {
                            CanvasGridOverlay()
                                .allowsHitTesting(false)
                        }

                        // Figma/Photoshop Magenta Center Snap Guides
                        if vm.snapGuideX {
                            Rectangle()
                                .fill(Color.pink.opacity(0.85))
                                .frame(width: 1, height: geo.size.height)
                                .allowsHitTesting(false)
                        }
                        if vm.snapGuideY {
                            Rectangle()
                                .fill(Color.pink.opacity(0.85))
                                .frame(width: geo.size.width, height: 1)
                                .allowsHitTesting(false)
                        }

                        // Interactive Before/After Wipe Divider
                        if vm.showBeforeAfter {
                            let splitX = geo.size.width * CGFloat(vm.beforeAfterSplitRatio)
                            ZStack {
                                Rectangle()
                                    .fill(Color.white.opacity(0.9))
                                    .frame(width: 2, height: geo.size.height)
                                Circle()
                                    .fill(Color.accentColor)
                                    .frame(width: 24, height: 24)
                                    .overlay(Image(systemName: "arrow.left.and.right").font(.system(size: 10, weight: .bold)).foregroundStyle(.white))
                                    .shadow(radius: 3)
                            }
                            .position(x: splitX, y: geo.size.height * 0.5)
                            .gesture(
                                DragGesture()
                                    .onChanged { val in
                                        vm.beforeAfterSplitRatio = max(0.04, min(0.96, Double(val.location.x / max(1, geo.size.width))))
                                    }
                            )

                            HStack {
                                Text(vm.l10n.t("view.before"))
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.horizontal, 7).padding(.vertical, 3)
                                    .background(Capsule().fill(.black.opacity(0.7)))
                                    .foregroundStyle(.white)
                                Spacer()
                                Text(vm.l10n.t("view.after"))
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.horizontal, 7).padding(.vertical, 3)
                                    .background(Capsule().fill(Color.accentColor.opacity(0.9)))
                                    .foregroundStyle(.white)
                            }
                            .padding(10)
                            .frame(maxHeight: .infinity, alignment: .top)
                            .allowsHitTesting(false)
                        }
                    }
                }

                Divider()
                bottomCanvasBar
            }
            .frame(minWidth: 420)

            // Right: Progressive Disclosure Inspector
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let layer = vm.selectedLayer {
                        layerInspector(layer: layer)
                    } else {
                        Text(vm.l10n.t("common.layers"))
                            .foregroundStyle(.secondary)
                            .padding()
                    }
                }
                .padding(12)
            }
            .frame(minWidth: 280, idealWidth: 315, maxWidth: 375)
        }
    }

    private var toolStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                toolButton(icon: "cursorarrow", tool: .select, help: "V") { vm.activeImageTool = .select }
                toolButton(icon: "textformat", tool: .text, help: vm.l10n.t("action.addTextLayer")) { vm.addTextLayer() }
                toolButton(icon: "square.on.circle", tool: .shape, help: vm.l10n.t("action.addShapeLayer")) { vm.addShapeLayer() }
                toolButton(icon: "cube.transparent", tool: .model3D, help: vm.l10n.t("action.add3DLayer")) { vm.add3DLayer() }
                toolButton(icon: "slider.horizontal.3", tool: .maskBrush, help: vm.l10n.t("action.addAdjustmentLayer")) { vm.addAdjustmentLayer() }
            }

            HStack(spacing: 6) {
                Button { vm.importImageOrRAWPanel() } label: {
                    Label(vm.l10n.t("common.import"), systemImage: "photo.badge.plus")
                        .font(.system(size: 11))
                }
                .controlSize(.small)

                Button { vm.import3DModelPanel() } label: {
                    Label("3D", systemImage: "cube")
                        .font(.system(size: 11))
                }
                .controlSize(.small)

                Button { vm.applyVisionCutoutToSelectedLayer() } label: {
                    Label("Cutout", systemImage: "person.crop.rectangle")
                        .font(.system(size: 11))
                }
                .controlSize(.small)
                .help(vm.l10n.t("action.visionCutout"))
            }

            Button {
                vm.sendActiveImageToVideoTimeline()
            } label: {
                Label(vm.l10n.t("action.sendImageToVideo"), systemImage: "film.stack")
                    .font(.system(size: 11, weight: .medium))
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.small)
        }
        .padding(10)
    }

    private func toolButton(icon: String, tool: ImageTool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .frame(width: 30, height: 28)
                .background(RoundedRectangle(cornerRadius: 6).fill(vm.activeImageTool == tool ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.06)))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var layersPanel: some View {
        VStack(spacing: 0) {
            HStack {
                Text(vm.l10n.t("common.layers"))
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Button { vm.duplicateSelectedLayer() } label: { Image(systemName: "plus.square.on.square") }
                    .buttonStyle(.plain)
                    .help("\(vm.l10n.t("common.duplicate")) (⌘D)")
                Button { vm.moveSelectedLayer(direction: 1) } label: { Image(systemName: "arrow.up") }.buttonStyle(.plain)
                Button { vm.moveSelectedLayer(direction: -1) } label: { Image(systemName: "arrow.down") }.buttonStyle(.plain)
                Button { vm.deleteSelectedLayer() } label: { Image(systemName: "trash") }.buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            let layers = (vm.activeImageDocument?.layers ?? []).reversed()
            List(Array(layers), selection: $vm.selectedLayerID) { layer in
                HStack(spacing: 7) {
                    Button {
                        toggleLayerVisibility(layer.id)
                    } label: {
                        Image(systemName: layer.isVisible ? "eye.fill" : "eye.slash")
                            .font(.system(size: 11))
                            .foregroundStyle(layer.isVisible ? .primary : .secondary)
                    }
                    .buttonStyle(.plain)

                    Image(systemName: iconForLayer(layer.kind))
                        .font(.system(size: 11))
                        .foregroundStyle(Color.accentColor)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(layer.name)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        Text("\(vm.l10n.t(layer.kind.localizationKey)) · \(Int(layer.opacity * 100))%")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()

                    Button {
                        toggleLayerLock(layer.id)
                    } label: {
                        Image(systemName: layer.isLocked ? "lock.fill" : "lock.open")
                            .font(.system(size: 10))
                            .foregroundStyle(layer.isLocked ? Color.orange : Color.secondary.opacity(0.45))
                    }
                    .buttonStyle(.plain)
                }
                .tag(layer.id)
                .padding(.vertical, 2)
                .contextMenu {
                    Button(vm.l10n.t("common.duplicate")) {
                        vm.selectedLayerID = layer.id
                        vm.duplicateSelectedLayer()
                    }
                    Button(layer.isLocked ? "Unlock" : "Lock") {
                        toggleLayerLock(layer.id)
                    }
                    Divider()
                    Button(vm.l10n.t("common.delete"), role: .destructive) {
                        vm.selectedLayerID = layer.id
                        vm.deleteSelectedLayer()
                    }
                }
            }
        }
    }

    private func toggleLayerVisibility(_ id: UUID) {
        vm.mutateProject(actionKey: "common.layers") { proj in
            let dIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            if let lIdx = proj.imageDocuments[dIdx].layers.firstIndex(where: { $0.id == id }) {
                proj.imageDocuments[dIdx].layers[lIdx].isVisible.toggle()
            }
        }
    }

    private func toggleLayerLock(_ id: UUID) {
        vm.mutateProject(actionKey: "common.layers") { proj in
            let dIdx = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
            if let lIdx = proj.imageDocuments[dIdx].layers.firstIndex(where: { $0.id == id }) {
                proj.imageDocuments[dIdx].layers[lIdx].isLocked.toggle()
            }
        }
    }

    private var bottomCanvasBar: some View {
        HStack(spacing: 10) {
            if let doc = vm.activeImageDocument {
                Text("\(doc.width) × \(doc.height) · \(doc.colorSpace.rawValue)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Toggle(vm.l10n.t("canvas.checkerboard"), isOn: $vm.showCheckerboard)
                .toggleStyle(.checkbox)
                .controlSize(.small)
            Toggle(vm.l10n.t("view.beforeAfter"), isOn: $vm.showBeforeAfter)
                .toggleStyle(.checkbox)
                .controlSize(.small)
            Toggle("Grid", isOn: $vm.showCanvasGrid)
                .toggleStyle(.checkbox)
                .controlSize(.small)
            Slider(value: $vm.canvasZoom, in: 0.25...4.0)
                .frame(width: 100)
                .controlSize(.small)
            Text("\(Int(vm.canvasZoom * 100))%")
                .font(.system(size: 11, design: .monospaced))
                .frame(width: 42)
            Button(vm.l10n.t("common.fit")) {
                vm.canvasZoom = 1.0
                vm.canvasPan = .zero
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }

    @ViewBuilder
    private func layerInspector(layer: ImageLayer) -> some View {
        let layerBinding = Binding<ImageLayer>(
            get: { vm.selectedLayer ?? layer },
            set: { updated in vm.updateSelectedLayer { $0 = updated } }
        )

        HStack {
            TextField("Layer", text: layerBinding.name)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, weight: .semibold))
        }

        // Shape Spec (Full Vector Shape Inspector + Color Pickers)
        if layer.kind == .shape {
            InspectorCard(title: vm.l10n.t("shape.section")) {
                let shapeBinding = Binding<ShapeSpec>(
                    get: { layerBinding.wrappedValue.shapeSpec ?? ShapeSpec() },
                    set: { layerBinding.wrappedValue.shapeSpec = $0 }
                )
                Picker("Kind", selection: shapeBinding.kind) {
                    ForEach(ShapePrimitiveKind.allCases, id: \.self) { sk in
                        Text(sk.rawValue.capitalized).tag(sk)
                    }
                }
                .controlSize(.small)

                ColorPicker(vm.l10n.t("shape.fill"), selection: Binding(
                    get: { swiftUIColor(from: shapeBinding.wrappedValue.fillColor) },
                    set: { shapeBinding.wrappedValue.fillColor = rgbaColor(from: $0) }
                ))
                .controlSize(.small)

                Toggle(vm.l10n.t("shape.gradient"), isOn: shapeBinding.useGradient)
                    .controlSize(.small)
                if shapeBinding.wrappedValue.useGradient {
                    ColorPicker(vm.l10n.t("shape.secondary"), selection: Binding(
                        get: { swiftUIColor(from: shapeBinding.wrappedValue.secondaryColor ?? .accentPurple) },
                        set: { shapeBinding.wrappedValue.secondaryColor = rgbaColor(from: $0) }
                    ))
                    .controlSize(.small)
                }

                LabeledSliderRow(vm.l10n.t("shape.cornerRadius"), value: shapeBinding.cornerRadius, in: 0...200, defaultValue: 24, format: "%.0f")
                LabeledSliderRow(vm.l10n.t("shape.strokeWidth"), value: shapeBinding.strokeWidth, in: 0...30, defaultValue: 0, format: "%.0f")
            }
        }

        // Text Spec + Color Pickers
        if layer.kind == .text {
            InspectorCard(title: vm.l10n.t("layer.kind.text")) {
                let textBinding = Binding<TextStyleSpec>(
                    get: { layerBinding.wrappedValue.textSpec ?? TextStyleSpec() },
                    set: { layerBinding.wrappedValue.textSpec = $0 }
                )
                TextEditor(text: textBinding.text)
                    .font(.system(size: 12))
                    .frame(height: 60)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.15)))
                ColorPicker("Text Color", selection: Binding(
                    get: { swiftUIColor(from: textBinding.wrappedValue.color) },
                    set: { textBinding.wrappedValue.color = rgbaColor(from: $0) }
                ))
                .controlSize(.small)
                LabeledSliderRow("Font Size", value: textBinding.fontSize, in: 14...220, defaultValue: 72, format: "%.0f")
                LabeledSliderRow("Tracking", value: textBinding.letterSpacing, in: -4...20, defaultValue: 0, format: "%.1f")
            }
        }

        // 3D Object Spec
        if layer.kind == .model3D {
            InspectorCard(title: vm.l10n.t("model3d.section")) {
                let specBinding = Binding<Model3DSpec>(
                    get: { layerBinding.wrappedValue.model3DSpec ?? Model3DSpec() },
                    set: { layerBinding.wrappedValue.model3DSpec = $0 }
                )
                Picker(vm.l10n.t("model3d.primitive"), selection: specBinding.primitive) {
                    ForEach(Model3DPrimitiveKind.allCases, id: \.self) { p in
                        Text(p.rawValue.capitalized).tag(p)
                    }
                }
                .controlSize(.small)
                ColorPicker("Material Tint", selection: Binding(
                    get: { swiftUIColor(from: specBinding.wrappedValue.tintColor) },
                    set: { specBinding.wrappedValue.tintColor = rgbaColor(from: $0) }
                ))
                .controlSize(.small)
                LabeledSliderRow(vm.l10n.t("model3d.metalness"), value: specBinding.metalness, in: 0...1, defaultValue: 0.65)
                LabeledSliderRow(vm.l10n.t("model3d.roughness"), value: specBinding.roughness, in: 0.05...1, defaultValue: 0.25)
                LabeledSliderRow(vm.l10n.t("model3d.light"), value: specBinding.lightIntensity, in: 0.2...3, defaultValue: 1.2)
            }
        }

        // RAW Develop Spec
        if layer.kind == .rawImage {
            InspectorCard(title: vm.l10n.t("raw.section")) {
                let rawBinding = Binding<RAWDevelopSettings>(
                    get: { layerBinding.wrappedValue.rawSettings ?? RAWDevelopSettings() },
                    set: { layerBinding.wrappedValue.rawSettings = $0 }
                )
                LabeledSliderRow(vm.l10n.t("raw.exposureEV"), value: rawBinding.exposureEV, in: -3...3, defaultValue: 0)
                LabeledSliderRow(vm.l10n.t("raw.temperature"), value: rawBinding.temperature, in: 2500...9500, defaultValue: 5500, format: "%.0fK")
                LabeledSliderRow(vm.l10n.t("raw.shadowBoost"), value: rawBinding.shadowBoost, in: 0...1, defaultValue: 0.25)
                LabeledSliderRow(vm.l10n.t("raw.highlightRecovery"), value: rawBinding.highlightRecovery, in: 0...1, defaultValue: 0.2)
                LabeledSliderRow(vm.l10n.t("raw.lumaNoise"), value: rawBinding.luminanceNoiseReduction, in: 0...1, defaultValue: 0.1)
                LabeledSliderRow(vm.l10n.t("raw.sharpness"), value: rawBinding.sharpness, in: 0...1, defaultValue: 0.35)
            }
        }

        TransformInspectorSection(
            l10n: vm.l10n,
            transform: layerBinding.transform,
            opacity: layerBinding.opacity,
            blendMode: layerBinding.blendMode
        )

        ColorGradingSection(
            l10n: vm.l10n,
            adjustments: layerBinding.colorAdjustments,
            histogram: vm.rgbHistogram,
            onLoadLUT: { vm.importLUTForSelectedLayer() }
        )

        VisualEffectsSection(
            l10n: vm.l10n,
            availableEffects: vm.renderEngine.allAvailableEffects(),
            effects: layerBinding.effects
        )

        InspectorCard(title: vm.l10n.t("mask.none"), initiallyExpanded: false) {
            Picker("", selection: layerBinding.mask.kind) {
                ForEach(MaskKind.allCases, id: \.self) { mk in
                    Text(vm.l10n.t(mk.localizationKey)).tag(mk)
                }
            }
            .labelsHidden()
            .controlSize(.small)
            if layerBinding.wrappedValue.mask.kind != .none {
                Toggle(vm.l10n.t("mask.inverted"), isOn: layerBinding.mask.inverted)
                    .controlSize(.small)
                LabeledSliderRow(vm.l10n.t("mask.feather"), value: layerBinding.mask.feather, in: 0...60, defaultValue: 12, format: "%.0f")
            }
        }
    }

    private func iconForLayer(_ kind: ImageLayerKind) -> String {
        switch kind {
        case .raster: return "photo"
        case .rawImage: return "camera.aperture"
        case .shape: return "square.on.circle"
        case .text: return "textformat"
        case .model3D: return "cube.transparent"
        case .adjustment: return "slider.horizontal.3"
        case .group: return "folder"
        case .nestedComp: return "square.stack.3d.up"
        }
    }
}

private struct CanvasGridOverlay: View {
    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 64
            var path = Path()
            for x in stride(from: 0, through: size.width, by: step) {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: 0, through: size.height, by: step) {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
            ctx.stroke(path, with: .color(.white.opacity(0.08)), lineWidth: 1)
        }
    }
}
