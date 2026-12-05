import Combine
import Foundation

struct CustomVocabulary: Sendable {
    static let maximumTerms = 100

    let terms: [String]
    private let preferredSpellings: [String]
    private let pattern: NSRegularExpression?

    init(terms: [String]) {
        self.terms = terms
        // Prefer the longer phrase when it starts with another dictionary entry.
        preferredSpellings = terms.sorted { $0.utf16.count > $1.utf16.count }
        let alternatives = preferredSpellings.map { term in
            "(" + NSRegularExpression.escapedPattern(for: term) + ")"
        }
        let wordCharacters = #"[\p{L}\p{M}\p{N}\p{Pc}]"#
        pattern = alternatives.isEmpty ? nil : try? NSRegularExpression(
            pattern: "(?<!\(wordCharacters))(?:\(alternatives.joined(separator: "|")))(?!\(wordCharacters))",
            options: .caseInsensitive
        )
    }

    func applyingPreferredSpellings(to text: String) -> String {
        guard let pattern else { return text }
        let matches = pattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard !matches.isEmpty else { return text }
        let output = NSMutableString(string: text)
        for match in matches.reversed() {
            if let index = preferredSpellings.indices.first(where: { match.range(at: $0 + 1).location != NSNotFound }) {
                output.replaceCharacters(in: match.range, with: preferredSpellings[index])
            }
        }
        return output as String
    }

    static func readTerms(from url: URL) throws -> [String] {
        let hasScopedAccess = url.startAccessingSecurityScopedResource()
        defer { if hasScopedAccess { url.stopAccessingSecurityScopedResource() } }

        var encoding = String.Encoding.utf8
        let text = try String(contentsOf: url, usedEncoding: &encoding)
        return text.drop(while: { $0 == "\u{FEFF}" })
            .split(whereSeparator: \.isNewline)
            .map(String.init)
    }

    fileprivate static func normalize(_ input: String) -> String {
        input.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

@MainActor
final class CustomVocabularyStore: ObservableObject {
    private static let key = "customVocabulary"
    private let defaults: UserDefaults
    @Published private(set) var vocabulary: CustomVocabulary

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        vocabulary = CustomVocabulary(terms: defaults.stringArray(forKey: Self.key) ?? [])
    }

    enum ValidationError: LocalizedError {
        case empty, duplicate, full

        var errorDescription: String? {
            switch self {
            case .empty: "Enter a word or short phrase."
            case .duplicate: "That term is already in your vocabulary."
            case .full: "Custom Vocabulary can hold up to \(CustomVocabulary.maximumTerms) terms."
            }
        }
    }

    func save(_ input: String, replacing previous: String?) throws {
        let term = CustomVocabulary.normalize(input)
        guard !term.isEmpty else { throw ValidationError.empty }
        var terms = vocabulary.terms
        let index = previous.flatMap { terms.firstIndex(of: $0) }
        let duplicate = terms.indices.contains { $0 != index && terms[$0].caseInsensitiveCompare(term) == .orderedSame }
        guard !duplicate else { throw ValidationError.duplicate }
        if let index {
            terms[index] = term
        } else {
            guard terms.count < CustomVocabulary.maximumTerms else { throw ValidationError.full }
            terms.append(term)
        }
        persist(terms)
    }

    func remove(_ term: String) {
        persist(vocabulary.terms.filter { $0 != term })
    }

    struct ImportResult {
        let addedCount: Int
        let skippedDueToLimit: Bool
    }

    func importTerms(_ incoming: [String]) -> ImportResult {
        var terms = vocabulary.terms
        var skippedDueToLimit = false
        for line in incoming {
            let term = CustomVocabulary.normalize(line)
            guard !term.isEmpty, !terms.contains(where: { $0.caseInsensitiveCompare(term) == .orderedSame })
            else { continue }
            guard terms.count < CustomVocabulary.maximumTerms else {
                skippedDueToLimit = true
                break
            }
            terms.append(term)
        }
        let addedCount = terms.count - vocabulary.terms.count
        if addedCount > 0 { persist(terms) }
        return ImportResult(addedCount: addedCount, skippedDueToLimit: skippedDueToLimit)
    }

    private func persist(_ terms: [String]) {
        defaults.set(terms, forKey: Self.key)
        vocabulary = CustomVocabulary(terms: terms)
    }
}
