import Foundation
import XCTest
import HangulKeyboardCore
import HAIlyMacCore

final class WarmupPolicyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 10_000)

    func testFirstCallWarms() {
        XCTAssertTrue(
            WarmupPolicy.shouldWarm(
                now: now,
                lastWarm: nil,
                lastRequest: nil,
                lastKeyActivity: nil
            )
        )
    }

    func testDoesNotWarmWithinCooldown() {
        XCTAssertFalse(
            WarmupPolicy.shouldWarm(
                now: now,
                lastWarm: now.addingTimeInterval(-44),
                lastRequest: nil,
                lastKeyActivity: now.addingTimeInterval(-5)
            )
        )
        XCTAssertTrue(
            WarmupPolicy.shouldWarm(
                now: now,
                lastWarm: now.addingTimeInterval(-45),
                lastRequest: nil,
                lastKeyActivity: now.addingTimeInterval(-5)
            )
        )
    }

    func testRecentRequestBlocksWarm() {
        XCTAssertFalse(
            WarmupPolicy.shouldWarm(
                now: now,
                lastWarm: now.addingTimeInterval(-100),
                lastRequest: now.addingTimeInterval(-10),
                lastKeyActivity: now.addingTimeInterval(-5)
            )
        )
    }

    func testNoKeepAliveAfterActivityWindow() {
        XCTAssertFalse(
            WarmupPolicy.shouldWarm(
                now: now,
                lastWarm: now.addingTimeInterval(-100),
                lastRequest: nil,
                lastKeyActivity: now.addingTimeInterval(-121)
            )
        )
    }

    func testProviderHostMapping() {
        XCTAssertEqual(
            WarmupPolicy.host(for: .gemini),
            "generativelanguage.googleapis.com"
        )
        XCTAssertEqual(WarmupPolicy.host(for: .openai), "api.openai.com")
        XCTAssertEqual(WarmupPolicy.host(for: .claude), "api.anthropic.com")
        XCTAssertNil(WarmupPolicy.host(for: .managedProxy))
        XCTAssertEqual(
            WarmupPolicy.warmURL(for: .gemini)?.absoluteString,
            "https://generativelanguage.googleapis.com/"
        )
    }
}
