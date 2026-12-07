@preconcurrency import CoreImage
import Foundation
import LumaAI
import LumaAudio
import LumaCore
import LumaRender
import Testing

@Suite("AI Studio & Smart Analysis Tests")
struct AIEngineTests {
    @Test("Bilingual local AI Copilot handles Chinese and English editing prompts")
    func bilingualCopilotExecution() async {
        let starter = LumaProject.makeStarterProject()
        let settings = AIProviderSettings(backend: .builtInLocal)

        let zhRes = await AICopilotEngine.execute(
            prompt: "9:16 竖屏适配 + 电影感调色 + 生成 Lo-Fi 配乐",
            project: starter,
            packageURL: nil,
            settings: settings
        )
        #expect(zhRes.project.imageDocuments[0].width == 1080)
        #expect(zhRes.project.imageDocuments[0].height == 1920)
        #expect(zhRes.project.videoDocuments[0].width == 1080)
        #expect(zhRes.project.videoDocuments[0].height == 1920)
        #expect(zhRes.appliedActions.contains("Smart Reframe 9:16"))
        #expect(zhRes.appliedActions.contains("Cinematic Film Grade"))
        #expect(zhRes.appliedActions.contains("AI Compose (lofi)"))

        let enRes = await AICopilotEngine.execute(
            prompt: "Cyberpunk neon look + add title + podcast polish",
            project: starter,
            packageURL: nil,
            settings: settings
        )
        #expect(enRes.appliedActions.contains("Cyberpunk Neon"))
        #expect(enRes.appliedActions.contains("AI Title & Captions"))
        #expect(enRes.appliedActions.contains("Podcast Voice Polish"))
    }

    @Test("SmartAudioAnalyzer detects speech segments, removes silence, and detects drum beats")
    func silenceAndBeatDetection() {
        let sr = 16000.0
        let activeTone = SignalAndMIDISynthesizer.generateSignal(kind: .sine, frequencyHz: 300, durationSeconds: 0.6, sampleRate: sr, amplitude: 0.5)
        let silence = [Float](repeating: 0.0, count: Int(0.8 * sr))
        let combined = activeTone + silence + activeTone

        let segments = SmartAudioAnalyzer.detectActiveSegments(samples: combined, sampleRate: sr, thresholdDB: -30, minSilenceSeconds: 0.25)
        #expect(segments.count == 2)

        // Synthetic 120 BPM beat pulses (every 0.5s)
        var beatSignal = [Float](repeating: 0, count: Int(3.0 * sr))
        for b in 0..<6 {
            let start = Int(Double(b) * 0.5 * sr)
            for k in 0..<400 where start + k < beatSignal.count {
                beatSignal[start + k] = 0.85 * Float(exp(-Double(k) / 80.0))
            }
        }
        let detected = SmartAudioAnalyzer.detectBeats(samples: beatSignal, sampleRate: sr)
        #expect(detected.beats.count >= 4)
        #expect(detected.estimatedBPM >= 90 && detected.estimatedBPM <= 150)
    }

    @Test("SmartVisualAnalyzer computes auto-color adjustments and focal point")
    func smartVisualAnalysis() {
        let engine = RenderEngine.shared
        let darkImg = CIImage(color: CIColor(red: 0.12, green: 0.14, blue: 0.20, alpha: 1))
            .cropped(to: CGRect(x: 0, y: 0, width: 128, height: 128))
        let adj = SmartVisualAnalyzer.analyzeAutoColor(image: darkImg, context: engine.ciContext)
        #expect(adj.exposure > 0.1)

        let focal = SmartVisualAnalyzer.detectFocalPoint(image: darkImg)
        #expect(focal.x >= 0 && focal.x <= 1)
        #expect(focal.y >= 0 && focal.y <= 1)
    }

    @Test("AIMusicComposer creates valid multi-track MIDI scores across all 4 moods")
    func aiMusicComposer() {
        for mood in MusicMood.allCases {
            let doc = AIMusicComposer.composeDocument(mood: mood, bars: 2)
            #expect(doc.tracks.count == 3)
            #expect(doc.tracks.allSatisfy { !$0.midiNotes.isEmpty })
        }
    }
}
