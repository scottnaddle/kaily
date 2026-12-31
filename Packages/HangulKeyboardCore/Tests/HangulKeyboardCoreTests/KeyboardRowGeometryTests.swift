import XCTest
import HangulKeyboardCore

final class KeyboardRowGeometryTests: XCTestCase {
    private let horizontalPadding = 3.0

    private func row1Keys() -> [KeyboardRowKeyDescriptor] {
        Array(repeating: KeyboardRowKeyDescriptor(kind: .character), count: 10)
    }

    private func row2Keys() -> [KeyboardRowKeyDescriptor] {
        Array(repeating: KeyboardRowKeyDescriptor(kind: .character), count: 9)
    }

    private func row3Keys() -> [KeyboardRowKeyDescriptor] {
        [KeyboardRowKeyDescriptor(kind: .shift, widthMultiplier: 1.4)]
            + Array(repeating: KeyboardRowKeyDescriptor(kind: .character), count: 7)
            + [KeyboardRowKeyDescriptor(kind: .backspace, widthMultiplier: 1.4)]
    }

    private func bottomRowKeys(hasGlobe: Bool = true) -> [KeyboardRowKeyDescriptor] {
        var keys = [KeyboardRowKeyDescriptor(kind: .modeSwitch, widthMultiplier: 1.2)]
        if hasGlobe {
            keys.append(KeyboardRowKeyDescriptor(kind: .globe, widthMultiplier: 1.0))
        } else {
            keys.append(KeyboardRowKeyDescriptor(kind: .modeSwitch, widthMultiplier: 1.0))
        }
        keys.append(KeyboardRowKeyDescriptor(kind: .space, widthMultiplier: 4.5))
        keys.append(KeyboardRowKeyDescriptor(kind: .returnKey, widthMultiplier: 1.6))
        return keys
    }

    private func symbolRow3Keys() -> [KeyboardRowKeyDescriptor] {
        [KeyboardRowKeyDescriptor(kind: .modeSwitch, widthMultiplier: 1.4)]
            + Array(repeating: KeyboardRowKeyDescriptor(kind: .character), count: 5)
            + [KeyboardRowKeyDescriptor(kind: .backspace, widthMultiplier: 1.4)]
    }

    private func proportionalFrames(
        rowWidth: Double,
        horizontalGap: Double,
        keys: [KeyboardRowKeyDescriptor]
    ) -> [KeyboardRowKeyFrame] {
        let totalGaps = horizontalGap * Double(max(keys.count - 1, 0))
        let availableWidth = max(rowWidth - totalGaps, 0)
        let totalUnits = keys.reduce(0.0) { $0 + $1.widthMultiplier }
        var x = 0.0
        return keys.map { key in
            let keyWidth = totalUnits > 0
                ? availableWidth * key.widthMultiplier / totalUnits
                : 0
            let frame = KeyboardRowKeyFrame(x: x, width: keyWidth)
            x += keyWidth + horizontalGap
            return frame
        }
    }

    private func assertFramesEqual(
        _ actual: [KeyboardRowKeyFrame],
        _ expected: [KeyboardRowKeyFrame],
        accuracy: Double = 1e-9,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(actual.count, expected.count, file: file, line: line)
        for (lhs, rhs) in zip(actual, expected) {
            XCTAssertEqual(lhs.x, rhs.x, accuracy: accuracy, file: file, line: line)
            XCTAssertEqual(lhs.width, rhs.width, accuracy: accuracy, file: file, line: line)
        }
    }

    private func assertNoOverlaps(
        _ frames: [KeyboardRowKeyFrame],
        rowWidth: Double,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for frame in frames {
            XCTAssertGreaterThanOrEqual(frame.width, 0, file: file, line: line)
            XCTAssertGreaterThanOrEqual(frame.x, 0, file: file, line: line)
            XCTAssertTrue(frame.x.isFinite && frame.width.isFinite, file: file, line: line)
        }
        for (lhs, rhs) in zip(frames, frames.dropFirst()) {
            XCTAssertLessThanOrEqual(
                lhs.x + lhs.width,
                rhs.x + 1e-9,
                file: file,
                line: line
            )
        }
        for frame in frames where frame.width > 0 {
            XCTAssertLessThanOrEqual(
                frame.x + frame.width,
                rowWidth + 1e-9,
                file: file,
                line: line
            )
        }
    }

    func testPortraitAndLandscapeCharacterKeyWidthsAndCentering() {
        let cases: [(totalWidth: Double, gap: Double)] = [
            (402, 6),
            (874, 4)
        ]

        for testCase in cases {
            let rowWidth = testCase.totalWidth - horizontalPadding * 2
            let gap = testCase.gap
            let baseWidth = (rowWidth - 9 * gap) / 10

            let row1 = KeyboardRowGeometry.frames(
                rowWidth: rowWidth,
                horizontalGap: gap,
                keys: row1Keys()
            )
            let row2 = KeyboardRowGeometry.frames(
                rowWidth: rowWidth,
                horizontalGap: gap,
                keys: row2Keys()
            )
            let row3 = KeyboardRowGeometry.frames(
                rowWidth: rowWidth,
                horizontalGap: gap,
                keys: row3Keys()
            )

            XCTAssertEqual(row1.count, 10)
            XCTAssertEqual(row2.count, 9)
            XCTAssertEqual(row3.count, 9)
            for frame in row1 {
                XCTAssertEqual(frame.width, baseWidth, accuracy: 1e-9)
            }
            for frame in row2 {
                XCTAssertEqual(frame.width, baseWidth, accuracy: 1e-9)
            }
            for frame in row3[1...7] {
                XCTAssertEqual(frame.width, baseWidth, accuracy: 1e-9)
            }

            let expectedRow2Inset = (baseWidth + gap) / 2
            XCTAssertEqual(row2[0].x, expectedRow2Inset, accuracy: 1e-9)
            XCTAssertEqual(
                rowWidth - (row2[8].x + row2[8].width),
                expectedRow2Inset,
                accuracy: 1e-9
            )

            let letterBlockWidth = 7 * baseWidth + 6 * gap
            let expectedBlockStart = (rowWidth - letterBlockWidth) / 2
            let actualBlockEnd = row3[7].x + row3[7].width
            XCTAssertEqual(row3[1].x, expectedBlockStart, accuracy: 1e-9)
            XCTAssertEqual(
                rowWidth - actualBlockEnd,
                expectedBlockStart,
                accuracy: 1e-9
            )
            XCTAssertEqual(row3[0].x, 0, accuracy: 1e-9)
            XCTAssertEqual(
                row3[8].x + row3[8].width,
                rowWidth,
                accuracy: 1e-9
            )

            let sideArea = expectedBlockStart
            let expectedSideWidth = min(1.25 * baseWidth, sideArea - gap)
            XCTAssertEqual(row3[0].width, expectedSideWidth, accuracy: 1e-9)
            XCTAssertEqual(row3[8].width, expectedSideWidth, accuracy: 1e-9)

            let leftSideGap = row3[1].x - (row3[0].x + row3[0].width)
            let rightSideGap = row3[8].x - (row3[7].x + row3[7].width)
            XCTAssertEqual(leftSideGap, rightSideGap, accuracy: 1e-9)
            XCTAssertGreaterThanOrEqual(leftSideGap, gap - 1e-9)

            assertNoOverlaps(row1, rowWidth: rowWidth)
            assertNoOverlaps(row2, rowWidth: rowWidth)
            assertNoOverlaps(row3, rowWidth: rowWidth)
        }
    }

    func testIPhone17PortraitKeyCenters() {
        let totalWidth = 402.0
        let rowWidth = totalWidth - horizontalPadding * 2
        let gap = 6.0
        let baseWidth = (rowWidth - 9 * gap) / 10

        let row2 = KeyboardRowGeometry.frames(
            rowWidth: rowWidth,
            horizontalGap: gap,
            keys: row2Keys()
        )
        let expectedLeadingInset = (baseWidth + gap) / 2
        let expectedIx = horizontalPadding
            + expectedLeadingInset
            + 8 * (baseWidth + gap)
            + baseWidth / 2
        let iCenterX = horizontalPadding + row2[8].x + row2[8].width / 2
        XCTAssertEqual(iCenterX, expectedIx, accuracy: 1e-9)
        XCTAssertEqual(iCenterX, 361.8, accuracy: 1e-9)

        let row3 = KeyboardRowGeometry.frames(
            rowWidth: rowWidth,
            horizontalGap: gap,
            keys: row3Keys()
        )
        let expectedTieutCenterX = 120.6
        let tieutCenterX = horizontalPadding + row3[2].x + row3[2].width / 2
        XCTAssertEqual(tieutCenterX, expectedTieutCenterX, accuracy: 1e-9)
    }

    func testRow3ShiftAndBackspaceGeometry() {
        let rowWidth = 396.0
        let gap = 6.0
        let baseWidth = (rowWidth - 9 * gap) / 10
        let frames = KeyboardRowGeometry.frames(
            rowWidth: rowWidth,
            horizontalGap: gap,
            keys: row3Keys()
        )

        XCTAssertEqual(frames.count, 9)
        XCTAssertEqual(frames[0].x, 0, accuracy: 1e-9)
        XCTAssertEqual(frames[0].width, 1.25 * baseWidth, accuracy: 1e-9)
        XCTAssertEqual(frames[0].width, 42.75, accuracy: 1e-9)
        XCTAssertEqual(
            frames[8].x,
            rowWidth - frames[8].width,
            accuracy: 1e-9
        )
        XCTAssertEqual(frames[8].width, frames[0].width, accuracy: 1e-9)

        let blockStart = frames[1].x
        let blockEnd = frames[7].x + frames[7].width
        XCTAssertEqual(blockStart, rowWidth - blockEnd, accuracy: 1e-9)
        XCTAssertEqual(blockEnd - blockStart, 7 * baseWidth + 6 * gap, accuracy: 1e-9)

        let leftGap = blockStart - (frames[0].x + frames[0].width)
        let rightGap = frames[8].x - blockEnd
        XCTAssertEqual(leftGap, rightGap, accuracy: 1e-9)
        XCTAssertEqual(leftGap, 17.55, accuracy: 1e-9)

        assertNoOverlaps(frames, rowWidth: rowWidth)
    }

    func testRow4AndSymbolRowsMatchProportionalLayout() {
        let rowWidth = 396.0
        let gap = 6.0
        let rows: [[KeyboardRowKeyDescriptor]] = [
            row1Keys(),
            bottomRowKeys(hasGlobe: true),
            bottomRowKeys(hasGlobe: false),
            symbolRow3Keys()
        ]

        for keys in rows {
            let actual = KeyboardRowGeometry.frames(
                rowWidth: rowWidth,
                horizontalGap: gap,
                keys: keys
            )
            let expected = proportionalFrames(
                rowWidth: rowWidth,
                horizontalGap: gap,
                keys: keys
            )
            assertFramesEqual(actual, expected)
        }
    }

    func testNarrowWidthsHaveNoNegativeWidthsOrOverlaps() {
        let gaps: [Double] = [6, 4]
        let widths: [Double] = [396, 220, 120, 80, 60, 54, 40, 20, 9, 0]
        let rows: [[KeyboardRowKeyDescriptor]] = [
            row1Keys(),
            row2Keys(),
            row3Keys(),
            bottomRowKeys(hasGlobe: true),
            symbolRow3Keys()
        ]

        for gap in gaps {
            for rowWidth in widths {
                for keys in rows {
                    let frames = KeyboardRowGeometry.frames(
                        rowWidth: rowWidth,
                        horizontalGap: gap,
                        keys: keys
                    )
                    XCTAssertEqual(frames.count, keys.count)
                    assertNoOverlaps(frames, rowWidth: rowWidth)
                }
            }
        }
    }

    func testRow3FallsBackToProportionalLayoutWhenTooNarrow() {
        let gap = 6.0
        let keys = row3Keys()
        for rowWidth in [54.0, 48.0, 20.0, 0.0] {
            let actual = KeyboardRowGeometry.frames(
                rowWidth: rowWidth,
                horizontalGap: gap,
                keys: keys
            )
            let expected = proportionalFrames(
                rowWidth: rowWidth,
                horizontalGap: gap,
                keys: keys
            )
            assertFramesEqual(actual, expected)
        }
    }
}
