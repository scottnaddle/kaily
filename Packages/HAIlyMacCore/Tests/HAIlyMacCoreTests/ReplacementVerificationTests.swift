import Foundation
import XCTest
import HAIlyMacCore

final class ReplacementVerificationTests: XCTestCase {
    func testExactMatchIsExpected() {
        XCTAssertEqual(
            ReplacementVerification.classify(
                read: "고친 문장",
                expected: "고친 문장",
                old: "틀린 문장"
            ),
            .matchesExpected
        )
    }

    func testNormalizedDifferencesMatchExpected() {
        XCTAssertTrue(
            ReplacementVerification.normalizedEquals("a\u{00A0}b", "a b")
        )
        XCTAssertEqual(
            ReplacementVerification.classify(
                read: "line1\r\nline2",
                expected: "line1\nline2",
                old: "old"
            ),
            .matchesExpected
        )
        XCTAssertEqual(
            ReplacementVerification.classify(
                read: "foo\n",
                expected: "foo",
                old: "old"
            ),
            .matchesExpected
        )
    }

    func testOldValueIsClassified() {
        XCTAssertEqual(
            ReplacementVerification.classify(
                read: "틀린 문장",
                expected: "고친 문장",
                old: "틀린 문장"
            ),
            .matchesOld
        )
    }

    func testThirdValueAndNilAreOther() {
        XCTAssertEqual(
            ReplacementVerification.classify(
                read: "전혀 다른 값",
                expected: "고친 문장",
                old: "틀린 문장"
            ),
            .other
        )
        XCTAssertEqual(
            ReplacementVerification.classify(
                read: nil,
                expected: "고친 문장",
                old: "틀린 문장"
            ),
            .other
        )
    }

    func testOnlySingleTrailingNewlineIsIgnored() {
        XCTAssertFalse(
            ReplacementVerification.normalizedEquals("foo\n\n", "foo")
        )
    }
}
