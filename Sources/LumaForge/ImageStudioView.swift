import LumaCore
import LumaRender
import SwiftUI
import UniformTypeIdentifiers

struct ImageStudioView: View {
    @Bindable var vm: StudioViewModel
    @State private var lastHandleTranslation: CGSize = .zero
    @State private var isHandleEditing: Bool = false

    var body: some View {
        HStack(spacing: 0) {
            // Left Zone: Non-cramping Persona-Adaptive Panels
            if vm.persona.usesSimplifiedTools {
                CasualImageLeftPanel(vm: vm)
                    .frame(width: 214)
            } else {
                proVerticalToolRail
                    .frame(width: 42)
                Divider()
                VStack(spacing: 0) {
                    Picker("", selection: $vm.showHistoryPanel) {
                        Text(vm.l10n.t("common.layers")).tag(false)
                        Text(vm.l10n.t("history.title")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.mini)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    Divider()
                    if vm.showHistoryPanel {
                        HistoryPanelView(vm: vm)
                    } else {
                        layersPanel
                    }
                }
                .frame(width: 206)
            }

            Divider()

            // Center: Spacious Canvas Workspace (always claims maximum horizontal space)
            VStack(spacing: 0) {
                canvasContextOptionsBar
                Divider()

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
                            StudioPillButton(title: vm.l10n.t("image.contentAwareFill"), systemImage: "wand.and.stars", height: 24) { vm.applyContentAwareFillToSelectedLayer() }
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
                    let ptScale = min(geo.size.width / docW, geo.size.height / docH) * 0.90 * vm.canvasZoom
                    ZStack {
                        let isAnyBrushOrLasso = vm.activeImageTool == .brush || vm.activeImageTool == .eraser || vm.activeImageTool == .maskBrush || vm.activeImageTool == .marquee || vm.activeImageTool == .lasso || vm.activeImageTool == .cloneStamp || vm.activeImageTool == .spotHeal || vm.activeImageTool == .dodge || vm.activeImageTool == .burn || vm.activeImageTool == .liquify
                        let isTapTool = vm.activeImageTool == .eyedropper || vm.activeImageTool == .pen || vm.activeImageTool == .magicWand
                        MetalCanvasView(
                            ciImage: vm.currentImageCI(),
                            beforeImage: vm.showBeforeAfter ? vm.ungradedImageCI() : nil,
                            splitRatio: vm.beforeAfterSplitRatio,
                            showCheckerboard: vm.showCheckerboard,
                            zoom: vm.canvasZoom,
                            pan: vm.canvasPan,
                            renderVersion: vm.imageRenderVersion,
                            docSize: CGSize(width: docW, height: docH),
                            isPaintMode: isAnyBrushOrLasso,
                            isTapOnlyMode: isTapTool,
                            cursorMode: (vm.activeImageTool == .eyedropper ? .eyedropper : ((isAnyBrushOrLasso || isTapTool) ? .crosshair : .arrow)),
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
                                } else if vm.activeImageTool == .magicWand {
                                    vm.applyMagicWandSelection(normalizedPoint: pt)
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
                            onPaintBegin: { pt, pressure, opt in
                                vm.beginPaintStroke(normalizedPoint: pt, pressure: pressure, optionDown: opt)
                            },
                            onPaintMove: { pt, pressure in
                                vm.appendPaintPoint(normalizedPoint: pt, pressure: pressure)
                            },
                            onPaintEnd: {
                                vm.endPaintStroke()
                            },
                            onDragBegin: {
                                vm.beginInteractiveEdit(actionKey: "transform.section")
                            },
                            onDragDelta: { delta in
                                let scale = max(0.05, ptScale)
                                let scaled = CGSize(
                                    width: delta.width / scale,
                                    height: delta.height / scale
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

                        // Marquee / Lasso / Magic Wand Marching-Ants Selection Overlay
                        if let sel = vm.activeSelectionRect, !vm.showBeforeAfter {
                            let ptScale = min(geo.size.width / docW, geo.size.height / docH) * 0.90 * vm.canvasZoom
                            let ptDrawW = docW * ptScale
                            let ptDrawH = docH * ptScale
                            let ptDx = (geo.size.width - ptDrawW) * 0.5 + vm.canvasPan.width
                            let ptTopY = (geo.size.height - ptDrawH) * 0.5 + vm.canvasPan.height
                            if vm.activeSelectionPolygon.count >= 3 {
                                Path { p in
                                    let first = vm.activeSelectionPolygon[0]
                                    p.move(to: CGPoint(x: ptDx + first.x * ptDrawW, y: ptTopY + first.y * ptDrawH))
                                    for pt in vm.activeSelectionPolygon.dropFirst() {
                                        p.addLine(to: CGPoint(x: ptDx + pt.x * ptDrawW, y: ptTopY + pt.y * ptDrawH))
                                    }
                                    p.closeSubpath()
                                }
                                .stroke(Color.cyan, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                                .allowsHitTesting(false)
                            } else {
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
                        }

                        // Live Freehand Lasso Trail
                        if vm.activeImageTool == .lasso && vm.activeLassoPoints.count >= 2 {
                            let ptScale = min(geo.size.width / docW, geo.size.height / docH) * 0.90 * vm.canvasZoom
                            let ptDrawW = docW * ptScale
                            let ptDrawH = docH * ptScale
                            let ptDx = (geo.size.width - ptDrawW) * 0.5 + vm.canvasPan.width
                            let ptTopY = (geo.size.height - ptDrawH) * 0.5 + vm.canvasPan.height
                            Path { p in
                                let first = vm.activeLassoPoints[0]
                                p.move(to: CGPoint(x: ptDx + first.x * ptDrawW, y: ptTopY + first.y * ptDrawH))
                                for pt in vm.activeLassoPoints.dropFirst() {
                                    p.addLine(to: CGPoint(x: ptDx + pt.x * ptDrawW, y: ptTopY + pt.y * ptDrawH))
                                }
                            }
                            .stroke(Color.cyan, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                            .allowsHitTesting(false)
                        }

                        // Clone Stamp Anchor Crosshair
                        if vm.activeImageTool == .cloneStamp, let src = vm.cloneSourcePoint {
                            let ptScale = min(geo.size.width / docW, geo.size.height / docH) * 0.90 * vm.canvasZoom
                            let ptDrawW = docW * ptScale
                            let ptDrawH = docH * ptScale
                            let ptDx = (geo.size.width - ptDrawW) * 0.5 + vm.canvasPan.width
                            let ptTopY = (geo.size.height - ptDrawH) * 0.5 + vm.canvasPan.height
                            Image(systemName: "plus.circle")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.yellow)
                                .position(x: ptDx + src.x * ptDrawW, y: ptTopY + (1.0 - src.y) * ptDrawH)
                                .allowsHitTesting(false)
                        }

                        // Direct Select (A) & Pen (P) Interactive Bézier Anchor & Control Handle Overlay
                        if (vm.activeImageTool == .pen || vm.activeImageTool == .directSelect),
                           let pts = vm.selectedLayer?.shapeSpec?.pathPoints,
                           !pts.isEmpty {
                            let ptScale = min(geo.size.width / docW, geo.size.height / docH) * 0.90 * vm.canvasZoom
                            let ptDrawW = docW * ptScale
                            let ptDrawH = docH * ptScale
                            let ptDx = (geo.size.width - ptDrawW) * 0.5 + vm.canvasPan.width
                            let ptTopY = (geo.size.height - ptDrawH) * 0.5 + vm.canvasPan.height
                            let cRect = CGRect(x: ptDx, y: ptTopY, width: ptDrawW, height: ptDrawH)

                            if vm.activeImageTool == .directSelect {
                                DirectSelectBezierOverlay(
                                    canvasRect: cRect,
                                    points: pts,
                                    onDragBegin: { vm.beginInteractiveEdit(actionKey: "tool.directSelect") },
                                    onMoveAnchor: { idx, normPt in vm.movePenAnchorPoint(index: idx, to: normPt) },
                                    onMoveHandle: { idx, isOut, normPt in vm.movePenHandle(index: idx, isOut: isOut, to: normPt) },
                                    onDragEnd: { vm.commitInteractiveEdit() }
                                )
                            } else {
                                Path { p in
                                    for (idx, pt) in pts.enumerated() {
                                        let pos = CGPoint(
                                            x: ptDx + CGFloat(pt.anchorX) * ptDrawW,
                                            y: ptTopY + CGFloat(1.0 - pt.anchorY) * ptDrawH
                                        )
                                        if idx == 0 {
                                            p.move(to: pos)
                                        } else {
                                            p.addLine(to: pos)
                                        }
                                    }
                                }
                                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                                .allowsHitTesting(false)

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

                        // Interactive Selection Bounding Box & Transform Handles (supports multi-select union bounds)
                        if vm.activeImageTool == .select,
                           !vm.showBeforeAfter,
                           let normBounds = vm.selectedUnionNormalizedBounds() {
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
                                    vm.scaleSelectedLayersBatch(deltaScale: deltaScale)
                                },
                                onRotateDelta: { deltaDeg in
                                    vm.rotateSelectedLayersBatch(deltaDegrees: deltaDeg)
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

                        // Pixel Rulers & Draggable Cyan Guides (⌘R)
                        if vm.showRulers, let activeDoc = vm.activeImageDocument {
                            let ptScale = min(geo.size.width / docW, geo.size.height / docH) * 0.90 * vm.canvasZoom
                            let ptDrawW = docW * ptScale
                            let ptDrawH = docH * ptScale
                            let ptDx = (geo.size.width - ptDrawW) * 0.5 + vm.canvasPan.width
                            let ptTopY = (geo.size.height - ptDrawH) * 0.5 + vm.canvasPan.height
                            let cRect = CGRect(x: ptDx, y: ptTopY, width: ptDrawW, height: ptDrawH)

                            CanvasRulersAndGuidesOverlay(
                                viewSize: geo.size,
                                canvasRect: cRect,
                                docWidth: Double(activeDoc.width),
                                docHeight: Double(activeDoc.height),
                                guides: activeDoc.guides,
                                onAddGuide: { isH, pos in vm.addCanvasGuide(horizontal: isH, position: pos) },
                                onDragGuideBegin: { vm.beginInteractiveEdit(actionKey: "view.rulers") },
                                onMoveGuide: { id, pos in vm.updateCanvasGuide(id: id, position: pos) },
                                onDragGuideEnd: { vm.commitInteractiveEdit() },
                                onRemoveGuide: { id in vm.removeCanvasGuide(id: id) },
                                removeGuideLabel: vm.l10n.t("view.removeGuide")
                            )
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
                                DragGesture(coordinateSpace: .named("imageCanvasSpace"))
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
                    .coordinateSpace(name: "imageCanvasSpace")
                }

                Divider()
                bottomCanvasBar
            }
            .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
            .layoutPriority(1)

            Divider()

            // Right: Single Unified Persona Inspector
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let layer = vm.selectedLayer {
                        if vm.persona.usesSimplifiedTools {
                            CasualImageInspectorView(vm: vm, layer: layer)
                        } else {
                            if vm.persona.showsDevCodeInspector {
                                DeveloperLayerSpecCard(vm: vm, layer: layer)
                            } else if vm.persona.showsBroadcastScopesDock {
                                editorScopesBanner
                            }
                            layerInspector(layer: layer)
                        }
                    } else {
                        Text(vm.l10n.t("common.layers"))
                            .foregroundStyle(.secondary)
                            .padding()
                    }
                }
                .padding(10)
            }
            .frame(width: vm.persona.showsDevCodeInspector ? 305 : 272)
        }
    }

    private var proVerticalToolRail: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 4) {
                StudioIconButton(systemImage: "cursorarrow", size: 28, isActive: vm.activeImageTool == .select, helpText: "V") { vm.activeImageTool = .select }
                StudioIconButton(systemImage: "cursorarrow.click.2", size: 28, isActive: vm.activeImageTool == .directSelect, helpText: "\(vm.l10n.t("tool.directSelect")) (A)") { vm.activeImageTool = .directSelect }
                StudioIconButton(systemImage: "rectangle.dashed", size: 28, isActive: vm.activeImageTool == .marquee, helpText: "\(vm.l10n.t("tool.marquee")) (M)") { vm.activeImageTool = .marquee }
                StudioIconButton(systemImage: "lasso", size: 28, isActive: vm.activeImageTool == .lasso, helpText: "\(vm.l10n.t("tool.lasso")) (L)") { vm.activeImageTool = .lasso }
                StudioIconButton(systemImage: "wand.and.stars", size: 28, isActive: vm.activeImageTool == .magicWand, helpText: "\(vm.l10n.t("tool.magicWand")) (W)") { vm.activeImageTool = .magicWand }
                StudioIconButton(systemImage: "pencil.tip", size: 28, isActive: vm.activeImageTool == .pen, helpText: "\(vm.l10n.t("tool.pen")) (P)") { vm.activeImageTool = .pen }
                Divider().padding(.horizontal, 6)
                StudioIconButton(systemImage: "paintbrush.pointed", size: 28, isActive: vm.activeImageTool == .brush, helpText: "\(vm.l10n.t("tool.brush")) (B)") { vm.activeImageTool = .brush }
                StudioIconButton(systemImage: "seal", size: 28, isActive: vm.activeImageTool == .cloneStamp, helpText: "\(vm.l10n.t("tool.cloneStamp")) (S)") { vm.activeImageTool = .cloneStamp }
                StudioIconButton(systemImage: "bandage", size: 28, isActive: vm.activeImageTool == .spotHeal, helpText: "\(vm.l10n.t("tool.spotHeal")) (J)") { vm.activeImageTool = .spotHeal }
                StudioIconButton(systemImage: "eraser", size: 28, isActive: vm.activeImageTool == .eraser, helpText: "\(vm.l10n.t("tool.eraser")) (E)") { vm.activeImageTool = .eraser }
                StudioIconButton(systemImage: "sun.max", size: 28, isActive: vm.activeImageTool == .dodge, helpText: vm.l10n.t("tool.dodge")) { vm.activeImageTool = .dodge }
                StudioIconButton(systemImage: "moon.fill", size: 28, isActive: vm.activeImageTool == .burn, helpText: vm.l10n.t("tool.burn")) { vm.activeImageTool = .burn }
                StudioIconButton(systemImage: "drop.halffull", size: 28, isActive: vm.activeImageTool == .liquify, helpText: vm.l10n.t("image.tool.liquify")) { vm.activeImageTool = .liquify }
                StudioIconButton(systemImage: "eyedropper", size: 28, isActive: vm.activeImageTool == .eyedropper, helpText: "\(vm.l10n.t("tool.eyedropper")) (I)") { vm.activeImageTool = .eyedropper }
                StudioIconButton(systemImage: "crop", size: 28, isActive: vm.activeImageTool == .crop, helpText: "\(vm.l10n.t("tool.crop")) (C)") {
                    vm.cropRect = Rect2D(x: 0.1, y: 0.1, width: 0.8, height: 0.8)
                    vm.activeImageTool = .crop
                }
                StudioIconButton(systemImage: "circle.lefthalf.filled", size: 28, isActive: vm.activeImageTool == .maskBrush, helpText: "\(vm.l10n.t("tool.maskBrush")) (Q)") { vm.activeImageTool = .maskBrush }
                Divider().padding(.horizontal, 6)
                StudioIconButton(systemImage: "textformat", size: 28, isActive: vm.activeImageTool == .text, helpText: "\(vm.l10n.t("action.addTextLayer")) (T)") { vm.addTextLayer() }
                StudioIconButton(systemImage: "square.on.circle", size: 28, isActive: vm.activeImageTool == .shape, helpText: vm.l10n.t("action.addShapeLayer")) { vm.addShapeLayer() }
                StudioIconButton(systemImage: "cube.transparent", size: 28, isActive: vm.activeImageTool == .model3D, helpText: vm.l10n.t("action.add3DLayer")) { vm.add3DLayer() }
                StudioIconButton(systemImage: "slider.horizontal.3", size: 28, helpText: vm.l10n.t("action.addAdjustmentLayer")) { vm.addAdjustmentLayer() }
                StudioIconButton(systemImage: "photo.badge.plus", size: 28, helpText: vm.l10n.t("action.importImage")) { vm.importImageOrRAWPanel() }
                StudioIconButton(systemImage: "person.crop.rectangle", size: 28, helpText: vm.l10n.t("action.visionCutout")) { vm.applyVisionCutoutToSelectedLayer() }
                Divider().padding(.horizontal, 6)
                StudioIconButton(systemImage: "film.stack", size: 28, helpText: vm.l10n.t("action.sendImageToVideo")) { vm.sendActiveImageToVideoTimeline() }
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
        }
        .background(.bar)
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
                    Button("\(vm.l10n.t("action.groupLayers")) (⌘G)") { vm.groupSelectedLayers() }
                    if vm.selectedLayer?.kind == .group {
                        Button("\(vm.l10n.t("action.ungroupLayers")) (⇧⌘G)") { vm.ungroupSelectedLayer() }
                    }
                    Divider()
                    Button(vm.l10n.t("action.flattenVisible")) { vm.flattenVisibleLayers() }
                    Button(vm.l10n.t("action.importPSD")) { vm.importPSDPanel() }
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
                        let childSuffix = layer.kind == .group ? " (\(layer.children.count))" : ""
                        Text("\(vm.l10n.t(layer.kind.localizationKey))\(childSuffix) · \(Int(layer.opacity * 100))%")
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
                    Button(vm.l10n.t("action.groupLayers")) {
                        if !vm.selectedLayerIDs.contains(layer.id) {
                            vm.selectedLayerID = layer.id
                            vm.selectedLayerIDs = [layer.id]
                        }
                        vm.groupSelectedLayers()
                    }
                    if layer.kind == .group {
                        Button(vm.l10n.t("action.ungroupLayers")) {
                            vm.selectedLayerID = layer.id
                            vm.ungroupSelectedLayer()
                        }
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
                systemImage: "printer",
                size: 24,
                isActive: vm.showCMYKSoftProof,
                activeColor: .orange,
                helpText: vm.l10n.t("view.cmykProof")
            ) { vm.showCMYKSoftProof.toggle() }

            StudioIconButton(
                systemImage: "clock.arrow.circlepath",
                size: 24,
                isActive: vm.showHistoryPanel,
                helpText: vm.l10n.t("history.title")
            ) { vm.showHistoryPanel.toggle() }

            StudioIconButton(
                systemImage: "ruler",
                size: 24,
                isActive: vm.showRulers,
                helpText: "\(vm.l10n.t("view.rulers")) (⌘R)"
            ) { vm.showRulers.toggle() }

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
                ColorPicker(vm.l10n.t("text.color"), selection: Binding(
                    get: { swiftUIColor(from: textBinding.wrappedValue.color) },
                    set: { textBinding.wrappedValue.color = rgbaColor(from: $0) }
                ))
                .controlSize(.small)
                LabeledSliderRow(vm.l10n.t("text.size"), value: textBinding.fontSize, in: 14...220, defaultValue: 72, format: "%.0f")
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

        InspectorCard(title: vm.l10n.t("tokens.section"), initiallyExpanded: vm.persona.showsProDesignDock) {
            HStack(spacing: 6) {
                Button {
                    vm.toggleDesignTheme()
                } label: {
                    Label(vm.l10n.t(vm.project.designTokens.activeTheme.localizationKey), systemImage: vm.project.designTokens.activeTheme == .dark ? "moon.stars" : "sun.max")
                }
                .controlSize(.small)

                Spacer()

                Button(vm.l10n.t("design.createComponent")) {
                    vm.createComponentFromSelectedLayer()
                }
                .controlSize(.small)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(vm.project.designTokens.colors) { token in
                    let resolved = token.resolvedColor(for: vm.project.designTokens.activeTheme)
                    Button {
                        vm.bindSelectedLayerToToken(token.id)
                    } label: {
                        Circle()
                            .fill(swiftUIColor(from: resolved))
                            .frame(width: 20, height: 20)
                            .overlay(Circle().stroke(layerBinding.wrappedValue.designTokenID == token.id ? Color.accentColor : Color.primary.opacity(0.25), lineWidth: layerBinding.wrappedValue.designTokenID == token.id ? 2 : 1))
                    }
                    .buttonStyle(.plain)
                    .help("\(token.name) (\(vm.l10n.t("design.bindToken")))")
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

            if !vm.project.components.isEmpty {
                Divider()
                Text(vm.l10n.t("design.components"))
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.secondary)
                ForEach(vm.project.components) { comp in
                    HStack(spacing: 6) {
                        Text(comp.name)
                            .font(.system(size: 11))
                            .lineLimit(1)
                        Spacer()
                        Button(vm.l10n.t("design.placeInstance")) {
                            vm.instantiateComponent(comp.id)
                        }
                        .controlSize(.mini)
                        Button(vm.l10n.t("design.syncMaster")) {
                            vm.propagateComponentMaster(comp.id)
                        }
                        .controlSize(.mini)
                    }
                }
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
        .id("tokens-\(vm.persona.rawValue)")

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

    private var editorScopesBanner: some View {
        InspectorCard(title: vm.l10n.t("persona.editor.scopesDock"), initiallyExpanded: true) {
            ProVideoScopeView(
                l10n: vm.l10n,
                histogram: vm.rgbHistogram,
                scopes: vm.videoScopes,
                initialMode: 3
            )
            Button {
                vm.sendActiveImageToVideoTimeline()
            } label: {
                Label(vm.l10n.t("action.sendImageToVideo"), systemImage: "film.stack")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .controlSize(.small)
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

    @ViewBuilder
    private var canvasContextOptionsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Label(contextToolLabel, systemImage: contextToolIcon)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .fixedSize()

                Divider().frame(height: 16)

                switch vm.activeImageTool {
                case .select, .directSelect, .text, .shape, .model3D:
                    Button { vm.groupSelectedLayers() } label: {
                        Label(vm.l10n.t("action.groupLayers"), systemImage: "folder")
                            .font(.system(size: 10.5))
                    }
                    .controlSize(.mini)
                    .help("⌘G")

                    if vm.selectedLayer?.kind == .group {
                        Button { vm.ungroupSelectedLayer() } label: {
                            Label(vm.l10n.t("action.ungroupLayers"), systemImage: "folder.badge.minus")
                                .font(.system(size: 10.5))
                        }
                        .controlSize(.mini)
                        .help("⇧⌘G")
                    }

                    if vm.selectedLayerIDs.count >= 2 {
                        Divider().frame(height: 16)
                        ForEach(VectorBooleanOp.allCases) { op in
                            Button(vm.l10n.t(op.localizationKey)) {
                                vm.applyVectorBoolean(op)
                            }
                            .controlSize(.mini)
                        }
                    }

                    Divider().frame(height: 16)

                    Button { vm.addCanvasGuide(horizontal: true) } label: {
                        Text("+ H")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                    }
                    .controlSize(.mini)
                    .help(vm.l10n.t("action.addGuideH"))

                    Button { vm.addCanvasGuide(horizontal: false) } label: {
                        Text("+ V")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                    }
                    .controlSize(.mini)
                    .help(vm.l10n.t("action.addGuideV"))

                    if !(vm.activeImageDocument?.guides.isEmpty ?? true) {
                        Button(vm.l10n.t("action.clearGuides")) { vm.clearCanvasGuides() }
                            .controlSize(.mini)
                    }

                    if vm.persona.showsProDesignDock {
                        Divider().frame(height: 16)
                        Button(vm.l10n.t("action.importPSD")) { vm.importPSDPanel() }.controlSize(.mini)
                        Button(vm.l10n.t("design.createComponent")) { vm.createComponentFromSelectedLayer() }.controlSize(.mini)
                    } else if vm.persona.showsDevCodeInspector {
                        Divider().frame(height: 16)
                        Button(vm.l10n.t("handoff.copySwiftUI")) { vm.copyLayerHandoffCode(swiftUI: true) }.controlSize(.mini)
                        Button(vm.l10n.t("handoff.copyCSS")) { vm.copyLayerHandoffCode(swiftUI: false) }.controlSize(.mini)
                        Button(vm.l10n.t("menu.plugins")) { vm.showPluginManager = true }.controlSize(.mini)
                    }

                case .brush, .eraser, .maskBrush, .cloneStamp, .spotHeal, .dodge, .burn:
                    Text(vm.l10n.t("brush.size")).font(.system(size: 10.5)).foregroundStyle(.secondary)
                    Slider(value: $vm.brushSize, in: 4...160).frame(width: 82).controlSize(.mini)
                    Text("\(Int(vm.brushSize))px").font(.system(size: 10, design: .monospaced)).frame(width: 34)
                    Text(vm.l10n.t("brush.hardness")).font(.system(size: 10.5)).foregroundStyle(.secondary)
                    Slider(value: $vm.brushHardness, in: 0.1...1.0).frame(width: 68).controlSize(.mini)
                    if vm.activeImageTool == .brush {
                        ColorPicker("", selection: Binding(
                            get: { swiftUIColor(from: vm.brushColor) },
                            set: { vm.brushColor = rgbaColor(from: $0) }
                        ))
                        .labelsHidden()
                        .controlSize(.mini)
                    } else if vm.activeImageTool == .cloneStamp {
                        Text("⌥+Click")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.yellow)
                    }

                case .magicWand:
                    Text(vm.l10n.t("wand.tolerance")).font(.system(size: 10.5)).foregroundStyle(.secondary)
                    Slider(value: $vm.magicWandTolerance, in: 0.02...0.5).frame(width: 82).controlSize(.mini)
                    Text("\(Int(vm.magicWandTolerance * 100))%").font(.system(size: 10, design: .monospaced))
                    if vm.activeSelectionRect != nil {
                        Button(vm.l10n.t("selection.mask")) { vm.applyMaskFromSelection(inverted: false) }.controlSize(.mini)
                        Button(vm.l10n.t("selection.clear")) { vm.activeSelectionRect = nil; vm.activeSelectionPolygon = [] }.controlSize(.mini)
                    }

                case .marquee, .lasso:
                    if vm.activeSelectionRect != nil {
                        Button(vm.l10n.t("selection.mask")) { vm.applyMaskFromSelection(inverted: false) }.controlSize(.mini)
                        Button(vm.l10n.t("selection.invertMask")) { vm.applyMaskFromSelection(inverted: true) }.controlSize(.mini)
                        Button(vm.l10n.t("image.contentAwareFill")) { vm.applyContentAwareFillToSelectedLayer() }.controlSize(.mini)
                        Button(vm.l10n.t("selection.crop")) { vm.cropToSelection() }.controlSize(.mini)
                        Button(vm.l10n.t("selection.clear")) { vm.activeSelectionRect = nil; vm.activeSelectionPolygon = [] }.controlSize(.mini)
                    } else {
                        Text(vm.l10n.t(vm.activeImageTool == .lasso ? "tool.lasso" : "tool.marquee")).font(.system(size: 10.5)).foregroundStyle(.secondary)
                    }

                case .liquify:
                    Picker("", selection: $vm.liquifyKind) {
                        ForEach(LiquifyKind.allCases, id: \.self) { lk in
                            Text(vm.l10n.t(lk.localizationKey)).tag(lk)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 96)
                    .controlSize(.mini)
                    Slider(value: $vm.liquifyRadius, in: 0.04...0.4).frame(width: 72).controlSize(.mini)
                    Slider(value: $vm.liquifyStrength, in: 0.1...1.0).frame(width: 72).controlSize(.mini)
                    Button(vm.l10n.t("image.contentAwareFill")) { vm.applyContentAwareFillToSelectedLayer() }.controlSize(.mini)

                case .pen:
                    Button(vm.l10n.t("pen.finish")) { vm.finishPenPath(closed: true) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                    Button(vm.l10n.t("common.cancel")) { vm.finishPenPath(closed: false) }
                        .controlSize(.mini)

                case .crop:
                    Button("16:9") { vm.cropRect = Rect2D(x: 0.05, y: 0.12, width: 0.9, height: 0.76) }.controlSize(.mini)
                    Button("1:1") { vm.cropRect = Rect2D(x: 0.22, y: 0.1, width: 0.56, height: 0.8) }.controlSize(.mini)
                    Button(vm.l10n.t("crop.apply")) { vm.applyCanvasCrop() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                    Button(vm.l10n.t("common.cancel")) { vm.activeImageTool = .select }.controlSize(.mini)

                case .eyedropper:
                    let r = Int((vm.brushColor.r * 255).rounded())
                    let g = Int((vm.brushColor.g * 255).rounded())
                    let b = Int((vm.brushColor.b * 255).rounded())
                    let hex = String(format: "#%02X%02X%02X", r, g, b)
                    Circle().fill(swiftUIColor(from: vm.brushColor)).frame(width: 14, height: 14)
                    Text(hex).font(.system(size: 11, design: .monospaced))
                    Button(vm.l10n.t("common.copy")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(hex, forType: .string)
                        vm.statusMessage = "\(vm.l10n.t("common.copied")) \(hex)"
                    }
                    .controlSize(.mini)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
        }
        .frame(height: 30)
        .background(.bar)
    }

    private var contextToolLabel: String {
        switch vm.activeImageTool {
        case .select: return vm.selectedLayer?.name ?? vm.l10n.t("studio.contextBar")
        case .directSelect: return vm.l10n.t("tool.directSelect")
        case .marquee: return vm.l10n.t("tool.marquee")
        case .lasso: return vm.l10n.t("tool.lasso")
        case .magicWand: return vm.l10n.t("tool.magicWand")
        case .pen: return vm.l10n.t("tool.pen")
        case .brush: return vm.l10n.t("tool.brush")
        case .cloneStamp: return vm.l10n.t("tool.cloneStamp")
        case .spotHeal: return vm.l10n.t("tool.spotHeal")
        case .eraser: return vm.l10n.t("tool.eraser")
        case .dodge: return vm.l10n.t("tool.dodge")
        case .burn: return vm.l10n.t("tool.burn")
        case .liquify: return vm.l10n.t("image.tool.liquify")
        case .eyedropper: return vm.l10n.t("tool.eyedropper")
        case .crop: return vm.l10n.t("tool.crop")
        case .maskBrush: return vm.l10n.t("tool.maskBrush")
        case .text: return vm.l10n.t("layer.kind.text")
        case .shape: return vm.l10n.t("layer.kind.shape")
        case .model3D: return vm.l10n.t("layer.kind.model3D")
        }
    }

    private var contextToolIcon: String {
        switch vm.activeImageTool {
        case .select: return "cursorarrow"
        case .directSelect: return "cursorarrow.click.2"
        case .marquee: return "rectangle.dashed"
        case .lasso: return "lasso"
        case .magicWand: return "wand.and.stars"
        case .pen: return "pencil.tip"
        case .brush: return "paintbrush.pointed"
        case .cloneStamp: return "seal"
        case .spotHeal: return "bandage"
        case .eraser: return "eraser"
        case .dodge: return "sun.max"
        case .burn: return "moon.fill"
        case .liquify: return "drop.halffull"
        case .eyedropper: return "eyedropper"
        case .crop: return "crop"
        case .maskBrush: return "circle.lefthalf.filled"
        case .text: return "textformat"
        case .shape: return "square.on.circle"
        case .model3D: return "cube.transparent"
        }
    }
}

private struct DirectSelectBezierOverlay: View {
    let canvasRect: CGRect
    let points: [VectorPathPoint]
    let onDragBegin: () -> Void
    let onMoveAnchor: (Int, CGPoint) -> Void
    let onMoveHandle: (Int, Bool, CGPoint) -> Void
    let onDragEnd: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            Path { p in
                for pt in points {
                    let ax = canvasRect.minX + CGFloat(pt.anchorX) * canvasRect.width
                    let ay = canvasRect.minY + CGFloat(1.0 - pt.anchorY) * canvasRect.height
                    let ix = canvasRect.minX + CGFloat(pt.inX) * canvasRect.width
                    let iy = canvasRect.minY + CGFloat(1.0 - pt.inY) * canvasRect.height
                    let ox = canvasRect.minX + CGFloat(pt.outX) * canvasRect.width
                    let oy = canvasRect.minY + CGFloat(1.0 - pt.outY) * canvasRect.height
                    p.move(to: CGPoint(x: ix, y: iy)); p.addLine(to: CGPoint(x: ax, y: ay))
                    p.move(to: CGPoint(x: ax, y: ay)); p.addLine(to: CGPoint(x: ox, y: oy))
                }
            }
            .stroke(Color.cyan.opacity(0.65), lineWidth: 1)
            .allowsHitTesting(false)

            ForEach(Array(points.enumerated()), id: \.offset) { idx, pt in
                let ax = canvasRect.minX + CGFloat(pt.anchorX) * canvasRect.width
                let ay = canvasRect.minY + CGFloat(1.0 - pt.anchorY) * canvasRect.height
                let ix = canvasRect.minX + CGFloat(pt.inX) * canvasRect.width
                let iy = canvasRect.minY + CGFloat(1.0 - pt.inY) * canvasRect.height
                let ox = canvasRect.minX + CGFloat(pt.outX) * canvasRect.width
                let oy = canvasRect.minY + CGFloat(1.0 - pt.outY) * canvasRect.height

                // In handle
                Circle()
                    .fill(Color.cyan)
                    .frame(width: 7, height: 7)
                    .position(x: ix, y: iy)
                    .gesture(
                        DragGesture(coordinateSpace: .named("imageCanvasSpace"))
                            .onChanged { val in
                                onDragBegin()
                                let nx = Double((val.location.x - canvasRect.minX) / max(1, canvasRect.width))
                                let ny = 1.0 - Double((val.location.y - canvasRect.minY) / max(1, canvasRect.height))
                                onMoveHandle(idx, false, CGPoint(x: nx, y: ny))
                            }
                            .onEnded { _ in onDragEnd() }
                    )

                // Out handle
                Circle()
                    .fill(Color.orange)
                    .frame(width: 7, height: 7)
                    .position(x: ox, y: oy)
                    .gesture(
                        DragGesture(coordinateSpace: .named("imageCanvasSpace"))
                            .onChanged { val in
                                onDragBegin()
                                let nx = Double((val.location.x - canvasRect.minX) / max(1, canvasRect.width))
                                let ny = 1.0 - Double((val.location.y - canvasRect.minY) / max(1, canvasRect.height))
                                onMoveHandle(idx, true, CGPoint(x: nx, y: ny))
                            }
                            .onEnded { _ in onDragEnd() }
                    )

                // Anchor point
                Rectangle()
                    .fill(Color.white)
                    .overlay(Rectangle().stroke(Color.accentColor, lineWidth: 1.8))
                    .frame(width: 9, height: 9)
                    .position(x: ax, y: ay)
                    .gesture(
                        DragGesture(coordinateSpace: .named("imageCanvasSpace"))
                            .onChanged { val in
                                onDragBegin()
                                let nx = Double((val.location.x - canvasRect.minX) / max(1, canvasRect.width))
                                let ny = 1.0 - Double((val.location.y - canvasRect.minY) / max(1, canvasRect.height))
                                onMoveAnchor(idx, CGPoint(x: nx, y: ny))
                            }
                            .onEnded { _ in onDragEnd() }
                    )
            }
        }
    }
}

private struct CanvasRulersAndGuidesOverlay: View {
    let viewSize: CGSize
    let canvasRect: CGRect
    let docWidth: Double
    let docHeight: Double
    let guides: [CanvasGuide]
    let onAddGuide: (Bool, Double) -> Void
    let onDragGuideBegin: () -> Void
    let onMoveGuide: (UUID, Double) -> Void
    let onDragGuideEnd: () -> Void
    let onRemoveGuide: (UUID) -> Void
    let removeGuideLabel: String

    private let rulerThick: CGFloat = 18

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Cyan Guide Lines across canvas
            ForEach(guides) { guide in
                if guide.isHorizontal {
                    let yPos = canvasRect.minY + CGFloat(guide.position / max(1, docHeight)) * canvasRect.height
                    ZStack {
                        Color.clear.frame(width: viewSize.width, height: 10)
                        Rectangle()
                            .fill(Color.cyan.opacity(0.85))
                            .frame(width: viewSize.width, height: 1)
                    }
                    .position(x: viewSize.width * 0.5, y: yPos)
                    .gesture(
                        DragGesture(coordinateSpace: .named("imageCanvasSpace"))
                            .onChanged { val in
                                onDragGuideBegin()
                                let px = Double((val.location.y - canvasRect.minY) / max(1, canvasRect.height)) * docHeight
                                onMoveGuide(guide.id, px)
                            }
                            .onEnded { _ in onDragGuideEnd() }
                    )
                    .onTapGesture(count: 2) { onRemoveGuide(guide.id) }
                    .contextMenu {
                        Button(removeGuideLabel, role: .destructive) { onRemoveGuide(guide.id) }
                    }
                } else {
                    let xPos = canvasRect.minX + CGFloat(guide.position / max(1, docWidth)) * canvasRect.width
                    ZStack {
                        Color.clear.frame(width: 10, height: viewSize.height)
                        Rectangle()
                            .fill(Color.cyan.opacity(0.85))
                            .frame(width: 1, height: viewSize.height)
                    }
                    .position(x: xPos, y: viewSize.height * 0.5)
                    .gesture(
                        DragGesture(coordinateSpace: .named("imageCanvasSpace"))
                            .onChanged { val in
                                onDragGuideBegin()
                                let px = Double((val.location.x - canvasRect.minX) / max(1, canvasRect.width)) * docWidth
                                onMoveGuide(guide.id, px)
                            }
                            .onEnded { _ in onDragGuideEnd() }
                    )
                    .onTapGesture(count: 2) { onRemoveGuide(guide.id) }
                    .contextMenu {
                        Button(removeGuideLabel, role: .destructive) { onRemoveGuide(guide.id) }
                    }
                }
            }

            // Top Horizontal Ruler Strip (click to drop vertical guide)
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: size.height)), with: .color(Color.black.opacity(0.55)))
                let step: Double = docWidth > 2000 ? 400 : 200
                var px: Double = 0
                while px <= docWidth {
                    let x = canvasRect.minX + CGFloat(px / max(1, docWidth)) * canvasRect.width
                    if x >= rulerThick && x <= size.width {
                        var tick = Path()
                        tick.move(to: CGPoint(x: x, y: size.height - 6))
                        tick.addLine(to: CGPoint(x: x, y: size.height))
                        ctx.stroke(tick, with: .color(.white.opacity(0.6)), lineWidth: 1)
                        let text = Text("\(Int(px))").font(.system(size: 8, design: .monospaced)).foregroundStyle(.white.opacity(0.72))
                        ctx.draw(text, at: CGPoint(x: x + 12, y: 7))
                    }
                    px += step
                }
            }
            .frame(width: viewSize.width, height: rulerThick)
            .contentShape(Rectangle())
            .onTapGesture { loc in
                let px = Double((loc.x - canvasRect.minX) / max(1, canvasRect.width)) * docWidth
                onAddGuide(false, px)
            }

            // Left Vertical Ruler Strip (click to drop horizontal guide)
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(x: 0, y: rulerThick, width: size.width, height: size.height - rulerThick)), with: .color(Color.black.opacity(0.55)))
                let step: Double = docHeight > 2000 ? 400 : 200
                var px: Double = 0
                while px <= docHeight {
                    let y = canvasRect.minY + CGFloat(px / max(1, docHeight)) * canvasRect.height
                    if y >= rulerThick && y <= size.height {
                        var tick = Path()
                        tick.move(to: CGPoint(x: size.width - 6, y: y))
                        tick.addLine(to: CGPoint(x: size.width, y: y))
                        ctx.stroke(tick, with: .color(.white.opacity(0.6)), lineWidth: 1)
                    }
                    px += step
                }
            }
            .frame(width: rulerThick, height: viewSize.height)
            .contentShape(Rectangle())
            .onTapGesture { loc in
                let py = Double((loc.y - canvasRect.minY) / max(1, canvasRect.height)) * docHeight
                onAddGuide(true, py)
            }

            // Top-Left Corner Box
            Rectangle()
                .fill(Color.black.opacity(0.75))
                .frame(width: rulerThick, height: rulerThick)
                .overlay(Text("px").font(.system(size: 7.5, design: .monospaced)).foregroundStyle(.secondary))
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
                            onRotateDelta(-dx * 0.55)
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
                DragGesture(coordinateSpace: .named("imageCanvasSpace"))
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
                DragGesture(coordinateSpace: .named("imageCanvasSpace"))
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

private struct CasualImageLeftPanel: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(vm.l10n.t("persona.casual"))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.purple)

                // 6 Essential Labeled Tool Cards
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    casualToolButton(.select, icon: "cursorarrow", title: "V · \(vm.l10n.t("tool.select"))")
                    casualToolButton(.crop, icon: "crop", title: vm.l10n.t("tool.crop"))
                    casualToolButton(.brush, icon: "paintbrush.pointed", title: vm.l10n.t("tool.brush"))
                    casualToolButton(.eraser, icon: "eraser", title: vm.l10n.t("tool.eraser"))
                    Button { vm.addTextLayer() } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "textformat")
                            Text(vm.l10n.t("layer.kind.text")).lineLimit(1)
                        }
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.07)))
                    }
                    .buttonStyle(.plain)

                    Button { vm.addShapeLayer() } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "square.on.circle")
                            Text(vm.l10n.t("layer.kind.shape")).lineLimit(1)
                        }
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.07)))
                    }
                    .buttonStyle(.plain)
                }

                Divider()

                // One-Click Curated Style Looks
                Text(vm.l10n.t("persona.casual.styles"))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(CasualStylePreset.allPresets) { preset in
                        Button {
                            vm.applyCasualStylePreset(preset)
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(casualHexColor(preset.previewHex))
                                    .frame(width: 12, height: 12)
                                Text(vm.l10n.t(preset.nameKey))
                                    .font(.system(size: 10.5, weight: .medium))
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Divider()

                // Simplified Layers List
                Text(vm.l10n.t("common.layers"))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.secondary)

                if let doc = vm.activeImageDocument {
                    ForEach(doc.layers.reversed()) { layer in
                        HStack(spacing: 6) {
                            Button {
                                vm.mutateProject(actionKey: "common.layers") { proj in
                                    let d = proj.imageDocuments.firstIndex(where: { $0.id == proj.activeImageDocID }) ?? 0
                                    if let l = proj.imageDocuments[d].layers.firstIndex(where: { $0.id == layer.id }) {
                                        proj.imageDocuments[d].layers[l].isVisible.toggle()
                                    }
                                }
                            } label: {
                                Image(systemName: layer.isVisible ? "eye" : "eye.slash")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(layer.isVisible ? Color.accentColor : Color.secondary)
                            }
                            .buttonStyle(.plain)

                            Text(layer.name)
                                .font(.system(size: 11.5, weight: vm.selectedLayerID == layer.id ? .bold : .regular))
                                .lineLimit(1)
                            Spacer()
                            Button {
                                vm.selectedLayerID = layer.id
                                vm.deleteSelectedLayer()
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(vm.selectedLayerID == layer.id ? Color.purple.opacity(0.18) : Color.primary.opacity(0.04)))
                        .onTapGesture {
                            vm.selectedLayerID = layer.id
                            vm.selectedLayerIDs = [layer.id]
                        }
                    }
                }
            }
            .padding(10)
        }
    }

    private func casualToolButton(_ tool: ImageTool, icon: String, title: String) -> some View {
        let active = vm.activeImageTool == tool
        return Button {
            if tool == .crop {
                vm.cropRect = Rect2D(x: 0.1, y: 0.1, width: 0.8, height: 0.8)
            }
            vm.activeImageTool = tool
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                Text(title).lineLimit(1)
            }
            .font(.system(size: 11, weight: .semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 7).fill(active ? Color.purple.opacity(0.24) : Color.primary.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(active ? Color.purple : Color.clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func casualHexColor(_ hex: String) -> Color {
        let clean = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var val: UInt64 = 0
        Scanner(string: clean).scanHexInt64(&val)
        return Color(
            red: Double((val >> 16) & 0xFF) / 255.0,
            green: Double((val >> 8) & 0xFF) / 255.0,
            blue: Double(val & 0xFF) / 255.0
        )
    }
}

private struct CasualImageInspectorView: View {
    @Bindable var vm: StudioViewModel
    let layer: ImageLayer

    var body: some View {
        let layerBinding = Binding<ImageLayer>(
            get: { vm.selectedLayer ?? layer },
            set: { updated in vm.updateSelectedLayer { $0 = updated } }
        )

        VStack(alignment: .leading, spacing: 10) {
            InspectorCard(title: vm.l10n.t("persona.casual.quickAdjust")) {
                LabeledSliderRow(vm.l10n.t("transform.opacity"), value: layerBinding.opacity, in: 0...1, defaultValue: 1.0, format: "%.2f")
                LabeledSliderRow(vm.l10n.t("color.exposure"), value: layerBinding.colorAdjustments.exposure, in: -2...2, defaultValue: 0)
                LabeledSliderRow(vm.l10n.t("color.contrast"), value: layerBinding.colorAdjustments.contrast, in: 0.5...2.0, defaultValue: 1.0)
                LabeledSliderRow(vm.l10n.t("color.saturation"), value: layerBinding.colorAdjustments.saturation, in: 0...2.0, defaultValue: 1.0)
                LabeledSliderRow(vm.l10n.t("color.temperature"), value: layerBinding.colorAdjustments.temperature, in: -50...50, defaultValue: 0, format: "%.0f")
                Button(vm.l10n.t("common.reset")) {
                    vm.updateSelectedLayer { $0.colorAdjustments = .neutral }
                }
                .controlSize(.small)
            }

            if layer.kind == .text {
                InspectorCard(title: vm.l10n.t("text.section")) {
                    let tb = Binding<TextStyleSpec>(
                        get: { layerBinding.wrappedValue.textSpec ?? TextStyleSpec() },
                        set: { layerBinding.wrappedValue.textSpec = $0 }
                    )
                    TextField(vm.l10n.t("text.content"), text: tb.text)
                        .textFieldStyle(.roundedBorder)
                    LabeledSliderRow(vm.l10n.t("text.size"), value: tb.fontSize, in: 14...240, defaultValue: 72, format: "%.0f px")
                    ColorPicker(vm.l10n.t("shape.fill"), selection: Binding(
                        get: {
                            let c = tb.wrappedValue.color
                            return Color(red: c.r, green: c.g, blue: c.b, opacity: c.a)
                        },
                        set: { newCol in
                            let ns = NSColor(newCol).usingColorSpace(.sRGB) ?? .white
                            tb.wrappedValue.color = ColorRGBA(r: Double(ns.redComponent), g: Double(ns.greenComponent), b: Double(ns.blueComponent), a: Double(ns.alphaComponent))
                        }
                    ))
                    .controlSize(.small)
                }
            } else if layer.kind == .shape {
                InspectorCard(title: vm.l10n.t("shape.section")) {
                    let sb = Binding<ShapeSpec>(
                        get: { layerBinding.wrappedValue.shapeSpec ?? ShapeSpec() },
                        set: { layerBinding.wrappedValue.shapeSpec = $0 }
                    )
                    ColorPicker(vm.l10n.t("shape.fill"), selection: Binding(
                        get: {
                            let c = sb.wrappedValue.fillColor
                            return Color(red: c.r, green: c.g, blue: c.b, opacity: c.a)
                        },
                        set: { newCol in
                            let ns = NSColor(newCol).usingColorSpace(.sRGB) ?? .white
                            sb.wrappedValue.fillColor = ColorRGBA(r: Double(ns.redComponent), g: Double(ns.greenComponent), b: Double(ns.blueComponent), a: Double(ns.alphaComponent))
                        }
                    ))
                    .controlSize(.small)
                    LabeledSliderRow(vm.l10n.t("shape.width"), value: sb.width, in: 20...1800, format: "%.0f")
                    LabeledSliderRow(vm.l10n.t("shape.height"), value: sb.height, in: 20...1800, format: "%.0f")
                    LabeledSliderRow(vm.l10n.t("shape.cornerRadius"), value: sb.cornerRadius, in: 0...200, defaultValue: 24, format: "%.0f")
                }
            }

            InspectorCard(title: vm.l10n.t("ai.smartReframe")) {
                HStack(spacing: 6) {
                    ForEach(["hd16x9", "vertical9x16", "social3x4", "square1x1"], id: \.self) { pid in
                        if let preset = CanvasPreset.preset(id: pid) {
                            Button(preset.aspectLabel) { vm.applyCanvasPreset(preset) }
                                .controlSize(.small)
                        }
                    }
                }
                Button {
                    vm.sendActiveImageToVideoTimeline()
                } label: {
                    Label(vm.l10n.t("action.sendImageToVideo"), systemImage: "film.stack")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
                .controlSize(.small)
            }
        }
    }
}

private struct DeveloperLayerSpecCard: View {
    @Bindable var vm: StudioViewModel
    let layer: ImageLayer
    @State private var codeTab: Int = 0 // 0=SwiftUI, 1=CSS, 2=JSON

    private var codeSnippet: String {
        switch codeTab {
        case 0:
            return DesignHandoffGenerator.swiftUISnippet(for: layer)
        case 1:
            return DesignHandoffGenerator.cssSnippet(for: layer)
        default:
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? enc.encode(layer), let str = String(data: data, encoding: .utf8) {
                return str
            }
            return "{}"
        }
    }

    var body: some View {
        InspectorCard(title: vm.l10n.t("persona.developer.devModeSpec"), initiallyExpanded: true) {
            VStack(alignment: .leading, spacing: 4) {
                Text(String(format: "x: %.0f  y: %.0f  scale: %.2f×%.2f  rot: %.1f°", layer.transform.x, layer.transform.y, layer.transform.scaleX, layer.transform.scaleY, layer.transform.rotationZ))
                    .font(.system(size: 10.5, design: .monospaced))
                Text("opacity: \(String(format: "%.2f", layer.opacity)) · blend: \(layer.blendMode.rawValue) · fx: \(layer.effects.count)")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Picker("", selection: $codeTab) {
                Text("SwiftUI").tag(0)
                Text("CSS").tag(1)
                Text("JSON").tag(2)
            }
            .pickerStyle(.segmented)
            .controlSize(.mini)

            ScrollView {
                Text(codeSnippet)
                    .font(.system(size: 10.5, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(6)
            }
            .frame(height: 118)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.35)))

            HStack(spacing: 6) {
                Button(vm.l10n.t("handoff.copySwiftUI")) {
                    vm.copyLayerHandoffCode(swiftUI: true)
                }
                .controlSize(.mini)
                Button(vm.l10n.t("handoff.copyCSS")) {
                    vm.copyLayerHandoffCode(swiftUI: false)
                }
                .controlSize(.mini)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(codeSnippet, forType: .string)
                    vm.statusMessage = "Snippet copied"
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .controlSize(.mini)
            }
        }
    }
}
