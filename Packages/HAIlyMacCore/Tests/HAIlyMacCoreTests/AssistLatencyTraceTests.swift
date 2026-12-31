import Foundation
import XCTest
import HAIlyMacCore

final class AssistLatencyTraceTests: XCTestCase {
    func testStageDurationsAndTotal() throws {
        var trace = AssistLatencyTrace()
        let base = ContinuousClock().now
        trace.mark(.triggerReceived, at: base)
        trace.mark(.extracted, at: base.advanced(by: .milliseconds(5)))
        trace.mark(.requestStart, at: base.advanced(by: .milliseconds(8)))
        trace.mark(.responseEnd, at: base.advanced(by: .milliseconds(108)))

        XCTAssertEqual(
            try XCTUnwrap(trace.durationMilliseconds(from: .triggerReceived, to: .responseEnd)),
            108,
            accuracy: 0.5
        )
        XCTAssertEqual(
            try XCTUnwrap(trace.durationMilliseconds(from: .triggerReceived, to: .extracted)),
            5,
            accuracy: 0.5
        )
        XCTAssertEqual(try XCTUnwrap(trace.totalMilliseconds()), 108, accuracy: 0.5)
    }

    func testSummaryContainsOnlyStagesAndNumbers() {
        var trace = AssistLatencyTrace()
        let base = ContinuousClock().now
        trace.mark(.triggerReceived, at: base)
        trace.mark(.extracted, at: base.advanced(by: .milliseconds(5)))
        trace.mark(.requestStart, at: base.advanced(by: .milliseconds(8)))

        let summary = trace.summary()
        XCTAssertTrue(summary.contains("extracted=5.0ms"))
        XCTAssertTrue(summary.contains("requestStart=3.0ms"))
        XCTAssertTrue(summary.contains("total=8.0ms"))
        XCTAssertFalse(summary.contains("안녕"))
        XCTAssertFalse(summary.contains("https://"))
    }
}
