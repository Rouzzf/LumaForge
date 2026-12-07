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
    let format: String

    init(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, format: String = "%.2f") {
        self.title = title
        self._value = value
        self.range = range
        self.format = format
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: format, value))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Slider(value: $value, in: range)
                .controlSize(.small)
        }
    }
}

struct TransformInspectorSection: View {
    let l10n: LocalizationManager
    @Binding var transform: Transform3D
    @Binding var opacity: Double
    @Binding var blendMode: LumaCore.BlendMode

    var body: some View {
        InspectorCard(title: l10n.t("transform.section"), initiallyExpanded: true) {
            LabeledSliderRow(l10n.t("transform.opacity"), value: $opacity, in: 0...1)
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
            LabeledSliderRow(l10n.t("transform.posX"), value: $transform.x, in: -960...960, format: "%.0f")
            LabeledSliderRow(l10n.t("transform.posY"), value: $transform.y, in: -540...540, format: "%.0f")
            LabeledSliderRow(l10n.t("transform.posZ"), value: $transform.z, in: -500...500, format: "%.0f")
            LabeledSliderRow(l10n.t("transform.scale"), value: Binding(
                get: { transform.scaleX },
                set: { transform.scaleX = $0; transform.scaleY = $0; transform.scaleZ = $0 }
            ), in: 0.1...3.0)
            LabeledSliderRow(l10n.t("transform.rotX"), value: $transform.rotationX, in: -65...65, format: "%.0f°")
            LabeledSliderRow(l10n.t("transform.rotY"), value: $transform.rotationY, in: -65...65, format: "%.0f°")
            LabeledSliderRow(l10n.t("transform.rotZ"), value: $transform.rotationZ, in: -180...180, format: "%.0f°")
        }
    }
}

struct ColorGradingSection: View {
    let l10n: LocalizationManager
    @Binding var adjustments: ColorAdjustments
    var onLoadLUT: (() -> Void)? = nil

    var body: some View {
        InspectorCard(title: l10n.t("color.section"), initiallyExpanded: false) {
            LabeledSliderRow(l10n.t("color.exposure"), value: $adjustments.exposure, in: -2.5...2.5)
            LabeledSliderRow(l10n.t("color.contrast"), value: $adjustments.contrast, in: 0.4...1.8)
            LabeledSliderRow(l10n.t("color.highlights"), value: $adjustments.highlights, in: -1...1)
            LabeledSliderRow(l10n.t("color.shadows"), value: $adjustments.shadows, in: -1...1)
            LabeledSliderRow(l10n.t("color.temperature"), value: $adjustments.temperature, in: -2500...2500, format: "%.0f")
            LabeledSliderRow(l10n.t("color.tint"), value: $adjustments.tint, in: -100...100, format: "%.0f")
            LabeledSliderRow(l10n.t("color.saturation"), value: $adjustments.saturation, in: 0...2)
            LabeledSliderRow(l10n.t("color.vibrance"), value: $adjustments.vibrance, in: -1...1)
            LabeledSliderRow(l10n.t("color.levelsGamma"), value: $adjustments.levelsGamma, in: 0.4...2.2)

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
                    LabeledSliderRow(l10n.t("color.lutIntensity"), value: $adjustments.lutIntensity, in: 0...1)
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
            Menu {
                ForEach(availableEffects) { desc in
                    Button(l10n.t(desc.nameKey)) {
                        effects.append(desc.makeDefaultInstance())
                    }
                }
            } label: {
                Label(l10n.t("common.add"), systemImage: "plus.circle")
                    .font(.system(size: 11, weight: .medium))
            }
            .controlSize(.small)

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
                                in: param.minValue...param.maxValue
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
