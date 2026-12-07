@preconcurrency import AVFoundation
import Foundation
import LumaCore

public struct AudioEffectParameterSchema: Sendable, Hashable, Identifiable {
    public var id: String { key }
    public let key: String
    public let defaultValue: Double
    public let minValue: Double
    public let maxValue: Double

    public init(key: String, defaultValue: Double, minValue: Double, maxValue: Double) {
        self.key = key
        self.defaultValue = defaultValue
        self.minValue = minValue
        self.maxValue = maxValue
    }
}

public struct AudioEffectDescriptor: Sendable, Hashable, Identifiable {
    public let id: String
    public let nameKey: String
    public let parameters: [AudioEffectParameterSchema]

    public init(id: String, nameKey: String, parameters: [AudioEffectParameterSchema]) {
        self.id = id
        self.nameKey = nameKey
        self.parameters = parameters
    }

    public func makeDefaultInstance() -> EffectInstance {
        var params: [String: EffectParamValue] = [:]
        for p in parameters {
            params[p.key] = .number(p.defaultValue)
        }
        return EffectInstance(effectID: id, displayNameKey: nameKey, isEnabled: true, parameters: params)
    }
}

public struct DiscoveredAUv3Plugin: Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let manufacturer: String
    public let typeDescription: String
    public let componentType: UInt32
    public let componentSubType: UInt32
    public let componentManufacturer: UInt32

    public var componentDescription: AudioComponentDescription {
        AudioComponentDescription(
            componentType: componentType,
            componentSubType: componentSubType,
            componentManufacturer: componentManufacturer,
            componentFlags: 0,
            componentFlagsMask: 0
        )
    }

    public init(
        id: String,
        name: String,
        manufacturer: String,
        typeDescription: String,
        componentType: UInt32 = 0,
        componentSubType: UInt32 = 0,
        componentManufacturer: UInt32 = 0
    ) {
        self.id = id
        self.name = name
        self.manufacturer = manufacturer
        self.typeDescription = typeDescription
        self.componentType = componentType
        self.componentSubType = componentSubType
        self.componentManufacturer = componentManufacturer
    }
}

public enum AudioEffectCatalog {
    /// 12 Built-in Audio DSP Effects
    public static let builtInEffects: [AudioEffectDescriptor] = [
        AudioEffectDescriptor(id: "audio.eq10", nameKey: "audioFx.eq10", parameters: [
            AudioEffectParameterSchema(key: "lowGainDB", defaultValue: 0, minValue: -12, maxValue: 12),
            AudioEffectParameterSchema(key: "midGainDB", defaultValue: 0, minValue: -12, maxValue: 12),
            AudioEffectParameterSchema(key: "highGainDB", defaultValue: 0, minValue: -12, maxValue: 12)
        ]),
        AudioEffectDescriptor(id: "audio.compressor", nameKey: "audioFx.compressor", parameters: [
            AudioEffectParameterSchema(key: "threshold", defaultValue: -16, minValue: -48, maxValue: 0),
            AudioEffectParameterSchema(key: "ratio", defaultValue: 3.5, minValue: 1, maxValue: 12)
        ]),
        AudioEffectDescriptor(id: "audio.noiseGate", nameKey: "audioFx.noiseGate", parameters: [
            AudioEffectParameterSchema(key: "threshold", defaultValue: -42, minValue: -80, maxValue: -10)
        ]),
        AudioEffectDescriptor(id: "audio.limiter", nameKey: "audioFx.limiter", parameters: [
            AudioEffectParameterSchema(key: "ceilingDB", defaultValue: -1.0, minValue: -12, maxValue: 0)
        ]),
        AudioEffectDescriptor(id: "audio.voiceDenoise", nameKey: "audioFx.voiceDenoise", parameters: [
            AudioEffectParameterSchema(key: "strength", defaultValue: 0.45, minValue: 0, maxValue: 1)
        ]),
        AudioEffectDescriptor(id: "audio.deEsser", nameKey: "audioFx.deEsser", parameters: [
            AudioEffectParameterSchema(key: "amount", defaultValue: 0.4, minValue: 0, maxValue: 1)
        ]),
        AudioEffectDescriptor(id: "audio.reverb", nameKey: "audioFx.reverb", parameters: [
            AudioEffectParameterSchema(key: "mix", defaultValue: 0.25, minValue: 0, maxValue: 1),
            AudioEffectParameterSchema(key: "decay", defaultValue: 0.65, minValue: 0.1, maxValue: 0.95)
        ]),
        AudioEffectDescriptor(id: "audio.delay", nameKey: "audioFx.delay", parameters: [
            AudioEffectParameterSchema(key: "timeMs", defaultValue: 280, minValue: 40, maxValue: 1000),
            AudioEffectParameterSchema(key: "mix", defaultValue: 0.25, minValue: 0, maxValue: 1)
        ]),
        AudioEffectDescriptor(id: "audio.pitchShift", nameKey: "audioFx.pitchShift", parameters: [
            AudioEffectParameterSchema(key: "semitones", defaultValue: 0, minValue: -12, maxValue: 12)
        ]),
        AudioEffectDescriptor(id: "audio.chorus", nameKey: "audioFx.chorus", parameters: [
            AudioEffectParameterSchema(key: "depth", defaultValue: 0.35, minValue: 0, maxValue: 1)
        ]),
        AudioEffectDescriptor(id: "audio.distortion", nameKey: "audioFx.distortion", parameters: [
            AudioEffectParameterSchema(key: "drive", defaultValue: 0.3, minValue: 0, maxValue: 1)
        ]),
        AudioEffectDescriptor(id: "audio.loudnessNorm", nameKey: "audioFx.loudnessNorm", parameters: [
            AudioEffectParameterSchema(key: "targetLUFS", defaultValue: -14, minValue: -24, maxValue: -6)
        ])
    ]

    public static func descriptor(for id: String) -> AudioEffectDescriptor? {
        builtInEffects.first { $0.id == id }
    }

    public static func discoverSystemAUv3Plugins() -> [DiscoveredAUv3Plugin] {
        let manager = AVAudioUnitComponentManager.shared()
        let desc = AudioComponentDescription(
            componentType: 0,
            componentSubType: 0,
            componentManufacturer: 0,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        let components = manager.components(matching: desc)
        return components.prefix(40).map { comp in
            let typeStr: String
            switch comp.audioComponentDescription.componentType {
            case kAudioUnitType_Effect: typeStr = "Effect"
            case kAudioUnitType_MusicDevice: typeStr = "Instrument"
            case kAudioUnitType_Mixer: typeStr = "Mixer"
            default: typeStr = "AudioUnit"
            }
            return DiscoveredAUv3Plugin(
                id: "\(comp.audioComponentDescription.componentType)-\(comp.audioComponentDescription.componentSubType)-\(comp.audioComponentDescription.componentManufacturer)",
                name: comp.name,
                manufacturer: comp.manufacturerName,
                typeDescription: typeStr,
                componentType: comp.audioComponentDescription.componentType,
                componentSubType: comp.audioComponentDescription.componentSubType,
                componentManufacturer: comp.audioComponentDescription.componentManufacturer
            )
        }
    }
}
