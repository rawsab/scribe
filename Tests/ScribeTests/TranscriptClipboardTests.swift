import AppKit
import XCTest
@testable import Scribe

final class TranscriptClipboardTests: XCTestCase {
    @MainActor
    func testWritingFinalTextToAnIsolatedPasteboard() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        XCTAssertEqual(TranscriptClipboard.copy("A first line.\nA second line.", to: board), board.changeCount)
        XCTAssertEqual(board.string(forType: .string), "A first line.\nA second line.")
        XCTAssertNil(TranscriptClipboard.copy("  ", to: board))
        XCTAssertEqual(board.string(forType: .string), "A first line.\nA second line.")
    }
}
