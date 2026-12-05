import XCTest
@testable import Scribe

final class GlobalShortcutTests: XCTestCase {
    func testControlActivationAcceptsEitherPhysicalControlKey() {
        for code: Int64 in [59, 62] {
            var detector = ModifierTapDetector()
            XCTAssertFalse(detector.observeModifier(code: code, flags: .maskControl, at: 1.01, activation: .control))
            XCTAssertFalse(detector.observeModifier(code: code, flags: [], at: 1.11, activation: .control))
            XCTAssertFalse(detector.observeModifier(code: code, flags: .maskControl, at: 1.40, activation: .control))
            XCTAssertTrue(detector.observeModifier(code: code, flags: [], at: 1.50, activation: .control))
        }
    }

    func testSecondPressWithinWindowCanBeReleasedLater() {
        var detector = ModifierTapDetector()
        detector.down(at: 1.00, alone: true)
        XCTAssertFalse(detector.up(at: 1.08))
        detector.down(at: 1.49, alone: true)
        XCTAssertTrue(detector.up(at: 1.65))
    }

    func testLongHoldDoesNotCountAsATap() {
        var detector = ModifierTapDetector()
        detector.down(at: 1.00, alone: true)
        XCTAssertFalse(detector.up(at: 1.08))
        detector.down(at: 1.25, alone: true)
        XCTAssertFalse(detector.up(at: 1.65))
    }

    func testDoubleTapRequiresTwoStandalonePresses() {
        var detector = ModifierTapDetector()
        detector.down(at: 1.00, alone: true)
        XCTAssertFalse(detector.up(at: 1.05))
        detector.down(at: 1.10, alone: false)
        XCTAssertFalse(detector.up(at: 1.15))
        detector.down(at: 1.20, alone: true)
        XCTAssertFalse(detector.up(at: 1.25))
        detector.down(at: 1.30, alone: true)
        XCTAssertTrue(detector.up(at: 1.35))
    }

    func testHandledReturnStaysSwallowedUntilReleaseAfterCancellation() {
        var keys = DictationKeyGate()
        let press = keys.filter(code: 36, down: true, repeated: false, modifiers: .maskShift, state: .recording)
        XCTAssertTrue(press.swallow)
        XCTAssertNotNil(press.action)

        let repeatPress = keys.filter(code: 36, down: true, repeated: true, modifiers: [], state: .idle)
        XCTAssertTrue(repeatPress.swallow)
        XCTAssertNil(repeatPress.action)
        XCTAssertTrue(keys.filter(code: 36, down: false, repeated: false, modifiers: [], state: .idle).swallow)
        XCTAssertFalse(keys.filter(code: 36, down: true, repeated: false, modifiers: [], state: .idle).swallow)
    }

    func testPlainReturnDoesNotTriggerInsertion() {
        var keys = DictationKeyGate()
        let press = keys.filter(code: 36, down: true, repeated: false, modifiers: [], state: .recording)
        XCTAssertFalse(press.swallow)
        XCTAssertNil(press.action)
    }

    func testModifiedReturnPassesThroughDuringActiveSession() {
        var keys = DictationKeyGate()
        let press = keys.filter(code: 36, down: true, repeated: false, modifiers: .maskCommand, state: .reviewing)
        XCTAssertFalse(press.swallow)
        XCTAssertNil(press.action)
    }

    func testShiftReturnInsertsAndRepeatIsSwallowedDuringFinalization() {
        var keys = DictationKeyGate()
        let press = keys.filter(code: 36, down: true, repeated: false, modifiers: .maskShift, state: .recording)
        XCTAssertTrue(press.swallow)
        XCTAssertEqual(press.action, .insert)

        let repeatPress = keys.filter(code: 36, down: true, repeated: true, modifiers: .maskShift,
                                      state: .processingForInsertion)
        XCTAssertTrue(repeatPress.swallow)
        XCTAssertNil(repeatPress.action)
        XCTAssertTrue(keys.filter(code: 36, down: false, repeated: false, modifiers: [],
                                  state: .idle).swallow)
    }
}
