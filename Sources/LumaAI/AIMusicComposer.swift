import Foundation
import LumaCore

public enum MusicMood: String, CaseIterable, Sendable, Identifiable {
    case lofi
    case cinematic
    case electronic
    case upbeat

    public var id: String { rawValue }

    public var bpm: Double {
        switch self {
        case .lofi: return 84
        case .cinematic: return 74
        case .electronic: return 124
        case .upbeat: return 118
        }
    }
}

public enum AIMusicComposer {
    /// Generates a coherent multi-track MIDI composition (Chords + Bass + Drums) ready for the DAW Piano Roll & Video soundtrack.
    public static func composeDocument(mood: MusicMood, bars: Int = 4, name: String? = nil) -> AudioDocument {
        let chordProgressions: [[Int]]
        let chordPreset: InstrumentPreset
        let bassPreset: InstrumentPreset = .bass

        switch mood {
        case .lofi:
            chordProgressions = [[60, 64, 67, 71], [57, 60, 64, 67], [53, 57, 60, 64], [55, 59, 62, 65]] // Cmaj7 Am7 Fmaj7 G7
            chordPreset = .piano
        case .cinematic:
            chordProgressions = [[57, 60, 64], [53, 57, 60], [60, 64, 67], [55, 59, 62]] // Am F C G
            chordPreset = .synthPad
        case .electronic:
            chordProgressions = [[57, 60, 64, 69], [55, 59, 62, 67], [53, 57, 60, 65], [52, 55, 59, 64]]
            chordPreset = .synthPad
        case .upbeat:
            chordProgressions = [[60, 64, 67], [55, 59, 62], [57, 60, 64], [53, 57, 60]]
            chordPreset = .piano
        }

        var chordNotes: [MIDINote] = []
        var bassNotes: [MIDINote] = []
        var drumNotes: [MIDINote] = []

        for bar in 0..<max(1, bars) {
            let chord = chordProgressions[bar % chordProgressions.count]
            let barStart = Double(bar * 4)

            for (idx, pitch) in chord.enumerated() {
                if mood == .electronic {
                    // Arpeggiated pulse
                    for sub in 0..<4 {
                        let notePitch = chord[(sub + idx) % chord.count]
                        chordNotes.append(MIDINote(pitch: notePitch, startBeat: barStart + Double(sub), durationBeats: 0.75, velocity: 92))
                    }
                } else {
                    chordNotes.append(MIDINote(pitch: pitch, startBeat: barStart, durationBeats: 3.75, velocity: 88))
                }
            }

            // Root bass pattern
            let root = chord[0] - 24
            if mood == .upbeat || mood == .electronic {
                for beat in 0..<4 {
                    bassNotes.append(MIDINote(pitch: root, startBeat: barStart + Double(beat), durationBeats: 0.75, velocity: 102))
                }
            } else {
                bassNotes.append(MIDINote(pitch: root, startBeat: barStart, durationBeats: 2.0, velocity: 96))
                bassNotes.append(MIDINote(pitch: root, startBeat: barStart + 2.0, durationBeats: 1.75, velocity: 90))
            }

            // Drum groove
            if mood != .cinematic {
                drumNotes.append(MIDINote(pitch: 36, startBeat: barStart + 0.0, durationBeats: 0.5, velocity: 112))
                drumNotes.append(MIDINote(pitch: 38, startBeat: barStart + 1.0, durationBeats: 0.5, velocity: 102))
                drumNotes.append(MIDINote(pitch: 36, startBeat: barStart + 2.0, durationBeats: 0.5, velocity: 110))
                if mood == .lofi {
                    drumNotes.append(MIDINote(pitch: 36, startBeat: barStart + 2.5, durationBeats: 0.25, velocity: 88))
                }
                drumNotes.append(MIDINote(pitch: 38, startBeat: barStart + 3.0, durationBeats: 0.5, velocity: 106))
                for eighth in 0..<8 {
                    drumNotes.append(MIDINote(pitch: 42, startBeat: barStart + Double(eighth) * 0.5, durationBeats: 0.25, velocity: eighth % 2 == 0 ? 84 : 66))
                }
            } else {
                drumNotes.append(MIDINote(pitch: 36, startBeat: barStart, durationBeats: 1.0, velocity: 108))
            }
        }

        let tracks = [
            AudioTrack(
                name: "AI Chords (\(mood.rawValue.capitalized))",
                kind: .midi,
                volume: 0.8,
                midiNotes: chordNotes,
                instrumentPreset: chordPreset,
                effects: [EffectInstance(effectID: "audio.reverb", displayNameKey: "audioFx.reverb", parameters: ["mix": .number(0.3)])]
            ),
            AudioTrack(
                name: "AI Bass",
                kind: .midi,
                volume: 0.85,
                midiNotes: bassNotes,
                instrumentPreset: bassPreset
            ),
            AudioTrack(
                name: "AI Drums",
                kind: .midi,
                volume: 0.88,
                midiNotes: drumNotes,
                instrumentPreset: .drumKit,
                effects: [EffectInstance(effectID: "audio.compressor", displayNameKey: "audioFx.compressor", parameters: ["threshold": .number(-14), "ratio": .number(3.5)])]
            )
        ]

        return AudioDocument(
            name: name ?? "AI \(mood.rawValue.capitalized) Score",
            sampleRate: 48000,
            bpm: mood.bpm,
            targetLoudnessLUFS: -14.0,
            tracks: tracks
        )
    }
}
