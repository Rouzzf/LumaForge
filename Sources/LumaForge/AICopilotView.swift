import LumaAI
import LumaCore
import SwiftUI

struct AICopilotView: View {
    @Bindable var vm: StudioViewModel
    @State private var promptInput: String = ""
    @State private var showSettings: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .foregroundStyle(LinearGradient(colors: [.cyan, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
                Text(vm.l10n.t("ai.copilot"))
                    .font(.system(size: 13, weight: .bold))
                    .lineLimit(1)
                Spacer()
                StudioIconButton(systemImage: "slider.horizontal.3", size: 24, helpText: vm.l10n.t("ai.settings")) {
                    showSettings.toggle()
                }
                .popover(isPresented: $showSettings) {
                    aiSettingsPopover
                }

                StudioIconButton(systemImage: "xmark", size: 24, helpText: vm.l10n.t("common.cancel")) {
                    vm.showAICopilot = false
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(.bar.opacity(0.6))

            Divider()

            // Contextual Magic AI Pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    magicPill(vm.l10n.t("ai.autoColor"), icon: "wand.and.rays") { vm.runAIAutoColor() }
                    magicPill(vm.l10n.t("ai.smartReframe"), icon: "aspectratio") { vm.runAISmartReframe() }
                    magicPill(vm.l10n.t("ai.composeMusic"), icon: "music.quarternote.3") { vm.runAIComposeMusic(mood: .lofi) }
                    magicPill(vm.l10n.t("ai.removeSilence"), icon: "waveform.slash") { vm.runAIRemoveSilence() }
                    magicPill(vm.l10n.t("ai.detectBeats"), icon: "metronome") { vm.runAIDetectBeats() }
                    magicPill(vm.l10n.t("ai.autoCaptions"), icon: "captions.bubble.fill") { vm.runAIAutoCaptions() }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }

            Divider()

            // Chat History
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if vm.aiMessages.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(vm.l10n.t("ai.copilot"))
                                .font(.system(size: 14, weight: .semibold))
                            Text("Try natural prompts in EN or 中文:\n• \"9:16 竖屏适配 + 电影感调色\"\n• \"生成 Lo-Fi 配乐并加入视频\"\n• \"去静音气口并识别节拍卡点\"\n• \"Cyberpunk neon look + add title\"")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
                    }

                    ForEach(vm.aiMessages) { msg in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(msg.role == .user ? "You" : "LumaForge AI")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(msg.role == .user ? Color.accentColor : Color.purple)
                                Spacer()
                            }
                            Text(msg.text)
                                .font(.system(size: 12))
                                .textSelection(.enabled)

                            if !msg.appliedActions.isEmpty {
                                HStack(spacing: 4) {
                                    ForEach(msg.appliedActions, id: \.self) { tag in
                                        Text(tag)
                                            .font(.system(size: 9, weight: .semibold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Capsule().fill(Color.purple.opacity(0.22)))
                                    }
                                    Spacer()
                                    if vm.history.canUndo {
                                        Button(vm.l10n.t("menu.undo")) { vm.undo() }
                                            .font(.system(size: 10))
                                            .buttonStyle(.bordered)
                                            .controlSize(.mini)
                                    }
                                }
                            }
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 8).fill(msg.role == .user ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.06)))
                    }
                }
                .padding(10)
            }

            Divider()

            // Prompt Input
            HStack(spacing: 8) {
                TextField(vm.l10n.t("ai.copilot.placeholder"), text: $promptInput, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...3)
                    .font(.system(size: 12))
                    .onSubmit { submitPrompt() }

                Button {
                    submitPrompt()
                } label: {
                    if vm.isAIWorking {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 20))
                    }
                }
                .buttonStyle(.plain)
                .disabled(vm.isAIWorking || promptInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(10)
        }
        .frame(width: 320)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.primary.opacity(0.14), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.32), radius: 18, x: -4, y: 6)
    }

    private func magicPill(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 10))
                Text(title).font(.system(size: 11, weight: .medium)).lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.purple.opacity(0.16)))
            .overlay(Capsule().stroke(Color.purple.opacity(0.35), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func submitPrompt() {
        let p = promptInput
        promptInput = ""
        vm.runAIPrompt(p)
    }

    private var aiSettingsPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(vm.l10n.t("ai.settings"))
                .font(.system(size: 13, weight: .bold))
            Picker("Engine", selection: Binding(
                get: { vm.aiSettings.backend },
                set: { vm.aiSettings.backend = $0; vm.aiSettings.save() }
            )) {
                ForEach(AIBackendKind.allCases) { kind in
                    Text(vm.l10n.t(kind.titleKey)).tag(kind)
                }
            }
            .controlSize(.small)

            if vm.aiSettings.backend != .builtInLocal {
                TextField("Endpoint URL", text: Binding(
                    get: { vm.aiSettings.endpointURL },
                    set: { vm.aiSettings.endpointURL = $0; vm.aiSettings.save() }
                ))
                .textFieldStyle(.roundedBorder)
                TextField("Model", text: Binding(
                    get: { vm.aiSettings.modelName },
                    set: { vm.aiSettings.modelName = $0; vm.aiSettings.save() }
                ))
                .textFieldStyle(.roundedBorder)
                SecureField("API Key (Optional for Ollama)", text: Binding(
                    get: { vm.aiSettings.apiKey },
                    set: { vm.aiSettings.apiKey = $0; vm.aiSettings.save() }
                ))
                .textFieldStyle(.roundedBorder)
            }
        }
        .padding(14)
        .frame(width: 310)
    }
}
