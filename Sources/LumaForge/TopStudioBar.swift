import LumaCore
import LumaLocalization
import SwiftUI

struct TopStudioBar: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        HStack(spacing: 10) {
            // Brand + Quick Templates Trigger
            Button {
                vm.showTemplateSheet = true
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "sparkles.rectangle.stack.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(
                            LinearGradient(colors: [.cyan, .blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)
                        )
                    Text("LumaForge")
                        .font(.system(size: 14, weight: .bold))
                    Text("· \(vm.project.name)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .buttonStyle(.plain)
            .help(vm.l10n.t("action.openTemplates"))

            // Persona Switcher Pill
            Menu {
                ForEach(WorkspacePersona.allCases) { p in
                    Button {
                        vm.applyPersona(p)
                    } label: {
                        Label(vm.l10n.t(p.titleKey), systemImage: p.iconName)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: vm.persona.iconName)
                        .font(.system(size: 11))
                    Text(vm.l10n.t(vm.persona.titleKey))
                        .font(.system(size: 11, weight: .semibold))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.primary.opacity(0.08)))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Spacer()

            // Tri-Studio Mode Switcher
            HStack(spacing: 4) {
                ForEach(StudioMode.allCases) { mode in
                    Button {
                        vm.dispatchAction("studio.switch.\(mode.rawValue)")
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: mode.iconName)
                                .font(.system(size: 12, weight: .semibold))
                            Text(vm.l10n.t(mode.localizationKey))
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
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

            // Canvas Aspect Ratio Preset Menu
            Menu {
                ForEach(CanvasPreset.allPresets) { preset in
                    Button("\(vm.l10n.t(preset.nameKey))") {
                        vm.applyCanvasPreset(preset)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "aspectratio")
                        .font(.system(size: 11))
                    if let img = vm.activeImageDocument, vm.project.activeMode == .image {
                        Text("\(img.width)×\(img.height)")
                            .font(.system(size: 10, design: .monospaced))
                    } else if let vid = vm.activeVideoDocument, vm.project.activeMode == .video {
                        Text("\(vid.width)×\(vid.height)")
                            .font(.system(size: 10, design: .monospaced))
                    } else {
                        Text("\(Int(vm.activeAudioDocument?.sampleRate ?? 48000)/1000)kHz")
                            .font(.system(size: 10, design: .monospaced))
                    }
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Spacer()

            // Quick Actions: Undo/Redo, AI Copilot, Command Palette, Theme, Language, Plugins, Export
            HStack(spacing: 7) {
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

                Button { vm.showAICopilot.toggle() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                        Text(vm.l10n.t("ai.copilot"))
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(LinearGradient(colors: [.purple.opacity(vm.showAICopilot ? 0.55 : 0.25), .blue.opacity(0.28)], startPoint: .leading, endPoint: .trailing))
                    )
                    .overlay(Capsule().stroke(Color.purple.opacity(0.5), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("\(vm.l10n.t("ai.copilot")) (⌘I)")

                Button { vm.showCommandPalette = true } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass")
                        Text(vm.keymap.shortcutHint(for: "commandPalette"))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.07)))
                }
                .buttonStyle(.plain)
                .help(vm.l10n.t("menu.commandPalette"))

                Button { vm.cycleAppearance() } label: {
                    Image(systemName: vm.appearance.iconName)
                }
                .help(vm.l10n.t("action.cycleTheme"))

                Button { vm.l10n.toggleLanguage() } label: {
                    Text(vm.l10n.currentLanguage.shortCode)
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help(vm.l10n.t("action.toggleLanguage"))

                Button { vm.showDevConsole.toggle() } label: {
                    Image(systemName: "terminal")
                }
                .help("\(vm.l10n.t("dev.console")) (⌥⌘J)")

                Button { vm.showPluginManager = true } label: {
                    Image(systemName: "puzzlepiece.extension")
                }
                .help(vm.l10n.t("menu.plugins"))

                Button { vm.showShortcutsSheet = true } label: {
                    Image(systemName: "keyboard")
                }
                .help("\(vm.l10n.t("action.showShortcuts")) (⌘/)")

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
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.bar)
    }
}
