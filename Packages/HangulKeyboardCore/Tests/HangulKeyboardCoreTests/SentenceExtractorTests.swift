import HangulKeyboardCore
import XCTest

final class SentenceExtractorTests: XCTestCase {
    private let extractor = SentenceExtractor()

    func testPeriodTerminator() {
        XCTAssertEqual(
            extractor.extract(from: "안녕하세요."),
            ExtractedSentence(leadingWhitespace: "", body: "안녕하세요.", trailingWhitespace: "")
        )
    }

    func testQuestionTerminator() {
        XCTAssertEqual(
            extractor.extract(from: "어디 가요?"),
            ExtractedSentence(leadingWhitespace: "", body: "어디 가요?", trailingWhitespace: "")
        )
    }

    func testExclamationTerminator() {
        XCTAssertEqual(
            extractor.extract(from: "빨리!"),
            ExtractedSentence(leadingWhitespace: "", body: "빨리!", trailingWhitespace: "")
        )
    }

    func testFullwidthPeriodTerminator() {
        XCTAssertEqual(
            extractor.extract(from: "안녕하세요。"),
            ExtractedSentence(leadingWhitespace: "", body: "안녕하세요。", trailingWhitespace: "")
        )
    }

    func testNewlineTriggerPreservesTrailingNewline() {
        XCTAssertEqual(
            extractor.extract(from: "안녕하세요.\n"),
            ExtractedSentence(leadingWhitespace: "", body: "안녕하세요.", trailingWhitespace: "\n")
        )
    }

    func testMultipleSentencesReturnsFullParagraph() {
        XCTAssertEqual(
            extractor.extract(from: "첫 번째 문장입니다. 두 번째 문장입니다."),
            ExtractedSentence(
                leadingWhitespace: "",
                body: "첫 번째 문장입니다. 두 번째 문장입니다.",
                trailingWhitespace: ""
            )
        )
    }

    func testNewlineSeparatedSentences() {
        XCTAssertEqual(
            extractor.extract(from: "첫 문장.\n둘째 문장"),
            ExtractedSentence(leadingWhitespace: "", body: "둘째 문장", trailingWhitespace: "")
        )
    }

    func testTrailingSpacesPreserved() {
        XCTAssertEqual(
            extractor.extract(from: "안녕하세요.   "),
            ExtractedSentence(leadingWhitespace: "", body: "안녕하세요.", trailingWhitespace: "   ")
        )
    }

    func testPreservedIndentation() {
        XCTAssertEqual(
            extractor.extract(from: "  안녕하세요.  "),
            ExtractedSentence(leadingWhitespace: "  ", body: "안녕하세요.", trailingWhitespace: "  ")
        )
        XCTAssertEqual(
            extractor.extract(from: "첫 줄.\n    들여쓴 문장."),
            ExtractedSentence(
                leadingWhitespace: "    ",
                body: "들여쓴 문장.",
                trailingWhitespace: ""
            )
        )
    }

    func testTerminatorRuns() {
        XCTAssertEqual(
            extractor.extract(from: "정말요?!"),
            ExtractedSentence(leadingWhitespace: "", body: "정말요?!", trailingWhitespace: "")
        )
        XCTAssertEqual(
            extractor.extract(from: "그래서..."),
            ExtractedSentence(leadingWhitespace: "", body: "그래서...", trailingWhitespace: "")
        )
        XCTAssertEqual(
            extractor.extract(from: "뭐야?! 정말?"),
            ExtractedSentence(leadingWhitespace: "", body: "뭐야?! 정말?", trailingWhitespace: "")
        )
    }

    func testReportedCaseExtractsFullParagraph() {
        XCTAssertEqual(
            extractor.extract(from: "그런것 같어. 나이 들었는데도 내력이 있어. "),
            ExtractedSentence(
                leadingWhitespace: "",
                body: "그런것 같어. 나이 들었는데도 내력이 있어.",
                trailingWhitespace: " "
            )
        )
    }

    func testNewlineBoundaryExtractsOnlyCurrentParagraph() {
        XCTAssertEqual(
            extractor.extract(from: "첫 줄 문장.\n그런것 같어. 나이 들었는데도 내력이 있어. "),
            ExtractedSentence(
                leadingWhitespace: "",
                body: "그런것 같어. 나이 들었는데도 내력이 있어.",
                trailingWhitespace: " "
            )
        )
    }

    func testLongParagraphSnapsToSentenceBoundaryWithParameter() {
        let first = "첫 번째 문장입니다."
        let second = "두 번째 문장입니다."
        let third = "세 번째 문장입니다."
        let paragraph = "\(first) \(second) \(third)"
        let maxLength = "\(second) \(third)".count

        XCTAssertEqual(
            extractor.extract(from: paragraph, maxLength: maxLength),
            ExtractedSentence(
                leadingWhitespace: "",
                body: "\(second) \(third)",
                trailingWhitespace: ""
            )
        )
    }

    func testLongParagraphSnapsToSentenceBoundaryWithInitMaxLength() {
        let first = "첫 번째 문장입니다."
        let second = "두 번째 문장입니다."
        let third = "세 번째 문장입니다."
        let paragraph = "\(first) \(second) \(third)"
        let maxLength = "\(second) \(third)".count
        let customExtractor = SentenceExtractor(maxLength: maxLength)

        XCTAssertEqual(
            customExtractor.extract(from: paragraph),
            ExtractedSentence(
                leadingWhitespace: "",
                body: "\(second) \(third)",
                trailingWhitespace: ""
            )
        )
    }

    func testSingleSentenceLongerThanMaxLengthIsExtractedInFull() {
        let longSentence = "가나다라마바사아자차카타파하."
        XCTAssertGreaterThan(longSentence.count, 5)
        XCTAssertEqual(
            extractor.extract(from: longSentence, maxLength: 5),
            ExtractedSentence(
                leadingWhitespace: "",
                body: longSentence,
                trailingWhitespace: ""
            )
        )
    }

    func testLastSentenceLongerThanMaxLengthAfterEarlierSentencesIsExtractedInFull() {
        let longSentence = "가나다라마바사아자차카타파하."
        let paragraph = "짧은 문장. \(longSentence)"
        XCTAssertGreaterThan(longSentence.count, 10)
        XCTAssertEqual(
            extractor.extract(from: paragraph, maxLength: 10),
            ExtractedSentence(
                leadingWhitespace: "",
                body: longSentence,
                trailingWhitespace: ""
            )
        )
    }

    func testCustomMaxLengthParameterOverridesStoredMaxLength() {
        let first = "첫 번째 문장입니다."
        let second = "두 번째 문장입니다."
        let paragraph = "\(first) \(second)"
        let customExtractor = SentenceExtractor(maxLength: 1000)

        XCTAssertEqual(
            customExtractor.extract(from: paragraph, maxLength: second.count),
            ExtractedSentence(
                leadingWhitespace: "",
                body: second,
                trailingWhitespace: ""
            )
        )
    }

    func testMaxLengthClampedToAtLeastOne() {
        XCTAssertEqual(SentenceExtractor(maxLength: 0).maxLength, 1)
        XCTAssertEqual(SentenceExtractor(maxLength: -10).maxLength, 1)
    }

    func testPunctuationOnlyIsRejected() {
        XCTAssertNil(extractor.extract(from: "..."))
        XCTAssertNil(extractor.extract(from: "?!"))
        XCTAssertNil(extractor.extract(from: "!!!"))
        XCTAssertNil(extractor.extract(from: "。"))
    }

    func testTooShortIsRejected() {
        XCTAssertNil(extractor.extract(from: "가"))
        XCTAssertNil(extractor.extract(from: "a"))
        XCTAssertNil(SentenceExtractor(minimumLength: 5).extract(from: "짧은."))
    }

    func testNilEmptyAndWhitespaceOnly() {
        XCTAssertNil(extractor.extract(from: nil))
        XCTAssertNil(extractor.extract(from: ""))
        XCTAssertNil(extractor.extract(from: "   "))
        XCTAssertNil(extractor.extract(from: "\n\n"))
        XCTAssertNil(extractor.extract(from: " \t "))
    }
}
