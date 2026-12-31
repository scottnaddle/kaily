import Foundation
import XCTest
import HAIlyMacCore

final class CaretMathTests: XCTestCase {
    private let range = UTF16Range(location: 4, length: 6)

    func testCaretBeforeRangeStays() {
        XCTAssertEqual(
            CaretMath.shift(2, replacing: range, newLength: 3),
            2
        )
    }

    func testCaretAtRangeEndShiftsByDelta() {
        XCTAssertEqual(
            CaretMath.shift(10, replacing: range, newLength: 9),
            13
        )
        XCTAssertEqual(
            CaretMath.shift(10, replacing: range, newLength: 3),
            7
        )
        XCTAssertEqual(
            CaretMath.shift(10, replacing: range, newLength: 6),
            10
        )
    }

    func testCaretAfterRangeShiftsWithLaterTyping() {
        XCTAssertEqual(
            CaretMath.shift(15, replacing: range, newLength: 2),
            11
        )
    }

    func testCaretInsideRangeMovesToReplacementEnd() {
        XCTAssertEqual(
            CaretMath.shift(6, replacing: range, newLength: 3),
            7
        )
    }

    func testEmojiSurrogateUTF16Delta() {
        XCTAssertEqual(
            CaretMath.shift(10, replacing: range, newLength: 2),
            6
        )
    }

    func testSelectionAfterRangeKeepsLength() {
        let selection = UTF16Range(location: 12, length: 4)
        XCTAssertEqual(
            CaretMath.shift(selection, replacing: range, newLength: 3),
            UTF16Range(location: 9, length: 4)
        )
    }

    func testSelectionOverlappingRangeCollapses() {
        let selection = UTF16Range(location: 2, length: 10)
        XCTAssertEqual(
            CaretMath.shift(selection, replacing: range, newLength: 3),
            UTF16Range(location: 7, length: 0)
        )
    }

    func testSelectionBeforeRangeStays() {
        let selection = UTF16Range(location: 0, length: 2)
        XCTAssertEqual(
            CaretMath.shift(selection, replacing: range, newLength: 1),
            selection
        )
    }
}
