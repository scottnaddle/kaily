import HangulKeyboardCore
import XCTest

final class CorrectionSkipFilterTests: XCTestCase {
    func testSkipsEmptyAndWhitespaceAndPunctuationOnly() {
        for text in ["", "   ", "\n\t", ".", "?", "!", "~", "。", "...", "?!"] {
            XCTAssertTrue(CorrectionSkipFilter.shouldSkip(text), "Expected skip for \(text)")
        }
    }

    func testSkipsPureJamoLaughterCryingAndFillers() {
        for text in [
            "ㅋㅋ", "ㅋㅋㅋ", "ㅎㅎ", "ㅠㅠ", "ㅜㅜ", "ㅇㅇ", "ㅇㅋ",
            "ㄱㅅ", "ㄴㄴ", "ㅋㅋㅋㅋ!", "ㅎㅎ...", "ㅠㅠ ", "ㅁㅁ"
        ] {
            XCTAssertTrue(CorrectionSkipFilter.shouldSkip(text), "Expected skip for \(text)")
        }
    }

    func testSkipsNumbersPunctuationSymbolsAndEmoji() {
        for text in ["123", "123.456", "😂", "👍👍", "ㅋㅋ😂", "!!!", "#@$", "2026-12-26"] {
            XCTAssertTrue(CorrectionSkipFilter.shouldSkip(text), "Expected skip for \(text)")
        }
    }

    func testSkipsExactTrivialAcknowledgements() {
        for text in [
            "응", "네", "예", "넵", "넹", "어", "웅", "음", "헉", "앗",
            "헐", "와", "굿", "오키", "감사", "고마워", "알겠어", "좋아", "안녕", "수고",
            " 응 ", "응.", "네!", "고마워~", "좋아。"
        ] {
            XCTAssertTrue(CorrectionSkipFilter.shouldSkip(text), "Expected skip for \(text)")
        }
    }

    func testDoesNotSkipRealWordsAndSentences() {
        for text in [
            "바",
            "그런것 같어.",
            "웅 알겠어 이따 7시에 역 앞에서 바",
            "오늘 날씨가 좋아요.",
            "네네 알겠습니다",
            "응 응",
            "Hello",
            "응 그래서?"
        ] {
            XCTAssertFalse(CorrectionSkipFilter.shouldSkip(text), "Expected not to skip \(text)")
        }
    }
}
