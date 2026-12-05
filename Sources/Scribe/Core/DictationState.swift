import Foundation

enum DictationState: Equatable {
    case idle
    case recording
    case processingForInsertion
    case processingForReview
    case reviewing
    case inserting
    case error
}

enum DictationEvent {
    case activate, finishAndInsert, finishAndReview, finalized, insert, failed, retry, cancel, inserted
}

struct DictationSession {
    private(set) var state = DictationState.idle
    private(set) var id: UUID?

    @discardableResult
    mutating func advance(_ event: DictationEvent, for sessionID: UUID? = nil) -> Bool {
        if let sessionID, sessionID != id { return false }
        switch (state, event) {
        case (.idle, .activate):
            id = UUID()
            state = .recording
        case (.recording, .finishAndInsert): state = .processingForInsertion
        case (.recording, .finishAndReview): state = .processingForReview
        case (.processingForInsertion, .finalized), (.reviewing, .insert): state = .inserting
        case (.processingForReview, .finalized), (.error, .retry): state = .reviewing
        case (.recording, .failed), (.processingForInsertion, .failed), (.processingForReview, .failed),
             (.reviewing, .failed), (.inserting, .failed):
            state = .error
        case (.inserting, .inserted):
            state = .idle
            id = nil
        case (.idle, .cancel): return false
        case (_, .cancel):
            state = .idle
            id = nil
        default: return false
        }
        return true
    }
}

enum Transcript {
    private static let stutterPattern = try? NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}_-])([\p{L}]+)[-‐]\h+(?=([\p{L}]+))"#
    )

    static func containsText(_ value: String) -> Bool {
        !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func removingStutterFragments(from text: String) -> String {
        let source = text as NSString
        let matches = stutterPattern?.matches(in: text, range: NSRange(location: 0, length: source.length)) ?? []
        let cleaned = NSMutableString(string: text)
        for match in matches.reversed() {
            let fragment = source.substring(with: match.range(at: 1)).lowercased()
            let word = source.substring(with: match.range(at: 2)).lowercased()
            if fragment == word || (fragment.count <= 3 && word.hasPrefix(fragment)) {
                cleaned.deleteCharacters(in: match.range)
            }
        }
        return cleaned as String
    }
}
