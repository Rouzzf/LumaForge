import LumaCore
import SwiftUI

struct HistoryPanelView: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label(vm.l10n.t("history.title"), systemImage: "clock.arrow.circlepath")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Button {
                    vm.showHistoryPanel = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(.bar)

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if vm.history.undoStack.isEmpty && vm.history.redoStack.isEmpty {
                        Text(vm.l10n.t("history.empty"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .padding(10)
                    } else {
                        Button {
                            vm.jumpToHistory(undoIndex: 0)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "circle")
                                    .font(.system(size: 8))
                                    .foregroundStyle(.secondary)
                                Text(vm.l10n.t("history.initial"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        ForEach(Array(vm.history.undoStack.enumerated()), id: \.element.id) { idx, entry in
                            let isCurrent = idx == vm.history.undoStack.count - 1
                            Button {
                                if !isCurrent {
                                    vm.jumpToHistory(undoIndex: idx + 1)
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: isCurrent ? "checkmark.circle.fill" : "circle.fill")
                                        .font(.system(size: 9))
                                        .foregroundStyle(isCurrent ? Color.accentColor : Color.secondary)
                                    Text(vm.l10n.t(entry.actionNameKey))
                                        .font(.system(size: 11, weight: isCurrent ? .semibold : .regular))
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 5)
                                        .fill(isCurrent ? Color.accentColor.opacity(0.18) : Color.clear)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }

                        ForEach(Array(vm.history.redoStack.enumerated().reversed()), id: \.element.id) { idx, entry in
                            Button {
                                vm.jumpToRedoHistory(redoIndex: idx)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "arrow.uturn.forward")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.secondary.opacity(0.6))
                                    Text(vm.l10n.t(entry.actionNameKey))
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary.opacity(0.6))
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
    }
}
