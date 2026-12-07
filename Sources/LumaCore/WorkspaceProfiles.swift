import Foundation

public enum WorkspacePersona: String, Codable, CaseIterable, Sendable, Identifiable {
    case casual
    case designer
    case editor
    case developer

    public var id: String { rawValue }
    public var titleKey: String { "persona.\(rawValue)" }
    public var descriptionKey: String { "persona.\(rawValue).desc" }

    public var iconName: String {
        switch self {
        case .casual: return "wand.and.stars"
        case .designer: return "paintpalette"
        case .editor: return "film"
        case .developer: return "terminal"
        }
    }

    public var defaultKeymap: KeymapProfile {
        switch self {
        case .casual: return .lumaStandard
        case .designer: return .photoshopFigma
        case .editor: return .premiereDaVinci
        case .developer: return .vscodeDeveloper
        }
    }

    public var showsQuickMagicBar: Bool {
        self == .casual
    }

    public var showsDevConsoleByDefault: Bool {
        self == .developer
    }

    public var expandsAdvancedInspectorsByDefault: Bool {
        self != .casual
    }
}

public enum KeymapProfile: String, Codable, CaseIterable, Sendable, Identifiable {
    case lumaStandard
    case photoshopFigma
    case premiereDaVinci
    case vscodeDeveloper

    public var id: String { rawValue }
    public var titleKey: String { "keymap.\(rawValue)" }

    public func shortcutHint(for semanticAction: String) -> String {
        switch (self, semanticAction) {
        case (.premiereDaVinci, "split"): return "⌘B / C"
        case (.photoshopFigma, "split"): return "B"
        case (.vscodeDeveloper, "split"): return "⌘\\"
        case (_, "split"): return "B"

        case (.premiereDaVinci, "playPause"): return "Space / K"
        case (_, "playPause"): return "Space"

        case (.premiereDaVinci, "shuttleReverse"): return "J"
        case (.premiereDaVinci, "shuttleForward"): return "L"

        case (.photoshopFigma, "zoomFit"): return "⌘0"
        case (.premiereDaVinci, "zoomFit"): return "⇧Z"
        case (_, "zoomFit"): return "⌘0"

        case (.vscodeDeveloper, "commandPalette"): return "⇧⌘P / ⌘K"
        case (_, "commandPalette"): return "⌘K"

        case (_, "aiCopilot"): return "⌘I"
        case (_, "beforeAfter"): return "\\"
        case (_, "devConsole"): return "⌥⌘J"
        default: return ""
        }
    }
}

public enum AppearanceMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case dark
    case light
    case system

    public var id: String { rawValue }
    public var titleKey: String { "theme.\(rawValue)" }

    public var iconName: String {
        switch self {
        case .dark: return "moon.fill"
        case .light: return "sun.max.fill"
        case .system: return "circle.lefthalf.filled"
        }
    }
}

public struct CanvasPreset: Identifiable, Hashable, Sendable {
    public let id: String
    public let nameKey: String
    public let width: Int
    public let height: Int
    public let aspectLabel: String

    public init(id: String, nameKey: String, width: Int, height: Int, aspectLabel: String) {
        self.id = id
        self.nameKey = nameKey
        self.width = width
        self.height = height
        self.aspectLabel = aspectLabel
    }

    public static let allPresets: [CanvasPreset] = [
        CanvasPreset(id: "hd16x9", nameKey: "preset.hd16x9", width: 1920, height: 1080, aspectLabel: "16:9"),
        CanvasPreset(id: "uhd16x9", nameKey: "preset.uhd16x9", width: 3840, height: 2160, aspectLabel: "16:9 4K"),
        CanvasPreset(id: "vertical9x16", nameKey: "preset.vertical9x16", width: 1080, height: 1920, aspectLabel: "9:16"),
        CanvasPreset(id: "social3x4", nameKey: "preset.social3x4", width: 1242, height: 1660, aspectLabel: "3:4"),
        CanvasPreset(id: "square1x1", nameKey: "preset.square1x1", width: 1080, height: 1080, aspectLabel: "1:1"),
        CanvasPreset(id: "cinema21x9", nameKey: "preset.cinema21x9", width: 2560, height: 1080, aspectLabel: "21:9"),
        CanvasPreset(id: "posterA4", nameKey: "preset.posterA4", width: 2480, height: 3508, aspectLabel: "A4")
    ]

    public static func preset(id: String) -> CanvasPreset? {
        allPresets.first { $0.id == id }
    }
}

public enum TimelineMarkerKind: String, Codable, CaseIterable, Sendable {
    case user
    case beat
    case sceneCut
    case silence
}

public struct TimelineMarker: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var time: Double
    public var label: String
    public var colorHex: String
    public var kind: TimelineMarkerKind

    public init(
        id: UUID = UUID(),
        time: Double,
        label: String,
        colorHex: String = "#FF9500",
        kind: TimelineMarkerKind = .user
    ) {
        self.id = id
        self.time = max(0, time)
        self.label = label
        self.colorHex = colorHex
        self.kind = kind
    }
}
