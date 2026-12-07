@preconcurrency import CoreImage
import Foundation
import LumaAudio
import LumaCore
import LumaRender

public struct AICopilotExecutionResult: Sendable {
    public let project: LumaProject
    public let replyText: String
    public let appliedActions: [String]

    public init(project: LumaProject, replyText: String, appliedActions: [String]) {
        self.project = project
        self.replyText = replyText
        self.appliedActions = appliedActions
    }
}

public enum AICopilotEngine {
    /// Executes a natural-language prompt (EN or 中文) using either the built-in local AI engine or an external LLM API.
    public static func execute(
        prompt: String,
        project: LumaProject,
        packageURL: URL?,
        settings: AIProviderSettings
    ) async -> AICopilotExecutionResult {
        if settings.backend != .builtInLocal && !settings.endpointURL.trimmingCharacters(in: .whitespaces).isEmpty {
            if let remote = try? await executeExternalLLM(prompt: prompt, project: project, packageURL: packageURL, settings: settings) {
                return remote
            }
        }
        return executeLocal(prompt: prompt, project: project, packageURL: packageURL)
    }

    public static func executeLocal(
        prompt: String,
        project: LumaProject,
        packageURL: URL?
    ) -> AICopilotExecutionResult {
        let q = prompt.lowercased()
        var updated = project
        var actions: [String] = []
        var notes: [String] = []

        // 1. Canvas Aspect Ratio / Smart Reframe
        if q.contains("9:16") || q.contains("竖屏") || q.contains("抖音") || q.contains("tiktok") || q.contains("reels") {
            updated = applySmartReframe(presetID: "vertical9x16", to: updated, packageURL: packageURL)
            actions.append("Smart Reframe 9:16")
            notes.append("Reframed canvas & sequence to 1080×1920 (9:16).")
        } else if q.contains("3:4") || q.contains("小红书") {
            updated = applySmartReframe(presetID: "social3x4", to: updated, packageURL: packageURL)
            actions.append("Smart Reframe 3:4")
            notes.append("Reframed canvas to 1242×1660 (3:4).")
        } else if q.contains("1:1") || q.contains("方形") || q.contains("square") {
            updated = applySmartReframe(presetID: "square1x1", to: updated, packageURL: packageURL)
            actions.append("Smart Reframe 1:1")
            notes.append("Reframed canvas to 1080×1080 (1:1).")
        } else if q.contains("21:9") || q.contains("宽银幕") || q.contains("cinema") {
            updated = applySmartReframe(presetID: "cinema21x9", to: updated, packageURL: packageURL)
            actions.append("Canvas 21:9")
            notes.append("Updated canvas to 2560×1080 (21:9).")
        }

        // 2. Color Grading & Visual Styles
        if q.contains("自动调色") || q.contains("auto color") || q.contains("enhance") || q.contains("优化画面") {
            updated = applyAutoColor(to: updated, packageURL: packageURL)
            actions.append("AI Auto Color")
            notes.append("Applied AI luminance & white-balance auto-color grading.")
        }

        if q.contains("电影") || q.contains("cinematic") || q.contains("胶片") || q.contains("film") {
            updated = applyStyleGrade(
                to: updated,
                adjustments: ColorAdjustments(exposure: 0.08, contrast: 1.15, temperature: -240, saturation: 1.05, vibrance: 0.22),
                effects: [
                    EffectCatalog.descriptor(for: "halation")?.makeDefaultInstance(),
                    EffectCatalog.descriptor(for: "vignette")?.makeDefaultInstance()
                ].compactMap { $0 }
            )
            actions.append("Cinematic Film Grade")
            notes.append("Applied cinematic contrast, warm film halation, and vignette.")
        }

        if q.contains("赛博") || q.contains("cyberpunk") || q.contains("霓虹") || q.contains("neon") {
            updated = applyStyleGrade(
                to: updated,
                adjustments: ColorAdjustments(contrast: 1.2, temperature: 550, tint: 24, vibrance: 0.45),
                effects: [
                    EffectCatalog.descriptor(for: "bloom")?.makeDefaultInstance(),
                    EffectCatalog.descriptor(for: "rgbSplit")?.makeDefaultInstance()
                ].compactMap { $0 }
            )
            actions.append("Cyberpunk Neon")
            notes.append("Applied neon color split, bloom glow, and RGB chromatic aberration.")
        }

        if q.contains("黑白") || q.contains("b&w") || q.contains("monochrome") || q.contains("复古") {
            updated = applyStyleGrade(
                to: updated,
                adjustments: ColorAdjustments(contrast: 1.18, saturation: 0.0),
                effects: [EffectCatalog.descriptor(for: "filmGrain")?.makeDefaultInstance()].compactMap { $0 }
            )
            actions.append("Monochrome Grain")
            notes.append("Converted to high-contrast monochrome with film grain.")
        }

        // 3. AI Music Composition
        if q.contains("配乐") || q.contains("bgm") || q.contains("music") || q.contains("beat") || q.contains("作曲") || q.contains("lofi") || q.contains("lo-fi") {
            let mood: MusicMood
            if q.contains("lofi") || q.contains("lo-fi") {
                mood = .lofi
            } else if q.contains("electronic") || q.contains("电音") || q.contains("edm") {
                mood = .electronic
            } else if q.contains("upbeat") || q.contains("欢快") || q.contains("vlog") {
                mood = .upbeat
            } else if q.contains("cinematic") || q.contains("史诗") || q.contains("电影") {
                mood = .cinematic
            } else {
                mood = .lofi
            }
            let composed = AIMusicComposer.composeDocument(mood: mood)
            if updated.audioDocuments.isEmpty {
                updated.audioDocuments.append(composed)
                updated.activeAudioDocID = composed.id
            } else {
                let idx = updated.audioDocuments.firstIndex(where: { $0.id == updated.activeAudioDocID }) ?? 0
                updated.audioDocuments[idx].tracks.append(contentsOf: composed.tracks)
                updated.audioDocuments[idx].bpm = composed.bpm
            }
            actions.append("AI Compose (\(mood.rawValue))")
            notes.append("Composed \(mood.rawValue) Chords + Bass + Drum MIDI tracks at \(Int(mood.bpm)) BPM.")
        }

        // 4. Podcast / Audio Polish
        if q.contains("播客") || q.contains("人声") || q.contains("降噪") || q.contains("podcast") || q.contains("voice") {
            if !updated.audioDocuments.isEmpty {
                let idx = updated.audioDocuments.firstIndex(where: { $0.id == updated.activeAudioDocID }) ?? 0
                updated.audioDocuments[idx].targetLoudnessLUFS = -16.0
                for tIdx in updated.audioDocuments[idx].tracks.indices where updated.audioDocuments[idx].tracks[tIdx].kind == .audio {
                    let polish = ["audio.voiceDenoise", "audio.eq10", "audio.compressor", "audio.loudnessNorm"]
                        .compactMap { AudioEffectCatalog.descriptor(for: $0)?.makeDefaultInstance() }
                    updated.audioDocuments[idx].tracks[tIdx].effects.append(contentsOf: polish)
                }
            }
            actions.append("Podcast Voice Polish")
            notes.append("Added voice denoise, EQ, compressor, and -16 LUFS loudness normalization.")
        }

        // 5. Silence Removal & Beat Detection
        if q.contains("气口") || q.contains("静音") || q.contains("silence") || q.contains("口误") {
            updated = applyRemoveSilence(to: updated, packageURL: packageURL)
            actions.append("AI Silence Cut")
            notes.append("Analyzed audio RMS and removed silent pauses.")
        }

        if q.contains("卡点") || q.contains("节拍") || q.contains("beat sync") || q.contains("节奏") {
            updated = applyBeatDetectionAndCut(to: updated, packageURL: packageURL)
            actions.append("AI Beat Markers & Cut")
            notes.append("Detected rhythmic beats, added beat markers, and synced video transitions.")
        }

        // 6. Title / Cover Generation
        if q.contains("标题") || q.contains("title") || q.contains("字幕") || q.contains("caption") {
            if !updated.imageDocuments.isEmpty {
                let dIdx = updated.imageDocuments.firstIndex(where: { $0.id == updated.activeImageDocID }) ?? 0
                let textLayer = ImageLayer(
                    name: "AI Title",
                    kind: .text,
                    textSpec: TextStyleSpec(text: "FEATURED STORY", fontSize: 68, color: .white),
                    transform: Transform3D(x: 0, y: -260)
                )
                updated.imageDocuments[dIdx].layers.append(textLayer)
            }
            if !updated.videoDocuments.isEmpty {
                let vIdx = updated.videoDocuments.firstIndex(where: { $0.id == updated.activeVideoDocID }) ?? 0
                if updated.videoDocuments[vIdx].subtitles.isEmpty {
                    updated.videoDocuments[vIdx].subtitles.append(
                        SubtitleCue(startTime: 0.2, endTime: 3.0, text: "LumaForge AI Story")
                    )
                }
            }
            actions.append("AI Title & Captions")
            notes.append("Added stylized title layer and subtitle cue.")
        }

        if q.contains("封面") || q.contains("cover") || q.contains("poster") {
            if let imgDoc = updated.imageDocuments.first, !updated.videoDocuments.isEmpty {
                let vIdx = updated.videoDocuments.firstIndex(where: { $0.id == updated.activeVideoDocID }) ?? 0
                let clip = VideoClip(
                    name: "\(imgDoc.name) (Cover)",
                    sourceKind: .imageDocument(imgDoc.id),
                    startTime: 0,
                    duration: 3.0,
                    transitionOut: TransitionSpec(transitionID: "crossDissolve", duration: 0.5)
                )
                if !updated.videoDocuments[vIdx].tracks.isEmpty {
                    updated.videoDocuments[vIdx].tracks[0].clips.insert(clip, at: 0)
                }
                actions.append("Attach Poster Cover")
                notes.append("Inserted poster cover composition into video track.")
            }
        }

        // Fallback helpful response + auto polish if prompt didn't match explicit keywords
        if actions.isEmpty {
            updated = applyAutoColor(to: updated, packageURL: packageURL)
            actions.append("AI Auto Enhance")
            notes.append("Applied balanced AI auto-color enhancement. Try prompts like \"9:16 竖屏\", \"电影感调色\", \"生成 Lo-Fi 配乐\", \"去静音气口\", or \"卡点剪辑\".")
        }

        return AICopilotExecutionResult(
            project: updated,
            replyText: notes.joined(separator: "\n"),
            appliedActions: actions
        )
    }

    public static func applyAutoColor(to project: LumaProject, packageURL: URL?) -> LumaProject {
        var updated = project
        let engine = RenderEngine.shared
        if !updated.imageDocuments.isEmpty {
            let dIdx = updated.imageDocuments.firstIndex(where: { $0.id == updated.activeImageDocID }) ?? 0
            let preview = engine.render(document: updated.imageDocuments[dIdx], project: updated, packageURL: packageURL)
            let autoGrade = SmartVisualAnalyzer.analyzeAutoColor(image: preview, context: engine.ciContext)
            if let adjIdx = updated.imageDocuments[dIdx].layers.firstIndex(where: { $0.kind == .adjustment }) {
                updated.imageDocuments[dIdx].layers[adjIdx].colorAdjustments = autoGrade
            } else {
                updated.imageDocuments[dIdx].layers.append(
                    ImageLayer(name: "AI Auto Color", kind: .adjustment, colorAdjustments: autoGrade)
                )
            }
        }
        if !updated.videoDocuments.isEmpty {
            let vIdx = updated.videoDocuments.firstIndex(where: { $0.id == updated.activeVideoDocID }) ?? 0
            for tIdx in updated.videoDocuments[vIdx].tracks.indices {
                for cIdx in updated.videoDocuments[vIdx].tracks[tIdx].clips.indices {
                    updated.videoDocuments[vIdx].tracks[tIdx].clips[cIdx].colorAdjustments.contrast = 1.08
                    updated.videoDocuments[vIdx].tracks[tIdx].clips[cIdx].colorAdjustments.vibrance = 0.2
                }
            }
        }
        return updated
    }

    public static func applySmartReframe(presetID: String, to project: LumaProject, packageURL: URL?) -> LumaProject {
        guard let preset = CanvasPreset.preset(id: presetID) else { return project }
        var updated = project
        let engine = RenderEngine.shared

        if !updated.imageDocuments.isEmpty {
            let dIdx = updated.imageDocuments.firstIndex(where: { $0.id == updated.activeImageDocID }) ?? 0
            let preview = engine.render(document: updated.imageDocuments[dIdx], project: updated, packageURL: packageURL)
            let focal = SmartVisualAnalyzer.detectFocalPoint(image: preview)
            updated.imageDocuments[dIdx].width = preset.width
            updated.imageDocuments[dIdx].height = preset.height
            let shiftX = (0.5 - focal.x) * Double(preset.width) * 0.35
            for lIdx in updated.imageDocuments[dIdx].layers.indices where updated.imageDocuments[dIdx].layers[lIdx].kind != .adjustment {
                updated.imageDocuments[dIdx].layers[lIdx].transform.x += shiftX
            }
        }
        if !updated.videoDocuments.isEmpty {
            let vIdx = updated.videoDocuments.firstIndex(where: { $0.id == updated.activeVideoDocID }) ?? 0
            updated.videoDocuments[vIdx].width = preset.width
            updated.videoDocuments[vIdx].height = preset.height
        }
        return updated
    }

    public static func applyRemoveSilence(to project: LumaProject, packageURL: URL?) -> LumaProject {
        var updated = project
        guard !updated.audioDocuments.isEmpty else { return updated }
        let idx = updated.audioDocuments.firstIndex(where: { $0.id == updated.activeAudioDocID }) ?? 0
        for tIdx in updated.audioDocuments[idx].tracks.indices where updated.audioDocuments[idx].tracks[tIdx].kind == .audio {
            updated.audioDocuments[idx].tracks[tIdx] = SmartAudioAnalyzer.removeSilence(
                from: updated.audioDocuments[idx].tracks[tIdx],
                project: updated,
                packageURL: packageURL
            )
        }
        return updated
    }

    public static func applyBeatDetectionAndCut(to project: LumaProject, packageURL: URL?) -> LumaProject {
        var updated = project
        var detectedBeats: [Double] = []
        var bpm = 120.0

        if !updated.audioDocuments.isEmpty {
            let aIdx = updated.audioDocuments.firstIndex(where: { $0.id == updated.activeAudioDocID }) ?? 0
            let mix = AudioOfflineMixer.renderOfflineMix(document: updated.audioDocuments[aIdx], project: updated, packageURL: packageURL)
            let res = SmartAudioAnalyzer.detectBeats(samples: mix.left, sampleRate: mix.sampleRate)
            detectedBeats = res.beats
            bpm = res.estimatedBPM
            let markers = SmartAudioAnalyzer.markers(fromBeats: detectedBeats)
            updated.audioDocuments[aIdx].markers = markers
            updated.audioDocuments[aIdx].bpm = bpm
        }

        if !updated.videoDocuments.isEmpty {
            let vIdx = updated.videoDocuments.firstIndex(where: { $0.id == updated.activeVideoDocID }) ?? 0
            updated.videoDocuments[vIdx].markers = SmartAudioAnalyzer.markers(fromBeats: detectedBeats)
            // Snap transitions onto video clips if beats exist
            if !detectedBeats.isEmpty {
                for tIdx in updated.videoDocuments[vIdx].tracks.indices where updated.videoDocuments[vIdx].tracks[tIdx].kind == .video {
                    for cIdx in updated.videoDocuments[vIdx].tracks[tIdx].clips.indices {
                        if updated.videoDocuments[vIdx].tracks[tIdx].clips[cIdx].transitionIn == nil {
                            updated.videoDocuments[vIdx].tracks[tIdx].clips[cIdx].transitionIn = TransitionSpec(transitionID: "zoomBlur", duration: 0.35)
                        }
                    }
                }
            }
        }
        return updated
    }

    private static func applyStyleGrade(
        to project: LumaProject,
        adjustments: ColorAdjustments,
        effects: [EffectInstance]
    ) -> LumaProject {
        var updated = project
        if !updated.imageDocuments.isEmpty {
            let dIdx = updated.imageDocuments.firstIndex(where: { $0.id == updated.activeImageDocID }) ?? 0
            updated.imageDocuments[dIdx].layers.append(
                ImageLayer(name: "AI Style Grade", kind: .adjustment, colorAdjustments: adjustments, effects: effects)
            )
        }
        if !updated.videoDocuments.isEmpty {
            let vIdx = updated.videoDocuments.firstIndex(where: { $0.id == updated.activeVideoDocID }) ?? 0
            for tIdx in updated.videoDocuments[vIdx].tracks.indices where updated.videoDocuments[vIdx].tracks[tIdx].kind == .video {
                for cIdx in updated.videoDocuments[vIdx].tracks[tIdx].clips.indices {
                    updated.videoDocuments[vIdx].tracks[tIdx].clips[cIdx].colorAdjustments = adjustments
                    updated.videoDocuments[vIdx].tracks[tIdx].clips[cIdx].effects.append(contentsOf: effects)
                }
            }
        }
        return updated
    }

    private static func executeExternalLLM(
        prompt: String,
        project: LumaProject,
        packageURL: URL?,
        settings: AIProviderSettings
    ) async throws -> AICopilotExecutionResult {
        guard let url = URL(string: settings.endpointURL) else {
            throw URLError(.badURL)
        }
        let systemPrompt = """
        You are LumaForge AI Copilot. Given the user's editing request, respond with a short friendly summary AND a JSON object on a new line: {"directives": ["autoColor", "reframe9x16", "cinematic", "lofiMusic", "removeSilence", "beatSync", "podcastPolish", "addTitle"]}.
        """
        let body: [String: Any] = [
            "model": settings.modelName,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": "Project '\(project.name)' mode=\(project.activeMode.rawValue). Request: \(prompt)"]
            ]
        ]
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !settings.apiKey.isEmpty {
            req.setValue("Bearer \(settings.apiKey)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = 15

        let (data, _) = try await URLSession.shared.data(for: req)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            return executeLocal(prompt: prompt, project: project, packageURL: packageURL)
        }
        let localApplied = executeLocal(prompt: prompt + " " + content, project: project, packageURL: packageURL)
        return AICopilotExecutionResult(project: localApplied.project, replyText: content, appliedActions: localApplied.appliedActions)
    }
}
