import Foundation

public enum KeyframeProperty: String, CaseIterable, Codable, Sendable, Identifiable {
    case positionX
    case positionY
    case scale
    case rotationZ
    case opacity

    public var id: String { rawValue }
    public var localizationKey: String { "keyframe.\(rawValue)" }
}

public struct ClipKeyframes: Codable, Equatable, Hashable, Sendable {
    public var positionX: [Keyframe<Double>]
    public var positionY: [Keyframe<Double>]
    public var scale: [Keyframe<Double>]
    public var rotationZ: [Keyframe<Double>]
    public var opacity: [Keyframe<Double>]

    public init(
        positionX: [Keyframe<Double>] = [],
        positionY: [Keyframe<Double>] = [],
        scale: [Keyframe<Double>] = [],
        rotationZ: [Keyframe<Double>] = [],
        opacity: [Keyframe<Double>] = []
    ) {
        self.positionX = positionX
        self.positionY = positionY
        self.scale = scale
        self.rotationZ = rotationZ
        self.opacity = opacity
    }

    public static let empty = ClipKeyframes()

    public var isEmpty: Bool {
        positionX.isEmpty && positionY.isEmpty && scale.isEmpty && rotationZ.isEmpty && opacity.isEmpty
    }

    public var allKeyframeTimes: [Double] {
        let all = positionX.map(\.time) + positionY.map(\.time) + scale.map(\.time) + rotationZ.map(\.time) + opacity.map(\.time)
        var unique: [Double] = []
        for t in all.sorted() {
            if let last = unique.last, abs(last - t) < 0.02 { continue }
            unique.append(t)
        }
        return unique
    }

    public func keyframeList(for property: KeyframeProperty) -> [Keyframe<Double>] {
        switch property {
        case .positionX: return positionX
        case .positionY: return positionY
        case .scale: return scale
        case .rotationZ: return rotationZ
        case .opacity: return opacity
        }
    }

    public mutating func setKeyframeList(_ list: [Keyframe<Double>], for property: KeyframeProperty) {
        switch property {
        case .positionX: positionX = list
        case .positionY: positionY = list
        case .scale: scale = list
        case .rotationZ: rotationZ = list
        case .opacity: opacity = list
        }
    }

    public func evaluatedTransform(base: Transform3D, at localTime: Double) -> Transform3D {
        var result = base
        if !positionX.isEmpty {
            result.x = KeyframeEvaluator.evaluate(positionX, at: localTime, fallback: base.x)
        }
        if !positionY.isEmpty {
            result.y = KeyframeEvaluator.evaluate(positionY, at: localTime, fallback: base.y)
        }
        if !scale.isEmpty {
            let s = KeyframeEvaluator.evaluate(scale, at: localTime, fallback: base.scaleX)
            result.scaleX = s
            result.scaleY = s
            result.scaleZ = s
        }
        if !rotationZ.isEmpty {
            result.rotationZ = KeyframeEvaluator.evaluate(rotationZ, at: localTime, fallback: base.rotationZ)
        }
        return result
    }

    public func evaluatedOpacity(base: Double, at localTime: Double) -> Double {
        guard !opacity.isEmpty else { return base }
        return max(0, min(1, KeyframeEvaluator.evaluate(opacity, at: localTime, fallback: base)))
    }

    public mutating func moveAllKeyframes(near oldTime: Double, to newTime: Double, maxDuration: Double? = nil, tolerance: Double = 0.04) -> Bool {
        let clampedNew = maxDuration.map { min($0, max(0, newTime)) } ?? max(0, newTime)
        var movedAny = false
        for prop in KeyframeProperty.allCases {
            var list = keyframeList(for: prop)
            if KeyframeEvaluator.moveKeyframe(from: oldTime, to: clampedNew, in: &list, tolerance: tolerance) {
                setKeyframeList(list, for: prop)
                movedAny = true
            }
        }
        return movedAny
    }

    public mutating func setEasing(_ easing: EasingCurve, near time: Double, for property: KeyframeProperty, tolerance: Double = 0.04) -> Bool {
        var list = keyframeList(for: property)
        guard let idx = list.firstIndex(where: { abs($0.time - time) <= tolerance }) else {
            return false
        }
        list[idx].easing = easing
        setKeyframeList(list, for: property)
        return true
    }
}

public enum KeyframeEvaluator {
    public static func evaluate(_ keyframes: [Keyframe<Double>], at localTime: Double, fallback: Double) -> Double {
        guard !keyframes.isEmpty else { return fallback }
        let sorted = keyframes.sorted { $0.time < $1.time }
        if localTime <= sorted[0].time { return sorted[0].value }
        if localTime >= sorted[sorted.count - 1].time { return sorted[sorted.count - 1].value }

        for i in 0..<(sorted.count - 1) {
            let a = sorted[i]
            let b = sorted[i + 1]
            if localTime >= a.time && localTime <= b.time {
                let span = max(0.0001, b.time - a.time)
                let rawProgress = (localTime - a.time) / span
                let eased = a.easing.evaluate(progress: rawProgress)
                return a.value + (b.value - a.value) * eased
            }
        }
        return fallback
    }

    public static func upsert(
        value: Double,
        at time: Double,
        easing: EasingCurve = EasingCurve(),
        in keyframes: inout [Keyframe<Double>],
        tolerance: Double = 0.04
    ) {
        let clampedTime = max(0, time)
        if let idx = keyframes.firstIndex(where: { abs($0.time - clampedTime) <= tolerance }) {
            keyframes[idx].value = value
            keyframes[idx].easing = easing
        } else {
            keyframes.append(Keyframe(time: clampedTime, value: value, easing: easing))
            keyframes.sort { $0.time < $1.time }
        }
    }

    public static func remove(near time: Double, in keyframes: inout [Keyframe<Double>], tolerance: Double = 0.04) {
        keyframes.removeAll { abs($0.time - time) <= tolerance }
    }

    public static func hasKeyframe(near time: Double, in keyframes: [Keyframe<Double>], tolerance: Double = 0.04) -> Bool {
        keyframes.contains { abs($0.time - time) <= tolerance }
    }

    @discardableResult
    public static func moveKeyframe(
        from oldTime: Double,
        to newTime: Double,
        in keyframes: inout [Keyframe<Double>],
        tolerance: Double = 0.04
    ) -> Bool {
        guard let idx = keyframes.firstIndex(where: { abs($0.time - oldTime) <= tolerance }) else {
            return false
        }
        keyframes[idx].time = max(0, newTime)
        keyframes.sort { $0.time < $1.time }
        return true
    }
}

public enum SpeedRampPreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case constant
    case slowMoDip
    case rampUp
    case bulletTime

    public var id: String { rawValue }
}

public enum ClipSpeedMath {
    /// Integrates variable speed curve `v(t)` from `0` to `localTime` via trapezoidal rule to compute source asset time.
    public static func sourceTime(
        forLocalTime localTime: Double,
        baseSpeed: Double,
        speedRamp: [Keyframe<Double>],
        steps: Int = 32
    ) -> Double {
        let tEnd = max(0, localTime)
        let clampedBase = max(0.1, baseSpeed)
        guard !speedRamp.isEmpty else {
            return tEnd * clampedBase
        }
        let n = max(4, steps)
        let dt = tEnd / Double(n)
        var acc = 0.0
        var prevSpeed = max(0.1, KeyframeEvaluator.evaluate(speedRamp, at: 0, fallback: clampedBase))
        for i in 1...n {
            let t = Double(i) * dt
            let curSpeed = max(0.1, KeyframeEvaluator.evaluate(speedRamp, at: t, fallback: clampedBase))
            acc += 0.5 * (prevSpeed + curSpeed) * dt
            prevSpeed = curSpeed
        }
        return acc
    }

    public static func presetRamp(kind: SpeedRampPreset, duration: Double) -> [Keyframe<Double>] {
        let d = max(0.5, duration)
        switch kind {
        case .constant:
            return []
        case .slowMoDip:
            return [
                Keyframe(time: 0.0, value: 1.6, easing: EasingCurve(preset: .easeInOut)),
                Keyframe(time: d * 0.35, value: 0.35, easing: EasingCurve(preset: .easeInOut)),
                Keyframe(time: d * 0.65, value: 0.35, easing: EasingCurve(preset: .easeInOut)),
                Keyframe(time: d, value: 1.6, easing: EasingCurve(preset: .linear))
            ]
        case .rampUp:
            return [
                Keyframe(time: 0.0, value: 0.4, easing: EasingCurve(preset: .easeIn)),
                Keyframe(time: d, value: 2.2, easing: EasingCurve(preset: .linear))
            ]
        case .bulletTime:
            return [
                Keyframe(time: 0.0, value: 2.5, easing: EasingCurve(preset: .easeOut)),
                Keyframe(time: d * 0.25, value: 0.25, easing: EasingCurve(preset: .hold)),
                Keyframe(time: d * 0.75, value: 0.25, easing: EasingCurve(preset: .easeIn)),
                Keyframe(time: d, value: 2.5, easing: EasingCurve(preset: .linear))
            ]
        }
    }
}
