import Foundation
import XCTest
import HangulKeyboardCore
import HAIlyMacCore

final class SentenceExtractionEngineTests: XCTestCase {
    private let engine = SentenceExtractionEngine()

    func testExtractsKoreanSentenceBeforeTrailingSpace() throws {
        let value = "안녕하세요. "
        let target = try engine.extract(
            makeSnapshot(value: value),
            mode: .auto,
            translate: false
        ).get()

        XCTAssertEqual(target.text, "안녕하세요.")
        XCTAssertEqual(target.replaceRange, UTF16Range(location: 0, length: 6))
        XCTAssertEqual(target.caret, 7)
        XCTAssertFalse(target.isSelection)
        let units = Array(value.utf16)
        let slice = String(
            decoding: units[target.replaceRange.location..<target.replaceRange.end],
            as: UTF16.self
        )
        XCTAssertEqual(slice, target.text)
    }

    func testUTF16OffsetAccountsForEmojiPrefix() throws {
        let value = "😀 첫 줄.\n오늘 날씨가 좋아요. "
        let target = try engine.extract(
            makeSnapshot(value: value),
            mode: .auto,
            translate: false
        ).get()

        XCTAssertEqual(target.text, "오늘 날씨가 좋아요.")
        XCTAssertEqual(target.replaceRange.location, 8)
        XCTAssertEqual(target.replaceRange.length, 11)
        XCTAssertEqual(target.replaceRange.end, value.utf16.count - 1)
        XCTAssertEqual(target.caret, value.utf16.count)
        XCTAssertEqual(target.text.utf16.count, target.replaceRange.length)
    }

    func testUTF16OffsetAccountsForEmojiInsideBody() throws {
        let value = "정말 😀 좋아요. "
        let target = try engine.extract(
            makeSnapshot(value: value),
            mode: .auto,
            translate: false
        ).get()

        XCTAssertEqual(target.text, "정말 😀 좋아요.")
        XCTAssertEqual(target.replaceRange, UTF16Range(location: 0, length: 10))
        XCTAssertEqual(target.caret, 11)
        XCTAssertEqual(target.text.utf16.count, 10)

        let units = Array(value.utf16)
        let slice = String(decoding: units[0..<target.replaceRange.length], as: UTF16.self)
        XCTAssertEqual(slice, target.text)
    }

    func testCRLFParagraphOffsetsAreUTF16Correct() throws {
        let value = "첫 줄.\r\n둘째 문장입니다. "
        let target = try engine.extract(
            makeSnapshot(value: value),
            mode: .auto,
            translate: false
        ).get()

        XCTAssertEqual(target.text, "둘째 문장입니다.")
        XCTAssertEqual(target.replaceRange, UTF16Range(location: 6, length: 9))
        XCTAssertEqual(target.caret, 16)
        XCTAssertEqual(value.utf16.count, 16)
    }

    func testMarkedRangeSkipsAsComposing() {
        let value = "안녕하세요. "
        let snapshot = makeSnapshot(
            value: value,
            markedRange: UTF16Range(location: 5, length: 1)
        )
        XCTAssertEqual(
            engine.extract(snapshot, mode: .auto, translate: false),
            .failure(.composing)
        )
    }

    func testZeroLengthMarkedRangeDoesNotSkip() throws {
        let value = "안녕하세요. "
        let snapshot = makeSnapshot(
            value: value,
            markedRange: UTF16Range(location: 0, length: 0)
        )
        let target = try engine.extract(snapshot, mode: .auto, translate: false).get()
        XCTAssertEqual(target.text, "안녕하세요.")
    }

    func testTrailingStandaloneCompatibilityJamoSkipsAsComposing() {
        let value = "안녕하세요 ㅎ"
        XCTAssertEqual(
            engine.extract(makeSnapshot(value: value), mode: .auto, translate: false),
            .failure(.composing)
        )
    }

    func testTrailingStandaloneConjoiningJamoSkipsAsComposing() {
        let value = "abc \u{1100}"
        XCTAssertEqual(
            engine.extract(makeSnapshot(value: value), mode: .manual, translate: false),
            .failure(.composing)
        )
    }

    func testTrailingStandaloneJamoBeforeSpaceSkipsAsComposing() {
        let value = "안녕하세요 ㅎ "
        XCTAssertEqual(
            engine.extract(makeSnapshot(value: value), mode: .auto, translate: false),
            .failure(.composing)
        )
    }

    func testCaretSplittingSurrogatePairIsInvalid() {
        let value = "😀 hello."
        let snapshot = makeSnapshot(value: value, selectionLocation: 1)
        XCTAssertEqual(
            engine.extract(snapshot, mode: .auto, translate: false),
            .failure(.invalidCaret)
        )

        let selectionSplitting = makeSnapshot(
            value: value,
            selectionLocation: 0,
            selectionLength: 1
        )
        XCTAssertEqual(
            engine.extract(selectionSplitting, mode: .manual, translate: false),
            .failure(.invalidCaret)
        )
    }

    func testOutOfBoundsCaretIsClampedToValueLength() throws {
        let value = "안녕하세요. "
        let snapshot = makeSnapshot(value: value, selectionLocation: 999)
        let target = try engine.extract(snapshot, mode: .auto, translate: false).get()
        XCTAssertEqual(target.text, "안녕하세요.")
        XCTAssertEqual(target.caret, value.utf16.count)
    }

    func testNegativeCaretIsClampedToStart() {
        let snapshot = makeSnapshot(value: "안녕하세요. ", selectionLocation: -10)
        XCTAssertEqual(
            engine.extract(snapshot, mode: .auto, translate: false),
            .failure(.noSentence)
        )
    }

    func testManualSelectionUsesExactSelectionRange() throws {
        let value = "앞 문장입니다. 틀린 문장이에요. 뒤"
        let selected = "틀린 문장이에요."
        let range = try XCTUnwrap(utf16Range(of: selected, in: value))
        let snapshot = makeSnapshot(
            value: value,
            selectionLocation: range.location,
            selectionLength: range.length
        )

        let target = try engine.extract(snapshot, mode: .manual, translate: false).get()

        XCTAssertEqual(target.text, selected)
        XCTAssertEqual(target.replaceRange, range)
        XCTAssertEqual(target.caret, range.end)
        XCTAssertTrue(target.isSelection)
    }

    func testManualSelectionWithEmojiUsesUTF16Range() throws {
        let value = "앞 😀 뒤"
        let range = UTF16Range(location: 2, length: 2)
        let snapshot = makeSnapshot(
            value: value,
            selectionLocation: range.location,
            selectionLength: range.length
        )

        let target = try engine.extract(snapshot, mode: .manual, translate: false).get()
        XCTAssertEqual(target.text, "😀")
        XCTAssertEqual(target.replaceRange, range)
        XCTAssertEqual(target.caret, 4)
        XCTAssertTrue(target.isSelection)
    }

    func testManualSelectionIsNotRejectedByCorrectionSkipFilter() throws {
        let value = "응"
        let snapshot = makeSnapshot(
            value: value,
            selectionLocation: 0,
            selectionLength: 1
        )
        let target = try engine.extract(snapshot, mode: .manual, translate: false).get()
        XCTAssertEqual(target.text, "응")
        XCTAssertTrue(target.isSelection)
    }

    func testManualWithoutSelectionExtractsSentenceAndAllowsTrivialText() throws {
        let value = "응. "
        let auto = engine.extract(makeSnapshot(value: value), mode: .auto, translate: false)
        XCTAssertEqual(auto, .failure(.emptyOrTrivial))

        let manual = try engine.extract(
            makeSnapshot(value: value),
            mode: .manual,
            translate: false
        ).get()
        XCTAssertEqual(manual.text, "응.")
        XCTAssertEqual(manual.replaceRange, UTF16Range(location: 0, length: 2))
        XCTAssertFalse(manual.isSelection)
    }

    func testAutoModeSkipsJamoOnlySentence() {
        let value = "ㅋㅋ. "
        XCTAssertEqual(
            engine.extract(makeSnapshot(value: value), mode: .auto, translate: false),
            .failure(.emptyOrTrivial)
        )
    }

    func testEmptyAndWhitespaceValuesHaveNoSentence() {
        XCTAssertEqual(
            engine.extract(makeSnapshot(value: ""), mode: .auto, translate: false),
            .failure(.noSentence)
        )
        XCTAssertEqual(
            engine.extract(makeSnapshot(value: "   "), mode: .auto, translate: false),
            .failure(.noSentence)
        )
        XCTAssertEqual(
            engine.extract(makeSnapshot(value: "."), mode: .auto, translate: false),
            .failure(.noSentence)
        )
    }

    func testTrailingWhitespaceIsExcludedFromReplaceRange() throws {
        let value = "안녕하세요.   "
        let target = try engine.extract(
            makeSnapshot(value: value),
            mode: .auto,
            translate: false
        ).get()
        XCTAssertEqual(target.replaceRange, UTF16Range(location: 0, length: 6))
        XCTAssertEqual(target.caret, value.utf16.count)
    }

    func testTranslateModeExtractsLastCompletedSentence() throws {
        let value = "Hello world. 오늘 날씨가 좋아요. "
        let target = try engine.extract(
            makeSnapshot(value: value),
            mode: .auto,
            translate: true
        ).get()

        XCTAssertEqual(target.text, "오늘 날씨가 좋아요.")
        XCTAssertEqual(target.replaceRange.location, 13)
        XCTAssertEqual(target.replaceRange.length, 11)
        XCTAssertEqual(target.caret, value.utf16.count)
        XCTAssertFalse(target.isSelection)
    }

    func testTranslateModeLeavesLaterTypingOutOfRange() throws {
        let value = "Hello. 안녕하세요. 다음 문장"
        let target = try engine.extract(
            makeSnapshot(value: value),
            mode: .manual,
            translate: true
        ).get()

        XCTAssertEqual(target.text, "안녕하세요.")
        XCTAssertEqual(target.replaceRange, UTF16Range(location: 7, length: 6))
        XCTAssertEqual(target.caret, value.utf16.count)
    }

    func testTranslateModeAppliesTargetLanguageGuard() {
        let english = "Hello world. "
        XCTAssertEqual(
            engine.extract(
                makeSnapshot(value: english),
                mode: .auto,
                translate: true,
                targetLanguage: .english
            ),
            .failure(.alreadyTargetLanguage)
        )

        let korean = "안녕하세요. "
        XCTAssertEqual(
            engine.extract(
                makeSnapshot(value: korean),
                mode: .auto,
                translate: true,
                targetLanguage: .korean
            ),
            .failure(.alreadyTargetLanguage)
        )

        let target = try? engine.extract(
            makeSnapshot(value: korean),
            mode: .auto,
            translate: true,
            targetLanguage: .english
        ).get()
        XCTAssertEqual(target?.text, "안녕하세요.")
    }

    func testTranslateSelectionAppliesTargetLanguageGuard() {
        let value = "Hello."
        let snapshot = makeSnapshot(
            value: value,
            selectionLocation: 0,
            selectionLength: value.utf16.count
        )
        XCTAssertEqual(
            engine.extract(
                snapshot,
                mode: .manual,
                translate: true,
                targetLanguage: .english
            ),
            .failure(.alreadyTargetLanguage)
        )
    }

    func testTranslateModeUsesLastCompletedSentenceEvenWithEmojiPrefix() throws {
        let value = "😀 Hi. 안녕하세요. "
        let target = try engine.extract(
            makeSnapshot(value: value),
            mode: .auto,
            translate: true
        ).get()
        let expectedRange = try XCTUnwrap(utf16Range(of: "안녕하세요.", in: value))
        XCTAssertEqual(target.text, "안녕하세요.")
        XCTAssertEqual(target.replaceRange, expectedRange)
    }

    func testAutoModeExtractsOnlyLastSentenceFromParagraph() throws {
        let value = "첫 문장입니다. 둘째 문장입니다. 셋째 문장입니다. "
        let target = try engine.extract(
            makeSnapshot(value: value),
            mode: .auto,
            translate: false
        ).get()

        XCTAssertEqual(target.text, "셋째 문장입니다.")
        XCTAssertEqual(
            target.replaceRange,
            UTF16Range(
                location: try XCTUnwrap(utf16Offset(of: "셋째 문장입니다.", in: value)),
                length: "셋째 문장입니다.".utf16.count
            )
        )
    }

    func testStartBoundaryScopesExtractionToTextAfterBoundary() throws {
        let value = "앞말 나는 학생입니다. "
        let boundary = try XCTUnwrap(utf16Offset(of: "나는", in: value))
        let target = try engine.extract(
            makeSnapshot(value: value),
            mode: .auto,
            translate: false,
            targetLanguage: nil,
            startBoundary: boundary
        ).get()

        XCTAssertEqual(target.text, "나는 학생입니다.")
        XCTAssertEqual(target.replaceRange.location, boundary)
    }

    func testStartBoundarySkipsEarlierUnpunctuatedSentence() throws {
        let value = "첫 문장입니다 둘째 문장입니다 "
        let boundary = try XCTUnwrap(utf16Offset(of: "둘째", in: value))
        let target = try engine.extract(
            makeSnapshot(value: value),
            mode: .auto,
            translate: false,
            targetLanguage: nil,
            startBoundary: boundary
        ).get()

        XCTAssertEqual(target.text, "둘째 문장입니다")
        XCTAssertEqual(target.replaceRange.location, boundary)
    }

    func testStartBoundaryAtSurrogateMiddleIsIgnored() throws {
        let value = "😀 둘째 문장입니다. "
        let withInvalid = try engine.extract(
            makeSnapshot(value: value),
            mode: .auto,
            translate: false,
            targetLanguage: nil,
            startBoundary: 1
        ).get()
        let withNil = try engine.extract(
            makeSnapshot(value: value),
            mode: .auto,
            translate: false
        ).get()

        XCTAssertEqual(withInvalid, withNil)
        XCTAssertEqual(withInvalid.text, "😀 둘째 문장입니다.")
    }

    func testManualModeKeepsParagraphWhenBoundaryProvided() throws {
        let value = "첫 문장입니다. 둘째 문장입니다. "
        let boundary = try XCTUnwrap(utf16Offset(of: "둘째", in: value))
        let target = try engine.extract(
            makeSnapshot(value: value),
            mode: .manual,
            translate: false,
            targetLanguage: nil,
            startBoundary: boundary
        ).get()

        XCTAssertEqual(target.text, "첫 문장입니다. 둘째 문장입니다.")
    }
}
