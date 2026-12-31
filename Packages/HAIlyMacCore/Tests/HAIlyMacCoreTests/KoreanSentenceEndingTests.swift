import Foundation
import XCTest
import HAIlyMacCore

final class KoreanSentenceEndingTests: XCTestCase {
    private func assertEnding(
        _ text: String,
        _ kind: SentenceEndingKind,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(
            KoreanSentenceEnding.evaluate(text),
            .ending(kind),
            text,
            file: file,
            line: line
        )
    }

    private func assertNone(
        _ text: String,
        _ reason: SentenceEndingRejection,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(
            KoreanSentenceEnding.evaluate(text),
            .none(reason),
            text,
            file: file,
            line: line
        )
    }

    func testPositiveExamples() {
        assertEnding("오늘 회의는 3시에 시작합니다", .formal)
        assertEnding("내일 학교에 갑니다", .formal)
        assertEnding("점심 먹었어요", .polite)
        assertEnding("이거 정말 좋네요", .polite)
        assertEnding("같이 갈까요", .polite)
        assertEnding("벌써 끝났죠", .polite)
        assertEnding("그건 제가 할게요", .polite)
        assertEnding("어제 영화를 봤다", .declarative)
        assertEnding("나는 학생이다", .declarative)
        assertEnding("밥 먹었어", .casualPast)
        assertEnding("내일 비 오겠네", .casualPast)
        assertEnding("우리 뭐 먹을까", .question)
        assertEnding("회의 자료 보내 드렸습니다", .formal)
        assertEnding("확인 부탁드려요", .polite)
        assertEnding("괜찮아", .lexicon)
    }

    func testNegativeExamples() {
        assertNone("그리고", .nounBlocklist)
        assertNone("학교", .noEnding)
        assertNone("오늘 학교", .noEnding)
        assertNone("에서", .noEnding)
        assertNone("학교에서", .noEnding)
        assertNone("저는", .noEnding)
        assertNone("우리 집에", .noEnding)
        assertNone("필요", .nounBlocklist)
        assertNone("중요", .nounBlocklist)
        assertNone("캐나다", .nounBlocklist)
        assertNone("바다", .nounBlocklist)
        assertNone("모두 다", .tooShort)
        assertNone("비가 와서", .connective)
        assertNone("먹었는데", .connective)
        assertNone("좋지만", .connective)
        assertNone("가다가", .connective)
        assertNone("했다고", .connective)
        assertNone("하니까", .connective)
        assertNone("하려고", .connective)
        assertNone("네", .tooShort)
        assertNone("해", .tooShort)
        assertNone("야", .tooShort)
        assertNone("응", .tooShort)
        assertNone("meeting at 3", .notHangul)
        assertNone("ok", .notHangul)
        assertNone("ㅋㅋㅋ", .notHangul)
        assertNone("먹었어ㅇ", .notHangul)
    }

    func testTrailingTailsAreStripped() {
        assertEnding("오늘 좋아요~", .polite)
        assertEnding("어제 갔어ㅋㅋ", .casualPast)
        assertEnding("정말 좋다!", .declarative)
        assertEnding("갔다.", .declarative)
    }

    func testEmptyWhitespaceAndMixedWords() {
        assertNone("", .notHangul)
        assertNone("   ", .notHangul)
        assertNone("abc먹었어요", .notHangul)
        assertNone("먹었어요 abc", .notHangul)
    }

    func testDocumentedLimitations() {
        assertEnding("가요", .polite)
        assertNone("판다", .nounBlocklist)
    }
}
