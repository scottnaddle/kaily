import AppKit
import ApplicationServices
import CoreGraphics
import HAIlyMacCore

enum SyntheticEventMarker {
    static let userData: Int64 = 0x4841496C
}

enum ReplacementPath: String, Equatable, Sendable {
    case selectedText
    case fullValue
    case clipboard
}

enum ReplacementFailure: Error, Equatable, Sendable {
    case notWritable
    case unverified
}

struct ReplacementReport: Equatable, Sendable {
    let path: ReplacementPath
    let caretVerified: Bool
    let verifyAttempts: Int
}

enum TextReplacementOutcome: Equatable, Sendable {
    case replaced(ReplacementReport)
    case failed(ReplacementFailure)
}

@MainActor
final class TextReplacer {
    private enum PathResult {
        case success(ReplacementReport)
        case retry
        case unverified
    }

    func replace(
        _ plan: ReplacementPlan,
        with replacement: String,
        in element: AXUIElement,
        clipboardFallbackEnabled: Bool
    ) async -> TextReplacementOutcome {
        let originalSelection = readSelectedRange(from: element)
        switch await replaceViaSelectedText(
            plan,
            replacement: replacement,
            in: element,
            originalSelection: originalSelection
        ) {
        case .success(let report):
            return .replaced(report)
        case .unverified:
            return .failed(.unverified)
        case .retry:
            break
        }

        switch await replaceViaFullValue(
            plan,
            replacement: replacement,
            in: element,
            originalSelection: originalSelection
        ) {
        case .success(let report):
            return .replaced(report)
        case .unverified:
            return .failed(.unverified)
        case .retry:
            break
        }

        if clipboardFallbackEnabled {
            return await replaceViaClipboard(
                plan,
                replacement: replacement,
                in: element,
                originalSelection: originalSelection
            )
        }
        return .failed(.notWritable)
    }

    private func replaceViaSelectedText(
        _ plan: ReplacementPlan,
        replacement: String,
        in element: AXUIElement,
        originalSelection: UTF16Range?
    ) async -> PathResult {
        let oldValue = readValue(from: element)
        guard setSelectedRange(plan.range, on: element) else {
            return .retry
        }
        guard setSelectedText(replacement, on: element) else {
            _ = await restoreSelection(originalSelection, in: element)
            return .retry
        }

        let target = targetSelection(
            plan: plan,
            replacement: replacement,
            originalSelection: originalSelection
        )

        if let oldValue {
            let expected = splice(oldValue, range: plan.range, replacement: replacement)
            let verification = await awaitValue(
                element: element,
                expected: expected,
                old: oldValue
            )
            switch verification.result {
            case .matchesExpected:
                let clamped = target.clamped(toUTF16Length: expected.utf16.count)
                let caretVerified = await setCaretVerified(
                    clamped,
                    in: element,
                    expectedValue: expected
                )
                return .success(
                    ReplacementReport(
                        path: .selectedText,
                        caretVerified: caretVerified,
                        verifyAttempts: verification.attempts
                    )
                )
            case .matchesOld:
                _ = await restoreSelection(originalSelection, in: element)
                return .retry
            case .other:
                return .unverified
            }
        }

        let caretVerified = await setCaretVerified(
            target,
            in: element,
            expectedValue: nil
        )
        return .success(
            ReplacementReport(
                path: .selectedText,
                caretVerified: caretVerified,
                verifyAttempts: 0
            )
        )
    }

    private func replaceViaFullValue(
        _ plan: ReplacementPlan,
        replacement: String,
        in element: AXUIElement,
        originalSelection: UTF16Range?
    ) async -> PathResult {
        let oldValue = readValue(from: element)
        guard let oldValue, oldValue.utf16.count < 20_000 else {
            return .retry
        }

        let expected = splice(oldValue, range: plan.range, replacement: replacement)
        let status = AXUIElementSetAttributeValue(
            element,
            kAXValueAttribute as CFString,
            expected as CFString
        )
        guard status == .success else {
            return .retry
        }

        let verification = await awaitValue(
            element: element,
            expected: expected,
            old: oldValue
        )
        switch verification.result {
        case .matchesExpected:
            let target = targetSelection(
                plan: plan,
                replacement: replacement,
                originalSelection: originalSelection
            ).clamped(toUTF16Length: expected.utf16.count)
            let caretVerified = await setCaretVerified(
                target,
                in: element,
                expectedValue: expected
            )
            return .success(
                ReplacementReport(
                    path: .fullValue,
                    caretVerified: caretVerified,
                    verifyAttempts: verification.attempts
                )
            )
        case .matchesOld:
            _ = await restoreSelection(originalSelection, in: element)
            return .retry
        case .other:
            return .unverified
        }
    }

    private func replaceViaClipboard(
        _ plan: ReplacementPlan,
        replacement: String,
        in element: AXUIElement,
        originalSelection: UTF16Range?
    ) async -> TextReplacementOutcome {
        let oldValue = readValue(from: element)
        let pasteboard = NSPasteboard.general
        let snapshot = PasteboardSnapshot.capture(from: pasteboard)

        guard setSelectedRange(plan.range, on: element) else {
            return .failed(.notWritable)
        }

        let target = targetSelection(
            plan: plan,
            replacement: replacement,
            originalSelection: originalSelection
        )

        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString(replacement, forType: .string)
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        guard pasteboard.writeObjects([item]) else {
            snapshot.restore(to: pasteboard)
            _ = await restoreSelection(originalSelection, in: element)
            return .failed(.notWritable)
        }

        let ourChangeCount = pasteboard.changeCount
        postSyntheticPaste()

        if let oldValue {
            let expected = splice(oldValue, range: plan.range, replacement: replacement)
            let verification = await awaitClipboardValue(
                element: element,
                expected: expected,
                old: oldValue
            )
            switch verification.result {
            case .matchesExpected:
                let clamped = target.clamped(toUTF16Length: expected.utf16.count)
                let caretVerified = await setCaretVerified(
                    clamped,
                    in: element,
                    expectedValue: expected
                )
                scheduleClipboardRestore(
                    snapshot: snapshot,
                    expectedChangeCount: ourChangeCount,
                    delay: 0
                )
                return .replaced(
                    ReplacementReport(
                        path: .clipboard,
                        caretVerified: caretVerified,
                        verifyAttempts: verification.attempts
                    )
                )
            case .matchesOld:
                _ = await restoreSelection(originalSelection, in: element)
                scheduleClipboardRestore(
                    snapshot: snapshot,
                    expectedChangeCount: ourChangeCount,
                    delay: 0.6
                )
                return .failed(.unverified)
            case .other:
                scheduleClipboardRestore(
                    snapshot: snapshot,
                    expectedChangeCount: ourChangeCount,
                    delay: 0.6
                )
                return .failed(.unverified)
            }
        }

        try? await Task.sleep(nanoseconds: 220_000_000)
        let caretVerified = await setCaretVerified(
            target,
            in: element,
            expectedValue: nil
        )
        scheduleClipboardRestore(
            snapshot: snapshot,
            expectedChangeCount: ourChangeCount,
            delay: 0.6
        )
        return .replaced(
            ReplacementReport(
                path: .clipboard,
                caretVerified: caretVerified,
                verifyAttempts: 0
            )
        )
    }

    private func awaitValue(
        element: AXUIElement,
        expected: String,
        old: String
    ) async -> (result: ReplacementVerificationResult, attempts: Int) {
        let delays: [UInt64] = [0, 15_000_000, 30_000_000, 60_000_000]
        var attempts = 0
        var sawOther = false

        for delay in delays {
            if delay > 0 {
                try? await Task.sleep(nanoseconds: delay)
            }
            attempts += 1
            let read = readValue(from: element)
            let result = ReplacementVerification.classify(
                read: read,
                expected: expected,
                old: old
            )
            if result == .matchesExpected {
                return (.matchesExpected, attempts)
            }
            if result == .other {
                sawOther = true
            }
        }
        return (sawOther ? .other : .matchesOld, attempts)
    }

    private func awaitClipboardValue(
        element: AXUIElement,
        expected: String,
        old: String
    ) async -> (result: ReplacementVerificationResult, attempts: Int) {
        var attempts = 0
        var sawOther = false
        for attempt in 0..<21 {
            if attempt > 0 {
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
            attempts += 1
            let read = readValue(from: element)
            let result = ReplacementVerification.classify(
                read: read,
                expected: expected,
                old: old
            )
            if result == .matchesExpected {
                return (.matchesExpected, attempts)
            }
            if result == .other {
                sawOther = true
            }
        }
        return (sawOther ? .other : .matchesOld, attempts)
    }

    private func setCaretVerified(
        _ selection: UTF16Range,
        in element: AXUIElement,
        expectedValue: String?
    ) async -> Bool {
        let delays: [UInt64] = [0, 30_000_000, 80_000_000]
        for (index, delay) in delays.enumerated() {
            if delay > 0 {
                try? await Task.sleep(nanoseconds: delay)
            }
            if index > 0,
               let expectedValue,
               let currentValue = readValue(from: element),
               !ReplacementVerification.normalizedEquals(currentValue, expectedValue) {
                return false
            }
            guard setSelectedRange(selection, on: element) else {
                continue
            }
            if let currentSelection = readSelectedRange(from: element),
               currentSelection == selection {
                return true
            }
        }
        return false
    }

    private func targetSelection(
        plan: ReplacementPlan,
        replacement: String,
        originalSelection: UTF16Range?
    ) -> UTF16Range {
        guard let originalSelection else {
            return plan.restoreSelection
        }
        return CaretMath.shift(
            originalSelection,
            replacing: plan.range,
            newLength: replacement.utf16.count
        )
    }

    @discardableResult
    private func restoreSelection(
        _ selection: UTF16Range?,
        in element: AXUIElement
    ) async -> Bool {
        guard let selection else { return false }
        return await setCaretVerified(selection, in: element, expectedValue: nil)
    }

    private func scheduleClipboardRestore(
        snapshot: PasteboardSnapshot,
        expectedChangeCount: Int,
        delay: TimeInterval
    ) {
        Task { @MainActor in
            if delay > 0 {
                let nanoseconds = UInt64(min(max(delay, 0), 5) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanoseconds)
            } else {
                await Task.yield()
            }
            let pasteboard = NSPasteboard.general
            guard pasteboard.changeCount == expectedChangeCount else { return }
            snapshot.restore(to: pasteboard)
        }
    }

    private func postSyntheticPaste() {
        guard let source = CGEventSource(stateID: .hidSystemState) else {
            return
        }
        let keyCode: CGKeyCode = 9
        if let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true) {
            keyDown.flags = .maskCommand
            keyDown.setIntegerValueField(.eventSourceUserData, value: SyntheticEventMarker.userData)
            keyDown.post(tap: .cghidEventTap)
        }
        if let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) {
            keyUp.flags = .maskCommand
            keyUp.setIntegerValueField(.eventSourceUserData, value: SyntheticEventMarker.userData)
            keyUp.post(tap: .cghidEventTap)
        }
    }

    private func readSelectedRange(from element: AXUIElement) -> UTF16Range? {
        var raw: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(
            element,
            kAXSelectedTextRangeAttribute as CFString,
            &raw
        )
        guard status == .success,
              let raw,
              CFGetTypeID(raw) == AXValueGetTypeID() else {
            return nil
        }
        var range = CFRange()
        guard AXValueGetValue(raw as! AXValue, .cfRange, &range) else {
            return nil
        }
        return UTF16Range(location: range.location, length: range.length)
    }

    private func setSelectedRange(_ range: UTF16Range, on element: AXUIElement) -> Bool {
        var cfRange = CFRange(location: range.location, length: range.length)
        guard let value = AXValueCreate(.cfRange, &cfRange) else {
            return false
        }
        return AXUIElementSetAttributeValue(
            element,
            kAXSelectedTextRangeAttribute as CFString,
            value
        ) == .success
    }

    private func setSelectedText(_ text: String, on element: AXUIElement) -> Bool {
        AXUIElementSetAttributeValue(
            element,
            kAXSelectedTextAttribute as CFString,
            text as CFString
        ) == .success
    }

    private func readValue(from element: AXUIElement) -> String? {
        var raw: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(
            element,
            kAXValueAttribute as CFString,
            &raw
        )
        guard status == .success, let raw else {
            return nil
        }
        if let string = raw as? String {
            return string
        }
        if let attributed = raw as? NSAttributedString {
            return attributed.string
        }
        return nil
    }

    private func splice(_ value: String, range: UTF16Range, replacement: String) -> String {
        let total = value.utf16.count
        let startOffset = clamp(range.location, to: total)
        let endOffset = clamp(range.location + max(0, range.length), to: total)
        guard startOffset <= endOffset else {
            return value
        }
        let startIndex = String.Index(utf16Offset: startOffset, in: value)
        let endIndex = String.Index(utf16Offset: endOffset, in: value)
        return String(value[..<startIndex]) + replacement + String(value[endIndex...])
    }

    private func clamp(_ value: Int, to upperBound: Int) -> Int {
        min(max(value, 0), max(0, upperBound))
    }
}

private struct PasteboardSnapshot: @unchecked Sendable {
    let items: [[(NSPasteboard.PasteboardType, Data)]]

    static func capture(from pasteboard: NSPasteboard) -> PasteboardSnapshot {
        let snapshots = (pasteboard.pasteboardItems ?? []).map { item -> [(NSPasteboard.PasteboardType, Data)] in
            item.types.compactMap { type in
                guard let data = item.data(forType: type) else { return nil }
                return (type, data)
            }
        }
        return PasteboardSnapshot(items: snapshots)
    }

    func restore(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        let restoredItems: [NSPasteboardItem] = items.map { entries in
            let item = NSPasteboardItem()
            for (type, data) in entries {
                item.setData(data, forType: type)
            }
            return item
        }
        if !restoredItems.isEmpty {
            pasteboard.writeObjects(restoredItems)
        }
    }
}
