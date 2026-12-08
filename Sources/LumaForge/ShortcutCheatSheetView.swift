import LumaCore
import SwiftUI

struct ShortcutCheatSheetView: View {
    @Bindable var vm: StudioViewModel

    private struct ShortcutRow: Identifiable {
        let id = UUID()
        let label: String
        let keys: String
    }

    private var rows: [ShortcutRow] {
        [
            ShortcutRow(label: vm.l10n.t("action.switchImage"), keys: "⌘1"),
            ShortcutRow(label: vm.l10n.t("action.switchAudio"), keys: "⌘2"),
            ShortcutRow(label: vm.l10n.t("action.switchVideo"), keys: "⌘3"),
            ShortcutRow(label: vm.l10n.t("menu.commandPalette"), keys: vm.keymap.shortcutHint(for: "commandPalette")),
            ShortcutRow(label: vm.l10n.t("ai.copilot"), keys: "⌘I"),
            ShortcutRow(label: vm.l10n.t("action.openTemplates"), keys: "⇧⌘N"),
            ShortcutRow(label: vm.l10n.t("menu.undo"), keys: "⌘Z"),
            ShortcutRow(label: vm.l10n.t("menu.redo"), keys: "⇧⌘Z"),
            ShortcutRow(label: vm.l10n.t("common.duplicate"), keys: "⌘D"),
            ShortcutRow(label: vm.l10n.t("action.toggleBeforeAfter"), keys: "\\"),
            ShortcutRow(label: vm.l10n.t("tool.select") + " / " + vm.l10n.t("tool.directSelect"), keys: "V / A"),
            ShortcutRow(label: vm.l10n.t("tool.brush") + " / " + vm.l10n.t("tool.pen") + " / " + vm.l10n.t("tool.crop"), keys: "B / P / C"),
            ShortcutRow(label: vm.l10n.t("image.tool.liquify"), keys: "X"),
            ShortcutRow(label: vm.l10n.t("shortcuts.nudgeLayer"), keys: "Arrows / ⇧Arrows"),
            ShortcutRow(label: vm.l10n.t("shortcuts.canvasZoomFit"), keys: "⌘+ / ⌘- / ⌘0"),
            ShortcutRow(label: vm.l10n.t("action.splitClip"), keys: vm.keymap.shortcutHint(for: "split")),
            ShortcutRow(label: vm.l10n.t("shortcuts.shuttle"), keys: "J / K / L"),
            ShortcutRow(label: vm.l10n.t("video.markIn") + " / " + vm.l10n.t("video.markOut"), keys: "I / O"),
            ShortcutRow(label: vm.l10n.t("video.snap"), keys: "N"),
            ShortcutRow(label: vm.l10n.t("video.addMarker"), keys: "M"),
            ShortcutRow(label: vm.l10n.t("dev.console"), keys: "⌥⌘J"),
            ShortcutRow(label: vm.l10n.t("action.toggleLanguage"), keys: "⌥⌘L"),
            ShortcutRow(label: vm.l10n.t("menu.save"), keys: "⌘S"),
            ShortcutRow(label: vm.l10n.t("menu.export"), keys: "⌘E")
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(vm.l10n.t("shortcuts.title"))
                        .font(.system(size: 16, weight: .bold))
                    Text("\(vm.l10n.t(vm.persona.titleKey)) · \(vm.l10n.t(vm.keymap.titleKey))")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(vm.l10n.t("common.done")) { vm.showShortcutsSheet = false }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }

            Divider()

            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(rows) { row in
                        HStack {
                            Text(row.label)
                                .font(.system(size: 12))
                            Spacer()
                            Text(row.keys)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.09)))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.04)))
                    }
                }
            }
            .frame(height: 310)

            Text(vm.l10n.t("shortcuts.doubleClickReset"))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 580)
    }
}
