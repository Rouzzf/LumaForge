import Foundation
@preconcurrency import JavaScriptCore
import LumaCore

public struct JSPluginExecutionResult: Sendable {
    public let project: LumaProject
    public let logs: [String]
    public let returnValue: String

    public init(project: LumaProject, logs: [String], returnValue: String) {
        self.project = project
        self.logs = logs
        self.returnValue = returnValue
    }
}

@MainActor
public final class JavaScriptPluginHost {
    public init() {}

    public func execute(scriptSource: String, on project: LumaProject) throws -> JSPluginExecutionResult {
        guard let context = JSContext() else {
            throw NSError(domain: "LumaPlugins.JS", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to initialize JSContext"])
        }

        var workingProject = project
        var logs: [String] = []
        var capturedError: String?

        context.exceptionHandler = { _, exception in
            capturedError = exception?.toString() ?? "Unknown JS error"
        }

        let logFn: @convention(block) (String) -> Void = { msg in
            logs.append(msg)
        }

        let summaryFn: @convention(block) () -> [String: Any] = {
            [
                "name": workingProject.name,
                "activeMode": workingProject.activeMode.rawValue,
                "imageDocCount": workingProject.imageDocuments.count,
                "audioDocCount": workingProject.audioDocuments.count,
                "videoDocCount": workingProject.videoDocuments.count
            ]
        }

        let addTextLayerFn: @convention(block) (String, String) -> Bool = { name, text in
            guard let docID = workingProject.activeImageDocID ?? workingProject.imageDocuments.first?.id,
                  let idx = workingProject.imageDocuments.firstIndex(where: { $0.id == docID }) else {
                return false
            }
            let layer = ImageLayer(
                name: name,
                kind: .text,
                textSpec: TextStyleSpec(text: text, fontSize: 44, color: .white),
                transform: Transform3D(x: 0, y: -380)
            )
            workingProject.imageDocuments[idx].layers.append(layer)
            return true
        }

        let addEffectFn: @convention(block) (String) -> Bool = { effectID in
            guard let docID = workingProject.activeImageDocID ?? workingProject.imageDocuments.first?.id,
                  let idx = workingProject.imageDocuments.firstIndex(where: { $0.id == docID }),
                  !workingProject.imageDocuments[idx].layers.isEmpty else {
                return false
            }
            let lastIdx = workingProject.imageDocuments[idx].layers.count - 1
            workingProject.imageDocuments[idx].layers[lastIdx].effects.append(
                EffectInstance(effectID: effectID, displayNameKey: "effect.\(effectID)")
            )
            return true
        }

        let addAudioTrackFn: @convention(block) (String) -> Bool = { name in
            guard let docID = workingProject.activeAudioDocID ?? workingProject.audioDocuments.first?.id,
                  let idx = workingProject.audioDocuments.firstIndex(where: { $0.id == docID }) else {
                return false
            }
            workingProject.audioDocuments[idx].tracks.append(AudioTrack(name: name, kind: .audio))
            return true
        }

        let addMIDINoteFn: @convention(block) (Int, Int, Double, Double) -> Bool = { trackIndex, pitch, startBeat, duration in
            guard let docID = workingProject.activeAudioDocID ?? workingProject.audioDocuments.first?.id,
                  let idx = workingProject.audioDocuments.firstIndex(where: { $0.id == docID }),
                  trackIndex >= 0,
                  trackIndex < workingProject.audioDocuments[idx].tracks.count else {
                return false
            }
            workingProject.audioDocuments[idx].tracks[trackIndex].midiNotes.append(
                MIDINote(pitch: pitch, startBeat: startBeat, durationBeats: duration)
            )
            return true
        }

        let lumaObj = JSValue(newObjectIn: context)
        lumaObj?.setObject(unsafeBitCast(logFn, to: AnyObject.self), forKeyedSubscript: "log" as NSString)
        lumaObj?.setObject(unsafeBitCast(summaryFn, to: AnyObject.self), forKeyedSubscript: "getProjectSummary" as NSString)
        lumaObj?.setObject(unsafeBitCast(addTextLayerFn, to: AnyObject.self), forKeyedSubscript: "addTextLayer" as NSString)
        lumaObj?.setObject(unsafeBitCast(addEffectFn, to: AnyObject.self), forKeyedSubscript: "addEffectToTopLayer" as NSString)
        lumaObj?.setObject(unsafeBitCast(addAudioTrackFn, to: AnyObject.self), forKeyedSubscript: "addAudioTrack" as NSString)
        lumaObj?.setObject(unsafeBitCast(addMIDINoteFn, to: AnyObject.self), forKeyedSubscript: "addMIDINote" as NSString)

        context.setObject(lumaObj, forKeyedSubscript: "luma" as NSString)

        let result = context.evaluateScript(scriptSource)
        if let err = capturedError {
            throw NSError(domain: "LumaPlugins.JS", code: 2, userInfo: [NSLocalizedDescriptionKey: err])
        }
        return JSPluginExecutionResult(
            project: workingProject,
            logs: logs,
            returnValue: result?.toString() ?? ""
        )
    }
}
