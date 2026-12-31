import Foundation
import XCTest
import HAIlyMacCore

final class SentenceTriggerDetectorTests: XCTestCase {
    private func key(
        _ keyCode: UInt16,
        characters: String? = nil,
        modifiers: ModifierSet = [],
        synthetic: Bool = false,
        at timestamp: TimeInterval
    ) -> KeyEventInfo {
        KeyEventInfo(
            keyCode: keyCode,
            characters: characters,
            modifiers: modifiers,
            isSynthetic: synthetic,
            timestamp: timestamp
        )
    }

    func testPunctuationFollowedBySpaceTriggers() {
        for punctuation in [".", "?", "!", "。", "？", "！"] {
            var detector = SentenceTriggerDetector(debounce: 0)
            XCTAssertNil(
                detector.handle(key(47, characters: String(punctuation), at: 1))
            )
            XCTAssertEqual(
                detector.handle(key(49, at: 2)),
                .punctuationSpace(punctuation.first!)
            )
        }
    }

    func testSpaceWithoutPunctuationDoesNotTrigger() {
        var detector = SentenceTriggerDetector(debounce: 0)
        XCTAssertNil(detector.handle(key(49, at: 1)))
        XCTAssertNil(detector.handle(key(0, characters: "a", at: 2)))
        XCTAssertNil(detector.handle(key(49, at: 3)))
    }

    func testNonPunctuationCharacterClearsHistory() {
        var detector = SentenceTriggerDetector(debounce: 0)
        XCTAssertNil(detector.handle(key(47, characters: ".", at: 1)))
        XCTAssertNil(detector.handle(key(0, characters: "a", at: 2)))
        XCTAssertNil(detector.handle(key(49, at: 3)))
    }

    func testExtraSpaceAfterTriggerDoesNotFireAgain() {
        var detector = SentenceTriggerDetector(debounce: 0)
        XCTAssertNil(detector.handle(key(47, characters: ".", at: 1)))
        XCTAssertEqual(detector.handle(key(49, at: 2)), .punctuationSpace("."))
        XCTAssertNil(detector.handle(key(49, at: 3)))
    }

    func testUSKeyCodeFallbackIgnoresKoreanIMECharacters() {
        var detector = SentenceTriggerDetector(debounce: 0)
        XCTAssertNil(
            detector.handle(key(47, characters: "ㅎ", at: 1))
        )
        XCTAssertEqual(detector.handle(key(49, at: 2)), .punctuationSpace("."))

        XCTAssertNil(
            detector.handle(key(44, characters: "ㅎ", modifiers: [.shift], at: 3))
        )
        XCTAssertEqual(detector.handle(key(49, at: 4)), .punctuationSpace("?"))

        XCTAssertNil(
            detector.handle(key(18, characters: "ㅎ", modifiers: [.shift], at: 5))
        )
        XCTAssertEqual(detector.handle(key(49, at: 6)), .punctuationSpace("!"))
    }

    func testReturnAndKeypadEnterTrigger() {
        var detector = SentenceTriggerDetector(debounce: 0)
        XCTAssertEqual(detector.handle(key(36, at: 1)), .returnKey)
        XCTAssertEqual(detector.handle(key(76, at: 2)), .returnKey)
    }

    func testReturnTriggersRegardlessOfPreviousCharacter() {
        var detector = SentenceTriggerDetector(debounce: 0)
        XCTAssertNil(detector.handle(key(0, characters: "a", at: 1)))
        XCTAssertEqual(detector.handle(key(36, at: 2)), .returnKey)
    }

    func testCommandControlOptionModifiersBlockEvents() {
        for modifier in [ModifierSet.command, .control, .option] {
            var detector = SentenceTriggerDetector(debounce: 0)
            XCTAssertNil(
                detector.handle(
                    key(47, characters: ".", modifiers: modifier, at: 1)
                )
            )
            XCTAssertNil(detector.handle(key(49, at: 2)))

            XCTAssertNil(detector.handle(key(47, characters: ".", at: 3)))
            XCTAssertNil(
                detector.handle(key(49, modifiers: modifier, at: 4))
            )
            XCTAssertNil(detector.handle(key(49, at: 5)))

            XCTAssertNil(
                detector.handle(key(36, modifiers: modifier, at: 6))
            )
        }
    }

    func testShiftIsAllowed() {
        var detector = SentenceTriggerDetector(debounce: 0)
        XCTAssertNil(
            detector.handle(key(44, characters: "?", modifiers: [.shift], at: 1))
        )
        XCTAssertEqual(detector.handle(key(49, at: 2)), .punctuationSpace("?"))
    }

    func testSyntheticEventsAreIgnored() {
        var detector = SentenceTriggerDetector(debounce: 0)
        XCTAssertNil(
            detector.handle(key(47, characters: ".", synthetic: true, at: 1))
        )
        XCTAssertNil(detector.handle(key(49, at: 2)))

        XCTAssertNil(detector.handle(key(47, characters: ".", at: 3)))
        XCTAssertNil(detector.handle(key(49, synthetic: true, at: 4)))
    }

    func testDebouncePreventsDoubleFiring() {
        var detector = SentenceTriggerDetector(debounce: 0.4)
        XCTAssertNil(detector.handle(key(47, characters: ".", at: 0.9)))
        XCTAssertEqual(detector.handle(key(49, at: 1.0)), .punctuationSpace("."))

        XCTAssertNil(detector.handle(key(47, characters: ".", at: 1.1)))
        XCTAssertNil(detector.handle(key(49, at: 1.2)))

        XCTAssertNil(detector.handle(key(47, characters: ".", at: 1.35)))
        XCTAssertNil(detector.handle(key(49, at: 1.39)))

        XCTAssertNil(detector.handle(key(47, characters: ".", at: 1.39)))
        XCTAssertEqual(detector.handle(key(49, at: 1.4)), .punctuationSpace("."))
    }

    func testDebounceAppliesAcrossTriggerKinds() {
        var detector = SentenceTriggerDetector(debounce: 0.4)
        XCTAssertNil(detector.handle(key(47, characters: ".", at: 1)))
        XCTAssertEqual(detector.handle(key(49, at: 2.0)), .punctuationSpace("."))
        XCTAssertNil(detector.handle(key(36, at: 2.1)))
        XCTAssertEqual(detector.handle(key(36, at: 2.4)), .returnKey)
    }

    func testNavigationAndDeleteKeysClearHistory() {
        for clearKey in [UInt16(123), 124, 125, 126, 51, 117, 53] {
            var detector = SentenceTriggerDetector(debounce: 0)
            XCTAssertNil(detector.handle(key(47, characters: ".", at: 1)))
            XCTAssertNil(detector.handle(key(clearKey, at: 2)))
            XCTAssertNil(detector.handle(key(49, at: 3)), "key \(clearKey)")
        }
    }

    func testDefaultDetectorDoesNotEmitWordBoundary() {
        var detector = SentenceTriggerDetector(debounce: 0)
        XCTAssertNil(detector.handle(key(0, characters: "a", at: 1)))
        XCTAssertNil(detector.handle(key(49, at: 2)))
    }

    func testOptInWordBoundaryTriggersOnCharacterThenSpace() {
        var detector = SentenceTriggerDetector(debounce: 0, emitWordBoundary: true)
        XCTAssertNil(detector.handle(key(0, characters: "a", at: 1)))
        XCTAssertEqual(detector.handle(key(49, at: 2)), .wordBoundary)
    }

    func testDoubleSpaceAfterWordDoesNotTriggerTwice() {
        var detector = SentenceTriggerDetector(debounce: 0, emitWordBoundary: true)
        XCTAssertNil(detector.handle(key(0, characters: "a", at: 1)))
        XCTAssertEqual(detector.handle(key(49, at: 2)), .wordBoundary)
        XCTAssertNil(detector.handle(key(49, at: 3)))
    }

    func testNavigationOrDeleteBeforeSpaceDoesNotTriggerWordBoundary() {
        for clearKey in [UInt16(123), 124, 125, 126, 51, 117, 53] {
            var detector = SentenceTriggerDetector(debounce: 0, emitWordBoundary: true)
            XCTAssertNil(detector.handle(key(0, characters: "a", at: 1)))
            XCTAssertNil(detector.handle(key(clearKey, at: 2)))
            XCTAssertNil(detector.handle(key(49, at: 3)), "key \(clearKey)")
        }
    }

    func testPunctuationSpaceWinsOverWordBoundary() {
        var detector = SentenceTriggerDetector(debounce: 0, emitWordBoundary: true)
        XCTAssertNil(detector.handle(key(47, characters: ".", at: 1)))
        XCTAssertEqual(detector.handle(key(49, at: 2)), .punctuationSpace("."))
    }

    func testSyntheticAndModifiedEventsDoNotEmitWordBoundary() {
        var detector = SentenceTriggerDetector(debounce: 0, emitWordBoundary: true)
        XCTAssertNil(detector.handle(key(0, characters: "a", synthetic: true, at: 1)))
        XCTAssertNil(detector.handle(key(49, at: 2)))

        XCTAssertNil(detector.handle(key(0, characters: "a", at: 3)))
        XCTAssertNil(detector.handle(key(49, modifiers: [.command], at: 4)))
        XCTAssertNil(detector.handle(key(49, at: 5)))
    }

    func testDebounceAppliesToWordBoundary() {
        var detector = SentenceTriggerDetector(debounce: 0.4, emitWordBoundary: true)
        XCTAssertNil(detector.handle(key(0, characters: "a", at: 0.9)))
        XCTAssertEqual(detector.handle(key(49, at: 1.0)), .wordBoundary)
        XCTAssertNil(detector.handle(key(0, characters: "b", at: 1.1)))
        XCTAssertNil(detector.handle(key(49, at: 1.2)))
        XCTAssertNil(detector.handle(key(0, characters: "c", at: 1.35)))
        XCTAssertEqual(detector.handle(key(49, at: 1.4)), .wordBoundary)
    }
}
