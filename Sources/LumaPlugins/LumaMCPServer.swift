import Foundation
import LumaAudio
import LumaCore
import LumaRender
import LumaVideo

public final class LumaMCPServer: @unchecked Sendable {
    public var project: LumaProject
    public var packageURL: URL?

    public init(project: LumaProject = .makeStarterProject(), packageURL: URL? = nil) {
        self.project = project
        self.packageURL = packageURL
    }

    public static func sampleClientConfigJSON(executablePath: String) -> String {
        """
        {
          "mcpServers": {
            "lumaforge": {
              "command": "\(executablePath)",
              "args": ["--mcp-server"]
            }
          }
        }
        """
    }

    public func runStdioLoop() {
        while let line = readLine(strippingNewline: true) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            if let response = handleRequestLine(trimmed) {
                print(response)
                fflush(stdout)
            }
        }
    }

    public func handleRequestLine(_ jsonLine: String) -> String? {
        guard let data = jsonLine.data(using: .utf8),
              let req = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return encodeResponse(id: NSNull(), result: nil, error: ["code": -32700, "message": "Parse error"])
        }

        let id = req["id"] ?? NSNull()
        guard let method = req["method"] as? String else {
            return encodeResponse(id: id, result: nil, error: ["code": -32600, "message": "Invalid Request"])
        }

        if method == "notifications/initialized" {
            return nil
        }

        switch method {
        case "initialize":
            return encodeResponse(id: id, result: [
                "protocolVersion": "2024-11-05",
                "capabilities": ["tools": [:]],
                "serverInfo": ["name": "LumaForge", "version": "2.2.0"]
            ])

        case "tools/list":
            return encodeResponse(id: id, result: ["tools": toolSchemas()])

        case "tools/call":
            let params = req["params"] as? [String: Any] ?? [:]
            let toolName = params["name"] as? String ?? ""
            let args = params["arguments"] as? [String: Any] ?? [:]
            let result = executeTool(name: toolName, arguments: args)
            return encodeResponse(id: id, result: result)

        default:
            return encodeResponse(id: id, result: nil, error: ["code": -32601, "message": "Method not found: \(method)"])
        }
    }

    private func toolSchemas() -> [[String: Any]] {
        [
            [
                "name": "get_project_summary",
                "description": "Inspect the current LumaForge project documents (Image, Audio, Video), layers, tracks, and assets.",
                "inputSchema": ["type": "object", "properties": [:]]
            ],
            [
                "name": "add_text_layer",
                "description": "Add a stylized text layer to the active ImageDocument.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "name": ["type": "string"],
                        "text": ["type": "string"],
                        "fontSize": ["type": "number"]
                    ],
                    "required": ["text"]
                ]
            ],
            [
                "name": "add_visual_effect",
                "description": "Attach one of LumaForge's 30 built-in or plugin visual effects to the top layer of the active ImageDocument.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "effectID": ["type": "string"]
                    ],
                    "required": ["effectID"]
                ]
            ],
            [
                "name": "add_midi_note",
                "description": "Add a MIDI note to a MIDI track in the active AudioDocument.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "pitch": ["type": "integer"],
                        "startBeat": ["type": "number"],
                        "durationBeats": ["type": "number"]
                    ],
                    "required": ["pitch", "startBeat"]
                ]
            ],
            [
                "name": "add_subtitle_cue",
                "description": "Add a timed subtitle cue to the active VideoDocument.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "startTime": ["type": "number"],
                        "endTime": ["type": "number"],
                        "text": ["type": "string"]
                    ],
                    "required": ["startTime", "endTime", "text"]
                ]
            ],
            [
                "name": "save_project",
                "description": "Atomically save the current project as a .luma folder package.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "path": ["type": "string"]
                    ],
                    "required": ["path"]
                ]
            ]
        ]
    }

    private func executeTool(name: String, arguments: [String: Any]) -> [String: Any] {
        switch name {
        case "get_project_summary":
            let imgLayers = project.imageDocuments.first?.layers.map(\.name) ?? []
            let audioTracks = project.audioDocuments.first?.tracks.map(\.name) ?? []
            let videoTracks = project.videoDocuments.first?.tracks.map(\.name) ?? []
            return textResult("""
            Project: \(project.name)
            Mode: \(project.activeMode.rawValue)
            Image Layers: \(imgLayers.joined(separator: ", "))
            Audio Tracks: \(audioTracks.joined(separator: ", "))
            Video Tracks: \(videoTracks.joined(separator: ", "))
            """)

        case "add_text_layer":
            let text = arguments["text"] as? String ?? "New Title"
            let layerName = arguments["name"] as? String ?? "MCP Text"
            let fontSize = arguments["fontSize"] as? Double ?? 64
            if project.imageDocuments.isEmpty {
                project.imageDocuments.append(ImageDocument())
            }
            let layer = ImageLayer(name: layerName, kind: .text, textSpec: TextStyleSpec(text: text, fontSize: fontSize))
            project.imageDocuments[0].layers.append(layer)
            return textResult("Added text layer '\(layerName)' with text '\(text)'.")

        case "add_visual_effect":
            let effectID = arguments["effectID"] as? String ?? "bloom"
            guard !project.imageDocuments.isEmpty, !project.imageDocuments[0].layers.isEmpty else {
                return textResult("No layer available to receive effect.")
            }
            let idx = project.imageDocuments[0].layers.count - 1
            let instance = EffectCatalog.descriptor(for: effectID)?.makeDefaultInstance()
                ?? EffectInstance(effectID: effectID, displayNameKey: "effect.\(effectID)")
            project.imageDocuments[0].layers[idx].effects.append(instance)
            return textResult("Added effect '\(effectID)' to layer '\(project.imageDocuments[0].layers[idx].name)'.")

        case "add_midi_note":
            let pitch = arguments["pitch"] as? Int ?? 60
            let startBeat = arguments["startBeat"] as? Double ?? 0
            let durationBeats = arguments["durationBeats"] as? Double ?? 0.5
            if project.audioDocuments.isEmpty {
                project.audioDocuments.append(AudioDocument())
            }
            if let trackIdx = project.audioDocuments[0].tracks.firstIndex(where: { $0.kind == .midi }) {
                project.audioDocuments[0].tracks[trackIdx].midiNotes.append(
                    MIDINote(pitch: pitch, startBeat: startBeat, durationBeats: durationBeats)
                )
            } else {
                project.audioDocuments[0].tracks.append(
                    AudioTrack(name: "MCP MIDI", kind: .midi, midiNotes: [MIDINote(pitch: pitch, startBeat: startBeat, durationBeats: durationBeats)])
                )
            }
            return textResult("Added MIDI note pitch=\(pitch) at beat \(startBeat).")

        case "add_subtitle_cue":
            let startTime = arguments["startTime"] as? Double ?? 0
            let endTime = arguments["endTime"] as? Double ?? 2
            let text = arguments["text"] as? String ?? ""
            if project.videoDocuments.isEmpty {
                project.videoDocuments.append(VideoDocument())
            }
            project.videoDocuments[0].subtitles.append(SubtitleCue(startTime: startTime, endTime: endTime, text: text))
            return textResult("Added subtitle cue '\(text)' [\(startTime)s..\(endTime)s].")

        case "save_project":
            guard let path = arguments["path"] as? String else {
                return textResult("Missing 'path' argument.")
            }
            let url = URL(fileURLWithPath: path)
            do {
                try ProjectPackageStore().save(project: project, to: url)
                self.packageURL = url
                return textResult("Saved .luma project to \(path).")
            } catch {
                return textResult("Save failed: \(error.localizedDescription)")
            }

        default:
            return textResult("Unknown tool '\(name)'.")
        }
    }

    private func textResult(_ text: String) -> [String: Any] {
        ["content": [["type": "text", "text": text]]]
    }

    private func encodeResponse(id: Any, result: Any?, error: [String: Any]? = nil) -> String {
        var payload: [String: Any] = ["jsonrpc": "2.0", "id": id]
        if let result { payload["result"] = result }
        if let error { payload["error"] = error }
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let str = String(data: data, encoding: .utf8) else {
            return "{\"jsonrpc\":\"2.0\",\"id\":null,\"error\":{\"code\":-32603,\"message\":\"Serialization failed\"}}"
        }
        return str
    }
}
