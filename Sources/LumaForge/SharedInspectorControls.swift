import LumaCore
import LumaLocalization
import LumaRender
import SwiftUI

struct InspectorCard<Content: View>: View {
    let title: String
    @State private var expanded: Bool
    @ViewBuilder let content: () -> Content

    init(title: String, initiallyExpanded: Bool = true, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self._expanded = State(initialValue: initiallyExpanded)
        self.content = content
    }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                content()
            }
            .padding(.top, 6)
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
    }
}

struct LabeledSliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let defaultValue: Double?
    let format: String

    init(
        _ title: String,
        value: Binding<Double>,
        in range: ClosedRange<Double>,
        defaultValue: Double? = nil,
        format: String = "%.2f"
    ) {
        self.title = title
        self._value = value
        self.range = range
        self.defaultValue = defaultValue
        self.format = format
    }

    private var isModified: Bool {
        guard let def = defaultValue else { return false }
        return abs(value - def) > 0.005
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                if isModified {
                    Circle().fill(Color.accentColor).frame(width: 5, height: 5)
                }
                Text(title)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: format, value))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(isModified ? .primary : .secondary)
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                if let def = defaultValue {
                    value = def
                }
            }
            Slider(value: $value, in: range)
                .controlSize(.small)
        }
    }
}

struct ProVideoScopeView: View {
    let l10n: LocalizationManager
    let histogram: RGBHistogramData
    var scopes: VideoScopesData? = nil
    @State private var mode: Int = 0 // 0=Histogram, 1=Waveform, 2=Parade, 3=Vectorscope

    init(l10n: LocalizationManager, histogram: RGBHistogramData, scopes: VideoScopesData? = nil, initialMode: Int = 0) {
        self.l10n = l10n
        self.histogram = histogram
        self.scopes = scopes
        self._mode = State(initialValue: initialMode)
    }

    var body: some View {
        VStack(spacing: 4) {
            Picker("", selection: $mode) {
                Text(l10n.t("scope.histogram")).tag(0)
                Text(l10n.t("scope.waveform")).tag(1)
                Text(l10n.t("scope.parade")).tag(2)
                Text(l10n.t("scope.vectorscope")).tag(3)
            }
            .pickerStyle(.segmented)
            .controlSize(.mini)

            if mode == 0 || scopes == nil {
                RGBHistogramView(histogram: histogram)
            } else if mode == 3, let s = scopes {
                VectorscopeCanvas(scopes: s)
                    .frame(height: 88)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.45)))
            } else if let s = scopes {
                ScopeGridCanvas(scopes: s, showParade: mode == 2)
                    .frame(height: 68)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.4)))
            }
        }
    }
}

private struct VectorscopeCanvas: View {
    let scopes: VideoScopesData

    var body: some View {
        Canvas { ctx, size in
            let side = min(size.width, size.height) - 8
            let radius = side * 0.5
            let cx = size.width * 0.5
            let cy = size.height * 0.5

            // Circular graticule & crosshairs
            ctx.stroke(Path(ellipseIn: CGRect(x: cx - radius, y: cy - radius, width: side, height: side)), with: .color(.white.opacity(0.18)), lineWidth: 1)
            ctx.stroke(Path(ellipseIn: CGRect(x: cx - radius * 0.5, y: cy - radius * 0.5, width: side * 0.5, height: side * 0.5)), with: .color(.white.opacity(0.08)), lineWidth: 1)
            var cross = Path()
            cross.move(to: CGPoint(x: cx - radius, y: cy)); cross.addLine(to: CGPoint(x: cx + radius, y: cy))
            cross.move(to: CGPoint(x: cx, y: cy - radius)); cross.addLine(to: CGPoint(x: cx, y: cy + radius))
            ctx.stroke(cross, with: .color(.white.opacity(0.12)), lineWidth: 1)

            // Skin-Tone I-Line (~123 deg)
            var skinLine = Path()
            skinLine.move(to: CGPoint(x: cx, y: cy))
            let radAngle = 123.0 * .pi / 180.0
            skinLine.addLine(to: CGPoint(x: cx + CGFloat(cos(radAngle)) * radius, y: cy - CGFloat(sin(radAngle)) * radius))
            ctx.stroke(skinLine, with: .color(.orange.opacity(0.55)), lineWidth: 1)

            // Chroma Cb/Cr cloud
            let vec = scopes.vectorscope
            let count = vec.count
            guard count > 0 else { return }
            let cell = side / CGFloat(count)
            for vx in 0..<count {
                for vy in 0..<vec[vx].count {
                    let d = vec[vx][vy]
                    if d < 0.04 { continue }
                    let nx = Double(vx) / Double(max(1, count - 1)) - 0.5
                    let ny = Double(vy) / Double(max(1, count - 1)) - 0.5
                    let px = cx + CGFloat(nx) * side
                    let py = cy - CGFloat(ny) * side
                    ctx.fill(Path(CGRect(x: px, y: py, width: max(2, ceil(cell)), height: max(2, ceil(cell)))), with: .color(Color.cyan.opacity(Double(min(1, d * 1.4)))))
                }
            }
        }
    }
}

private struct ScopeGridCanvas: View {
    let scopes: VideoScopesData
    let showParade: Bool

    var body: some View {
        Canvas { ctx, size in
            guard scopes.columns > 0, scopes.bins > 0, !scopes.luma.isEmpty else { return }
            if !showParade {
                let cw = size.width / CGFloat(scopes.columns)
                let bh = size.height / CGFloat(scopes.bins)
                for c in 0..<scopes.columns {
                    for b in 0..<scopes.bins {
                        let d = scopes.luma[c][b]
                        if d < 0.04 { continue }
                        let rect = CGRect(x: CGFloat(c) * cw, y: size.height - CGFloat(b + 1) * bh, width: ceil(cw), height: ceil(bh))
                        ctx.fill(Path(rect), with: .color(Color.green.opacity(Double(min(1, d * 1.4)))))
                    }
                }
            } else {
                let thirdW = size.width / 3.0
                let cw = thirdW / CGFloat(scopes.columns)
                let bh = size.height / CGFloat(scopes.bins)
                let channels: [([[Float]], Color, CGFloat)] = [
                    (scopes.red, .red, 0),
                    (scopes.green, .green, thirdW),
                    (scopes.blue, .blue, thirdW * 2)
                ]
                for (grid, color, xOffset) in channels where !grid.isEmpty {
                    for c in 0..<scopes.columns {
                        for b in 0..<scopes.bins {
                            let d = grid[c][b]
                            if d < 0.04 { continue }
                            let rect = CGRect(x: xOffset + CGFloat(c) * cw, y: size.height - CGFloat(b + 1) * bh, width: ceil(cw), height: ceil(bh))
                            ctx.fill(Path(rect), with: .color(color.opacity(Double(min(1, d * 1.5)))))
                        }
                    }
                }
            }
        }
    }
}

struct RGBHistogramView: View {
    let histogram: RGBHistogramData

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            // Grid lines
            for i in 1...3 {
                let x = w * CGFloat(i) / 4.0
                var grid = Path()
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: h))
                ctx.stroke(grid, with: .color(.white.opacity(0.08)), lineWidth: 1)
            }

            drawChannel(histogram.red, color: .red.opacity(0.55), in: ctx, size: size)
            drawChannel(histogram.green, color: .green.opacity(0.55), in: ctx, size: size)
            drawChannel(histogram.blue, color: .blue.opacity(0.55), in: ctx, size: size)
            drawChannel(histogram.luma, color: .white.opacity(0.35), in: ctx, size: size)
        }
        .frame(height: 68)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.35)))
    }

    private func drawChannel(_ bins: [Float], color: Color, in ctx: GraphicsContext, size: CGSize) {
        guard bins.count >= 2 else { return }
        var path = Path()
        path.move(to: CGPoint(x: 0, y: size.height))
        let step = size.width / CGFloat(bins.count - 1)
        for (i, val) in bins.enumerated() {
            let x = CGFloat(i) * step
            let y = size.height - CGFloat(min(1, max(0, val))) * (size.height - 4)
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.addLine(to: CGPoint(x: size.width, y: size.height))
        path.closeSubpath()
        ctx.fill(path, with: .color(color))
    }
}

struct InteractiveToneCurveView: View {
    @Binding var points: [CurvePoint]

    private var normalizedPoints: [CurvePoint] {
        if points.count >= 3 { return points.sorted { $0.x < $1.x } }
        return [CurvePoint(x: 0, y: 0), CurvePoint(x: 0.5, y: 0.5), CurvePoint(x: 1, y: 1)]
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let pts = normalizedPoints

            ZStack {
                Canvas { ctx, size in
                    // 4x4 grid + diagonal baseline
                    for i in 1...3 {
                        let gx = size.width * CGFloat(i) / 4.0
                        let gy = size.height * CGFloat(i) / 4.0
                        var g = Path()
                        g.move(to: CGPoint(x: gx, y: 0)); g.addLine(to: CGPoint(x: gx, y: size.height))
                        g.move(to: CGPoint(x: 0, y: gy)); g.addLine(to: CGPoint(x: size.width, y: gy))
                        ctx.stroke(g, with: .color(.white.opacity(0.08)), lineWidth: 1)
                    }
                    var diag = Path()
                    diag.move(to: CGPoint(x: 0, y: size.height))
                    diag.addLine(to: CGPoint(x: size.width, y: 0))
                    ctx.stroke(diag, with: .color(.white.opacity(0.18)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                    var curve = Path()
                    for (idx, p) in pts.enumerated() {
                        let pt = CGPoint(x: p.x * size.width, y: (1.0 - p.y) * size.height)
                        if idx == 0 { curve.move(to: pt) } else { curve.addLine(to: pt) }
                    }
                    ctx.stroke(curve, with: .color(.cyan), lineWidth: 2)
                }
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.32)))

                ForEach(Array(pts.enumerated()), id: \.offset) { idx, pt in
                    Circle()
                        .fill(Color.white)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(Color.cyan, lineWidth: 2))
                        .position(x: pt.x * w, y: (1.0 - pt.y) * h)
                        .gesture(
                            DragGesture()
                                .onChanged { val in
                                    var updated = pts
                                    let nx = idx == 0 ? 0.0 : (idx == pts.count - 1 ? 1.0 : max(0.05, min(0.95, val.location.x / w)))
                                    let ny = max(0.0, min(1.0, 1.0 - val.location.y / h))
                                    updated[idx] = CurvePoint(x: nx, y: ny)
                                    points = updated
                                }
                        )
                }
            }
        }
        .frame(height: 110)
    }
}

struct TransformInspectorSection: View {
    let l10n: LocalizationManager
    @Binding var transform: Transform3D
    @Binding var opacity: Double
    @Binding var blendMode: LumaCore.BlendMode

    var body: some View {
        InspectorCard(title: l10n.t("transform.section"), initiallyExpanded: true) {
            LabeledSliderRow(l10n.t("transform.opacity"), value: $opacity, in: 0...1, defaultValue: 1.0)
            HStack {
                Text(l10n.t("transform.blendMode")).font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $blendMode) {
                    ForEach(LumaCore.BlendMode.allCases) { mode in
                        Text(l10n.t(mode.localizationKey)).tag(mode)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
            }
            LabeledSliderRow(l10n.t("transform.posX"), value: $transform.x, in: -960...960, defaultValue: 0, format: "%.0f")
            LabeledSliderRow(l10n.t("transform.posY"), value: $transform.y, in: -540...540, defaultValue: 0, format: "%.0f")
            LabeledSliderRow(l10n.t("transform.posZ"), value: $transform.z, in: -500...500, defaultValue: 0, format: "%.0f")
            LabeledSliderRow(l10n.t("transform.scale"), value: Binding(
                get: { transform.scaleX },
                set: { transform.scaleX = $0; transform.scaleY = $0; transform.scaleZ = $0 }
            ), in: 0.1...3.0, defaultValue: 1.0)
            LabeledSliderRow(l10n.t("transform.rotX"), value: $transform.rotationX, in: -65...65, defaultValue: 0, format: "%.0f°")
            LabeledSliderRow(l10n.t("transform.rotY"), value: $transform.rotationY, in: -65...65, defaultValue: 0, format: "%.0f°")
            LabeledSliderRow(l10n.t("transform.rotZ"), value: $transform.rotationZ, in: -180...180, defaultValue: 0, format: "%.0f°")
        }
    }
}

struct ColorWheelControl: View {
    let label: String
    @Binding var color: ColorRGBA

    private let wheelSize: CGFloat = 68

    private var puckOffset: CGSize {
        guard color.a > 0.005 else { return .zero }
        let ns = NSColor(calibratedRed: color.r, green: color.g, blue: color.b, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.usingColorSpace(.sRGB)?.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let angle = Double(h) * 2.0 * .pi
        let radius = min(1.0, max(0.0, color.a)) * Double(wheelSize * 0.44)
        return CGSize(width: cos(angle) * radius, height: sin(angle) * radius)
    }

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(
                        AngularGradient(
                            gradient: Gradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red]),
                            center: .center
                        )
                    )
                    .overlay(
                        RadialGradient(
                            gradient: Gradient(colors: [Color(white: 0.45), .clear]),
                            center: .center,
                            startRadius: 0,
                            endRadius: wheelSize * 0.5
                        )
                    )
                    .overlay(Circle().stroke(Color.primary.opacity(0.22), lineWidth: 1))

                // Crosshair
                Path { p in
                    let mid = wheelSize * 0.5
                    p.move(to: CGPoint(x: mid - 6, y: mid))
                    p.addLine(to: CGPoint(x: mid + 6, y: mid))
                    p.move(to: CGPoint(x: mid, y: mid - 6))
                    p.addLine(to: CGPoint(x: mid, y: mid + 6))
                }
                .stroke(Color.white.opacity(0.45), lineWidth: 1)

                Circle()
                    .fill(color.a > 0.01 ? swiftUIColor(from: color) : Color.white)
                    .frame(width: 10, height: 10)
                    .overlay(Circle().stroke(Color.black.opacity(0.8), lineWidth: 1.5))
                    .offset(puckOffset)
            }
            .frame(width: wheelSize, height: wheelSize)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        let cx = wheelSize * 0.5
                        let dx = val.location.x - cx
                        let dy = val.location.y - cx
                        let maxR = wheelSize * 0.44
                        let dist = min(maxR, hypot(dx, dy))
                        let strength = Double(dist / maxR)
                        if strength < 0.04 {
                            color = .clear
                            return
                        }
                        var angle = atan2(dy, dx) / (2.0 * .pi)
                        if angle < 0 { angle += 1.0 }
                        let picked = NSColor(calibratedHue: CGFloat(angle), saturation: CGFloat(min(1.0, strength * 1.1)), brightness: 1.0, alpha: 1.0)
                            .usingColorSpace(.sRGB) ?? .white
                        color = ColorRGBA(r: picked.redComponent, g: picked.greenComponent, b: picked.blueComponent, a: strength)
                    }
            )
            .onTapGesture(count: 2) {
                color = .clear
            }

            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(color.a > 0.01 ? .primary : .secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

struct ColorGradingSection: View {
    let l10n: LocalizationManager
    @Binding var adjustments: ColorAdjustments
    var histogram: RGBHistogramData? = nil
    var scopes: VideoScopesData? = nil
    var onLoadLUT: (() -> Void)? = nil
    @State private var selectedHSLBand: String = "red"

    private let hslBands: [(id: String, color: Color)] = [
        ("red", .red),
        ("yellow", .yellow),
        ("green", .green),
        ("cyan", .cyan),
        ("blue", .blue),
        ("magenta", .purple)
    ]

    var body: some View {
        InspectorCard(title: l10n.t("color.section"), initiallyExpanded: false) {
            if let histogram {
                ProVideoScopeView(l10n: l10n, histogram: histogram, scopes: scopes)
            }

            HStack {
                Text(l10n.t("color.cst")).font(.system(size: 10.5)).foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $adjustments.colorSpaceTransform) {
                    ForEach(ColorSpaceTransformPreset.allCases) { p in
                        Text(l10n.t(p.localizationKey)).tag(p)
                    }
                }
                .labelsHidden()
                .controlSize(.mini)
            }

            HStack {
                Text(l10n.t("color.wheels")).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                if adjustments.colorBalanceShadowTint.a > 0.005 ||
                    adjustments.colorBalanceMidtoneTint.a > 0.005 ||
                    adjustments.colorBalanceHighlightTint.a > 0.005 {
                    Button(l10n.t("common.reset")) {
                        adjustments.colorBalanceShadowTint = .clear
                        adjustments.colorBalanceMidtoneTint = .clear
                        adjustments.colorBalanceHighlightTint = .clear
                    }
                    .controlSize(.mini)
                }
            }
            HStack(spacing: 6) {
                ColorWheelControl(label: l10n.t("color.lift"), color: $adjustments.colorBalanceShadowTint)
                ColorWheelControl(label: l10n.t("color.gamma"), color: $adjustments.colorBalanceMidtoneTint)
                ColorWheelControl(label: l10n.t("color.gain"), color: $adjustments.colorBalanceHighlightTint)
            }
            .padding(.vertical, 2)

            LabeledSliderRow(l10n.t("color.exposure"), value: $adjustments.exposure, in: -2.5...2.5, defaultValue: 0)
            LabeledSliderRow(l10n.t("color.contrast"), value: $adjustments.contrast, in: 0.4...1.8, defaultValue: 1.0)
            LabeledSliderRow(l10n.t("color.highlights"), value: $adjustments.highlights, in: -1...1, defaultValue: 0)
            LabeledSliderRow(l10n.t("color.shadows"), value: $adjustments.shadows, in: -1...1, defaultValue: 0)
            LabeledSliderRow(l10n.t("color.temperature"), value: $adjustments.temperature, in: -2500...2500, defaultValue: 0, format: "%.0f")
            LabeledSliderRow(l10n.t("color.tint"), value: $adjustments.tint, in: -100...100, defaultValue: 0, format: "%.0f")
            LabeledSliderRow(l10n.t("color.saturation"), value: $adjustments.saturation, in: 0...2, defaultValue: 1.0)
            LabeledSliderRow(l10n.t("color.vibrance"), value: $adjustments.vibrance, in: -1...1, defaultValue: 0)
            LabeledSliderRow(l10n.t("color.levelsGamma"), value: $adjustments.levelsGamma, in: 0.4...2.2, defaultValue: 1.0)

            HStack {
                Text(l10n.t("scope.toneCurve")).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                Button(l10n.t("common.reset")) {
                    adjustments.toneCurvePoints = [CurvePoint(x: 0, y: 0), CurvePoint(x: 0.5, y: 0.5), CurvePoint(x: 1, y: 1)]
                }
                .controlSize(.mini)
            }
            InteractiveToneCurveView(points: $adjustments.toneCurvePoints)

            Divider()

            // Selective 6-Band HSL Qualifier
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(l10n.t("color.hsl")).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                    Spacer()
                    if !adjustments.hslShifts.isEmpty {
                        Button(l10n.t("common.reset")) { adjustments.hslShifts.removeAll() }
                            .controlSize(.mini)
                    }
                }
                HStack(spacing: 6) {
                    ForEach(hslBands, id: \.id) { band in
                        let active = selectedHSLBand == band.id
                        Button {
                            selectedHSLBand = band.id
                        } label: {
                            Circle()
                                .fill(band.color)
                                .frame(width: 16, height: 16)
                                .overlay(Circle().stroke(active ? Color.white : Color.clear, lineWidth: 2))
                        }
                        .buttonStyle(.plain)
                    }
                }
                let bandBinding = Binding<HSLRangeShift>(
                    get: { adjustments.hslShifts[selectedHSLBand] ?? HSLRangeShift() },
                    set: { adjustments.hslShifts[selectedHSLBand] = $0 }
                )
                LabeledSliderRow(l10n.t("blend.hue"), value: bandBinding.hueShift, in: -90...90, defaultValue: 0, format: "%.0f°")
                LabeledSliderRow(l10n.t("color.saturation"), value: bandBinding.saturationScale, in: 0...2, defaultValue: 1.0)
                LabeledSliderRow(l10n.t("blend.luminosity"), value: bandBinding.lightnessOffset, in: -0.6...0.6, defaultValue: 0)
            }

            if let onLoadLUT {
                HStack {
                    Button(l10n.t("color.importLUT")) { onLoadLUT() }
                        .controlSize(.small)
                    Spacer()
                    if adjustments.lutAssetID != nil {
                        Button(l10n.t("common.reset")) { adjustments.lutAssetID = nil }
                            .controlSize(.small)
                    }
                }
                if adjustments.lutAssetID != nil {
                    LabeledSliderRow(l10n.t("color.lutIntensity"), value: $adjustments.lutIntensity, in: 0...1, defaultValue: 1.0)
                }
            }
        }
    }
}

struct VisualEffectsSection: View {
    let l10n: LocalizationManager
    let availableEffects: [VisualEffectDescriptor]
    @Binding var effects: [EffectInstance]

    var body: some View {
        InspectorCard(title: "\(l10n.t("common.effects")) (\(effects.count))", initiallyExpanded: true) {
            HStack {
                Menu {
                    ForEach(EffectCategory.allCases, id: \.self) { cat in
                        let items = availableEffects.filter { $0.category == cat }
                        if !items.isEmpty {
                            Menu(l10n.t("effectCat.\(cat.rawValue)")) {
                                ForEach(items) { desc in
                                    Button(l10n.t(desc.nameKey)) {
                                        effects.append(desc.makeDefaultInstance())
                                    }
                                }
                            }
                        }
                    }
                } label: {
                    Label(l10n.t("common.add"), systemImage: "plus.circle")
                        .font(.system(size: 11, weight: .medium))
                }
                .controlSize(.small)

                Spacer()
                if !effects.isEmpty {
                    Button(l10n.t("common.reset")) { effects.removeAll() }
                        .controlSize(.mini)
                }
            }

            ForEach($effects) { $fx in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Toggle("", isOn: $fx.isEnabled)
                            .labelsHidden()
                            .controlSize(.mini)
                        Text(l10n.t(fx.displayNameKey))
                            .font(.system(size: 11, weight: .semibold))
                        Spacer()
                        Button {
                            effects.removeAll { $0.id == fx.id }
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    if let schema = availableEffects.first(where: { $0.id == fx.effectID }) {
                        ForEach(schema.parameters) { param in
                            LabeledSliderRow(
                                param.key,
                                value: Binding(
                                    get: { fx.parameters[param.key]?.doubleValue ?? param.defaultValue },
                                    set: { fx.parameters[param.key] = .number($0) }
                                ),
                                in: param.minValue...param.maxValue,
                                defaultValue: param.defaultValue
                            )
                        }
                    }
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
            }
        }
    }
}

func swiftUIColor(from rgba: ColorRGBA) -> Color {
    Color(.sRGB, red: rgba.r, green: rgba.g, blue: rgba.b, opacity: rgba.a)
}

func rgbaColor(from color: Color) -> ColorRGBA {
    let ns = NSColor(color).usingColorSpace(.sRGB) ?? NSColor.white
    return ColorRGBA(r: ns.redComponent, g: ns.greenComponent, b: ns.blueComponent, a: ns.alphaComponent)
}
