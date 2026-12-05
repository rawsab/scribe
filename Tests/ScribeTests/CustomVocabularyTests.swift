import XCTest
@testable import Scribe

final class CustomVocabularyTests: XCTestCase {
    func testPreservesSpellingOfWholeTermsAndPrefersLongerPhrases() {
        let vocabulary = CustomVocabulary(terms: ["OPEN", "Open AI", "OpenAI", "C++", "Café"])
        let text = "🙂 open ai, open, openai; c++, café. Reopen openai_tools c++17."
        XCTAssertEqual(
            vocabulary.applyingPreferredSpellings(to: text),
            "🙂 Open AI, OPEN, OpenAI; C++, Café. Reopen openai_tools c++17."
        )
    }

    func testLeavesOtherTextAlone() {
        let text = "  Normal punctuation.\nAnother line!  "
        XCTAssertEqual(CustomVocabulary(terms: []).applyingPreferredSpellings(to: text), text)
        XCTAssertEqual(CustomVocabulary(terms: ["OpenAI"]).applyingPreferredSpellings(to: text), text)
    }

    @MainActor
    func testSavesEditsAndRemovalLocally() throws {
        let suite = "CustomVocabularyTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = CustomVocabularyStore(defaults: defaults)

        try store.save("  OpenAI  ", replacing: nil)
        try store.save("Project   Atlas", replacing: nil)
        XCTAssertThrowsError(try store.save("openai", replacing: nil))
        XCTAssertThrowsError(try store.save(" ", replacing: nil))
        let originalVocabulary = store.vocabulary
        try store.save("OPENAI", replacing: "OpenAI")
        store.remove("Project Atlas")

        XCTAssertEqual(originalVocabulary.terms, ["OpenAI", "Project Atlas"])
        XCTAssertEqual(CustomVocabularyStore(defaults: defaults).vocabulary.terms, ["OPENAI"])
    }

    @MainActor
    func testAllowsEditingWhenTheVocabularyIsFull() throws {
        let suite = "CustomVocabularyTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = CustomVocabularyStore(defaults: defaults)

        for index in 0..<CustomVocabulary.maximumTerms {
            try store.save("Term \(index)", replacing: nil)
        }
        XCTAssertThrowsError(try store.save("Extra term", replacing: nil))
        try store.save("TERM 0", replacing: "Term 0")
        XCTAssertEqual(store.vocabulary.terms.count, CustomVocabulary.maximumTerms)
        XCTAssertEqual(store.vocabulary.terms.first, "TERM 0")
    }

    @MainActor
    func testImportsTextFileWithoutOverwritingExistingTerms() throws {
        let suite = "CustomVocabularyTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(suite).txt")
        defer { try? FileManager.default.removeItem(at: file) }
        let contents = "\u{FEFF}  openai\r\n\t\r\nCaféKit\r\n  Project   Atlas  \r\nCAFÉKIT\r\nSwiftUI"
        try contents.write(to: file, atomically: true, encoding: .utf8)
        let store = CustomVocabularyStore(defaults: defaults)
        try store.save("OpenAI", replacing: nil)

        let result = store.importTerms(try CustomVocabulary.readTerms(from: file))

        XCTAssertEqual(result.addedCount, 3)
        XCTAssertFalse(result.skippedDueToLimit)
        let reloaded = CustomVocabularyStore(defaults: defaults).vocabulary
        XCTAssertEqual(reloaded.terms, ["OpenAI", "CaféKit", "Project Atlas", "SwiftUI"])
        XCTAssertEqual(reloaded.applyingPreferredSpellings(to: "cafékit and swiftui"), "CaféKit and SwiftUI")
    }

    @MainActor
    func testImportFillsRemainingCapacityInFileOrder() throws {
        let suite = "CustomVocabularyTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = CustomVocabularyStore(defaults: defaults)
        let existing = (0..<(CustomVocabulary.maximumTerms - 1)).map { "Term \($0)" }
        _ = store.importTerms(existing)

        let result = store.importTerms(["TERM 0", "First new term", "FIRST NEW TERM", "Second new term"])
        XCTAssertEqual(result.addedCount, 1)
        XCTAssertTrue(result.skippedDueToLimit)
        XCTAssertEqual(store.vocabulary.terms, existing + ["First new term"])
    }
}
