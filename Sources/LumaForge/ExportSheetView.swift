import AppKit
import LumaAudio
import LumaCore
import LumaRender
import LumaVideo
import SwiftUI

private enum ImageExportChoice: String, CaseIterable, Identifiable {
    case png, jpeg, tiff, heic, webp, bmp, pdf, psd, svg, multiScale

    var id: String { rawValue }

    var ext: String {
        switch self {
        case .svg: return "svg"
        case .multiScale: return "png"
        default: return rawValue
        }
    }
}

struct ExportSheetView: View {
    @Bindable var vm: StudioViewModel
    @State private var imageChoice: ImageExportChoice = .png
    @State private var imageQuality: Double = 0.92
    @State private var bitDepth: ExportBitDepth = .bit8
    @State private var colorProfile: ExportColorProfile = .displayP3
    @State private var audioFormat: AudioExportFormat = .wav
    @State private var targetLUFS: Double = -14.0
    @State private var videoCodec: VideoExportCodec = .h264
    @State private var statusText: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("\(vm.l10n.t("export.title")) · \(vm.l10n.t(vm.project.activeMode.localizationKey))")
                    .font(.system(size: 16, weight: .bold))
                Spacer()
                Button(vm.l10n.t("common.cancel")) { vm.showExportSheet = false }
                    .buttonStyle(.plain)
            }

            Divider()

            switch vm.project.activeMode {
            case .image:
                Picker(vm.l10n.t("export.format"), selection: $imageChoice) {
                    ForEach(ImageExportChoice.allCases) { f in
                        switch f {
                        case .psd: Text(vm.l10n.t("export.psd")).tag(f)
                        case .svg: Text(vm.l10n.t("export.svg")).tag(f)
                        case .multiScale: Text(vm.l10n.t("export.multiScale")).tag(f)
                        default: Text(f.rawValue.uppercased()).tag(f)
                        }
                    }
                }
                if imageChoice == .jpeg || imageChoice == .heic || imageChoice == .webp {
                    LabeledSliderRow(vm.l10n.t("export.quality"), value: $imageQuality, in: 0.2...1.0)
                }
                if imageChoice == .png || imageChoice == .tiff || imageChoice == .pdf || imageChoice == .jpeg {
                    Picker(vm.l10n.t("export.bitDepth"), selection: $bitDepth) {
                        Text("8-bit").tag(ExportBitDepth.bit8)
                        Text("16-bit Deep").tag(ExportBitDepth.bit16)
                    }
                    .controlSize(.small)

                    Picker(vm.l10n.t("export.colorProfile"), selection: $colorProfile) {
                        Text("Display P3").tag(ExportColorProfile.displayP3)
                        Text("sRGB").tag(ExportColorProfile.sRGB)
                        Text("CMYK (Print)").tag(ExportColorProfile.cmyk)
                    }
                    .controlSize(.small)
                }

            case .audio:
                Picker(vm.l10n.t("export.format"), selection: $audioFormat) {
                    Text("WAV (24-bit PCM)").tag(AudioExportFormat.wav)
                    Text("FLAC (Lossless)").tag(AudioExportFormat.flac)
                    Text("M4A (AAC 256kbps)").tag(AudioExportFormat.m4a)
                    Text("M4A (Apple Lossless ALAC)").tag(AudioExportFormat.alac)
                    Text("AIFF (24-bit)").tag(AudioExportFormat.aiff)
                    Text("CAF (Core Audio)").tag(AudioExportFormat.caf)
                    Text("MIDI (.mid Standard MIDI)").tag(AudioExportFormat.midi)
                }
                if audioFormat != .midi {
                    LabeledSliderRow(vm.l10n.t("audio.targetLUFS"), value: $targetLUFS, in: -24 ... -6, format: "%.0f LUFS")
                }

            case .video:
                Picker(vm.l10n.t("export.format"), selection: $videoCodec) {
                    Text("MP4 (H.264)").tag(VideoExportCodec.h264)
                    Text("MP4 (HEVC / H.265)").tag(VideoExportCodec.hevc)
                    Text("MOV (Apple ProRes 422)").tag(VideoExportCodec.proRes422)
                    Text("MOV (Apple ProRes 4444)").tag(VideoExportCodec.proRes4444)
                    Text("Animated GIF (.gif)").tag(VideoExportCodec.animatedGIF)
                    Text("PNG Image Sequence").tag(VideoExportCodec.pngSequence)
                    Text("Final Cut Pro XML (.fcpxml)").tag(VideoExportCodec.fcpxml)
                    Text(vm.l10n.t("export.edl")).tag(VideoExportCodec.edl)
                }
            }

            if vm.isExporting {
                ProgressView(value: vm.exportProgress)
                Text(vm.l10n.t("export.running"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            if !statusText.isEmpty {
                Text(statusText)
                    .font(.system(size: 11))
                    .foregroundStyle(.green)
            }

            HStack {
                if vm.isExporting {
                    Button(vm.l10n.t("export.cancel"), role: .destructive) {
                        vm.cancelExport()
                        statusText = vm.l10n.t("export.cancel")
                    }
                    .controlSize(.regular)
                }
                Spacer()
                Button(vm.l10n.t("common.export")) {
                    runExport()
                }
                .buttonStyle(.borderedProminent)
                .disabled(vm.isExporting)
            }
        }
        .padding(20)
        .frame(width: 450)
    }

    private func runExport() {
        let panel = NSSavePanel()
        switch vm.project.activeMode {
        case .image:
            panel.nameFieldStringValue = "\(vm.activeImageDocument?.name ?? "Image").\(imageChoice.ext)"
        case .audio:
            panel.nameFieldStringValue = "\(vm.activeAudioDocument?.name ?? "AudioMix").\(audioFormat.fileExtension)"
        case .video:
            panel.nameFieldStringValue = "\(vm.activeVideoDocument?.name ?? "Video").\(videoCodec.fileExtension)"
        }

        guard panel.runModal() == .OK, let dest = panel.url else { return }

        switch vm.project.activeMode {
        case .image:
            guard let doc = vm.activeImageDocument else { return }
            do {
                switch imageChoice {
                case .psd:
                    try vm.renderEngine.exportPSD(document: doc, project: vm.project, packageURL: vm.packageURL, to: dest)
                    statusText = "\(vm.l10n.t("export.success")): \(dest.lastPathComponent)"
                case .svg:
                    try SVGExporter.export(document: doc, to: dest)
                    statusText = "\(vm.l10n.t("export.success")): \(dest.lastPathComponent)"
                case .multiScale:
                    let urls = try vm.renderEngine.exportMultiScaleAssets(document: doc, project: vm.project, packageURL: vm.packageURL, toBaseURL: dest)
                    statusText = "\(vm.l10n.t("export.success")): \(urls.map(\.lastPathComponent).joined(separator: ", "))"
                default:
                    let fmt = ImageExportFormat(rawValue: imageChoice.rawValue) ?? .png
                    try vm.renderEngine.exportImage(
                        document: doc,
                        project: vm.project,
                        packageURL: vm.packageURL,
                        format: fmt,
                        quality: imageQuality,
                        bitDepth: bitDepth,
                        colorProfile: colorProfile,
                        to: dest
                    )
                    statusText = "\(vm.l10n.t("export.success")): \(dest.lastPathComponent)"
                }
            } catch {
                statusText = error.localizedDescription
            }

        case .audio:
            guard let doc = vm.activeAudioDocument else { return }
            do {
                try vm.audioEngine.exportAudio(document: doc, project: vm.project, packageURL: vm.packageURL, format: audioFormat, targetLUFS: targetLUFS, to: dest)
                statusText = "\(vm.l10n.t("export.success")): \(dest.lastPathComponent)"
            } catch {
                statusText = error.localizedDescription
            }

        case .video:
            guard let doc = vm.activeVideoDocument else { return }
            vm.isExporting = true
            vm.exportProgress = 0
            let projSnapshot = vm.project
            let pkgURL = vm.packageURL
            let codec = videoCodec
            vm.exportTask = Task {
                do {
                    try await vm.videoExporter.exportVideo(document: doc, project: projSnapshot, packageURL: pkgURL, codec: codec, to: dest) { p in
                        Task { @MainActor in
                            vm.exportProgress = p
                        }
                    }
                    vm.isExporting = false
                    vm.exportTask = nil
                    statusText = "\(vm.l10n.t("export.success")): \(dest.lastPathComponent)"
                } catch is CancellationError {
                    vm.isExporting = false
                    vm.exportTask = nil
                    statusText = vm.l10n.t("export.cancel")
                } catch {
                    vm.isExporting = false
                    vm.exportTask = nil
                    statusText = error.localizedDescription
                }
            }
        }
    }
}
