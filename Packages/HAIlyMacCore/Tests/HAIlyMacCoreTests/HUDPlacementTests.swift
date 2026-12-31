import CoreGraphics
import XCTest
import HAIlyMacCore

final class HUDPlacementTests: XCTestCase {
    private let size = CGSize(width: 200, height: 32)
    private let mainScreen = HUDScreen(
        frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
        visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 900)
    )

    func testPlacesAboveLineAtSentenceStart() {
        let line = CGRect(x: 500, y: 400, width: 10, height: 18)
        let anchor = HUDAnchor(
            caretLine: line,
            sentenceStart: CGPoint(x: 300, y: 409)
        )

        let result = HUDPlacement.place(
            size: size,
            anchor: anchor,
            preference: .aboveSentence,
            screens: [mainScreen]
        )

        XCTAssertEqual(result.source, .aboveLine)
        XCTAssertEqual(result.frame.minY, line.maxY + HUDPlacement.gap, accuracy: 0.001)
        XCTAssertEqual(result.frame.minX, 300, accuracy: 0.001)
        XCTAssertLessThanOrEqual(result.frame.maxX, line.maxX)
        XCTAssertGreaterThanOrEqual(result.frame.minY, line.maxY)
    }

    func testShiftsLeftWhenSentenceHudWouldPassCaret() {
        let line = CGRect(x: 500, y: 400, width: 10, height: 18)
        let anchor = HUDAnchor(
            caretLine: line,
            sentenceStart: CGPoint(x: 450, y: 409)
        )

        let result = HUDPlacement.place(
            size: size,
            anchor: anchor,
            preference: .aboveSentence,
            screens: [mainScreen]
        )

        XCTAssertEqual(result.source, .aboveLine)
        XCTAssertEqual(result.frame.maxX, line.maxX, accuracy: 0.001)
        XCTAssertLessThanOrEqual(result.frame.maxX, line.maxX)
    }

    func testFlipsBelowWhenLineIsNearTop() {
        let line = CGRect(x: 300, y: 850, width: 10, height: 18)
        let anchor = HUDAnchor(
            caretLine: line,
            sentenceStart: CGPoint(x: 300, y: 859)
        )

        let result = HUDPlacement.place(
            size: size,
            anchor: anchor,
            preference: .aboveSentence,
            screens: [mainScreen]
        )

        XCTAssertEqual(result.source, .belowLine)
        XCTAssertEqual(
            result.frame.maxY,
            line.minY - HUDPlacement.gap,
            accuracy: 0.001
        )
        XCTAssertLessThanOrEqual(result.frame.maxY, line.minY)
    }

    func testClampsToLeftEdge() {
        let line = CGRect(x: 100, y: 400, width: 0, height: 18)
        let anchor = HUDAnchor(
            caretLine: line,
            sentenceStart: CGPoint(x: -100, y: 409)
        )

        let result = HUDPlacement.place(
            size: size,
            anchor: anchor,
            preference: .aboveSentence,
            screens: [mainScreen]
        )

        XCTAssertEqual(result.frame.minX, HUDPlacement.margin, accuracy: 0.001)
    }

    func testClampsToRightEdge() {
        let line = CGRect(x: 1439, y: 400, width: 0, height: 18)
        let anchor = HUDAnchor(
            caretLine: line,
            sentenceStart: CGPoint(x: 1439, y: 409)
        )

        let result = HUDPlacement.place(
            size: size,
            anchor: anchor,
            preference: .aboveSentence,
            screens: [mainScreen]
        )

        XCTAssertEqual(
            result.frame.maxX,
            mainScreen.visibleFrame.maxX - HUDPlacement.margin,
            accuracy: 0.001
        )
        XCTAssertLessThanOrEqual(result.frame.maxX, mainScreen.visibleFrame.maxX)
    }

    func testSelectsScreenAtNegativeX() {
        let leftScreen = HUDScreen(
            frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: -1920, y: 0, width: 1920, height: 1055)
        )
        let line = CGRect(x: -1000, y: 500, width: 10, height: 18)
        let anchor = HUDAnchor(
            caretLine: line,
            sentenceStart: CGPoint(x: -1100, y: 509)
        )

        let result = HUDPlacement.place(
            size: size,
            anchor: anchor,
            preference: .aboveSentence,
            screens: [mainScreen, leftScreen]
        )

        XCTAssertEqual(result.source, .aboveLine)
        XCTAssertTrue(leftScreen.visibleFrame.contains(result.frame))
        XCTAssertEqual(result.frame.minY, line.maxY + HUDPlacement.gap, accuracy: 0.001)
    }

    func testSelectsStackedScreen() {
        let topScreen = HUDScreen(
            frame: CGRect(x: 0, y: 900, width: 1440, height: 900),
            visibleFrame: CGRect(x: 0, y: 900, width: 1440, height: 875)
        )
        let line = CGRect(x: 300, y: 1110, width: 10, height: 18)
        let anchor = HUDAnchor(
            caretLine: line,
            sentenceStart: CGPoint(x: 300, y: 1119)
        )

        let result = HUDPlacement.place(
            size: size,
            anchor: anchor,
            preference: .aboveSentence,
            screens: [mainScreen, topScreen]
        )

        XCTAssertEqual(result.source, .aboveLine)
        XCTAssertTrue(topScreen.visibleFrame.contains(result.frame))
        XCTAssertGreaterThan(result.frame.minY, mainScreen.frame.maxY)
    }

    func testUsesVisibleFrameOfScreenContainingCaret() {
        let secondScreen = HUDScreen(
            frame: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 1440, y: 80, width: 1920, height: 960)
        )
        let line = CGRect(x: 2000, y: 1010, width: 10, height: 18)
        let anchor = HUDAnchor(
            caretLine: line,
            sentenceStart: CGPoint(x: 2000, y: 1019)
        )

        let result = HUDPlacement.place(
            size: size,
            anchor: anchor,
            preference: .aboveSentence,
            screens: [mainScreen, secondScreen]
        )

        XCTAssertEqual(result.source, .belowLine)
        XCTAssertTrue(secondScreen.visibleFrame.contains(result.frame))
        XCTAssertGreaterThan(result.frame.minX, mainScreen.frame.maxX)
    }

    func testFallsBackToWindowTopRight() {
        let window = CGRect(x: 100, y: 100, width: 600, height: 400)
        let anchor = HUDAnchor(
            caretLine: nil,
            sentenceStart: nil,
            focusedWindow: window
        )

        let result = HUDPlacement.place(
            size: size,
            anchor: anchor,
            preference: .aboveSentence,
            screens: [mainScreen]
        )

        XCTAssertEqual(result.source, .windowTopRight)
        XCTAssertEqual(
            result.frame.maxX,
            window.maxX - HUDPlacement.margin,
            accuracy: 0.001
        )
        XCTAssertEqual(
            result.frame.maxY,
            window.maxY - HUDPlacement.margin,
            accuracy: 0.001
        )
        XCTAssertTrue(window.contains(result.frame))
        XCTAssertTrue(mainScreen.visibleFrame.contains(result.frame))
    }

    func testFallsBackToScreenTopRight() {
        let result = HUDPlacement.place(
            size: size,
            anchor: nil,
            preference: .aboveSentence,
            screens: [mainScreen]
        )

        XCTAssertEqual(result.source, .screenTopRight)
        XCTAssertEqual(
            result.frame.maxX,
            mainScreen.visibleFrame.maxX - HUDPlacement.margin,
            accuracy: 0.001
        )
        XCTAssertEqual(
            result.frame.maxY,
            mainScreen.visibleFrame.maxY - HUDPlacement.margin,
            accuracy: 0.001
        )
    }

    func testScreenTopRightPreferenceIgnoresCaret() {
        let line = CGRect(x: 300, y: 300, width: 10, height: 18)
        let anchor = HUDAnchor(
            caretLine: line,
            sentenceStart: CGPoint(x: 300, y: 309)
        )

        let result = HUDPlacement.place(
            size: size,
            anchor: anchor,
            preference: .screenTopRight,
            screens: [mainScreen]
        )

        XCTAssertEqual(result.source, .screenTopRight)
        XCTAssertEqual(
            result.frame.maxX,
            mainScreen.visibleFrame.maxX - HUDPlacement.margin,
            accuracy: 0.001
        )
        XCTAssertEqual(
            result.frame.maxY,
            mainScreen.visibleFrame.maxY - HUDPlacement.margin,
            accuracy: 0.001
        )
    }

    func testZeroHeightLineUsesFallbackHeight() {
        let line = CGRect(x: 300, y: 400, width: 0, height: 0)
        let anchor = HUDAnchor(
            caretLine: line,
            sentenceStart: CGPoint(x: 300, y: 400)
        )

        let result = HUDPlacement.place(
            size: size,
            anchor: anchor,
            preference: .aboveSentence,
            screens: [mainScreen]
        )

        XCTAssertEqual(result.source, .aboveLine)
        XCTAssertEqual(
            result.frame.minY,
            line.minY + HUDPlacement.fallbackLineHeight + HUDPlacement.gap,
            accuracy: 0.001
        )
        XCTAssertGreaterThanOrEqual(
            result.frame.minY,
            line.minY + HUDPlacement.fallbackLineHeight
        )
    }

    func testConvertsAXRectToCocoa() {
        let axRect = CGRect(x: 100, y: 50, width: 200, height: 40)
        let cocoa = HUDPlacement.cocoaRect(fromAX: axRect, primaryScreenMaxY: 1000)

        XCTAssertEqual(cocoa.origin.x, 100, accuracy: 0.001)
        XCTAssertEqual(cocoa.origin.y, 910, accuracy: 0.001)
        XCTAssertEqual(cocoa.width, 200, accuracy: 0.001)
        XCTAssertEqual(cocoa.height, 40, accuracy: 0.001)
    }
}
