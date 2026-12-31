import Foundation
import XCTest
import HangulKeyboardCore

final class KeyboardUXLogicTests: XCTestCase {
    private let baseDate = Date(timeIntervalSinceReferenceDate: 1_000_000)

    func testDoubleSpacePeriodEligibleCases() {
        XCTAssertTrue(DoubleSpacePeriod.shouldReplace(
            contextBeforeInput: "hello ",
            lastSpaceTap: baseDate,
            now: baseDate.addingTimeInterval(0.2),
            lastSpaceWasPlainInsertion: true
        ))
        XCTAssertTrue(DoubleSpacePeriod.shouldReplace(
            contextBeforeInput: "안녕 ",
            lastSpaceTap: baseDate,
            now: baseDate.addingTimeInterval(0.1),
            lastSpaceWasPlainInsertion: true
        ))
        XCTAssertTrue(DoubleSpacePeriod.shouldReplace(
            contextBeforeInput: "hello ",
            lastSpaceTap: baseDate,
            now: baseDate.addingTimeInterval(0.35),
            lastSpaceWasPlainInsertion: true
        ))
    }

    func testDoubleSpacePeriodIneligibleCases() {
        let now = baseDate.addingTimeInterval(0.1)
        let ineligibleContexts: [String?] = [
            nil,
            "",
            " ",
            "hello",
            "hello  ",
            ". ",
            "hello. ",
            "a, ",
            "a; ",
            "a: ",
            "a? ",
            "a! ",
            "a… ",
            "a。 ",
            "hello\t"
        ]

        for context in ineligibleContexts {
            XCTAssertFalse(
                DoubleSpacePeriod.shouldReplace(
                    contextBeforeInput: context,
                    lastSpaceTap: baseDate,
                    now: now,
                    lastSpaceWasPlainInsertion: true
                ),
                "Expected ineligible context: \(context ?? "nil")"
            )
        }

        XCTAssertFalse(DoubleSpacePeriod.shouldReplace(
            contextBeforeInput: "hello ",
            lastSpaceTap: baseDate,
            now: baseDate.addingTimeInterval(0.351),
            lastSpaceWasPlainInsertion: true
        ))
        XCTAssertFalse(DoubleSpacePeriod.shouldReplace(
            contextBeforeInput: "hello ",
            lastSpaceTap: nil,
            now: now,
            lastSpaceWasPlainInsertion: true
        ))
        XCTAssertFalse(DoubleSpacePeriod.shouldReplace(
            contextBeforeInput: "hello ",
            lastSpaceTap: baseDate,
            now: now,
            lastSpaceWasPlainInsertion: false
        ))
        XCTAssertFalse(DoubleSpacePeriod.shouldReplace(
            contextBeforeInput: "hello ",
            lastSpaceTap: baseDate,
            now: baseDate.addingTimeInterval(-0.01),
            lastSpaceWasPlainInsertion: true
        ))
    }

    func testCursorTrackpadAccumulatesRemainder() {
        var trackpad = CursorTrackpad()
        XCTAssertEqual(trackpad.consume(translationX: 6), 0)
        XCTAssertEqual(trackpad.consume(translationX: 6), 1)
        XCTAssertEqual(trackpad.consume(translationX: 10), 1)
        XCTAssertEqual(trackpad.consume(translationX: 0), 0)
    }

    func testCursorTrackpadThresholdAndNegativeMovement() {
        var trackpad = CursorTrackpad()
        XCTAssertEqual(trackpad.consume(translationX: 10), 0)
        XCTAssertEqual(trackpad.consume(translationX: 1), 1)
        XCTAssertEqual(trackpad.consume(translationX: -5), 0)
        XCTAssertEqual(trackpad.consume(translationX: -6), -1)
        XCTAssertEqual(trackpad.consume(translationX: -22), -2)

        trackpad.reset()
        XCTAssertEqual(trackpad.consume(translationX: 21.9), 1)
    }

    func testCursorTrackpadCustomStepSize() {
        var trackpad = CursorTrackpad(stepSize: 20)
        XCTAssertEqual(trackpad.consume(translationX: 19), 0)
        XCTAssertEqual(trackpad.consume(translationX: 1), 1)
    }

    func testBackwardDeletionWordDeleteCount() {
        XCTAssertEqual(BackwardDeletion.wordDeleteCount(contextBeforeInput: nil), 0)
        XCTAssertEqual(BackwardDeletion.wordDeleteCount(contextBeforeInput: ""), 0)
        XCTAssertEqual(BackwardDeletion.wordDeleteCount(contextBeforeInput: "hello"), 5)
        XCTAssertEqual(BackwardDeletion.wordDeleteCount(contextBeforeInput: "hello world"), 5)
        XCTAssertEqual(BackwardDeletion.wordDeleteCount(contextBeforeInput: "hello world   "), 8)
        XCTAssertEqual(BackwardDeletion.wordDeleteCount(contextBeforeInput: "hello   "), 8)
        XCTAssertEqual(BackwardDeletion.wordDeleteCount(contextBeforeInput: "   "), 3)
        XCTAssertEqual(BackwardDeletion.wordDeleteCount(contextBeforeInput: "안녕하세요 세계"), 2)
        XCTAssertEqual(BackwardDeletion.wordDeleteCount(contextBeforeInput: "안녕하세요\n"), 6)
        XCTAssertEqual(BackwardDeletion.wordDeleteCount(contextBeforeInput: "x 👨‍👩‍👧‍👦 "), 2)
    }

    func testAutoCapitalizationNone() {
        XCTAssertFalse(AutoCapitalization.shouldCapitalize(contextBeforeInput: nil, mode: .none))
        XCTAssertFalse(AutoCapitalization.shouldCapitalize(contextBeforeInput: "", mode: .none))
        XCTAssertFalse(AutoCapitalization.shouldCapitalize(contextBeforeInput: "hello. ", mode: .none))
    }

    func testAutoCapitalizationAllCharacters() {
        XCTAssertTrue(AutoCapitalization.shouldCapitalize(contextBeforeInput: nil, mode: .allCharacters))
        XCTAssertTrue(AutoCapitalization.shouldCapitalize(contextBeforeInput: "", mode: .allCharacters))
        XCTAssertTrue(AutoCapitalization.shouldCapitalize(contextBeforeInput: "hello", mode: .allCharacters))
        XCTAssertTrue(AutoCapitalization.shouldCapitalize(contextBeforeInput: "hello ", mode: .allCharacters))
    }

    func testAutoCapitalizationWords() {
        XCTAssertTrue(AutoCapitalization.shouldCapitalize(contextBeforeInput: nil, mode: .words))
        XCTAssertTrue(AutoCapitalization.shouldCapitalize(contextBeforeInput: "", mode: .words))
        XCTAssertTrue(AutoCapitalization.shouldCapitalize(contextBeforeInput: "hello ", mode: .words))
        XCTAssertTrue(AutoCapitalization.shouldCapitalize(contextBeforeInput: "hello\n", mode: .words))
        XCTAssertTrue(AutoCapitalization.shouldCapitalize(contextBeforeInput: "   ", mode: .words))
        XCTAssertFalse(AutoCapitalization.shouldCapitalize(contextBeforeInput: "hello", mode: .words))
        XCTAssertFalse(AutoCapitalization.shouldCapitalize(contextBeforeInput: "hello.", mode: .words))
    }

    func testAutoCapitalizationSentences() {
        XCTAssertTrue(AutoCapitalization.shouldCapitalize(contextBeforeInput: nil, mode: .sentences))
        XCTAssertTrue(AutoCapitalization.shouldCapitalize(contextBeforeInput: "", mode: .sentences))
        XCTAssertTrue(AutoCapitalization.shouldCapitalize(contextBeforeInput: "hello. ", mode: .sentences))
        XCTAssertTrue(AutoCapitalization.shouldCapitalize(contextBeforeInput: "hello? ", mode: .sentences))
        XCTAssertTrue(AutoCapitalization.shouldCapitalize(contextBeforeInput: "hello!  ", mode: .sentences))
        XCTAssertTrue(AutoCapitalization.shouldCapitalize(contextBeforeInput: "hello.\n", mode: .sentences))
        XCTAssertTrue(AutoCapitalization.shouldCapitalize(contextBeforeInput: "\n", mode: .sentences))
        XCTAssertTrue(AutoCapitalization.shouldCapitalize(contextBeforeInput: "   ", mode: .sentences))
        XCTAssertTrue(AutoCapitalization.shouldCapitalize(contextBeforeInput: "hello. \n", mode: .sentences))

        XCTAssertFalse(AutoCapitalization.shouldCapitalize(contextBeforeInput: "hello", mode: .sentences))
        XCTAssertFalse(AutoCapitalization.shouldCapitalize(contextBeforeInput: "hello.", mode: .sentences))
        XCTAssertFalse(AutoCapitalization.shouldCapitalize(contextBeforeInput: "hello ", mode: .sentences))
        XCTAssertFalse(AutoCapitalization.shouldCapitalize(contextBeforeInput: "hello, ", mode: .sentences))
    }

    func testShiftBehaviorTransitions() {
        let first = ShiftBehavior.nextState(
            current: .off,
            lastShiftTap: nil,
            now: baseDate
        )
        XCTAssertEqual(first.state, .once)
        XCTAssertEqual(first.lastShiftTap, baseDate)

        let locked = ShiftBehavior.nextState(
            current: .once,
            lastShiftTap: baseDate,
            now: baseDate.addingTimeInterval(0.35)
        )
        XCTAssertEqual(locked.state, .locked)
        XCTAssertNil(locked.lastShiftTap)

        let turnedOff = ShiftBehavior.nextState(
            current: .once,
            lastShiftTap: baseDate,
            now: baseDate.addingTimeInterval(0.351)
        )
        XCTAssertEqual(turnedOff.state, .off)
        XCTAssertNil(turnedOff.lastShiftTap)

        let noPreviousTap = ShiftBehavior.nextState(
            current: .once,
            lastShiftTap: nil,
            now: baseDate
        )
        XCTAssertEqual(noPreviousTap.state, .off)
        XCTAssertNil(noPreviousTap.lastShiftTap)

        let unlocked = ShiftBehavior.nextState(
            current: .locked,
            lastShiftTap: baseDate,
            now: baseDate
        )
        XCTAssertEqual(unlocked.state, .off)
        XCTAssertNil(unlocked.lastShiftTap)
    }
    func testKeyCommitPolicy() {
        XCTAssertEqual(KeyCommitPolicy.commitPhase(for: .character), .down)
        XCTAssertEqual(KeyCommitPolicy.commitPhase(for: .shift), .down)
        XCTAssertEqual(KeyCommitPolicy.commitPhase(for: .backspace), .down)
        XCTAssertEqual(KeyCommitPolicy.commitPhase(for: .modeSwitch), .up)
        XCTAssertEqual(KeyCommitPolicy.commitPhase(for: .globe), .up)
        XCTAssertEqual(KeyCommitPolicy.commitPhase(for: .space), .up)
        XCTAssertEqual(KeyCommitPolicy.commitPhase(for: .returnKey), .up)
    }

    func testDoubleSpacePeriodLongContext() {
        let longBody = String(repeating: "가", count: 10_000)
        let now = baseDate.addingTimeInterval(0.1)

        XCTAssertTrue(DoubleSpacePeriod.shouldReplace(
            contextBeforeInput: longBody + " ",
            lastSpaceTap: baseDate,
            now: now,
            lastSpaceWasPlainInsertion: true
        ))
        XCTAssertFalse(DoubleSpacePeriod.shouldReplace(
            contextBeforeInput: longBody + "  ",
            lastSpaceTap: baseDate,
            now: now,
            lastSpaceWasPlainInsertion: true
        ))
        XCTAssertFalse(DoubleSpacePeriod.shouldReplace(
            contextBeforeInput: longBody + ". ",
            lastSpaceTap: baseDate,
            now: now,
            lastSpaceWasPlainInsertion: true
        ))
    }

    func testAutoCapitalizationSentencesLongContext() {
        let longBody = String(repeating: "a", count: 10_000)

        XCTAssertTrue(AutoCapitalization.shouldCapitalize(
            contextBeforeInput: longBody + ". ",
            mode: .sentences
        ))
        XCTAssertTrue(AutoCapitalization.shouldCapitalize(
            contextBeforeInput: longBody + ".\n",
            mode: .sentences
        ))
        XCTAssertTrue(AutoCapitalization.shouldCapitalize(
            contextBeforeInput: String(repeating: "\n", count: 10_000),
            mode: .sentences
        ))
        XCTAssertFalse(AutoCapitalization.shouldCapitalize(
            contextBeforeInput: longBody + " ",
            mode: .sentences
        ))
        XCTAssertFalse(AutoCapitalization.shouldCapitalize(
            contextBeforeInput: longBody + ".",
            mode: .sentences
        ))
    }
}
