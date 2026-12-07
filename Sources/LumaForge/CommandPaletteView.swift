import LumaCore
import SwiftUI

struct CommandPaletteView: View {
    @Bindable var vm: StudioViewModel
    @State private var query: String = ""
    @FocusState private var isSearchFocused: Bool

    private var filteredActions: [StudioActionDescriptor] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return ActionCatalog.standardActions }
        return ActionCatalog.standardActions.filter { action in
            let title = vm.l10n.t(action.titleKey).lowercased()
            let cat = vm.l10n.t(action.categoryKey).lowercased()
            return title.contains(q) || cat.contains(q) || action.id.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField(vm.l10n.t("common.search"), text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($isSearchFocused)
                Button {
                    vm.showCommandPalette = false
                } label: {
                    Text("ESC")
                        .font(.system(size: 10, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.1)))
                }
                .buttonStyle(.plain)
            }
            .padding(14)

            Divider()

            List(filteredActions) { action in
                Button {
                    vm.showCommandPalette = false
                    vm.dispatchAction(action.id)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: action.iconName)
                            .frame(width: 20)
                            .foregroundStyle(Color.accentColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(vm.l10n.t(action.titleKey))
                                .font(.system(size: 13, weight: .medium))
                            Text(vm.l10n.t(action.categoryKey))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !action.shortcutHint.isEmpty {
                            Text(action.shortcutHint)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, 2)
            }
            .frame(height: 320)
        }
        .frame(width: 520)
        .onAppear { isSearchFocused = true }
    }
}
