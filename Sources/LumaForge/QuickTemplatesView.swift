import LumaCore
import SwiftUI

struct QuickTemplatesView: View {
    @Bindable var vm: StudioViewModel

    private struct TemplateItem: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let ratio: String
        let icon: String
        let colors: [Color]
    }

    private var templates: [TemplateItem] {
        [
            TemplateItem(id: "starter", title: "All-in-One Starter", subtitle: "Image + 3D + MIDI + Video", ratio: "16:9", icon: "sparkles.rectangle.stack.fill", colors: [.blue, .purple]),
            TemplateItem(id: "vertical9x16", title: "Vertical Short / 抖音 / Reels", subtitle: "Easy Mode · 1080×1920", ratio: "9:16", icon: "iphone", colors: [.pink, .orange]),
            TemplateItem(id: "xiaohongshu3x4", title: "Social Cover / 小红书", subtitle: "Pro Design · 1242×1660", ratio: "3:4", icon: "photo.artframe", colors: [.red, .purple]),
            TemplateItem(id: "uhd4k", title: "4K Pro Master Sequence", subtitle: "Pro Editor · 3840×2160", ratio: "16:9 4K", icon: "film.stack", colors: [.indigo, .cyan]),
            TemplateItem(id: "podcast", title: "Podcast & Voiceover", subtitle: "-16 LUFS Loudness + DSP", ratio: "Audio", icon: "mic.fill", colors: [.teal, .green]),
            TemplateItem(id: "lofiBeat", title: "Lo-Fi Beat Maker (DAW)", subtitle: "AI Chords + Bass + Drums", ratio: "84 BPM", icon: "pianokeys", colors: [.purple, .blue])
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(vm.l10n.t("templates.title"))
                        .font(.system(size: 17, weight: .bold))
                    Text(vm.l10n.t("templates.subtitle"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(vm.l10n.t("common.cancel")) { vm.showTemplateSheet = false }
            }

            Divider()

            // Persona Quick Selector
            HStack(spacing: 8) {
                ForEach(WorkspacePersona.allCases) { p in
                    Button {
                        vm.applyPersona(p)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: p.iconName)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(vm.l10n.t(p.titleKey)).font(.system(size: 11, weight: .bold))
                                Text(vm.l10n.t(p.descriptionKey)).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(vm.persona == p ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.06)))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(vm.persona == p ? Color.accentColor : Color.clear, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                ForEach(templates) { item in
                    Button {
                        vm.applyQuickTemplate(id: item.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: item.icon)
                                    .font(.system(size: 20))
                                    .foregroundStyle(.white)
                                Spacer()
                                Text(item.ratio)
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(.white.opacity(0.22)))
                                    .foregroundStyle(.white)
                            }
                            Spacer()
                            Text(item.title)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                            Text(item.subtitle)
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.85))
                        }
                        .padding(12)
                        .frame(height: 112)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(LinearGradient(colors: item.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(20)
        .frame(width: 720)
    }
}
