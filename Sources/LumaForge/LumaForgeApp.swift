import AppKit
import LumaCore
import LumaPlugins
import SwiftUI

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

struct LumaForgeMainApp: App {
    @NSApplicationDelegateAdaptor(LumaAppDelegate.self) var appDelegate
    @State private var vm = StudioViewModel()

    var body: some Scene {
        WindowGroup("LumaForge") {
            StudioRootView(vm: vm)
                .frame(minWidth: 1100, minHeight: 700)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.titleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(vm.l10n.t("menu.newProject")) { vm.newStarterProject() }
                    .keyboardShortcut("n", modifiers: .command)
                Button(vm.l10n.t("menu.openProject")) { vm.openProjectPanel() }
                    .keyboardShortcut("o", modifiers: .command)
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
            }

            CommandMenu("Studio") {
                Button(vm.l10n.t("action.switchImage")) { vm.dispatchAction("studio.switch.image") }
                    .keyboardShortcut("1", modifiers: .command)
                Button(vm.l10n.t("action.switchAudio")) { vm.dispatchAction("studio.switch.audio") }
                    .keyboardShortcut("2", modifiers: .command)
                Button(vm.l10n.t("action.switchVideo")) { vm.dispatchAction("studio.switch.video") }
                    .keyboardShortcut("3", modifiers: .command)
                Divider()
                Button(vm.l10n.t("menu.commandPalette")) { vm.showCommandPalette = true }
                    .keyboardShortcut("k", modifiers: .command)
                Button(vm.l10n.t("action.toggleLanguage")) { vm.l10n.toggleLanguage() }
                    .keyboardShortcut("l", modifiers: [.command, .option])
                Button(vm.l10n.t("menu.plugins")) { vm.showPluginManager = true }
            }
        }
    }
}

@MainActor
final class LumaAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

struct StudioRootView: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        VStack(spacing: 0) {
            TopStudioBar(vm: vm)
            Divider()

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
        .sheet(isPresented: $vm.showCommandPalette) {
            CommandPaletteView(vm: vm)
        }
        .sheet(isPresented: $vm.showExportSheet) {
            ExportSheetView(vm: vm)
        }
        .sheet(isPresented: $vm.showPluginManager) {
            PluginManagerView(vm: vm)
        }
    }
}
