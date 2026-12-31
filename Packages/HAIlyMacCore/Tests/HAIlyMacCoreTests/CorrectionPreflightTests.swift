import Foundation
import XCTest
import HAIlyMacCore

final class CorrectionPreflightTests: XCTestCase {
    func testNormalKoreanSentenceIsSent() {
        XCTAssertEqual(
            CorrectionPreflight.decide(text: "오늘 날씨가 좋아요.", mode: .auto),
            .send
        )
    }

    func testShortTextIsSkipped() {
        XCTAssertEqual(
            CorrectionPreflight.decide(text: "갔다.", mode: .auto),
            .skip(.tooShort)
        )
    }

    func testJamoOnlyIsSkippedAsTrivial() {
        XCTAssertEqual(
            CorrectionPreflight.decide(text: "ㅋㅋㅋㅋ", mode: .auto),
            .skip(.trivial)
        )
    }

    func testTextWithoutHangulIsSkipped() {
        XCTAssertEqual(
            CorrectionPreflight.decide(text: "hello world", mode: .auto),
            .skip(.notKorean)
        )
    }

    func testURLEmailAndCodeAreSkipped() {
        XCTAssertEqual(
            CorrectionPreflight.decide(text: "https://example.com/path", mode: .auto),
            .skip(.url)
        )
        XCTAssertEqual(
            CorrectionPreflight.decide(text: "someone@example.com", mode: .auto),
            .skip(.email)
        )
        XCTAssertEqual(
            CorrectionPreflight.decide(text: "`let value = 1`", mode: .auto),
            .skip(.code)
        )
        XCTAssertEqual(
            CorrectionPreflight.decide(text: "func run() { return; }", mode: .auto),
            .skip(.code)
        )
    }

    func testRecentOutputIsSkipped() {
        let text = "오늘 날씨가 좋아요."
        XCTAssertEqual(
            CorrectionPreflight.decide(
                text: text,
                mode: .auto,
                recentOutputs: [text]
            ),
            .skip(.recentOutput)
        )
    }

    func testManualModeAlwaysSends() {
        XCTAssertEqual(
            CorrectionPreflight.decide(text: "갔다.", mode: .manual),
            .send
        )
        XCTAssertEqual(
            CorrectionPreflight.decide(text: "hello", mode: .manual),
            .send
        )
    }
}
