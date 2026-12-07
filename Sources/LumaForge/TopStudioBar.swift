import LumaCore
import LumaLocalization
import SwiftUI

struct TopStudioBar: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        HStack(spacing: 14) {
            // Brand + Project Badge
            HStack(spacing: 8) {
                Image(systemName: "sparkles.rectangle.stack.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(
                        LinearGradient(colors: [.cyan, .blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                Text("LumaForge")
                    .font(.system(size: 14, weight: .bold))
                Text("· \(vm.project.name)")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            // Tri-Studio Mode Switcher
            HStack(spacing: 4) {
                ForEach(StudioMode.allCases) { mode in
                    Button {
                        vm.dispatchAction("studio.switch.\(mode.rawValue)")
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: mode.iconName)
                                .font(.system(size: 12, weight: .semibold))
                            Text(vm.l10n.t(mode.localizationKey))
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(vm.project.activeMode == mode ? Color.accentColor.opacity(0.24) : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .stroke(vm.project.activeMode == mode ? Color.accentColor.opacity(0.65) : Color.clear, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.06)))

            Spacer()

            // Quick Actions: Undo/Redo, Command Palette, Language, Plugins, Export
            HStack(spacing: 8) {
                Button { vm.undo() } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .disabled(!vm.history.canUndo)
                .help("\(vm.l10n.t("menu.undo")) (⌘Z)")

                Button { vm.redo() } label: {
                    Image(systemName: "arrow.uturn.forward")
                }
                .disabled(!vm.history.canRedo)
                .help("\(vm.l10n.t("menu.redo")) (⇧⌘Z)")

                Divider().frame(height: 16)

                Button { vm.showCommandPalette = true } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass")
                        Text("⌘K")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help(vm.l10n.t("menu.commandPalette"))

                Button { vm.l10n.toggleLanguage() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "globe")
                        Text(vm.l10n.currentLanguage.shortCode)
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help(vm.l10n.t("action.toggleLanguage"))

                Button { vm.showPluginManager = true } label: {
                    Image(systemName: "puzzlepiece.extension")
                }
                .help(vm.l10n.t("menu.plugins"))

                Button { vm.showExportSheet = true } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "square.and.arrow.up")
                        Text(vm.l10n.t("common.export"))
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.accentColor))
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .help("\(vm.l10n.t("menu.export")) (⌘E)")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
    }
}
