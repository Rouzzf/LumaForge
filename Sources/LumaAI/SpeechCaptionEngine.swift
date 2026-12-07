import Foundation
import LumaCore
@preconcurrency import Speech

public enum SpeechCaptionError: Error, LocalizedError, Sendable {
    case recognizerUnavailable(String)
    case permissionDenied
    case transcriptionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .recognizerUnavailable(let locale):
            return "Speech recognizer unavailable for locale \(locale)"
        case .permissionDenied:
            return "Speech recognition permission denied in macOS System Settings"
        case .transcriptionFailed(let msg):
            return "Transcription failed: \(msg)"
        }
    }
}

public enum SpeechCaptionEngine {
    public static func transcribe(audioURL: URL, localeIdentifier: String = "zh-CN") async throws -> [SubtitleCue] {
        let authStatus: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                cont.resume(returning: status)
            }
        }
        guard authStatus == .authorized else {
            throw SpeechCaptionError.permissionDenied
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)), recognizer.isAvailable else {
            throw SpeechCaptionError.recognizerUnavailable(localeIdentifier)
        }

        let request = SFSpeechURLRecognitionRequest(url: audioURL)
        request.shouldReportPartialResults = false
        if #available(macOS 13.0, *) {
            request.addsPunctuation = true
        }

        return try await withCheckedThrowingContinuation { cont in
            recognizer.recognitionTask(with: request) { result, error in
                if let error {
                    cont.resume(throwing: SpeechCaptionError.transcriptionFailed(error.localizedDescription))
                    return
                }
                guard let result, result.isFinal else { return }
                var cues: [SubtitleCue] = []
                var bufferText = ""
                var segStart: Double?
                var segEnd: Double = 0

                for seg in result.bestTranscription.segments {
                    if segStart == nil { segStart = seg.timestamp }
                    bufferText += (bufferText.isEmpty ? "" : " ") + seg.substring
                    segEnd = seg.timestamp + seg.duration
                    if bufferText.count >= 24 || (segEnd - (segStart ?? 0)) >= 3.5 {
                        cues.append(SubtitleCue(startTime: segStart ?? 0, endTime: max((segStart ?? 0) + 0.5, segEnd), text: bufferText))
                        bufferText = ""
                        segStart = nil
                    }
                }
                if !bufferText.isEmpty, let start = segStart {
                    cues.append(SubtitleCue(startTime: start, endTime: max(start + 0.5, segEnd), text: bufferText))
                }
                cont.resume(returning: cues)
            }
        }
    }
}
