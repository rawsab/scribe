import XCTest
@testable import Scribe

final class DictationStateTests: XCTestCase {
    func testFinalizedRecordingCanInsertWithoutOpeningReview() {
        var session = DictationSession()
        XCTAssertTrue(session.advance(.activate))
        XCTAssertTrue(session.advance(.finishAndInsert))
        XCTAssertFalse(session.advance(.inserted))
        XCTAssertTrue(session.advance(.finalized, for: session.id))
        XCTAssertEqual(session.state, .inserting)
        XCTAssertTrue(session.advance(.inserted, for: session.id))
        XCTAssertEqual(session.state, .idle)
    }

    func testStutterCleanupPreservesWholeWordRepetitionAndHyphenatedWords() {
        XCTAssertEqual(Transcript.removingStutterFragments(from: "I- I- I th- think it's very very clear."),
                       "I think it's very very clear.")
        XCTAssertEqual(Transcript.removingStutterFragments(from: "A well-known fact and one- two."),
                       "A well-known fact and one- two.")
    }

    func testReviewAndInsert() {
        var session = DictationSession()
        XCTAssertFalse(session.advance(.insert))
        XCTAssertTrue(session.advance(.activate))
        XCTAssertFalse(session.advance(.activate))
        XCTAssertTrue(session.advance(.finishAndReview))
        XCTAssertTrue(session.advance(.finalized, for: session.id))
        XCTAssertEqual(session.state, .reviewing)
        XCTAssertTrue(session.advance(.insert))
        XCTAssertTrue(session.advance(.inserted))
        XCTAssertEqual(session.state, .idle)
        XCTAssertNil(session.id)
    }

    func testCancellationRejectsStaleRecognition() {
        var session = DictationSession()
        session.advance(.activate)
        let cancelled = session.id
        session.advance(.finishAndInsert)
        session.advance(.cancel)
        session.advance(.activate)
        session.advance(.finishAndInsert)
        XCTAssertFalse(session.advance(.finalized, for: cancelled))
        XCTAssertTrue(session.advance(.finalized, for: session.id))
        XCTAssertEqual(session.state, .inserting)
    }

    func testEmptySpeech() {
        XCTAssertFalse(Transcript.containsText(" \n\t"))
        XCTAssertTrue(Transcript.containsText("git status"))
    }
}
