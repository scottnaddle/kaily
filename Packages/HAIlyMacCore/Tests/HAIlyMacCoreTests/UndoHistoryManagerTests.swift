import Foundation
import XCTest
import HAIlyMacCore

final class UndoHistoryManagerTests: XCTestCase {
    private func makeManager(
        clock: MutableClock,
        window: TimeInterval = 30,
        capacity: Int = 10
    ) -> UndoHistoryManager {
        UndoHistoryManager(
            window: window,
            capacity: capacity,
            clock: { clock.now }
        )
    }

    func testRecordAndLatestForBundle() {
        let clock = MutableClock()
        let manager = makeManager(clock: clock)
        let record = UndoRecord(
            original: "안녕하세요",
            corrected: "안녕하세요!",
            bundleID: "com.example.Editor",
            range: UTF16Range(location: 0, length: 6),
            timestamp: clock.now,
            elementToken: 1
        )

        manager.record(record)

        XCTAssertEqual(manager.latest(for: "com.example.Editor"), record)
        XCTAssertNil(manager.latest(for: "com.example.Other"))
    }

    func testReversePlanRestoresOriginalTextAtExactRange() {
        let clock = MutableClock()
        let manager = makeManager(clock: clock)
        let record = UndoRecord(
            original: "안녕하세요",
            corrected: "안녕하세요!",
            bundleID: "com.example.Editor",
            range: UTF16Range(location: 0, length: 6),
            timestamp: clock.now,
            elementToken: 1
        )
        manager.record(record)

        let current = makeSnapshot(
            value: "안녕하세요! ",
            bundleID: "com.example.Editor"
        )
        let plan = try? manager.reversePlan(for: record, current: current).get()

        XCTAssertEqual(plan?.range, UTF16Range(location: 0, length: 6))
        XCTAssertEqual(plan?.restoreCaret, 6)
    }

    func testReversePlanFindsShiftedTargetAfterEarlierEdit() {
        let clock = MutableClock()
        let manager = makeManager(clock: clock)
        let corrected = "맞는 문장."
        let original = "틀린 문장"
        let record = UndoRecord(
            original: original,
            corrected: corrected,
            bundleID: "com.example.Editor",
            range: UTF16Range(location: 5, length: corrected.utf16.count),
            timestamp: clock.now,
            elementToken: 1
        )
        manager.record(record)

        let current = makeSnapshot(
            value: "12345678" + corrected + " 끝",
            bundleID: "com.example.Editor"
        )
        let plan = try? manager.reversePlan(for: record, current: current).get()

        XCTAssertEqual(plan?.range.location, 8)
        XCTAssertEqual(plan?.range.length, corrected.utf16.count)
        XCTAssertEqual(
            plan?.restoreCaret,
            current.caret + (original.utf16.count - corrected.utf16.count)
        )
    }

    func testReversePlanPicksNearestMatch() {
        let clock = MutableClock()
        let manager = makeManager(clock: clock)
        let corrected = "맞는 문장."
        let record = UndoRecord(
            original: "틀린 문장",
            corrected: corrected,
            bundleID: "com.example.Editor",
            range: UTF16Range(location: 5, length: corrected.utf16.count),
            timestamp: clock.now,
            elementToken: 1
        )
        manager.record(record)

        let current = makeSnapshot(
            value: "12345678" + corrected + "abcdefghij" + corrected,
            bundleID: "com.example.Editor"
        )
        let plan = try? manager.reversePlan(for: record, current: current).get()

        XCTAssertEqual(plan?.range.location, 8)
    }

    func testReversePlanRejectsAmbiguousEquidistantMatches() {
        let clock = MutableClock()
        let manager = makeManager(clock: clock)
        let record = UndoRecord(
            original: "bb",
            corrected: "aa",
            bundleID: "com.example.Editor",
            range: UTF16Range(location: 5, length: 2),
            timestamp: clock.now,
            elementToken: 1
        )
        manager.record(record)

        let current = makeSnapshot(
            value: "123aaXXaa",
            bundleID: "com.example.Editor"
        )
        XCTAssertEqual(
            manager.reversePlan(for: record, current: current),
            .failure(.textChanged)
        )
    }

    func testReversePlanSearchIsLimitedToWindow() {
        let clock = MutableClock()
        let manager = makeManager(clock: clock)
        let corrected = "맞는 문장."
        let record = UndoRecord(
            original: "틀린 문장",
            corrected: corrected,
            bundleID: "com.example.Editor",
            range: UTF16Range(location: 5, length: corrected.utf16.count),
            timestamp: clock.now,
            elementToken: 1
        )
        manager.record(record)

        let current = makeSnapshot(
            value: String(repeating: "x", count: 300) + corrected,
            bundleID: "com.example.Editor"
        )
        XCTAssertEqual(
            manager.reversePlan(for: record, current: current),
            .failure(.textChanged)
        )
    }

    func testReversePlanHandlesUTF16EmojiBoundaries() {
        let clock = MutableClock()
        let manager = makeManager(clock: clock)
        let record = UndoRecord(
            original: "hello",
            corrected: "😀",
            bundleID: "com.example.Editor",
            range: UTF16Range(location: 1, length: 2),
            timestamp: clock.now,
            elementToken: 1
        )
        manager.record(record)

        let current = makeSnapshot(
            value: "앞 😀 뒤",
            bundleID: "com.example.Editor"
        )
        let plan = try? manager.reversePlan(for: record, current: current).get()
        XCTAssertEqual(plan?.range, UTF16Range(location: 2, length: 2))
        XCTAssertEqual(
            plan?.restoreCaret,
            current.caret + (5 - 2)
        )
    }

    func testExpirationWindow() {
        let clock = MutableClock()
        let manager = makeManager(clock: clock, window: 30)
        let record = UndoRecord(
            original: "안녕하세요",
            corrected: "안녕하세요!",
            bundleID: "com.example.Editor",
            range: UTF16Range(location: 0, length: 6),
            timestamp: clock.now,
            elementToken: 1
        )
        manager.record(record)

        clock.advance(29)
        XCTAssertEqual(manager.latest(for: "com.example.Editor"), record)
        let current = makeSnapshot(
            value: "안녕하세요!",
            bundleID: "com.example.Editor"
        )
        XCTAssertNoThrow(try manager.reversePlan(for: record, current: current).get())

        clock.advance(2)
        XCTAssertNil(manager.latest(for: "com.example.Editor"))
        XCTAssertEqual(
            manager.reversePlan(for: record, current: current),
            .failure(.expired)
        )
    }

    func testReversePlanRejectsOtherApp() {
        let clock = MutableClock()
        let manager = makeManager(clock: clock)
        let record = UndoRecord(
            original: "안녕하세요",
            corrected: "안녕하세요!",
            bundleID: "com.example.Editor",
            range: UTF16Range(location: 0, length: 6),
            timestamp: clock.now,
            elementToken: 1
        )
        manager.record(record)

        let current = makeSnapshot(
            value: "안녕하세요!",
            bundleID: "com.example.Other"
        )
        XCTAssertEqual(
            manager.reversePlan(for: record, current: current),
            .failure(.otherApp)
        )
    }

    func testReversePlanRejectsChangedText() {
        let clock = MutableClock()
        let manager = makeManager(clock: clock)
        let record = UndoRecord(
            original: "안녕하세요",
            corrected: "안녕하세요!",
            bundleID: "com.example.Editor",
            range: UTF16Range(location: 0, length: 6),
            timestamp: clock.now,
            elementToken: 1
        )
        manager.record(record)

        let current = makeSnapshot(
            value: "완전히 다른 텍스트",
            bundleID: "com.example.Editor"
        )
        XCTAssertEqual(
            manager.reversePlan(for: record, current: current),
            .failure(.textChanged)
        )
    }

    func testConsumeRemovesRecordAndExposesPrevious() {
        let clock = MutableClock()
        let manager = makeManager(clock: clock)
        let first = UndoRecord(
            original: "a",
            corrected: "A",
            bundleID: "com.example.Editor",
            range: UTF16Range(location: 0, length: 1),
            timestamp: clock.now,
            elementToken: 1
        )
        manager.record(first)
        clock.advance(1)
        let second = UndoRecord(
            original: "b",
            corrected: "B",
            bundleID: "com.example.Editor",
            range: UTF16Range(location: 0, length: 1),
            timestamp: clock.now,
            elementToken: 1
        )
        manager.record(second)

        XCTAssertEqual(manager.latest(for: "com.example.Editor"), second)
        manager.consume(second)
        XCTAssertEqual(manager.latest(for: "com.example.Editor"), first)
        manager.consume(first)
        XCTAssertNil(manager.latest(for: "com.example.Editor"))
    }

    func testCapacityDropsOldestRecords() {
        let clock = MutableClock()
        let manager = makeManager(clock: clock, capacity: 2)
        var records: [UndoRecord] = []
        for index in 0..<3 {
            let record = UndoRecord(
                original: "o\(index)",
                corrected: "c\(index)",
                bundleID: "com.example.Editor",
                range: UTF16Range(location: 0, length: 2),
                timestamp: clock.now,
                elementToken: 1
            )
            records.append(record)
            manager.record(record)
            clock.advance(1)
        }

        XCTAssertEqual(manager.latest(for: "com.example.Editor"), records[2])
        manager.consume(records[2])
        XCTAssertEqual(manager.latest(for: "com.example.Editor"), records[1])
        manager.consume(records[1])
        XCTAssertNil(manager.latest(for: "com.example.Editor"))
    }

    func testReversePlanKeepsCaretAtOriginalSpotWhenNothingTypedAfter() {
        let clock = MutableClock()
        let manager = makeManager(clock: clock)
        let record = UndoRecord(
            original: "틀린 문장",
            corrected: "맞는 문장.",
            bundleID: "com.example.Editor",
            range: UTF16Range(location: 0, length: "맞는 문장.".utf16.count),
            timestamp: clock.now,
            elementToken: 1
        )
        manager.record(record)
        let corrected = "맞는 문장."
        let current = makeSnapshot(
            value: corrected,
            bundleID: "com.example.Editor"
        )
        let plan = try? manager.reversePlan(for: record, current: current).get()
        XCTAssertEqual(plan?.restoreCaret, record.original.utf16.count)
    }

    func testReversePlanPreservesTrailingTypingAfterCorrectedText() {
        let clock = MutableClock()
        let manager = makeManager(clock: clock)
        let record = UndoRecord(
            original: "틀린 문장",
            corrected: "맞는 문장.",
            bundleID: "com.example.Editor",
            range: UTF16Range(location: 0, length: "맞는 문장.".utf16.count),
            timestamp: clock.now,
            elementToken: 1
        )
        manager.record(record)
        let current = makeSnapshot(
            value: "맞는 문장. 추가 입력",
            bundleID: "com.example.Editor"
        )
        let plan = try? manager.reversePlan(for: record, current: current).get()
        XCTAssertEqual(plan?.restoreCaret, current.caret - ("맞는 문장.".utf16.count - "틀린 문장".utf16.count))
    }

    func testReversePlanLeavesCaretBeforeRangeUnchanged() {
        let clock = MutableClock()
        let manager = makeManager(clock: clock)
        let corrected = "맞는 문장."
        let record = UndoRecord(
            original: "틀린 문장",
            corrected: corrected,
            bundleID: "com.example.Editor",
            range: UTF16Range(location: 5, length: corrected.utf16.count),
            timestamp: clock.now,
            elementToken: 1
        )
        manager.record(record)
        let current = makeSnapshot(
            value: "   " + corrected,
            selectionLocation: 1,
            bundleID: "com.example.Editor"
        )
        let plan = try? manager.reversePlan(for: record, current: current).get()
        XCTAssertEqual(plan?.restoreCaret, 1)
    }
}
