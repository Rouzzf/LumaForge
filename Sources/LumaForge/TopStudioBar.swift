import LumaCore
import LumaLocalization
import SwiftUI

struct TopStudioBar: View {
    @Bindable var vm: StudioViewModel

    private var shortAspectBadge: String {
        switch vm.project.activeMode {
        case .image:
            guard let img = vm.activeImageDocument else { return "16:9" }
            return ratioLabel(width: img.width, height: img.height)
        case .video:
            guard let vid = vm.activeVideoDocument else { return "16:9" }
            return ratioLabel(width: vid.width, height: vid.height)
        case .audio:
            let khz = Int((vm.activeAudioDocument?.sampleRate ?? 48000) / 1000)
            return "\(khz)kHz"
        }
    }

    private func ratioLabel(width: Int, height: Int) -> String {
        if width == 3840 && height == 2160 { return "4K 16:9" }
        if width == 1920 && height == 1080 { return "16:9" }
        if width == 1080 && height == 1920 { return "9:16" }
        if width == 1242 && height == 1660 { return "3:4" }
        if width == 1080 && height == 1080 { return "1:1" }
        if width == 2560 && height == 1080 { return "21:9" }
        if width == 2480 && height == 3508 { return "A4" }
        return "\(width)×\(height)"
    }

    var body: some View {
        HStack(spacing: 8) {
            // LEFT ZONE: Brand + Persona + Undo/Redo
            HStack(spacing: 6) {
                Button {
                    vm.showTemplateSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles.rectangle.stack.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(
                                LinearGradient(colors: [.cyan, .blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)
                            )
                        Text("LumaForge")
                            .font(.system(size: 13.5, weight: .bold))
                            .lineLimit(1)
                        if vm.hasUnsavedChanges {
                            Circle()
                                .fill(Color.orange)
                                .frame(width: 6, height: 6)
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 6)
                    .frame(height: 28)
                }
                .buttonStyle(.plain)
                .help("\(vm.project.name) · \(vm.l10n.t("action.openTemplates")) (⇧⌘N)")

                Menu {
                    ForEach(WorkspacePersona.allCases) { p in
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                vm.applyPersona(p)
                            }
                        } label: {
                            Label(
                                "\(vm.l10n.t(p.titleKey)) — \(vm.l10n.t(p.descriptionKey))",
                                systemImage: vm.persona == p ? "checkmark.circle.fill" : p.iconName
                            )
                        }
                    }
                } label: {
                    let personaTint: Color = switch vm.persona {
                    case .casual: .purple
                    case .designer: .blue
                    case .editor: .orange
                    case .developer: .green
                    }
                    HStack(spacing: 4) {
                        Image(systemName: vm.persona.iconName)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(personaTint)
                        Text(vm.l10n.t(vm.persona.titleKey))
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .background(Capsule().fill(personaTint.opacity(0.16)))
                    .overlay(Capsule().stroke(personaTint.opacity(0.45), lineWidth: 1))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(vm.l10n.t(vm.persona.descriptionKey))

                Divider().frame(height: 16)

                StudioIconButton(
                    systemImage: "square.and.arrow.down",
                    size: 26,
                    isActive: vm.hasUnsavedChanges,
                    activeColor: .orange,
                    helpText: "\(vm.l10n.t("menu.save")) (⌘S)"
                ) { vm.saveProject() }

                StudioIconButton(
                    systemImage: "arrow.uturn.backward",
                    size: 26,
                    helpText: "\(vm.l10n.t("menu.undo")) (⌘Z)"
                ) { vm.undo() }
                .disabled(!vm.history.canUndo)
                .opacity(vm.history.canUndo ? 1.0 : 0.4)

                StudioIconButton(
                    systemImage: "arrow.uturn.forward",
                    size: 26,
                    helpText: "\(vm.l10n.t("menu.redo")) (⇧⌘Z)"
                ) { vm.redo() }
                .disabled(!vm.history.canRedo)
                .opacity(vm.history.canRedo ? 1.0 : 0.4)
            }

            Spacer(minLength: 8)

            // CENTER ZONE: Tri-Studio Switcher
            HStack(spacing: 2) {
                ForEach(StudioMode.allCases) { mode in
                    let active = vm.project.activeMode == mode
                    Button {
                        vm.dispatchAction("studio.switch.\(mode.rawValue)")
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: mode.iconName)
                                .font(.system(size: 11.5, weight: .semibold))
                            Text(vm.l10n.t(mode.localizationKey))
                                .font(.system(size: 12, weight: .semibold))
                                .lineLimit(1)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(active ? Color.accentColor.opacity(0.24) : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(active ? Color.accentColor.opacity(0.65) : Color.clear, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
            .fixedSize()

            Spacer(minLength: 8)

            // RIGHT ZONE: Compact Ratio + Compact AI Pill + Search + More Overflow + Export
            HStack(spacing: 6) {
                Menu {
                    ForEach(CanvasPreset.allPresets) { preset in
                        Button(vm.l10n.t(preset.nameKey)) {
                            vm.applyCanvasPreset(preset)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "aspectratio")
                            .font(.system(size: 10.5))
                        Text(shortAspectBadge)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 7)
                    .frame(height: 26)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                StudioPillButton(
                    title: "AI",
                    systemImage: "sparkles",
                    height: 26,
                    gradient: LinearGradient(
                        colors: [
                            Color.purple.opacity(vm.showAICopilot ? 0.65 : 0.30),
                            Color.blue.opacity(vm.showAICopilot ? 0.55 : 0.28)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    isActive: vm.showAICopilot,
                    helpText: "\(vm.l10n.t("ai.copilot")) (⌘I)"
                ) {
                    vm.showAICopilot.toggle()
                }

                StudioIconButton(
                    systemImage: "photo.stack",
                    size: 26,
                    isActive: vm.showMediaBin,
                    helpText: "\(vm.l10n.t("mediaBin.title")) (⌘B)"
                ) {
                    vm.showMediaBin.toggle()
                }

                StudioIconButton(
                    systemImage: "magnifyingglass",
                    size: 26,
                    helpText: "\(vm.l10n.t("menu.commandPalette")) (\(vm.keymap.shortcutHint(for: "commandPalette")))"
                ) {
                    vm.showCommandPalette = true
                }

                // Overflow Workspace Menu (Theme, Language, Dev Console, Plugins, Shortcuts)
                Menu {
                    Menu {
                        ForEach(AppLanguage.allCases) { lang in
                            Button {
                                vm.l10n.setLanguage(lang)
                            } label: {
                                if vm.l10n.currentLanguage == lang {
                                    Label(lang.displayName, systemImage: "checkmark")
                                } else {
                                    Text(lang.displayName)
                                }
                            }
                        }
                    } label: {
                        Label("\(vm.l10n.t("menu.language")): \(vm.l10n.currentLanguage.shortCode)", systemImage: "globe")
                    }
                    Button {
                        vm.cycleAppearance()
                    } label: {
                        Label("\(vm.l10n.t("action.cycleTheme")) (\(vm.l10n.t(vm.appearance.titleKey)))", systemImage: vm.appearance.iconName)
                    }
                    Divider()
                    Button {
                        vm.showDevConsole.toggle()
                    } label: {
                        Label("\(vm.l10n.t("dev.console")) (⌥⌘J)", systemImage: "terminal")
                    }
                    Button {
                        vm.showPluginManager = true
                    } label: {
                        Label(vm.l10n.t("menu.plugins"), systemImage: "puzzlepiece.extension")
                    }
                    Button {
                        vm.showShortcutsSheet = true
                    } label: {
                        Label("\(vm.l10n.t("action.showShortcuts")) (⌘/)", systemImage: "keyboard")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 26, height: 26)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                StudioPillButton(
                    title: vm.l10n.t("common.export"),
                    systemImage: "square.and.arrow.up",
                    height: 26,
                    tint: .accentColor,
                    helpText: "\(vm.l10n.t("menu.export")) (⌘E)"
                ) {
                    vm.showExportSheet = true
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
        .background(.bar)
    }
}
