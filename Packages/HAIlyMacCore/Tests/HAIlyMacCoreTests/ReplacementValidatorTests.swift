import Foundation
import XCTest
import HAIlyMacCore

final class ReplacementValidatorTests: XCTestCase {
    private func target(
        text: String,
        range: UTF16Range,
        caret: Int,
        isSelection: Bool = false
    ) -> ExtractionTarget {
        ExtractionTarget(
            text: text,
            replaceRange: range,
            caret: caret,
            isSelection: isSelection
        )
    }

    func testValidReplacementPlanUsesDeltaForRestoreCaret() {
        let value = "안녕하세요. "
        let snapshot = makeSnapshot(value: value)
        let original = target(
            text: "안녕하세요.",
            range: UTF16Range(location: 0, length: 6),
            caret: 7
        )
        let validator = ReplacementValidator()

        let plan = try? validator.validate(
            original: original,
            at: snapshot,
            now: snapshot,
            replacement: "안녕하세요!"
        ).get()

        XCTAssertEqual(plan?.range, UTF16Range(location: 0, length: 6))
        XCTAssertEqual(plan?.restoreCaret, 7)
    }

    func testAllowsFurtherTypingAfterTargetAndShiftsCaret() {
        let at = makeSnapshot(value: "Hi. 안녕하세요. ")
        let original = target(
            text: "안녕하세요.",
            range: UTF16Range(location: 4, length: 6),
            caret: 11
        )
        let now = makeSnapshot(value: "Hi. 안녕하세요. 더")
        let validator = ReplacementValidator()

        let plan = try? validator.validate(
            original: original,
            at: at,
            now: now,
            replacement: "안녕!"
        ).get()

        XCTAssertEqual(plan?.range, UTF16Range(location: 4, length: 6))
        XCTAssertEqual(plan?.restoreCaret, now.caret - 3)
    }

    func testStrictCaretRejectsFurtherTyping() {
        let at = makeSnapshot(value: "Hi. 안녕하세요. ")
        let original = target(
            text: "안녕하세요.",
            range: UTF16Range(location: 4, length: 6),
            caret: 11
        )
        let now = makeSnapshot(value: "Hi. 안녕하세요. 더")
        let strict = ReplacementValidator(strictCaret: true)

        XCTAssertEqual(
            strict.validate(
                original: original,
                at: at,
                now: now,
                replacement: "안녕하세요!"
            ),
            .failure(.caretMovedBefore)
        )

        let plan = try? strict.validate(
            original: original,
            at: at,
            now: at,
            replacement: "안녕하세요!"
        ).get()
        XCTAssertEqual(plan?.restoreCaret, 11)
    }

    func testFocusChangesAreRejected() {
        let at = makeSnapshot(
            value: "안녕하세요. ",
            bundleID: "com.example.Editor",
            pid: 10,
            elementToken: 20
        )
        let original = target(
            text: "안녕하세요.",
            range: UTF16Range(location: 0, length: 6),
            caret: 7
        )
        let validator = ReplacementValidator()

        let differentBundle = makeSnapshot(
            value: "안녕하세요. ",
            bundleID: "com.example.Other",
            pid: 10,
            elementToken: 20
        )
        XCTAssertEqual(
            validator.validate(
                original: original,
                at: at,
                now: differentBundle,
                replacement: "x"
            ),
            .failure(.focusChanged)
        )

        let differentPID = makeSnapshot(
            value: "안녕하세요. ",
            bundleID: "com.example.Editor",
            pid: 11,
            elementToken: 20
        )
        XCTAssertEqual(
            validator.validate(
                original: original,
                at: at,
                now: differentPID,
                replacement: "x"
            ),
            .failure(.focusChanged)
        )

        let differentToken = makeSnapshot(
            value: "안녕하세요. ",
            bundleID: "com.example.Editor",
            pid: 10,
            elementToken: 21
        )
        XCTAssertEqual(
            validator.validate(
                original: original,
                at: at,
                now: differentToken,
                replacement: "x"
            ),
            .failure(.focusChanged)
        )
    }

    func testTargetTextChangeIsRejected() {
        let at = makeSnapshot(value: "Hi. 안녕하세요. ")
        let original = target(
            text: "안녕하세요.",
            range: UTF16Range(location: 4, length: 6),
            caret: 11
        )
        let now = makeSnapshot(value: "Hi. 안녕하세여. ")
        let validator = ReplacementValidator()

        XCTAssertEqual(
            validator.validate(
                original: original,
                at: at,
                now: now,
                replacement: "안녕하세요!"
            ),
            .failure(.targetTextChanged)
        )
    }

    func testEditBeforeTargetIsRejected() {
        let at = makeSnapshot(value: "Hi. 안녕하세요. ")
        let original = target(
            text: "안녕하세요.",
            range: UTF16Range(location: 4, length: 6),
            caret: 11
        )
        let now = makeSnapshot(value: "Yo. 안녕하세요. ")
        let validator = ReplacementValidator()

        XCTAssertEqual(
            validator.validate(
                original: original,
                at: at,
                now: now,
                replacement: "안녕하세요!"
            ),
            .failure(.editedBeforeTarget)
        )
    }

    func testDeletionBeforeTargetIsRejected() {
        let at = makeSnapshot(value: "Hi. 안녕하세요. ")
        let original = target(
            text: "안녕하세요.",
            range: UTF16Range(location: 4, length: 6),
            caret: 11
        )
        let now = makeSnapshot(value: "H. 안녕하세요. ")
        let validator = ReplacementValidator()

        XCTAssertEqual(
            validator.validate(
                original: original,
                at: at,
                now: now,
                replacement: "안녕하세요!"
            ),
            .failure(.editedBeforeTarget)
        )
    }

    func testCaretBeforeRangeEndIsRejected() {
        let at = makeSnapshot(value: "Hi. 안녕하세요. ")
        let original = target(
            text: "안녕하세요.",
            range: UTF16Range(location: 4, length: 6),
            caret: 11
        )
        let now = makeSnapshot(value: "Hi. 안녕하세요. ", selectionLocation: 6)
        let validator = ReplacementValidator()

        XCTAssertEqual(
            validator.validate(
                original: original,
                at: at,
                now: now,
                replacement: "안녕하세요!"
            ),
            .failure(.caretMovedBefore)
        )
    }

    func testEmojiReplacementChangesRestoreCaretByUTF16Delta() {
        let at = makeSnapshot(value: "안녕하세요. ")
        let original = target(
            text: "안녕하세요.",
            range: UTF16Range(location: 0, length: 6),
            caret: 7
        )
        let validator = ReplacementValidator()

        let plan = try? validator.validate(
            original: original,
            at: at,
            now: at,
            replacement: "😀"
        ).get()

        XCTAssertEqual(plan?.restoreCaret, 3)
    }

    func testTargetOutOfBoundsIsRejected() {
        let at = makeSnapshot(value: "안녕하세요. ")
        let original = target(
            text: "안녕하세요.",
            range: UTF16Range(location: 0, length: 6),
            caret: 7
        )
        let now = makeSnapshot(value: "abc")
        let validator = ReplacementValidator()

        XCTAssertEqual(
            validator.validate(
                original: original,
                at: at,
                now: now,
                replacement: "x"
            ),
            .failure(.targetTextChanged)
        )
    }

    func testManualSelectionReplacementIsValid() {
        let value = "앞 틀린 문장이에요. 뒤"
        let range = UTF16Range(location: 2, length: 9)
        let at = makeSnapshot(
            value: value,
            selectionLocation: range.location,
            selectionLength: range.length
        )
        let original = target(
            text: "틀린 문장이에요.",
            range: range,
            caret: range.end,
            isSelection: true
        )
        let validator = ReplacementValidator()

        let plan = try? validator.validate(
            original: original,
            at: at,
            now: at,
            replacement: "고친 문장이에요."
        ).get()

        XCTAssertEqual(plan?.range, range)
        XCTAssertEqual(
            plan?.restoreCaret,
            range.end + ("고친 문장이에요.".utf16.count - range.length)
        )
    }

    func testMarkedTextIsRejectedAsComposing() {
        let at = makeSnapshot(value: "Hi. 안녕하세요. ")
        let original = target(
            text: "안녕하세요.",
            range: UTF16Range(location: 4, length: 6),
            caret: 11
        )
        let now = makeSnapshot(
            value: "Hi. 안녕하세요. ",
            markedRange: UTF16Range(location: 9, length: 1)
        )
        let validator = ReplacementValidator()

        XCTAssertEqual(
            validator.validate(
                original: original,
                at: at,
                now: now,
                replacement: "안녕하세요!"
            ),
            .failure(.composing)
        )
    }

    func testRestoreSelectionMatchesCaretMathWithTrailingSelection() {
        let at = makeSnapshot(value: "Hi. 안녕하세요. ")
        let original = target(
            text: "안녕하세요.",
            range: UTF16Range(location: 4, length: 6),
            caret: 11
        )
        let now = makeSnapshot(
            value: "Hi. 안녕하세요. 더보기",
            selectionLocation: 12,
            selectionLength: 2
        )
        let replacement = "안녕!"
        let validator = ReplacementValidator()
        let plan = try? validator.validate(
            original: original,
            at: at,
            now: now,
            replacement: replacement
        ).get()

        let expected = CaretMath.shift(
            now.selection,
            replacing: original.replaceRange,
            newLength: replacement.utf16.count
        )
        XCTAssertEqual(plan?.restoreSelection, expected)
        XCTAssertEqual(plan?.restoreSelection, UTF16Range(location: 9, length: 2))
        XCTAssertEqual(plan?.restoreCaret, 11)
    }

    func testTrailingSelectionMovesWithTypedText() {
        let at = makeSnapshot(value: "Hi. 안녕하세요. ")
        let original = target(
            text: "안녕하세요.",
            range: UTF16Range(location: 4, length: 6),
            caret: 11
        )
        let now = makeSnapshot(
            value: "Hi. 안녕하세요. 더보기",
            selectionLocation: 13,
            selectionLength: 1
        )
        let validator = ReplacementValidator()
        let plan = try? validator.validate(
            original: original,
            at: at,
            now: now,
            replacement: "안녕하세요!"
        ).get()

        XCTAssertEqual(plan?.restoreSelection, UTF16Range(location: 13, length: 1))
    }
}
