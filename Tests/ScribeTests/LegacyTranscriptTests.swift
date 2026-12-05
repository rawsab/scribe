import XCTest
@testable import Scribe

final class LegacyTranscriptTests: XCTestCase {
    func testPreviewIncludesInterimWordsWithoutChangingTheFinalTranscript() {
        var transcript = LegacyTranscript()
        transcript.append(.init(text: "The first sentence.", audioRange: 0.3..<1.8))
        XCTAssertEqual(transcript.preview(with: "The second"), "The first sentence. The second")
        XCTAssertEqual(transcript.preview(with: "The first sentence. The second"), "The first sentence. The second")
        XCTAssertEqual(transcript.text, "The first sentence.")
    }

    func testKeepsEarlierSentencesWhenRecognizerResetsAfterPause() {
        var transcript = LegacyTranscript()
        transcript.append(.init(text: "The first sentence.", audioRange: 0.3..<1.8))
        transcript.append(.init(text: "The second sentence.", audioRange: 4.5..<6.0))
        transcript.append(.init(text: "The final sentence.", audioRange: 8.2..<9.5))
        XCTAssertEqual(transcript.text, "The first sentence. The second sentence. The final sentence.")
    }

    func testEmptyFinalCallbackKeepsCompletedSpeech() {
        var transcript = LegacyTranscript()
        transcript.append(.init(text: "A sentence before the pause.", audioRange: 0.3..<2.5))
        transcript.append(.init(text: " ", audioRange: nil))
        XCTAssertEqual(transcript.text, "A sentence before the pause.")
    }

    func testCumulativeFinalCallbackReplacesOverlappingPhrases() {
        var transcript = LegacyTranscript()
        transcript.append(.init(text: "The old result.", audioRange: 0.2..<1.8))
        transcript.append(.init(text: "The corrected result. One more.", audioRange: 0.25..<4.0))
        XCTAssertEqual(transcript.text, "The corrected result. One more.")
    }

    func testIntentionallyRepeatedSpeechIsRetainedAtDistinctTimes() {
        var transcript = LegacyTranscript()
        transcript.append(.init(text: "Yes.", audioRange: 0.5..<0.9))
        transcript.append(.init(text: "Yes.", audioRange: 3.0..<3.4))
        XCTAssertEqual(transcript.text, "Yes. Yes.")
    }

    func testUntimedCumulativeFinalCallbackDoesNotDuplicateEarlierSpeech() {
        var transcript = LegacyTranscript()
        transcript.append(.init(text: "The first sentence.", audioRange: 0.5..<1.5))
        transcript.append(.init(text: "The first sentence. The second sentence.", audioRange: nil))
        XCTAssertEqual(transcript.text, "The first sentence. The second sentence.")
    }
}
