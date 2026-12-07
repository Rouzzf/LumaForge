@preconcurrency import AVFoundation
import Foundation
import LumaAudio
import LumaCore
import Testing

@Suite("Audio, DSP & DAW Engine Tests")
struct AudioEngineTests {
    @Test("Signal Generator & Waveform/Spectrogram FFT analysis")
    func signalAndAnalysis() {
        let samples = SignalAndMIDISynthesizer.generateSignal(kind: .sine, frequencyHz: 440, durationSeconds: 1.0, sampleRate: 48000)
        #expect(samples.count == 48000)

        let analysis = WaveformAnalyzer.analyze(samples: samples, binCount: 100, fftSize: 512)
        #expect(analysis.peaks.count == 100)
        #expect(!analysis.spectrogramColumns.isEmpty)
        #expect(analysis.rmsDB > -30)
    }

    @Test("All 12 built-in Audio DSP effects and MIDI synth render non-silent WAV export")
    @MainActor
    func midiAndDSPOfflineExport() throws {
        #expect(AudioEffectCatalog.builtInEffects.count == 12)

        let project = LumaProject.makeStarterProject()
        var doc = project.audioDocuments[0]
        doc.tracks[0].effects = AudioEffectCatalog.builtInEffects.map { $0.makeDefaultInstance() }

        let manager = AudioEngineManager()
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("luma-audio-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: outURL) }

        try manager.exportAudio(document: doc, project: project, packageURL: nil, format: .wav, targetLUFS: -14.0, to: outURL)
        let file = try AVAudioFile(forReading: outURL)
        #expect(file.length > 48000)

        let readBack = manager.readStereoSamples(from: outURL, targetSampleRate: doc.sampleRate)
        #expect(readBack != nil)
        let maxPeak = readBack?.left.map { abs($0) }.max() ?? 0
        #expect(maxPeak > 0.05)
    }
}
