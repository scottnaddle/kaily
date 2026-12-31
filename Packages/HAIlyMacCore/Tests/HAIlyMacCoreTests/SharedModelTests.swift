import Foundation
import XCTest
import HAIlyMacCore

final class SharedModelTests: XCTestCase {
    func testUTF16RangeGeometry() {
        let range = UTF16Range(location: 3, length: 5)
        XCTAssertEqual(range.end, 8)
        XCTAssertFalse(range.isEmpty)
        XCTAssertTrue(range.contains(3))
        XCTAssertTrue(range.contains(7))
        XCTAssertFalse(range.contains(8))
        XCTAssertEqual(range.nsRange, NSRange(location: 3, length: 5))
        XCTAssertEqual(UTF16Range(nsRange: NSRange(location: 3, length: 5)), range)
    }

    func testUTF16RangeClamping() {
        XCTAssertEqual(
            UTF16Range(location: -4, length: 10).clamped(toUTF16Length: 6),
            UTF16Range(location: 0, length: 6)
        )
        XCTAssertEqual(
            UTF16Range(location: 4, length: 10).clamped(toUTF16Length: 6),
            UTF16Range(location: 4, length: 2)
        )
        XCTAssertEqual(
            UTF16Range(location: 20, length: 2).clamped(toUTF16Length: 6),
            UTF16Range(location: 6, length: 0)
        )
        XCTAssertEqual(
            UTF16Range(location: 2, length: 0).clamped(toUTF16Length: 6),
            UTF16Range(location: 2, length: 0)
        )
    }

    func testSnapshotCaretUsesUTF16SelectionEnd() {
        let snapshot = FocusedTextSnapshot(
            bundleID: "com.example.Editor",
            pid: 7,
            role: "AXTextArea",
            subrole: nil,
            value: "😀안녕",
            selection: UTF16Range(location: 2, length: 2),
            markedRange: nil,
            elementToken: 9
        )

        XCTAssertEqual(snapshot.caret, 4)
        XCTAssertEqual(snapshot.selectedRange, UTF16Range(location: 2, length: 2))
        XCTAssertFalse(snapshot.hasMarkedText)
    }

    func testTextSnapshotAliasInitializesFocusedSnapshot() {
        let snapshot = TextSnapshot(
            value: "hello",
            selection: UTF16Range(location: 5, length: 0)
        )
        XCTAssertEqual(snapshot.caret, 5)
        XCTAssertFalse(snapshot.hasMarkedText)
    }

    func testHasMarkedTextRequiresPositiveLength() {
        var snapshot = makeSnapshot(value: "안녕")
        XCTAssertFalse(snapshot.hasMarkedText)
        snapshot.markedRange = UTF16Range(location: 0, length: 0)
        XCTAssertFalse(snapshot.hasMarkedText)
        snapshot.markedRange = UTF16Range(location: 0, length: 1)
        XCTAssertTrue(snapshot.hasMarkedText)
    }

    func testMacPermissionStatus() {
        let none = MacPermissionStatus()
        XCTAssertFalse(none.isReady)
        XCTAssertFalse(none.hasAllPermissions)
        XCTAssertEqual(none.missingPermissions, [.accessibility, .inputMonitoring])

        let accessibilityOnly = MacPermissionStatus(isAccessibilityTrusted: true)
        XCTAssertTrue(accessibilityOnly.isReady)
        XCTAssertFalse(accessibilityOnly.hasAllPermissions)
        XCTAssertEqual(accessibilityOnly.missingPermissions, [.inputMonitoring])

        let all = MacPermissionStatus(
            isAccessibilityTrusted: true,
            isInputMonitoringGranted: true
        )
        XCTAssertTrue(all.isReady)
        XCTAssertTrue(all.hasAllPermissions)
        XCTAssertTrue(all.missingPermissions.isEmpty)
        XCTAssertEqual(MacPermission.accessibility.displayName, "손쉬운 사용")
        XCTAssertEqual(MacPermission.inputMonitoring.displayName, "입력 모니터링")
        XCTAssertTrue(
            MacPermission.accessibility.settingsURLString.contains("Privacy_Accessibility")
        )
        XCTAssertTrue(
            MacPermission.inputMonitoring.settingsURLString.contains("Privacy_ListenEvent")
        )
    }

    func testHUDStateProperties() {
        XCTAssertFalse(HUDState.hidden.isVisible)
        XCTAssertTrue(HUDState.working.isVisible)
        XCTAssertTrue(HUDState.working.isWorking)
        XCTAssertTrue(HUDState.translating.isWorking)
        XCTAssertEqual(HUDState.done(undo: true), .done(undo: true))
        XCTAssertFalse(HUDState.done(undo: true).isWorking)
        XCTAssertTrue(HUDState.restored.isVisible)
        XCTAssertEqual(HUDState.error("실패").message, "실패")
        XCTAssertNil(HUDState.done(undo: true).message)
    }

    func testAssistTriggerKindMapsToExtractionMode() {
        XCTAssertEqual(
            AssistTriggerKind.automatic(.punctuationSpace(".")).extractionMode,
            .auto
        )
        XCTAssertEqual(AssistTriggerKind.manualHotkey.extractionMode, .manual)
        XCTAssertEqual(
            AssistTriggerKind.automatic(.returnKey).triggerKind,
            .returnKey
        )
        XCTAssertNil(AssistTriggerKind.manualHotkey.triggerKind)
    }
}
