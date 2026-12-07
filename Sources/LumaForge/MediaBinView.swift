import AppKit
import LumaCore
import LumaVideo
import SwiftUI

struct MediaBinView: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(vm.l10n.t("mediaBin.title"), systemImage: "photo.stack")
                    .font(.system(size: 16, weight: .bold))
                Spacer()
                Button(vm.l10n.t("mediaBin.purgeUnused")) {
                    vm.purgeUnusedAssets()
                }
                .controlSize(.small)
                .disabled(vm.project.assets.isEmpty)

                Button(vm.l10n.t("common.done")) {
                    vm.showMediaBin = false
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            Divider()

            if vm.project.assets.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                    Text(vm.l10n.t("mediaBin.empty"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(vm.project.assets) { entry in
                    HStack(spacing: 10) {
                        Image(systemName: iconForKind(entry.mediaKind))
                            .font(.system(size: 15))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 24)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(entry.originalFilename)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .lineLimit(1)
                                Text(entry.mediaKind.rawValue.uppercased())
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                                if entry.mediaKind == .video,
                                   let pkg = vm.packageURL,
                                   ProxyMediaManager.shared.hasProxy(for: entry.id, in: pkg) {
                                    Text("PROXY")
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .foregroundStyle(.yellow)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Capsule().fill(Color.yellow.opacity(0.16)))
                                }
                            }
                            Text(entry.relativePath)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        Spacer()

                        if let pkg = vm.packageURL {
                            Button {
                                let url = ProjectPackageStore().resolveAssetURL(entry, in: pkg)
                                NSWorkspace.shared.activateFileViewerSelecting([url])
                            } label: {
                                Image(systemName: "finder")
                            }
                            .buttonStyle(.plain)
                            .help("Reveal in Finder")
                        }

                        Button(vm.l10n.t("mediaBin.insert")) {
                            vm.insertAssetIntoActiveStudio(entry)
                            vm.showMediaBin = false
                        }
                        .controlSize(.small)
                    }
                    .padding(.vertical, 3)
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(18)
        .frame(width: 620, height: 420)
    }

    private func iconForKind(_ kind: AssetMediaKind) -> String {
        switch kind {
        case .image: return "photo"
        case .rawImage: return "camera.aperture"
        case .audio: return "waveform"
        case .video: return "film"
        case .model3D: return "cube.transparent"
        case .lut: return "camera.filters"
        case .subtitle: return "captions.bubble"
        case .font: return "textformat"
        }
    }
}
