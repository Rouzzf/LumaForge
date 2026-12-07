import AppKit
import LumaCore
import LumaPlugins
import SwiftUI
import UniformTypeIdentifiers

@main
enum LumaForgeEntry {
    static func main() {
        if CommandLine.arguments.contains("--mcp-server") {
            let server = LumaMCPServer()
            server.runStdioLoop()
            return
        }
        LumaForgeMainApp.main()
    }
}

import LumaLocalization

struct LumaForgeMainApp: App {
    @NSApplicationDelegateAdaptor(LumaAppDelegate.self) var appDelegate
    @State private var vm = StudioViewModel()

    private var colorSchemePreference: ColorScheme? {
        switch vm.appearance {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }

    var body: some Scene {
        WindowGroup("LumaForge") {
            StudioRootView(vm: vm)
                .frame(minWidth: 980, minHeight: 640)
                .preferredColorScheme(colorSchemePreference)
        }
        .defaultSize(width: 1280, height: 800)
        .windowStyle(.titleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(vm.l10n.t("menu.newProject")) { vm.newStarterProject() }
                    .keyboardShortcut("n", modifiers: .command)
                Button(vm.l10n.t("action.openTemplates")) { vm.showTemplateSheet = true }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                Button(vm.l10n.t("menu.openProject")) { vm.openProjectPanel() }
                    .keyboardShortcut("o", modifiers: .command)
                Button(vm.l10n.t("action.importPSD")) { vm.importPSDPanel() }
                Divider()
                Button(vm.l10n.t("menu.save")) { vm.saveProject() }
                    .keyboardShortcut("s", modifiers: .command)
                Button(vm.l10n.t("menu.saveAs")) { vm.saveProject(forceSaveAs: true) }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                Divider()
                Button(vm.l10n.t("menu.export")) { vm.showExportSheet = true }
                    .keyboardShortcut("e", modifiers: .command)
            }

            CommandGroup(replacing: .undoRedo) {
                Button(vm.l10n.t("menu.undo")) { vm.undo() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!vm.history.canUndo)
                Button(vm.l10n.t("menu.redo")) { vm.redo() }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(!vm.history.canRedo)
                Divider()
                Button(vm.l10n.t("common.duplicate")) { vm.dispatchAction("edit.duplicate") }
                    .keyboardShortcut("d", modifiers: .command)
                Button(vm.l10n.t("action.groupLayers")) { vm.groupSelectedLayers() }
                    .keyboardShortcut("g", modifiers: .command)
                Button(vm.l10n.t("action.ungroupLayers")) { vm.ungroupSelectedLayer() }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
                Divider()
                Button(vm.l10n.t("view.rulers")) { vm.showRulers.toggle() }
                    .keyboardShortcut("r", modifiers: .command)
                Button(vm.l10n.t("history.title")) { vm.showHistoryPanel.toggle() }
                Button(vm.l10n.t("view.cmykProof")) { vm.showCMYKSoftProof.toggle() }
            }

            CommandMenu("Studio") {
                Button(vm.l10n.t("action.switchImage")) { vm.dispatchAction("studio.switch.image") }
                    .keyboardShortcut("1", modifiers: .command)
                Button(vm.l10n.t("action.switchAudio")) { vm.dispatchAction("studio.switch.audio") }
                    .keyboardShortcut("2", modifiers: .command)
                Button(vm.l10n.t("action.switchVideo")) { vm.dispatchAction("studio.switch.video") }
                    .keyboardShortcut("3", modifiers: .command)
                Divider()
                Button(vm.l10n.t("ai.copilot")) { vm.showAICopilot.toggle() }
                    .keyboardShortcut("i", modifiers: .command)
                Button(vm.l10n.t("mediaBin.title")) { vm.showMediaBin.toggle() }
                    .keyboardShortcut("b", modifiers: .command)
                Button(vm.l10n.t("menu.commandPalette")) { vm.showCommandPalette = true }
                    .keyboardShortcut("k", modifiers: .command)
                Button(vm.l10n.t("dev.console")) { vm.showDevConsole.toggle() }
                    .keyboardShortcut("j", modifiers: [.command, .option])
                Button(vm.l10n.t("action.toggleBeforeAfter")) { vm.showBeforeAfter.toggle() }
                    .keyboardShortcut("\\", modifiers: [])
                Button(vm.l10n.t("action.showShortcuts")) { vm.showShortcutsSheet.toggle() }
                    .keyboardShortcut("/", modifiers: .command)
                Divider()
                Menu(vm.l10n.t("cat.persona")) {
                    ForEach(WorkspacePersona.allCases) { p in
                        Button(vm.l10n.t(p.titleKey)) { vm.applyPersona(p) }
                    }
                }
                Button(vm.l10n.t("action.cycleTheme")) { vm.cycleAppearance() }
                Menu(vm.l10n.t("menu.language")) {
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
                    Divider()
                    Button(vm.l10n.t("action.toggleLanguage")) { vm.l10n.toggleLanguage() }
                        .keyboardShortcut("l", modifiers: [.command, .option])
                }
                Button(vm.l10n.t("menu.plugins")) { vm.showPluginManager = true }
            }
        }
    }
}

@MainActor
final class LumaAppDelegate: NSObject, NSApplicationDelegate {
    var shouldConfirmQuit: (() -> Bool)?
    var onSaveBeforeQuit: (() -> Void)?
    private var keyMonitor: Any?

    func installKeyMonitor(for vm: StudioViewModel) {
        if keyMonitor != nil { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak vm] event in
            guard let vm else { return event }
            let code = event.keyCode
            let chars = event.charactersIgnoringModifiers ?? ""
            let rawFlags = event.modifierFlags.rawValue
            let handled = MainActor.assumeIsolated {
                vm.handleStudioKeyEvent(keyCode: code, chars: chars, modifierFlagsRaw: rawFlags)
            }
            return handled ? nil : event
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard shouldConfirmQuit?() == true else {
            return .terminateNow
        }
        let l10n = LocalizationManager.shared
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = l10n.t("quit.unsavedTitle")
        alert.informativeText = l10n.t("quit.unsavedMessage")
        alert.addButton(withTitle: l10n.t("menu.save"))
        alert.addButton(withTitle: l10n.t("quit.dontSave"))
        alert.addButton(withTitle: l10n.t("common.cancel"))

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            onSaveBeforeQuit?()
            return (shouldConfirmQuit?() == true) ? .terminateCancel : .terminateNow
        case .alertSecondButtonReturn:
            return .terminateNow
        default:
            return .terminateCancel
        }
    }
}

struct StudioRootView: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        VStack(spacing: 0) {
            TopStudioBar(vm: vm)
            Divider()

            if vm.pendingRecoveryURL != nil {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.counterclockwise.circle.fill")
                        .foregroundStyle(.orange)
                    Text(vm.l10n.t("recovery.banner"))
                        .font(.system(size: 11.5, weight: .medium))
                    Spacer()
                    Button(vm.l10n.t("recovery.restore")) {
                        vm.restorePendingRecovery()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    Button(vm.l10n.t("recovery.dismiss")) {
                        vm.dismissPendingRecovery()
                    }
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(0.12))
                Divider()
            }

            ZStack(alignment: .trailing) {
                VStack(spacing: 0) {
                    ZStack {
                        switch vm.project.activeMode {
                        case .image:
                            ImageStudioView(vm: vm)
                        case .audio:
                            AudioStudioView(vm: vm)
                        case .video:
                            VideoStudioView(vm: vm)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if vm.showDevConsole {
                        Divider()
                        DeveloperConsoleView(vm: vm)
                    }
                }

                if vm.showAICopilot {
                    AICopilotView(vm: vm)
                        .padding(10)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                        .zIndex(20)
                }
            }
            .animation(.easeOut(duration: 0.18), value: vm.showAICopilot)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !vm.statusMessage.isEmpty {
                Divider()
                HStack {
                    Text(vm.statusMessage)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("×") { vm.statusMessage = "" }
                        .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(.bar)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url {
                        Task { @MainActor in
                            vm.handleDroppedURLs([url])
                        }
                    }
                }
            }
            return true
        }
        .sheet(isPresented: $vm.showCommandPalette) {
            CommandPaletteView(vm: vm)
        }
        .sheet(isPresented: $vm.showExportSheet) {
            ExportSheetView(vm: vm)
        }
        .sheet(isPresented: $vm.showPluginManager) {
            PluginManagerView(vm: vm)
        }
        .sheet(isPresented: $vm.showTemplateSheet) {
            QuickTemplatesView(vm: vm)
        }
        .sheet(isPresented: $vm.showShortcutsSheet) {
            ShortcutCheatSheetView(vm: vm)
        }
        .sheet(isPresented: $vm.showMediaBin) {
            MediaBinView(vm: vm)
        }
        .onAppear {
            let model = vm
            if let delegate = NSApp.delegate as? LumaAppDelegate {
                delegate.shouldConfirmQuit = { [weak model] in model?.hasUnsavedChanges ?? false }
                delegate.onSaveBeforeQuit = { [weak model] in model?.saveProject() }
                delegate.installKeyMonitor(for: model)
            }
        }
    }
}
