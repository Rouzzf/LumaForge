import Foundation

public enum AssetMediaKind: String, Codable, Sendable {
    case image
    case rawImage
    case audio
    case video
    case model3D
    case lut
    case subtitle
    case font
}

public struct AssetEntry: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var relativePath: String
    public var mediaKind: AssetMediaKind
    public var originalFilename: String
    public var durationSeconds: Double?
    public var pixelSize: Size2D?

    public init(
        id: UUID = UUID(),
        relativePath: String,
        mediaKind: AssetMediaKind,
        originalFilename: String,
        durationSeconds: Double? = nil,
        pixelSize: Size2D? = nil
    ) {
        self.id = id
        self.relativePath = relativePath
        self.mediaKind = mediaKind
        self.originalFilename = originalFilename
        self.durationSeconds = durationSeconds
        self.pixelSize = pixelSize
    }
}

// MARK: - Image Document Models

public enum ImageLayerKind: String, Codable, CaseIterable, Sendable {
    case raster
    case rawImage
    case shape
    case text
    case model3D
    case adjustment
    case group
    case nestedComp

    public var localizationKey: String { "layer.kind.\(rawValue)" }
}

public enum ShapePrimitiveKind: String, Codable, CaseIterable, Sendable {
    case rectangle
    case roundedRectangle
    case ellipse
    case polygon
    case line
    case arrow
    case bezierPath
}

public struct VectorPathPoint: Codable, Equatable, Hashable, Sendable {
    public var anchorX: Double
    public var anchorY: Double
    public var inX: Double
    public var inY: Double
    public var outX: Double
    public var outY: Double

    public init(
        anchorX: Double,
        anchorY: Double,
        inX: Double? = nil,
        inY: Double? = nil,
        outX: Double? = nil,
        outY: Double? = nil
    ) {
        self.anchorX = anchorX
        self.anchorY = anchorY
        self.inX = inX ?? anchorX
        self.inY = inY ?? anchorY
        self.outX = outX ?? anchorX
        self.outY = outY ?? anchorY
    }
}

public struct ShapeSpec: Codable, Equatable, Hashable, Sendable {
    public var kind: ShapePrimitiveKind
    public var fillColor: ColorRGBA
    public var secondaryColor: ColorRGBA?
    public var useGradient: Bool
    public var strokeColor: ColorRGBA
    public var strokeWidth: Double
    public var cornerRadius: Double
    public var width: Double
    public var height: Double
    public var pathPoints: [VectorPathPoint]
    public var isClosedPath: Bool

    public init(
        kind: ShapePrimitiveKind = .roundedRectangle,
        fillColor: ColorRGBA = .accentBlue,
        secondaryColor: ColorRGBA? = nil,
        useGradient: Bool = false,
        strokeColor: ColorRGBA = .white,
        strokeWidth: Double = 0,
        cornerRadius: Double = 24,
        width: Double = 420,
        height: Double = 260,
        pathPoints: [VectorPathPoint] = [],
        isClosedPath: Bool = true
    ) {
        self.kind = kind
        self.fillColor = fillColor
        self.secondaryColor = secondaryColor
        self.useGradient = useGradient
        self.strokeColor = strokeColor
        self.strokeWidth = strokeWidth
        self.cornerRadius = cornerRadius
        self.width = width
        self.height = height
        self.pathPoints = pathPoints
        self.isClosedPath = isClosedPath
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(ShapePrimitiveKind.self, forKey: .kind)
        fillColor = try c.decode(ColorRGBA.self, forKey: .fillColor)
        secondaryColor = try c.decodeIfPresent(ColorRGBA.self, forKey: .secondaryColor)
        useGradient = try c.decodeIfPresent(Bool.self, forKey: .useGradient) ?? false
        strokeColor = try c.decodeIfPresent(ColorRGBA.self, forKey: .strokeColor) ?? .white
        strokeWidth = try c.decodeIfPresent(Double.self, forKey: .strokeWidth) ?? 0
        cornerRadius = try c.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? 24
        width = try c.decodeIfPresent(Double.self, forKey: .width) ?? 420
        height = try c.decodeIfPresent(Double.self, forKey: .height) ?? 260
        pathPoints = try c.decodeIfPresent([VectorPathPoint].self, forKey: .pathPoints) ?? []
        isClosedPath = try c.decodeIfPresent(Bool.self, forKey: .isClosedPath) ?? true
    }
}

public struct TextStyleSpec: Codable, Equatable, Hashable, Sendable {
    public var text: String
    public var fontName: String
    public var fontSize: Double
    public var color: ColorRGBA
    public var letterSpacing: Double
    public var lineSpacing: Double
    public var alignment: String // "left", "center", "right"
    public var strokeColor: ColorRGBA
    public var strokeWidth: Double
    public var backgroundColor: ColorRGBA

    public init(
        text: String = "LumaForge",
        fontName: String = "SFProDisplay-Bold",
        fontSize: Double = 72,
        color: ColorRGBA = .white,
        letterSpacing: Double = 0,
        lineSpacing: Double = 8,
        alignment: String = "center",
        strokeColor: ColorRGBA = .black,
        strokeWidth: Double = 0,
        backgroundColor: ColorRGBA = .clear
    ) {
        self.text = text
        self.fontName = fontName
        self.fontSize = fontSize
        self.color = color
        self.letterSpacing = letterSpacing
        self.lineSpacing = lineSpacing
        self.alignment = alignment
        self.strokeColor = strokeColor
        self.strokeWidth = strokeWidth
        self.backgroundColor = backgroundColor
    }
}

public enum Model3DPrimitiveKind: String, Codable, CaseIterable, Sendable {
    case externalAsset
    case cube
    case sphere
    case torus
    case pyramid
    case cylinder
}

public struct Model3DSpec: Codable, Equatable, Hashable, Sendable {
    public var primitive: Model3DPrimitiveKind
    public var assetID: UUID?
    public var tintColor: ColorRGBA
    public var metalness: Double
    public var roughness: Double
    public var lightIntensity: Double
    public var spinSpeed: Double

    public init(
        primitive: Model3DPrimitiveKind = .torus,
        assetID: UUID? = nil,
        tintColor: ColorRGBA = ColorRGBA(r: 0.35, g: 0.72, b: 1.0, a: 1),
        metalness: Double = 0.65,
        roughness: Double = 0.25,
        lightIntensity: Double = 1.2,
        spinSpeed: Double = 25
    ) {
        self.primitive = primitive
        self.assetID = assetID
        self.tintColor = tintColor
        self.metalness = metalness
        self.roughness = roughness
        self.lightIntensity = lightIntensity
        self.spinSpeed = spinSpeed
    }
}

public enum DesignThemeMode: String, Codable, CaseIterable, Sendable {
    case light
    case dark

    public var localizationKey: String { "design.theme.\(rawValue)" }
}

public enum LiquifyKind: String, Codable, CaseIterable, Sendable {
    case push
    case bloat
    case pinch
    case twirl

    public var localizationKey: String { "image.liquify.\(rawValue)" }
}

public struct LiquifyWarpSpec: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var kind: LiquifyKind
    public var centerX: Double
    public var centerY: Double
    public var radius: Double
    public var strength: Double
    public var deltaX: Double
    public var deltaY: Double

    public init(
        id: UUID = UUID(),
        kind: LiquifyKind = .push,
        centerX: Double,
        centerY: Double,
        radius: Double = 0.14,
        strength: Double = 0.45,
        deltaX: Double = 0,
        deltaY: Double = 0
    ) {
        self.id = id
        self.kind = kind
        self.centerX = centerX
        self.centerY = centerY
        self.radius = radius
        self.strength = strength
        self.deltaX = deltaX
        self.deltaY = deltaY
    }
}

public struct ComponentOverride: Codable, Equatable, Hashable, Sendable {
    public var text: String?
    public var fillColor: ColorRGBA?
    public var opacity: Double?

    public init(text: String? = nil, fillColor: ColorRGBA? = nil, opacity: Double? = nil) {
        self.text = text
        self.fillColor = fillColor
        self.opacity = opacity
    }
}

public struct ImageLayer: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var kind: ImageLayerKind
    public var assetID: UUID?
    public var nestedImageDocID: UUID?
    public var shapeSpec: ShapeSpec?
    public var textSpec: TextStyleSpec?
    public var model3DSpec: Model3DSpec?
    public var rawSettings: RAWDevelopSettings?
    public var transform: Transform3D
    public var opacity: Double
    public var blendMode: BlendMode
    public var isVisible: Bool
    public var isLocked: Bool
    public var clippingMask: Bool
    public var mask: MaskSpec
    public var colorAdjustments: ColorAdjustments
    public var effects: [EffectInstance]
    public var paintStrokes: [PaintStroke]
    public var children: [ImageLayer]
    public var designTokenID: UUID?
    public var componentMasterID: UUID?
    public var componentVariantName: String?
    public var componentOverrides: ComponentOverride?
    public var liquifyWarps: [LiquifyWarpSpec]

    public init(
        id: UUID = UUID(),
        name: String,
        kind: ImageLayerKind,
        assetID: UUID? = nil,
        nestedImageDocID: UUID? = nil,
        shapeSpec: ShapeSpec? = nil,
        textSpec: TextStyleSpec? = nil,
        model3DSpec: Model3DSpec? = nil,
        rawSettings: RAWDevelopSettings? = nil,
        transform: Transform3D = .identity,
        opacity: Double = 1.0,
        blendMode: BlendMode = .normal,
        isVisible: Bool = true,
        isLocked: Bool = false,
        clippingMask: Bool = false,
        mask: MaskSpec = MaskSpec(),
        colorAdjustments: ColorAdjustments = .neutral,
        effects: [EffectInstance] = [],
        paintStrokes: [PaintStroke] = [],
        children: [ImageLayer] = [],
        designTokenID: UUID? = nil,
        componentMasterID: UUID? = nil,
        componentVariantName: String? = nil,
        componentOverrides: ComponentOverride? = nil,
        liquifyWarps: [LiquifyWarpSpec] = []
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.assetID = assetID
        self.nestedImageDocID = nestedImageDocID
        self.shapeSpec = shapeSpec
        self.textSpec = textSpec
        self.model3DSpec = model3DSpec
        self.rawSettings = rawSettings
        self.transform = transform
        self.opacity = opacity
        self.blendMode = blendMode
        self.isVisible = isVisible
        self.isLocked = isLocked
        self.clippingMask = clippingMask
        self.mask = mask
        self.colorAdjustments = colorAdjustments
        self.effects = effects
        self.paintStrokes = paintStrokes
        self.children = children
        self.designTokenID = designTokenID
        self.componentMasterID = componentMasterID
        self.componentVariantName = componentVariantName
        self.componentOverrides = componentOverrides
        self.liquifyWarps = liquifyWarps
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        kind = try c.decode(ImageLayerKind.self, forKey: .kind)
        assetID = try c.decodeIfPresent(UUID.self, forKey: .assetID)
        nestedImageDocID = try c.decodeIfPresent(UUID.self, forKey: .nestedImageDocID)
        shapeSpec = try c.decodeIfPresent(ShapeSpec.self, forKey: .shapeSpec)
        textSpec = try c.decodeIfPresent(TextStyleSpec.self, forKey: .textSpec)
        model3DSpec = try c.decodeIfPresent(Model3DSpec.self, forKey: .model3DSpec)
        rawSettings = try c.decodeIfPresent(RAWDevelopSettings.self, forKey: .rawSettings)
        transform = try c.decodeIfPresent(Transform3D.self, forKey: .transform) ?? .identity
        opacity = try c.decodeIfPresent(Double.self, forKey: .opacity) ?? 1.0
        blendMode = try c.decodeIfPresent(BlendMode.self, forKey: .blendMode) ?? .normal
        isVisible = try c.decodeIfPresent(Bool.self, forKey: .isVisible) ?? true
        isLocked = try c.decodeIfPresent(Bool.self, forKey: .isLocked) ?? false
        clippingMask = try c.decodeIfPresent(Bool.self, forKey: .clippingMask) ?? false
        mask = try c.decodeIfPresent(MaskSpec.self, forKey: .mask) ?? MaskSpec()
        colorAdjustments = try c.decodeIfPresent(ColorAdjustments.self, forKey: .colorAdjustments) ?? .neutral
        effects = try c.decodeIfPresent([EffectInstance].self, forKey: .effects) ?? []
        paintStrokes = try c.decodeIfPresent([PaintStroke].self, forKey: .paintStrokes) ?? []
        children = try c.decodeIfPresent([ImageLayer].self, forKey: .children) ?? []
        designTokenID = try c.decodeIfPresent(UUID.self, forKey: .designTokenID)
        componentMasterID = try c.decodeIfPresent(UUID.self, forKey: .componentMasterID)
        componentVariantName = try c.decodeIfPresent(String.self, forKey: .componentVariantName)
        componentOverrides = try c.decodeIfPresent(ComponentOverride.self, forKey: .componentOverrides)
        liquifyWarps = try c.decodeIfPresent([LiquifyWarpSpec].self, forKey: .liquifyWarps) ?? []
    }
}

public struct ComponentDefinition: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var variantName: String
    public var templateLayer: ImageLayer

    public init(
        id: UUID = UUID(),
        name: String,
        variantName: String = "Default",
        templateLayer: ImageLayer
    ) {
        self.id = id
        self.name = name
        self.variantName = variantName
        self.templateLayer = templateLayer
    }
}

public enum WorkingColorSpace: String, Codable, CaseIterable, Sendable {
    case sRGB
    case displayP3
}

public struct CanvasGuide: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var isHorizontal: Bool
    /// Canvas pixel coordinate in top-left origin (`0...height` for horizontal, `0...width` for vertical).
    public var position: Double

    public init(id: UUID = UUID(), isHorizontal: Bool, position: Double) {
        self.id = id
        self.isHorizontal = isHorizontal
        self.position = position
    }
}

public struct ImageDocument: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var width: Int
    public var height: Int
    public var colorSpace: WorkingColorSpace
    public var backgroundColor: ColorRGBA
    public var layers: [ImageLayer]
    public var guides: [CanvasGuide]

    public init(
        id: UUID = UUID(),
        name: String = "Untitled Image",
        width: Int = 1920,
        height: Int = 1080,
        colorSpace: WorkingColorSpace = .displayP3,
        backgroundColor: ColorRGBA = .slateDark,
        layers: [ImageLayer] = [],
        guides: [CanvasGuide] = []
    ) {
        self.id = id
        self.name = name
        self.width = width
        self.height = height
        self.colorSpace = colorSpace
        self.backgroundColor = backgroundColor
        self.layers = layers
        self.guides = guides
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        width = try c.decode(Int.self, forKey: .width)
        height = try c.decode(Int.self, forKey: .height)
        colorSpace = try c.decodeIfPresent(WorkingColorSpace.self, forKey: .colorSpace) ?? .displayP3
        backgroundColor = try c.decodeIfPresent(ColorRGBA.self, forKey: .backgroundColor) ?? .slateDark
        layers = try c.decodeIfPresent([ImageLayer].self, forKey: .layers) ?? []
        guides = try c.decodeIfPresent([CanvasGuide].self, forKey: .guides) ?? []
    }
}

// MARK: - Audio & Basic DAW Models

public enum InstrumentPreset: String, Codable, CaseIterable, Sendable, Identifiable {
    case piano
    case synthPad
    case bass
    case drumKit

    public var id: String { rawValue }
    public var localizationKey: String { "daw.preset.\(rawValue)" }
}

public struct AudioClip: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var assetID: UUID
    public var startTime: Double
    public var duration: Double
    public var trimIn: Double
    public var gainDB: Double
    public var fadeIn: Double
    public var fadeOut: Double
    public var speed: Double
    public var pitchSemitones: Double
    public var isReversed: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        assetID: UUID,
        startTime: Double = 0,
        duration: Double = 4,
        trimIn: Double = 0,
        gainDB: Double = 0,
        fadeIn: Double = 0.05,
        fadeOut: Double = 0.05,
        speed: Double = 1.0,
        pitchSemitones: Double = 0,
        isReversed: Bool = false
    ) {
        self.id = id
        self.name = name
        self.assetID = assetID
        self.startTime = startTime
        self.duration = duration
        self.trimIn = trimIn
        self.gainDB = gainDB
        self.fadeIn = fadeIn
        self.fadeOut = fadeOut
        self.speed = speed
        self.pitchSemitones = pitchSemitones
        self.isReversed = isReversed
    }
}

public struct MIDINote: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var pitch: Int // 0..127 (60 = C4)
    public var startBeat: Double
    public var durationBeats: Double
    public var velocity: Int // 1..127

    public init(
        id: UUID = UUID(),
        pitch: Int,
        startBeat: Double,
        durationBeats: Double = 0.5,
        velocity: Int = 100
    ) {
        self.id = id
        self.pitch = max(0, min(127, pitch))
        self.startBeat = max(0, startBeat)
        self.durationBeats = max(0.0625, durationBeats)
        self.velocity = max(1, min(127, velocity))
    }
}

public enum AudioTrackKind: String, Codable, CaseIterable, Sendable {
    case audio
    case midi
    case bus

    public var localizationKey: String { "audio.trackKind.\(rawValue)" }
}

public struct AUv3InsertSpec: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var manufacturer: String
    public var componentType: UInt32
    public var componentSubType: UInt32
    public var componentManufacturer: UInt32
    public var isBypassed: Bool
    public var fullStateBase64: String?

    public init(
        id: UUID = UUID(),
        name: String,
        manufacturer: String,
        componentType: UInt32,
        componentSubType: UInt32,
        componentManufacturer: UInt32,
        isBypassed: Bool = false,
        fullStateBase64: String? = nil
    ) {
        self.id = id
        self.name = name
        self.manufacturer = manufacturer
        self.componentType = componentType
        self.componentSubType = componentSubType
        self.componentManufacturer = componentManufacturer
        self.isBypassed = isBypassed
        self.fullStateBase64 = fullStateBase64
    }
}

public struct AudioTrack: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var kind: AudioTrackKind
    public var volume: Double // linear 0..2
    public var pan: Double // -1..1
    public var isMuted: Bool
    public var isSolo: Bool
    public var isArmedForRecord: Bool
    public var clips: [AudioClip]
    public var midiNotes: [MIDINote]
    public var instrumentPreset: InstrumentPreset
    public var soundFontAssetID: UUID?
    public var effects: [EffectInstance]
    public var volumeAutomation: [Keyframe<Double>]
    public var sendBusID: UUID?
    public var sendLevel: Double
    public var sidechainSourceTrackID: UUID?
    public var auv3Inserts: [AUv3InsertSpec]

    public init(
        id: UUID = UUID(),
        name: String,
        kind: AudioTrackKind = .audio,
        volume: Double = 0.85,
        pan: Double = 0.0,
        isMuted: Bool = false,
        isSolo: Bool = false,
        isArmedForRecord: Bool = false,
        clips: [AudioClip] = [],
        midiNotes: [MIDINote] = [],
        instrumentPreset: InstrumentPreset = .piano,
        soundFontAssetID: UUID? = nil,
        effects: [EffectInstance] = [],
        volumeAutomation: [Keyframe<Double>] = [],
        sendBusID: UUID? = nil,
        sendLevel: Double = 0.0,
        sidechainSourceTrackID: UUID? = nil,
        auv3Inserts: [AUv3InsertSpec] = []
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.volume = volume
        self.pan = pan
        self.isMuted = isMuted
        self.isSolo = isSolo
        self.isArmedForRecord = isArmedForRecord
        self.clips = clips
        self.midiNotes = midiNotes
        self.instrumentPreset = instrumentPreset
        self.soundFontAssetID = soundFontAssetID
        self.effects = effects
        self.volumeAutomation = volumeAutomation
        self.sendBusID = sendBusID
        self.sendLevel = sendLevel
        self.sidechainSourceTrackID = sidechainSourceTrackID
        self.auv3Inserts = auv3Inserts
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        kind = try c.decodeIfPresent(AudioTrackKind.self, forKey: .kind) ?? .audio
        volume = try c.decodeIfPresent(Double.self, forKey: .volume) ?? 0.85
        pan = try c.decodeIfPresent(Double.self, forKey: .pan) ?? 0.0
        isMuted = try c.decodeIfPresent(Bool.self, forKey: .isMuted) ?? false
        isSolo = try c.decodeIfPresent(Bool.self, forKey: .isSolo) ?? false
        isArmedForRecord = try c.decodeIfPresent(Bool.self, forKey: .isArmedForRecord) ?? false
        clips = try c.decodeIfPresent([AudioClip].self, forKey: .clips) ?? []
        midiNotes = try c.decodeIfPresent([MIDINote].self, forKey: .midiNotes) ?? []
        instrumentPreset = try c.decodeIfPresent(InstrumentPreset.self, forKey: .instrumentPreset) ?? .piano
        soundFontAssetID = try c.decodeIfPresent(UUID.self, forKey: .soundFontAssetID)
        effects = try c.decodeIfPresent([EffectInstance].self, forKey: .effects) ?? []
        volumeAutomation = try c.decodeIfPresent([Keyframe<Double>].self, forKey: .volumeAutomation) ?? []
        sendBusID = try c.decodeIfPresent(UUID.self, forKey: .sendBusID)
        sendLevel = try c.decodeIfPresent(Double.self, forKey: .sendLevel) ?? 0.0
        sidechainSourceTrackID = try c.decodeIfPresent(UUID.self, forKey: .sidechainSourceTrackID)
        auv3Inserts = try c.decodeIfPresent([AUv3InsertSpec].self, forKey: .auv3Inserts) ?? []
    }
}

public struct AudioDocument: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var sampleRate: Double
    public var bpm: Double
    public var metronomeEnabled: Bool
    public var targetLoudnessLUFS: Double
    public var tracks: [AudioTrack]
    public var markers: [TimelineMarker]

    public init(
        id: UUID = UUID(),
        name: String = "Untitled Audio",
        sampleRate: Double = 48000,
        bpm: Double = 120,
        metronomeEnabled: Bool = false,
        targetLoudnessLUFS: Double = -14.0,
        tracks: [AudioTrack] = [],
        markers: [TimelineMarker] = []
    ) {
        self.id = id
        self.name = name
        self.sampleRate = sampleRate
        self.bpm = bpm
        self.metronomeEnabled = metronomeEnabled
        self.targetLoudnessLUFS = targetLoudnessLUFS
        self.tracks = tracks
        self.markers = markers
    }

    public var durationSeconds: Double {
        let clipMax = tracks.flatMap(\.clips).map { $0.startTime + $0.duration }.max() ?? 0
        let midiBeats = tracks.flatMap(\.midiNotes).map { $0.startBeat + $0.durationBeats }.max() ?? 0
        let midiSec = midiBeats * (60.0 / max(20.0, bpm))
        return max(8.0, max(clipMax, midiSec))
    }
}

// MARK: - Video Timeline Models

public enum TimelineTrimMode: String, Codable, CaseIterable, Sendable {
    case select
    case ripple
    case roll
    case slip
    case slide

    public var localizationKey: String { "video.trim.\(rawValue)" }
}

public enum VideoClipSourceKind: Codable, Equatable, Hashable, Sendable {
    case videoAsset(UUID)
    case audioAsset(UUID)
    case imageDocument(UUID)
    case audioDocument(UUID)
    case textTitle(TextStyleSpec)
    case model3D(Model3DSpec)
    case adjustment
    case compound(clips: [VideoClip])
}

public struct TransitionSpec: Codable, Equatable, Hashable, Sendable {
    public var transitionID: String
    public var duration: Double

    public init(transitionID: String = "crossDissolve", duration: Double = 0.6) {
        self.transitionID = transitionID
        self.duration = duration
    }
}

public struct VideoClip: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var sourceKind: VideoClipSourceKind
    public var startTime: Double
    public var duration: Double
    public var trimIn: Double
    public var speed: Double
    public var isReversed: Bool
    public var opacity: Double
    public var blendMode: BlendMode
    public var transform: Transform3D
    public var colorAdjustments: ColorAdjustments
    public var effects: [EffectInstance]
    public var transitionIn: TransitionSpec?
    public var transitionOut: TransitionSpec?
    public var audioGainDB: Double
    public var keyframes: ClipKeyframes
    public var speedRamp: [Keyframe<Double>]
    public var fadeIn: Double
    public var fadeOut: Double

    public init(
        id: UUID = UUID(),
        name: String,
        sourceKind: VideoClipSourceKind,
        startTime: Double = 0,
        duration: Double = 4,
        trimIn: Double = 0,
        speed: Double = 1.0,
        isReversed: Bool = false,
        opacity: Double = 1.0,
        blendMode: BlendMode = .normal,
        transform: Transform3D = .identity,
        colorAdjustments: ColorAdjustments = .neutral,
        effects: [EffectInstance] = [],
        transitionIn: TransitionSpec? = nil,
        transitionOut: TransitionSpec? = nil,
        audioGainDB: Double = 0,
        keyframes: ClipKeyframes = .empty,
        speedRamp: [Keyframe<Double>] = [],
        fadeIn: Double = 0,
        fadeOut: Double = 0
    ) {
        self.id = id
        self.name = name
        self.sourceKind = sourceKind
        self.startTime = startTime
        self.duration = duration
        self.trimIn = trimIn
        self.speed = speed
        self.isReversed = isReversed
        self.opacity = opacity
        self.blendMode = blendMode
        self.transform = transform
        self.colorAdjustments = colorAdjustments
        self.effects = effects
        self.transitionIn = transitionIn
        self.transitionOut = transitionOut
        self.audioGainDB = audioGainDB
        self.keyframes = keyframes
        self.speedRamp = speedRamp
        self.fadeIn = fadeIn
        self.fadeOut = fadeOut
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        sourceKind = try c.decode(VideoClipSourceKind.self, forKey: .sourceKind)
        startTime = try c.decode(Double.self, forKey: .startTime)
        duration = try c.decode(Double.self, forKey: .duration)
        trimIn = try c.decodeIfPresent(Double.self, forKey: .trimIn) ?? 0
        speed = try c.decodeIfPresent(Double.self, forKey: .speed) ?? 1.0
        isReversed = try c.decodeIfPresent(Bool.self, forKey: .isReversed) ?? false
        opacity = try c.decodeIfPresent(Double.self, forKey: .opacity) ?? 1.0
        blendMode = try c.decodeIfPresent(BlendMode.self, forKey: .blendMode) ?? .normal
        transform = try c.decodeIfPresent(Transform3D.self, forKey: .transform) ?? .identity
        colorAdjustments = try c.decodeIfPresent(ColorAdjustments.self, forKey: .colorAdjustments) ?? .neutral
        effects = try c.decodeIfPresent([EffectInstance].self, forKey: .effects) ?? []
        transitionIn = try c.decodeIfPresent(TransitionSpec.self, forKey: .transitionIn)
        transitionOut = try c.decodeIfPresent(TransitionSpec.self, forKey: .transitionOut)
        audioGainDB = try c.decodeIfPresent(Double.self, forKey: .audioGainDB) ?? 0
        keyframes = try c.decodeIfPresent(ClipKeyframes.self, forKey: .keyframes) ?? .empty
        speedRamp = try c.decodeIfPresent([Keyframe<Double>].self, forKey: .speedRamp) ?? []
        fadeIn = try c.decodeIfPresent(Double.self, forKey: .fadeIn) ?? 0
        fadeOut = try c.decodeIfPresent(Double.self, forKey: .fadeOut) ?? 0
    }
}

public enum TimelineTrackKind: String, Codable, CaseIterable, Sendable {
    case video
    case audio
    case midi
    case subtitle
    case adjustment

    public var localizationKey: String { "video.trackKind.\(rawValue)" }
}

public struct TimelineTrack: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var kind: TimelineTrackKind
    public var isMuted: Bool
    public var isHidden: Bool
    public var isLocked: Bool
    public var clips: [VideoClip]

    public init(
        id: UUID = UUID(),
        name: String,
        kind: TimelineTrackKind = .video,
        isMuted: Bool = false,
        isHidden: Bool = false,
        isLocked: Bool = false,
        clips: [VideoClip] = []
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.isMuted = isMuted
        self.isHidden = isHidden
        self.isLocked = isLocked
        self.clips = clips
    }
}

public struct SubtitleCue: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var startTime: Double
    public var endTime: Double
    public var text: String

    public init(id: UUID = UUID(), startTime: Double, endTime: Double, text: String) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.text = text
    }
}

public struct VideoDocument: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var width: Int
    public var height: Int
    public var fps: Double
    public var backgroundColor: ColorRGBA
    public var tracks: [TimelineTrack]
    public var subtitles: [SubtitleCue]
    public var subtitleStyle: TextStyleSpec
    public var markers: [TimelineMarker]
    public var inPoint: Double?
    public var outPoint: Double?

    public init(
        id: UUID = UUID(),
        name: String = "Main Sequence",
        width: Int = 1920,
        height: Int = 1080,
        fps: Double = 30.0,
        backgroundColor: ColorRGBA = .black,
        tracks: [TimelineTrack] = [],
        subtitles: [SubtitleCue] = [],
        subtitleStyle: TextStyleSpec = TextStyleSpec(
            text: "",
            fontName: "SFProDisplay-Semibold",
            fontSize: 42,
            color: .white,
            strokeColor: .black,
            strokeWidth: 3,
            backgroundColor: ColorRGBA(r: 0, g: 0, b: 0, a: 0.45)
        ),
        markers: [TimelineMarker] = [],
        inPoint: Double? = nil,
        outPoint: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.width = width
        self.height = height
        self.fps = fps
        self.backgroundColor = backgroundColor
        self.tracks = tracks
        self.subtitles = subtitles
        self.subtitleStyle = subtitleStyle
        self.markers = markers
        self.inPoint = inPoint
        self.outPoint = outPoint
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        width = try c.decode(Int.self, forKey: .width)
        height = try c.decode(Int.self, forKey: .height)
        fps = try c.decodeIfPresent(Double.self, forKey: .fps) ?? 30.0
        backgroundColor = try c.decodeIfPresent(ColorRGBA.self, forKey: .backgroundColor) ?? .black
        tracks = try c.decodeIfPresent([TimelineTrack].self, forKey: .tracks) ?? []
        subtitles = try c.decodeIfPresent([SubtitleCue].self, forKey: .subtitles) ?? []
        subtitleStyle = try c.decodeIfPresent(TextStyleSpec.self, forKey: .subtitleStyle) ?? TextStyleSpec(
            text: "",
            fontName: "SFProDisplay-Semibold",
            fontSize: 42,
            color: .white,
            strokeColor: .black,
            strokeWidth: 3,
            backgroundColor: ColorRGBA(r: 0, g: 0, b: 0, a: 0.45)
        )
        markers = try c.decodeIfPresent([TimelineMarker].self, forKey: .markers) ?? []
        inPoint = try c.decodeIfPresent(Double.self, forKey: .inPoint)
        outPoint = try c.decodeIfPresent(Double.self, forKey: .outPoint)
    }

    public var durationSeconds: Double {
        let clipMax = tracks.flatMap(\.clips).map { $0.startTime + $0.duration }.max() ?? 0
        let subMax = subtitles.map(\.endTime).max() ?? 0
        return max(1.0, max(clipMax, subMax))
    }
}

public struct ColorToken: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var color: ColorRGBA
    public var darkColor: ColorRGBA?

    public init(id: UUID = UUID(), name: String, color: ColorRGBA, darkColor: ColorRGBA? = nil) {
        self.id = id
        self.name = name
        self.color = color
        self.darkColor = darkColor
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        color = try c.decode(ColorRGBA.self, forKey: .color)
        darkColor = try c.decodeIfPresent(ColorRGBA.self, forKey: .darkColor)
    }

    public func resolvedColor(for theme: DesignThemeMode) -> ColorRGBA {
        theme == .dark ? (darkColor ?? color) : color
    }
}

public struct DesignTokenLibrary: Codable, Equatable, Hashable, Sendable {
    public var colors: [ColorToken]
    public var activeTheme: DesignThemeMode

    public init(colors: [ColorToken], activeTheme: DesignThemeMode = .dark) {
        self.colors = colors
        self.activeTheme = activeTheme
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        colors = try c.decodeIfPresent([ColorToken].self, forKey: .colors) ?? Self.starterDefaults.colors
        activeTheme = try c.decodeIfPresent(DesignThemeMode.self, forKey: .activeTheme) ?? .dark
    }

    public static let starterDefaults = DesignTokenLibrary(colors: [
        ColorToken(name: "Primary Blue", color: ColorRGBA(r: 0.12, g: 0.45, b: 0.96, a: 1.0), darkColor: ColorRGBA(r: 0.24, g: 0.58, b: 1.0, a: 1.0)),
        ColorToken(name: "Electric Purple", color: ColorRGBA(r: 0.48, g: 0.18, b: 0.88, a: 1.0), darkColor: ColorRGBA(r: 0.62, g: 0.34, b: 0.98, a: 1.0)),
        ColorToken(name: "Cyan Accent", color: ColorRGBA(r: 0.06, g: 0.68, b: 0.82, a: 1.0), darkColor: ColorRGBA(r: 0.20, g: 0.84, b: 0.96, a: 1.0)),
        ColorToken(name: "Coral Alert", color: ColorRGBA(r: 0.88, g: 0.24, b: 0.24, a: 1.0), darkColor: ColorRGBA(r: 0.96, g: 0.36, b: 0.34, a: 1.0)),
        ColorToken(name: "Surface Canvas", color: ColorRGBA(r: 0.95, g: 0.96, b: 0.97, a: 1.0), darkColor: ColorRGBA(r: 0.08, g: 0.10, b: 0.15, a: 1.0)),
        ColorToken(name: "Foreground Ink", color: ColorRGBA(r: 0.09, g: 0.11, b: 0.15, a: 1.0), darkColor: .white)
    ], activeTheme: .dark)
}

// MARK: - Root Project Container

public struct LumaProject: Codable, Equatable, Sendable, Identifiable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var id: UUID
    public var name: String
    public var createdAt: Date
    public var updatedAt: Date
    public var activeMode: StudioMode
    public var assets: [AssetEntry]
    public var imageDocuments: [ImageDocument]
    public var audioDocuments: [AudioDocument]
    public var videoDocuments: [VideoDocument]
    public var activeImageDocID: UUID?
    public var activeAudioDocID: UUID?
    public var activeVideoDocID: UUID?
    public var designTokens: DesignTokenLibrary
    public var components: [ComponentDefinition]

    public init(
        schemaVersion: Int = LumaProject.currentSchemaVersion,
        id: UUID = UUID(),
        name: String = "LumaForge Project",
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        activeMode: StudioMode = .image,
        assets: [AssetEntry] = [],
        imageDocuments: [ImageDocument] = [],
        audioDocuments: [AudioDocument] = [],
        videoDocuments: [VideoDocument] = [],
        activeImageDocID: UUID? = nil,
        activeAudioDocID: UUID? = nil,
        activeVideoDocID: UUID? = nil,
        designTokens: DesignTokenLibrary = .starterDefaults,
        components: [ComponentDefinition] = []
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.activeMode = activeMode
        self.assets = assets
        self.imageDocuments = imageDocuments
        self.audioDocuments = audioDocuments
        self.videoDocuments = videoDocuments
        self.activeImageDocID = activeImageDocID
        self.activeAudioDocID = activeAudioDocID
        self.activeVideoDocID = activeVideoDocID
        self.designTokens = designTokens
        self.components = components
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? LumaProject.currentSchemaVersion
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        activeMode = try c.decode(StudioMode.self, forKey: .activeMode)
        assets = try c.decodeIfPresent([AssetEntry].self, forKey: .assets) ?? []
        imageDocuments = try c.decodeIfPresent([ImageDocument].self, forKey: .imageDocuments) ?? []
        audioDocuments = try c.decodeIfPresent([AudioDocument].self, forKey: .audioDocuments) ?? []
        videoDocuments = try c.decodeIfPresent([VideoDocument].self, forKey: .videoDocuments) ?? []
        activeImageDocID = try c.decodeIfPresent(UUID.self, forKey: .activeImageDocID)
        activeAudioDocID = try c.decodeIfPresent(UUID.self, forKey: .activeAudioDocID)
        activeVideoDocID = try c.decodeIfPresent(UUID.self, forKey: .activeVideoDocID)
        designTokens = try c.decodeIfPresent(DesignTokenLibrary.self, forKey: .designTokens) ?? .starterDefaults
        components = try c.decodeIfPresent([ComponentDefinition].self, forKey: .components) ?? []
    }

    public func imageDocument(id: UUID) -> ImageDocument? {
        imageDocuments.first { $0.id == id }
    }

    public func audioDocument(id: UUID) -> AudioDocument? {
        audioDocuments.first { $0.id == id }
    }

    public func videoDocument(id: UUID) -> VideoDocument? {
        videoDocuments.first { $0.id == id }
    }

    public func asset(id: UUID) -> AssetEntry? {
        assets.first { $0.id == id }
    }

    public static func makeStarterProject() -> LumaProject {
        let backdropLayer = ImageLayer(
            name: "Backdrop Glow",
            kind: .shape,
            shapeSpec: ShapeSpec(
                kind: .roundedRectangle,
                fillColor: ColorRGBA(r: 0.10, g: 0.16, b: 0.34, a: 1),
                secondaryColor: ColorRGBA(r: 0.36, g: 0.14, b: 0.45, a: 1),
                useGradient: true,
                cornerRadius: 42,
                width: 1520,
                height: 820
            )
        )

        let modelLayer = ImageLayer(
            name: "3D Studio Ring",
            kind: .model3D,
            model3DSpec: Model3DSpec(
                primitive: .torus,
                tintColor: ColorRGBA(r: 0.32, g: 0.78, b: 1.0, a: 1),
                metalness: 0.75,
                roughness: 0.2,
                lightIntensity: 1.35,
                spinSpeed: 30
            ),
            transform: Transform3D(x: -360, y: 0, z: 0, scaleX: 1, scaleY: 1, rotationX: 25, rotationY: -20, rotationZ: 12),
            effects: [
                EffectInstance(
                    effectID: "bloom",
                    displayNameKey: "effect.bloom",
                    parameters: ["intensity": .number(0.55), "radius": .number(18)]
                )
            ]
        )

        let titleLayer = ImageLayer(
            name: "Hero Title",
            kind: .text,
            textSpec: TextStyleSpec(
                text: "LUMAFORGE\nCREATIVE STUDIO",
                fontName: "SFProDisplay-Heavy",
                fontSize: 82,
                color: .white,
                letterSpacing: 2.5,
                lineSpacing: 12,
                alignment: "center",
                strokeColor: ColorRGBA(r: 0.15, g: 0.45, b: 0.95, a: 0.6),
                strokeWidth: 2
            ),
            transform: Transform3D(x: 160, y: 20, rotationY: -8),
            effects: [
                EffectInstance(
                    effectID: "dropShadow",
                    displayNameKey: "effect.dropShadow",
                    parameters: ["radius": .number(22), "opacity": .number(0.7)]
                )
            ]
        )

        let gradeLayer = ImageLayer(
            name: "Cinematic Grade",
            kind: .adjustment,
            colorAdjustments: ColorAdjustments(contrast: 1.08, vibrance: 0.22)
        )

        let starterImage = ImageDocument(
            name: "Poster Cover",
            width: 1920,
            height: 1080,
            colorSpace: .displayP3,
            backgroundColor: ColorRGBA(r: 0.05, g: 0.06, b: 0.09, a: 1),
            layers: [backdropLayer, modelLayer, titleLayer, gradeLayer]
        )

        // Starter Audio Document with playable MIDI Drums + Piano Melody
        let drumNotes: [MIDINote] = [
            MIDINote(pitch: 36, startBeat: 0.0, durationBeats: 0.5, velocity: 115), // Kick
            MIDINote(pitch: 42, startBeat: 0.5, durationBeats: 0.25, velocity: 80), // Hat
            MIDINote(pitch: 38, startBeat: 1.0, durationBeats: 0.5, velocity: 105), // Snare
            MIDINote(pitch: 42, startBeat: 1.5, durationBeats: 0.25, velocity: 85),
            MIDINote(pitch: 36, startBeat: 2.0, durationBeats: 0.5, velocity: 115),
            MIDINote(pitch: 36, startBeat: 2.5, durationBeats: 0.25, velocity: 95),
            MIDINote(pitch: 38, startBeat: 3.0, durationBeats: 0.5, velocity: 110),
            MIDINote(pitch: 42, startBeat: 3.5, durationBeats: 0.25, velocity: 90),
            MIDINote(pitch: 36, startBeat: 4.0, durationBeats: 0.5, velocity: 115),
            MIDINote(pitch: 38, startBeat: 5.0, durationBeats: 0.5, velocity: 108),
            MIDINote(pitch: 36, startBeat: 6.0, durationBeats: 0.5, velocity: 115),
            MIDINote(pitch: 38, startBeat: 7.0, durationBeats: 0.5, velocity: 110)
        ]

        let melodyNotes: [MIDINote] = [
            MIDINote(pitch: 60, startBeat: 0.0, durationBeats: 1.0, velocity: 95), // C4
            MIDINote(pitch: 64, startBeat: 1.0, durationBeats: 1.0, velocity: 92), // E4
            MIDINote(pitch: 67, startBeat: 2.0, durationBeats: 1.5, velocity: 98), // G4
            MIDINote(pitch: 71, startBeat: 3.5, durationBeats: 0.5, velocity: 90), // B4
            MIDINote(pitch: 69, startBeat: 4.0, durationBeats: 1.5, velocity: 94), // A4
            MIDINote(pitch: 67, startBeat: 5.5, durationBeats: 1.0, velocity: 90), // G4
            MIDINote(pitch: 64, startBeat: 6.5, durationBeats: 1.5, velocity: 96)  // E4
        ]

        let starterAudio = AudioDocument(
            name: "Studio Beat & Theme",
            sampleRate: 48000,
            bpm: 116,
            tracks: [
                AudioTrack(
                    name: "MIDI Melody",
                    kind: .midi,
                    volume: 0.85,
                    midiNotes: melodyNotes,
                    instrumentPreset: .piano,
                    effects: [
                        EffectInstance(effectID: "audio.reverb", displayNameKey: "audioFx.reverb", parameters: ["mix": .number(0.22)])
                    ]
                ),
                AudioTrack(
                    name: "Drum Groove",
                    kind: .midi,
                    volume: 0.9,
                    midiNotes: drumNotes,
                    instrumentPreset: .drumKit,
                    effects: [
                        EffectInstance(effectID: "audio.compressor", displayNameKey: "audioFx.compressor", parameters: ["threshold": .number(-14), "ratio": .number(3.5)])
                    ]
                ),
                AudioTrack(
                    name: "Voiceover / Foley",
                    kind: .audio,
                    volume: 0.95
                )
            ]
        )

        // Starter Video Document nesting the Image & Audio docs + 3D + Subtitles
        let videoTrack1 = TimelineTrack(
            name: "V1 · Main",
            kind: .video,
            clips: [
                VideoClip(
                    name: "Poster Intro (Nested Image)",
                    sourceKind: .imageDocument(starterImage.id),
                    startTime: 0,
                    duration: 4.5,
                    transitionIn: TransitionSpec(transitionID: "crossDissolve", duration: 0.5),
                    transitionOut: TransitionSpec(transitionID: "zoomBlur", duration: 0.6)
                ),
                VideoClip(
                    name: "3D Showcase Scene",
                    sourceKind: .model3D(Model3DSpec(primitive: .cube, tintColor: ColorRGBA(r: 0.96, g: 0.42, b: 0.34, a: 1), spinSpeed: 40)),
                    startTime: 4.5,
                    duration: 4.5,
                    transitionIn: TransitionSpec(transitionID: "crossDissolve", duration: 0.5)
                )
            ]
        )

        let videoTrack2 = TimelineTrack(
            name: "V2 · Overlay Titles",
            kind: .video,
            clips: [
                VideoClip(
                    name: "Lower Third Title",
                    sourceKind: .textTitle(TextStyleSpec(
                        text: "Image · Audio · Video Unified",
                        fontSize: 44,
                        color: .white,
                        backgroundColor: ColorRGBA(r: 0.12, g: 0.42, b: 0.96, a: 0.72)
                    )),
                    startTime: 4.8,
                    duration: 3.8,
                    transform: Transform3D(x: 0, y: -320),
                    transitionIn: TransitionSpec(transitionID: "slideLeft", duration: 0.4),
                    keyframes: ClipKeyframes(
                        positionY: [
                            Keyframe(time: 0.0, value: -420, easing: EasingCurve(preset: .easeOut)),
                            Keyframe(time: 0.65, value: -310, easing: EasingCurve(preset: .easeInOut))
                        ],
                        opacity: [
                            Keyframe(time: 0.0, value: 0.0, easing: EasingCurve(preset: .easeInOut)),
                            Keyframe(time: 0.5, value: 1.0, easing: EasingCurve(preset: .linear)),
                            Keyframe(time: 3.3, value: 1.0, easing: EasingCurve(preset: .easeInOut)),
                            Keyframe(time: 3.8, value: 0.0)
                        ]
                    )
                )
            ]
        )

        let audioTrack = TimelineTrack(
            name: "A1 · Soundtrack (Nested Audio)",
            kind: .audio,
            clips: [
                VideoClip(
                    name: "Studio Beat & Theme",
                    sourceKind: .audioDocument(starterAudio.id),
                    startTime: 0,
                    duration: 9.0
                )
            ]
        )

        let starterVideo = VideoDocument(
            name: "Master Sequence",
            width: 1920,
            height: 1080,
            fps: 30,
            tracks: [videoTrack1, videoTrack2, audioTrack],
            subtitles: [
                SubtitleCue(startTime: 0.4, endTime: 4.0, text: "LumaForge · Native macOS Creative Studio"),
                SubtitleCue(startTime: 4.8, endTime: 8.5, text: "Edit Images, Audio & 3D Video Seamlessly")
            ]
        )

        return LumaProject(
            name: "Starter Studio",
            activeMode: .image,
            imageDocuments: [starterImage],
            audioDocuments: [starterAudio],
            videoDocuments: [starterVideo],
            activeImageDocID: starterImage.id,
            activeAudioDocID: starterAudio.id,
            activeVideoDocID: starterVideo.id
        )
    }
}
