import Foundation
import XCTest
import HAIlyMacCore

final class IdleTriggerPolicyTests: XCTestCase {
    func testFiresAfterDelay() {
        XCTAssertFalse(
            IdleTriggerPolicy.shouldFire(
                delay: 1.8,
                now: 101.7,
                lastKeyTime: 100,
                lastKeyIsCharacter: true,
                lastTriggerTime: nil
            )
        )
        XCTAssertTrue(
            IdleTriggerPolicy.shouldFire(
                delay: 1.8,
                now: 101.8,
                lastKeyTime: 100,
                lastKeyIsCharacter: true,
                lastTriggerTime: nil
            )
        )
    }

    func testNavigationOrCommandKeyBlocksIdle() {
        XCTAssertFalse(
            IdleTriggerPolicy.shouldFire(
                delay: 1.8,
                now: 110,
                lastKeyTime: 100,
                lastKeyIsCharacter: false,
                lastTriggerTime: nil
            )
        )
    }

    func testRecentTriggerBlocksIdle() {
        XCTAssertFalse(
            IdleTriggerPolicy.shouldFire(
                delay: 1.8,
                now: 110,
                lastKeyTime: 100,
                lastKeyIsCharacter: true,
                lastTriggerTime: 100
            )
        )
        XCTAssertTrue(
            IdleTriggerPolicy.shouldFire(
                delay: 1.8,
                now: 110,
                lastKeyTime: 100,
                lastKeyIsCharacter: true,
                lastTriggerTime: 99
            )
        )
    }

    func testZeroDelayDisablesIdle() {
        XCTAssertFalse(
            IdleTriggerPolicy.shouldFire(
                delay: 0,
                now: 110,
                lastKeyTime: 100,
                lastKeyIsCharacter: true,
                lastTriggerTime: nil
            )
        )
    }
}
