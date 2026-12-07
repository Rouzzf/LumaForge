import LumaCore
import SwiftUI
import UniformTypeIdentifiers

struct ImageStudioView: View {
    @Bindable var vm: StudioViewModel
    @State private var lastHandleTranslation: CGSize = .zero
    @State private var isHandleEditing: Bool = false

    var body: some View {
        HSplitView {
            // Left: Compact Tool Strip + Layer Tree
            VStack(spacing: 0) {
                toolStrip
                Divider()
                layersPanel
            }
            .frame(minWidth: 200, idealWidth: 235, maxWidth: 290)

            // Center: Metal GPU Canvas + Snap Guides + Draggable Before/After Wipe + Bottom Zoom Bar
            VStack(spacing: 0) {
                if vm.persona.showsQuickMagicBar {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Label(vm.l10n.t("ai.magicBar"), systemImage: "sparkles")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.purple)
                                .fixedSize()
                            StudioPillButton(title: vm.l10n.t("ai.autoColor"), systemImage: "wand.and.rays", height: 24) { vm.runAIAutoColor() }
                            StudioPillButton(title: vm.l10n.t("action.visionCutout"), systemImage: "person.crop.rectangle", height: 24) { vm.applyVisionCutoutToSelectedLayer() }
                            StudioPillButton(title: vm.l10n.t("ai.smartReframe"), systemImage: "aspectratio", height: 24) { vm.runAISmartReframe() }
                            StudioPillButton(title: vm.l10n.t("action.addTextLayer"), systemImage: "textformat", height: 24) { vm.addTextLayer() }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                    }
                    .background(Color.purple.opacity(0.08))
                    Divider()
                }

                GeometryReader { geo in
                    let docW = max(1.0, CGFloat(vm.activeImageDocument?.width ?? 1920))
                    let docH = max(1.0, CGFloat(vm.activeImageDocument?.height ?? 1080))
                    ZStack {
                        MetalCanvasView(
                            ciImage: vm.currentImageCI(),
                            beforeImage: vm.showBeforeAfter ? vm.ungradedImageCI() : nil,
                            splitRatio: vm.beforeAfterSplitRatio,
                            showCheckerboard: vm.showCheckerboard,
                            zoom: vm.canvasZoom,
                            pan: vm.canvasPan,
                            renderVersion: vm.imageRenderVersion,
                            docSize: CGSize(width: docW, height: docH),
                            isPaintMode: vm.activeImageTool == .brush || vm.activeImageTool == .eraser || vm.activeImageTool == .maskBrush || vm.activeImageTool == .marquee,
                            isTapOnlyMode: vm.activeImageTool == .eyedropper || vm.activeImageTool == .pen,
                            cursorMode: (vm.activeImageTool == .eyedropper ? .eyedropper : ((vm.activeImageTool == .brush || vm.activeImageTool == .eraser || vm.activeImageTool == .maskBrush || vm.activeImageTool == .marquee || vm.activeImageTool == .pen) ? .crosshair : .arrow)),
                            onZoomDelta: { delta in
                                vm.canvasZoom = max(0.2, min(4.0, vm.canvasZoom + delta))
                            },
                            onPanDelta: { delta in
                                vm.canvasPan = CGSize(width: vm.canvasPan.width + delta.width, height: vm.canvasPan.height + delta.height)
                            },
                            onTapNormalized: { pt in
                                if vm.activeImageTool == .eyedropper {
                                    vm.sampleCanvasColor(atNormalizedPoint: pt)
                                } else if vm.activeImageTool == .pen {
                                    vm.addPenAnchorPoint(normalizedPoint: pt)
                                } else {
                                    vm.editingTextInline = false
                                    vm.hitTestAndSelectLayer(normalizedPoint: pt)
                                }
                            },
                            onDoubleTapNormalized: { pt in
                                vm.hitTestAndSelectLayer(normalizedPoint: pt)
                                if vm.selectedLayer?.kind == .text {
                                    vm.editingTextInline = true
                                }
                            },
                            onPaintBegin: { pt in
                                vm.beginPaintStroke(normalizedPoint: pt)
                            },
                            onPaintMove: { pt in
                                vm.appendPaintPoint(normalizedPoint: pt)
                            },
                            onPaintEnd: {
                                vm.endPaintStroke()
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

                        // Marquee Marching-Ants Selection Overlay
                        if let sel = vm.activeSelectionRect, !vm.showBeforeAfter {
                            let ptScale = min(geo.size.width / docW, geo.size.height / docH) * 0.90 * vm.canvasZoom
                            let ptDrawW = docW * ptScale
                            let ptDrawH = docH * ptScale
                            let ptDx = (geo.size.width - ptDrawW) * 0.5 + vm.canvasPan.width
                            let ptTopY = (geo.size.height - ptDrawH) * 0.5 + vm.canvasPan.height
                            let sRect = CGRect(
                                x: ptDx + CGFloat(sel.x) * ptDrawW,
                                y: ptTopY + CGFloat(sel.y) * ptDrawH,
                                width: CGFloat(sel.width) * ptDrawW,
                                height: CGFloat(sel.height) * ptDrawH
                            )
                            Rectangle()
                                .stroke(Color.black, lineWidth: 1.5)
                                .overlay(Rectangle().stroke(Color.white, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                                .frame(width: sRect.width, height: sRect.height)
                                .position(x: sRect.midX, y: sRect.midY)
                                .allowsHitTesting(false)
                        }

                        // Pen Path Anchor Overlay
                        if vm.activeImageTool == .pen,
                           let pts = vm.selectedLayer?.shapeSpec?.pathPoints,
                           !pts.isEmpty {
                            let ptScale = min(geo.size.width / docW, geo.size.height / docH) * 0.90 * vm.canvasZoom
                            let ptDrawW = docW * ptScale
                            let ptDrawH = docH * ptScale
                            let ptDx = (geo.size.width - ptDrawW) * 0.5 + vm.canvasPan.width
                            let ptTopY = (geo.size.height - ptDrawH) * 0.5 + vm.canvasPan.height
                            ForEach(Array(pts.enumerated()), id: \.offset) { _, pt in
                                Circle()
                                    .fill(Color.white)
                                    .overlay(Circle().stroke(Color.accentColor, lineWidth: 1.8))
                                    .frame(width: 8, height: 8)
                                    .position(
                                        x: ptDx + CGFloat(pt.anchorX) * ptDrawW,
                                        y: ptTopY + CGFloat(1.0 - pt.anchorY) * ptDrawH
                                    )
                                    .allowsHitTesting(false)
                            }
                        }

                        // Interactive Crop Overlay
                        if vm.activeImageTool == .crop && !vm.showBeforeAfter {
                            let ptScale = min(geo.size.width / docW, geo.size.height / docH) * 0.90 * vm.canvasZoom
                            let ptDrawW = docW * ptScale
                            let ptDrawH = docH * ptScale
                            let ptDx = (geo.size.width - ptDrawW) * 0.5 + vm.canvasPan.width
                            let ptTopY = (geo.size.height - ptDrawH) * 0.5 + vm.canvasPan.height
                            CanvasCropOverlay(
                                canvasRect: CGRect(x: ptDx, y: ptTopY, width: ptDrawW, height: ptDrawH),
                                cropRect: $vm.cropRect
                            )
                        }

                        // Interactive Selection Bounding Box & Transform Handles
                        if vm.activeImageTool == .select,
                           !vm.showBeforeAfter,
                           let normBounds = vm.selectedLayerNormalizedBounds() {
                            let ptScale = min(geo.size.width / docW, geo.size.height / docH) * 0.90 * vm.canvasZoom
                            let ptDrawW = docW * ptScale
                            let ptDrawH = docH * ptScale
                            let ptDx = (geo.size.width - ptDrawW) * 0.5 + vm.canvasPan.width
                            let ptTopY = (geo.size.height - ptDrawH) * 0.5 + vm.canvasPan.height
                            let boxRect = CGRect(
                                x: ptDx + normBounds.minX * ptDrawW,
                                y: ptTopY + normBounds.minY * ptDrawH,
                                width: max(16, normBounds.width * ptDrawW),
                                height: max(16, normBounds.height * ptDrawH)
                            )
                            SelectionBoundingBoxOverlay(
                                boxRect: boxRect,
                                onBegin: {
                                    if !isHandleEditing {
                                        isHandleEditing = true
                                        vm.beginInteractiveEdit(actionKey: "transform.section")
                                    }
                                },
                                onScaleDelta: { deltaScale in
                                    vm.scaleSelectedLayer(deltaScale: deltaScale)
                                },
                                onRotateDelta: { deltaDeg in
                                    vm.rotateSelectedLayer(deltaDegrees: deltaDeg)
                                },
                                onEnd: {
                                    isHandleEditing = false
                                    lastHandleTranslation = .zero
                                    vm.commitInteractiveEdit()
                                },
                                lastTranslation: $lastHandleTranslation
                            )
                        }

                        // Inline Double-Click Text Editor Overlay
                        if vm.editingTextInline, let sel = vm.selectedLayer, sel.kind == .text {
                            VStack(spacing: 8) {
                                HStack(spacing: 6) {
                                    Image(systemName: "textformat")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(Color.accentColor)
                                    Text(sel.name)
                                        .font(.system(size: 11, weight: .semibold))
                                    Spacer()
                                    Button(vm.l10n.t("common.done")) {
                                        vm.editingTextInline = false
                                    }
                                    .controlSize(.small)
                                }
                                TextField(
                                    "",
                                    text: Binding(
                                        get: { vm.selectedLayer?.textSpec?.text ?? sel.textSpec?.text ?? "" },
                                        set: { newVal in
                                            vm.updateSelectedLayer { l in
                                                var spec = l.textSpec ?? TextStyleSpec()
                                                spec.text = newVal
                                                l.textSpec = spec
                                            }
                                        }
                                    )
                                )
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 13))
                                .onSubmit { vm.editingTextInline = false }
                            }
                            .padding(10)
                            .frame(width: 280)
                            .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.accentColor.opacity(0.6), lineWidth: 1))
                            .shadow(radius: 10)
                            .position(x: geo.size.width * 0.5, y: max(54, geo.size.height * 0.16))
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
            .frame(minWidth: 340)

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
            .frame(minWidth: 260, idealWidth: 290, maxWidth: 350)
        }
    }

    private var toolStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 5), spacing: 5) {
                StudioIconButton(systemImage: "cursorarrow", size: 28, isActive: vm.activeImageTool == .select, helpText: "V") { vm.activeImageTool = .select }
                StudioIconButton(systemImage: "rectangle.dashed", size: 28, isActive: vm.activeImageTool == .marquee, helpText: "\(vm.l10n.t("tool.marquee")) (M)") { vm.activeImageTool = .marquee }
                StudioIconButton(systemImage: "pencil.tip", size: 28, isActive: vm.activeImageTool == .pen, helpText: "\(vm.l10n.t("tool.pen")) (P)") { vm.activeImageTool = .pen }
                StudioIconButton(systemImage: "paintbrush.pointed", size: 28, isActive: vm.activeImageTool == .brush, helpText: "\(vm.l10n.t("tool.brush")) (B)") { vm.activeImageTool = .brush }
                StudioIconButton(systemImage: "eraser", size: 28, isActive: vm.activeImageTool == .eraser, helpText: "\(vm.l10n.t("tool.eraser")) (E)") { vm.activeImageTool = .eraser }
                StudioIconButton(systemImage: "eyedropper", size: 28, isActive: vm.activeImageTool == .eyedropper, helpText: "\(vm.l10n.t("tool.eyedropper")) (I)") { vm.activeImageTool = .eyedropper }
                StudioIconButton(systemImage: "crop", size: 28, isActive: vm.activeImageTool == .crop, helpText: "\(vm.l10n.t("tool.crop")) (C)") {
                    vm.cropRect = Rect2D(x: 0.1, y: 0.1, width: 0.8, height: 0.8)
                    vm.activeImageTool = .crop
                }
                StudioIconButton(systemImage: "circle.lefthalf.filled", size: 28, isActive: vm.activeImageTool == .maskBrush, helpText: "\(vm.l10n.t("tool.maskBrush")) (Q)") { vm.activeImageTool = .maskBrush }
                StudioIconButton(systemImage: "textformat", size: 28, isActive: vm.activeImageTool == .text, helpText: "\(vm.l10n.t("action.addTextLayer")) (T)") { vm.addTextLayer() }
                StudioIconButton(systemImage: "square.on.circle", size: 28, isActive: vm.activeImageTool == .shape, helpText: vm.l10n.t("action.addShapeLayer")) { vm.addShapeLayer() }
                StudioIconButton(systemImage: "cube.transparent", size: 28, isActive: vm.activeImageTool == .model3D, helpText: vm.l10n.t("action.add3DLayer")) { vm.add3DLayer() }
                StudioIconButton(systemImage: "slider.horizontal.3", size: 28, helpText: vm.l10n.t("action.addAdjustmentLayer")) { vm.addAdjustmentLayer() }
                StudioIconButton(systemImage: "photo.badge.plus", size: 28, helpText: vm.l10n.t("action.importImage")) { vm.importImageOrRAWPanel() }
                StudioIconButton(systemImage: "person.crop.rectangle", size: 28, helpText: vm.l10n.t("action.visionCutout")) { vm.applyVisionCutoutToSelectedLayer() }
            }

            Button {
                vm.sendActiveImageToVideoTimeline()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "film.stack")
                        .font(.system(size: 11))
                    Text(vm.l10n.t("action.sendImageToVideo"))
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.07)))
            }
            .buttonStyle(.plain)
        }
        .padding(10)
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
                Menu {
                    Button(vm.l10n.t("action.flipH")) { vm.flipSelectedLayer(horizontal: true) }
                    Button(vm.l10n.t("action.flipV")) { vm.flipSelectedLayer(horizontal: false) }
                    Button(vm.l10n.t("action.clearPaint")) { vm.clearSelectedLayerPaintStrokes() }
                    Divider()
                    Button(vm.l10n.t("action.flattenVisible")) { vm.flattenVisibleLayers() }
                    Button(vm.l10n.t("action.import3D")) { vm.import3DModelPanel() }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                Button { vm.deleteSelectedLayer() } label: { Image(systemName: "trash") }.buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            HStack(spacing: 4) {
                alignmentButton("align.horizontal.left", alignment: .left)
                alignmentButton("align.horizontal.center", alignment: .centerH)
                alignmentButton("align.horizontal.right", alignment: .right)
                Divider().frame(height: 14)
                alignmentButton("align.vertical.top", alignment: .top)
                alignmentButton("align.vertical.center", alignment: .centerV)
                alignmentButton("align.vertical.bottom", alignment: .bottom)
                Divider().frame(height: 14)
                Button { vm.distributeSelectedLayers(horizontal: true) } label: {
                    Image(systemName: "rectangle.split.3x1").font(.system(size: 10.5)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(vm.l10n.t("align.distributeH"))
                .disabled(vm.selectedLayerIDs.count < 3)

                Button { vm.distributeSelectedLayers(horizontal: false) } label: {
                    Image(systemName: "rectangle.split.1x2").font(.system(size: 10.5)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(vm.l10n.t("align.distributeV"))
                .disabled(vm.selectedLayerIDs.count < 3)
                Spacer()
                if vm.selectedLayerIDs.count > 1 {
                    Text("\(vm.selectedLayerIDs.count)")
                        .font(.system(size: 10, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.accentColor.opacity(0.2)))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)

            Divider()

            let layers = (vm.activeImageDocument?.layers ?? []).reversed()
            List(Array(layers), selection: Binding<Set<UUID>>(
                get: {
                    if !vm.selectedLayerIDs.isEmpty { return vm.selectedLayerIDs }
                    return vm.selectedLayerID.map { Set([$0]) } ?? []
                },
                set: { newSelection in
                    vm.selectedLayerIDs = newSelection
                    if let first = newSelection.first {
                        if let current = vm.selectedLayerID, newSelection.contains(current) {
                            // keep primary inspector layer if still inside multi-selection
                        } else {
                            vm.selectedLayerID = first
                        }
                    } else {
                        vm.selectedLayerID = nil
                    }
                }
            )) { layer in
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

    private func alignmentButton(_ systemImage: String, alignment: LayerAlignment) -> some View {
        Button {
            vm.alignSelectedLayers(alignment)
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help(vm.l10n.t(alignment.localizationKey))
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
        HStack(spacing: 8) {
            if let doc = vm.activeImageDocument {
                Text("\(doc.width)×\(doc.height)")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if vm.activeImageTool == .brush || vm.activeImageTool == .eraser || vm.activeImageTool == .maskBrush || vm.activeImageTool == .eyedropper {
                Divider().frame(height: 16)
                if vm.activeImageTool != .eyedropper {
                    Text(vm.l10n.t("brush.size"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Slider(value: $vm.brushSize, in: 4...160)
                        .frame(width: 64)
                        .controlSize(.small)
                    Text(vm.l10n.t("brush.hardness"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Slider(value: $vm.brushHardness, in: 0.1...1.0)
                        .frame(width: 52)
                        .controlSize(.small)
                }
                if vm.activeImageTool == .brush || vm.activeImageTool == .eyedropper {
                    ColorPicker("", selection: Binding(
                        get: { swiftUIColor(from: vm.brushColor) },
                        set: { vm.brushColor = rgbaColor(from: $0) }
                    ))
                    .labelsHidden()
                    .controlSize(.small)
                }
            } else if vm.activeImageTool == .crop {
                Divider().frame(height: 16)
                Button(vm.l10n.t("crop.apply")) {
                    vm.applyCanvasCrop()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                Button(vm.l10n.t("common.cancel")) {
                    vm.activeImageTool = .select
                }
                .controlSize(.small)
            } else if vm.activeImageTool == .pen {
                Divider().frame(height: 16)
                Button(vm.l10n.t("pen.finish")) {
                    vm.finishPenPath(closed: true)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                Button(vm.l10n.t("common.cancel")) {
                    vm.finishPenPath(closed: false)
                }
                .controlSize(.small)
            } else if vm.activeSelectionRect != nil {
                Divider().frame(height: 16)
                Button(vm.l10n.t("selection.mask")) { vm.applyMaskFromSelection(inverted: false) }.controlSize(.small)
                Button(vm.l10n.t("selection.invertMask")) { vm.applyMaskFromSelection(inverted: true) }.controlSize(.small)
                Button(vm.l10n.t("selection.crop")) { vm.cropToSelection() }.controlSize(.small)
                Button(vm.l10n.t("selection.clear")) { vm.activeSelectionRect = nil }.controlSize(.small)
            }
            Spacer()
            StudioIconButton(
                systemImage: "checkerboard.rectangle",
                size: 24,
                isActive: vm.showCheckerboard,
                helpText: vm.l10n.t("canvas.checkerboard")
            ) { vm.showCheckerboard.toggle() }

            StudioIconButton(
                systemImage: "rectangle.split.2x1",
                size: 24,
                isActive: vm.showBeforeAfter,
                helpText: "\(vm.l10n.t("view.beforeAfter")) (\\)"
            ) { vm.showBeforeAfter.toggle() }

            StudioIconButton(
                systemImage: "grid",
                size: 24,
                isActive: vm.showCanvasGrid,
                helpText: "Grid"
            ) { vm.showCanvasGrid.toggle() }

            Slider(value: $vm.canvasZoom, in: 0.25...4.0)
                .frame(width: 76)
                .controlSize(.small)
            Text("\(Int(vm.canvasZoom * 100))%")
                .font(.system(size: 10.5, design: .monospaced))
                .frame(width: 36)
            StudioIconButton(
                systemImage: "arrow.up.left.and.arrow.down.right",
                size: 24,
                helpText: vm.l10n.t("common.fit")
            ) {
                vm.canvasZoom = 1.0
                vm.canvasPan = .zero
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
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
            scopes: vm.videoScopes,
            onLoadLUT: { vm.importLUTForSelectedLayer() }
        )

        InspectorCard(title: vm.l10n.t("tokens.section"), initiallyExpanded: false) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(vm.project.designTokens.colors) { token in
                    Button {
                        vm.applyColorToken(token)
                    } label: {
                        Circle()
                            .fill(swiftUIColor(from: token.color))
                            .frame(width: 20, height: 20)
                            .overlay(Circle().stroke(Color.primary.opacity(0.25), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help(token.name)
                }
                Button {
                    vm.addCurrentColorAsToken()
                } label: {
                    Circle()
                        .fill(Color.primary.opacity(0.08))
                        .frame(width: 20, height: 20)
                        .overlay(Image(systemName: "plus").font(.system(size: 10, weight: .bold)))
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                Button(vm.l10n.t("handoff.copySwiftUI")) {
                    vm.copyLayerHandoffCode(swiftUI: true)
                }
                .controlSize(.small)
                Button(vm.l10n.t("handoff.copyCSS")) {
                    vm.copyLayerHandoffCode(swiftUI: false)
                }
                .controlSize(.small)
            }
        }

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

private struct SelectionBoundingBoxOverlay: View {
    let boxRect: CGRect
    let onBegin: () -> Void
    let onScaleDelta: (Double) -> Void
    let onRotateDelta: (Double) -> Void
    let onEnd: () -> Void
    @Binding var lastTranslation: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle()
                .stroke(Color.accentColor.opacity(0.92), style: StrokeStyle(lineWidth: 1.5))
                .frame(width: boxRect.width, height: boxRect.height)
                .position(x: boxRect.midX, y: boxRect.midY)
                .allowsHitTesting(false)

            Path { p in
                p.move(to: CGPoint(x: boxRect.midX, y: boxRect.minY))
                p.addLine(to: CGPoint(x: boxRect.midX, y: boxRect.minY - 16))
            }
            .stroke(Color.accentColor.opacity(0.85), lineWidth: 1.2)
            .allowsHitTesting(false)

            // Rotation handle
            Circle()
                .fill(Color.white)
                .overlay(Circle().stroke(Color.accentColor, lineWidth: 1.6))
                .frame(width: 10, height: 10)
                .position(x: boxRect.midX, y: boxRect.minY - 18)
                .gesture(
                    DragGesture(coordinateSpace: .global)
                        .onChanged { val in
                            onBegin()
                            let dx = val.translation.width - lastTranslation.width
                            lastTranslation = val.translation
                            onRotateDelta(dx * 0.55)
                        }
                        .onEnded { _ in onEnd() }
                )

            // 4 corner scale handles
            cornerHandle(x: boxRect.minX, y: boxRect.minY, signX: -1, signY: -1)
            cornerHandle(x: boxRect.maxX, y: boxRect.minY, signX: 1, signY: -1)
            cornerHandle(x: boxRect.minX, y: boxRect.maxY, signX: -1, signY: 1)
            cornerHandle(x: boxRect.maxX, y: boxRect.maxY, signX: 1, signY: 1)
        }
    }

    private func cornerHandle(x: CGFloat, y: CGFloat, signX: CGFloat, signY: CGFloat) -> some View {
        Rectangle()
            .fill(Color.white)
            .overlay(Rectangle().stroke(Color.accentColor, lineWidth: 1.5))
            .frame(width: 8, height: 8)
            .position(x: x, y: y)
            .gesture(
                DragGesture(coordinateSpace: .global)
                    .onChanged { val in
                        onBegin()
                        let dx = val.translation.width - lastTranslation.width
                        let dy = val.translation.height - lastTranslation.height
                        lastTranslation = val.translation
                        onScaleDelta((dx * signX + dy * signY) * 0.004)
                    }
                    .onEnded { _ in onEnd() }
            )
    }
}

private struct CanvasCropOverlay: View {
    let canvasRect: CGRect
    @Binding var cropRect: Rect2D
    @State private var baseRect: Rect2D?

    var body: some View {
        let x = canvasRect.minX + CGFloat(cropRect.x) * canvasRect.width
        let y = canvasRect.minY + CGFloat(cropRect.y) * canvasRect.height
        let w = CGFloat(cropRect.width) * canvasRect.width
        let h = CGFloat(cropRect.height) * canvasRect.height

        ZStack(alignment: .topLeading) {
            // Dimmed outside region inside canvas
            Path { p in
                p.addRect(canvasRect)
                p.addRect(CGRect(x: x, y: y, width: w, height: h))
            }
            .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
            .allowsHitTesting(false)

            // Rule-of-thirds crop border
            Rectangle()
                .stroke(Color.white, lineWidth: 1.5)
                .frame(width: w, height: h)
                .position(x: x + w * 0.5, y: y + h * 0.5)
                .allowsHitTesting(false)

            // 4 corner crop handles
            cropCorner(cx: x, cy: y, isLeft: true, isTop: true)
            cropCorner(cx: x + w, cy: y, isLeft: false, isTop: true)
            cropCorner(cx: x, cy: y + h, isLeft: true, isTop: false)
            cropCorner(cx: x + w, cy: y + h, isLeft: false, isTop: false)
        }
    }

    private func cropCorner(cx: CGFloat, cy: CGFloat, isLeft: Bool, isTop: Bool) -> some View {
        Circle()
            .fill(Color.white)
            .overlay(Circle().stroke(Color.orange, lineWidth: 2))
            .frame(width: 11, height: 11)
            .position(x: cx, y: cy)
            .gesture(
                DragGesture(coordinateSpace: .global)
                    .onChanged { val in
                        if baseRect == nil { baseRect = cropRect }
                        guard let start = baseRect else { return }
                        let dxNorm = Double(val.translation.width / max(1, canvasRect.width))
                        let dyNorm = Double(val.translation.height / max(1, canvasRect.height))
                        var r = start
                        if isLeft {
                            let newX = max(0, min(start.x + start.width - 0.1, start.x + dxNorm))
                            r.width = (start.x + start.width) - newX
                            r.x = newX
                        } else {
                            r.width = max(0.1, min(1.0 - start.x, start.width + dxNorm))
                        }
                        if isTop {
                            let newY = max(0, min(start.y + start.height - 0.1, start.y + dyNorm))
                            r.height = (start.y + start.height) - newY
                            r.y = newY
                        } else {
                            r.height = max(0.1, min(1.0 - start.y, start.height + dyNorm))
                        }
                        cropRect = r
                    }
                    .onEnded { _ in baseRect = nil }
            )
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
