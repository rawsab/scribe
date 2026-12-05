import Foundation

struct LegacyTranscript {
    struct Phrase: Sendable {
        let text: String
        let audioRange: Range<TimeInterval>?
    }

    private var phrases: [Phrase] = []

    var text: String { phrases.map(\.text).joined(separator: " ") }

    func preview(with hypothesis: String) -> String {
        let partial = hypothesis.trimmingCharacters(in: .whitespacesAndNewlines)
        let completed = text
        if completed.isEmpty || partial.hasPrefix(completed + " ") { return partial }
        if partial.isEmpty || partial == completed || partial == phrases.last?.text { return completed }
        return completed + " " + partial
    }

    mutating func append(_ result: Phrase) {
        let text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        if let range = result.audioRange {
            // Revised timings can shift a little between callbacks. A result
            // covering the same audio or a larger span supersedes earlier text.
            let timeTolerance = 0.1
            phrases.removeAll { phrase in
                guard let earlier = phrase.audioRange else { return false }
                return earlier.lowerBound >= range.lowerBound - timeTolerance &&
                    earlier.upperBound <= range.upperBound + timeTolerance
            }
            let index = phrases.firstIndex { ($0.audioRange?.lowerBound ?? .infinity) > range.lowerBound }
            phrases.insert(Phrase(text: text, audioRange: range), at: index ?? phrases.endIndex)
        } else {
            // A final callback can omit timings. Coalesce an exact cumulative
            // result or a repeat of the last phrase when audio identity is unavailable.
            let assembled = self.text
            if !assembled.isEmpty, text == assembled || text.hasPrefix(assembled + " ") {
                phrases = [Phrase(text: text, audioRange: nil)]
            } else if text != phrases.last?.text {
                phrases.append(Phrase(text: text, audioRange: nil))
            }
        }
    }
}
