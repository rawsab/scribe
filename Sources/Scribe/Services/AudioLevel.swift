import Foundation
import Synchronization

struct AudioLevelProcessor {
    private(set) var smoothed: Float = 0
    private var peak: Float = 0

    static func normalized(rms: Float) -> Float {
        guard rms.isFinite else { return 0 }
        let decibels = 20 * log10(max(rms, 0.000_001))
        return min(1, max(0, (decibels + 49) / 34))
    }

    mutating func update(rms: Float, duration: Float) -> Float {
        let level = Self.normalized(rms: rms)
        let timeConstant: Float = level > smoothed ? 0.018 : 0.090
        let coefficient = 1 - exp(-duration / timeConstant)
        smoothed += (level - smoothed) * coefficient
        peak = max(peak, smoothed)
        return smoothed
    }

    var heardSpeech: Bool { peak >= 0.14 }
}

final class AudioLevel: Sendable {
    private let value = Atomic<Float>(0)
    private let heardSpeechFlag = Atomic<Bool>(false)
    var current: Float { value.load(ordering: .relaxed) }
    var heardSpeech: Bool { heardSpeechFlag.load(ordering: .relaxed) }

    func publish(_ level: Float, heardSpeech: Bool) {
        value.store(level, ordering: .relaxed)
        if heardSpeech { heardSpeechFlag.store(true, ordering: .relaxed) }
    }
}
