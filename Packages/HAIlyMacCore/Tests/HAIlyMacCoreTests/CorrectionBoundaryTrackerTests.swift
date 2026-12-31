import Foundation
import XCTest
import HAIlyMacCore

final class CorrectionBoundaryTrackerTests: XCTestCase {
    func testReturnsBoundaryForMatchingPrefix() {
        var tracker = CorrectionBoundaryTracker()
        let snapshot = makeSnapshot(value: "안녕하세요. 다음 문장입니다. ")
        tracker.markChecked(snapshot: snapshot, checkedEnd: 6)

        XCTAssertEqual(tracker.boundary(for: snapshot), 6)
    }

    func testReturnsBoundaryWhenOnlySuffixChanges() {
        var tracker = CorrectionBoundaryTracker()
        let snapshot = makeSnapshot(value: "안녕하세요. 다음 문장입니다. ")
        tracker.markChecked(snapshot: snapshot, checkedEnd: 6)

        let editedSuffix = makeSnapshot(value: "안녕하세요. 다른 문장입니다. ")
        XCTAssertEqual(tracker.boundary(for: editedSuffix), 6)
    }

    func testReturnsNilWhenPrefixChanges() {
        var tracker = CorrectionBoundaryTracker()
        let snapshot = makeSnapshot(value: "안녕하세요. 다음 문장입니다. ")
        tracker.markChecked(snapshot: snapshot, checkedEnd: 6)

        let modified = makeSnapshot(value: "안녕하세여. 다음 문장입니다. ")
        XCTAssertNil(tracker.boundary(for: modified))
    }

    func testReturnsNilForDifferentElementToken() {
        var tracker = CorrectionBoundaryTracker()
        let snapshot = makeSnapshot(value: "안녕하세요. 다음 문장입니다. ", elementToken: 1)
        tracker.markChecked(snapshot: snapshot, checkedEnd: 6)

        let other = makeSnapshot(value: "안녕하세요. 다음 문장입니다. ", elementToken: 2)
        XCTAssertNil(tracker.boundary(for: other))
    }

    func testEvictsOldestEntriesOverCapacity() {
        var tracker = CorrectionBoundaryTracker(capacity: 2)
        let first = makeSnapshot(value: "첫 번째 문장입니다. ", elementToken: 1)
        let second = makeSnapshot(value: "두 번째 문장입니다. ", elementToken: 2)
        let third = makeSnapshot(value: "세 번째 문장입니다. ", elementToken: 3)

        tracker.markChecked(snapshot: first, checkedEnd: 2)
        tracker.markChecked(snapshot: second, checkedEnd: 2)
        tracker.markChecked(snapshot: third, checkedEnd: 2)

        XCTAssertNil(tracker.boundary(for: first))
        XCTAssertEqual(tracker.boundary(for: second), 2)
        XCTAssertEqual(tracker.boundary(for: third), 2)
    }
}
