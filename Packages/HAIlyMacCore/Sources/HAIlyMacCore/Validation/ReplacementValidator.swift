import Foundation

public enum StaleReason: Error, Equatable, Sendable {
    case focusChanged
    case targetTextChanged
    case editedBeforeTarget
    case caretMovedBefore
    case composing
}

public struct ReplacementPlan: Equatable, Sendable {
    public var range: UTF16Range
    public var restoreSelection: UTF16Range

    public var restoreCaret: Int {
        restoreSelection.end
    }

    public init(range: UTF16Range, restoreSelection: UTF16Range) {
        self.range = range
        self.restoreSelection = restoreSelection
    }

    public init(range: UTF16Range, restoreCaret: Int) {
        self.range = range
        self.restoreSelection = UTF16Range(location: restoreCaret, length: 0)
    }
}

public struct ReplacementValidator: Sendable {
    public var strictCaret: Bool

    public init(strictCaret: Bool = false) {
        self.strictCaret = strictCaret
    }

    public func validate(
        original: ExtractionTarget,
        at: FocusedTextSnapshot,
        now: FocusedTextSnapshot,
        replacement: String
    ) -> Result<ReplacementPlan, StaleReason> {
        guard originalSnapshotMatches(at, now) else {
            return .failure(.focusChanged)
        }

        guard !now.hasMarkedText else {
            return .failure(.composing)
        }

        let range = original.replaceRange
        guard range.location >= 0, range.length >= 0 else {
            return .failure(.targetTextChanged)
        }

        guard UTF16Support.prefixUTF16(at.value, length: range.location)
            == UTF16Support.prefixUTF16(now.value, length: range.location) else {
            return .failure(.editedBeforeTarget)
        }

        guard range.end <= now.value.utf16.count,
              UTF16Support.matches(now.value, range: range, expected: original.text) else {
            return .failure(.targetTextChanged)
        }

        if strictCaret {
            guard now.caret == original.caret else {
                return .failure(.caretMovedBefore)
            }
        } else {
            guard now.caret >= range.end else {
                return .failure(.caretMovedBefore)
            }
        }

        let restoreSelection = CaretMath.shift(
            now.selection,
            replacing: range,
            newLength: replacement.utf16.count
        )
        return .success(
            ReplacementPlan(range: range, restoreSelection: restoreSelection)
        )
    }

    private func originalSnapshotMatches(
        _ at: FocusedTextSnapshot,
        _ now: FocusedTextSnapshot
    ) -> Bool {
        at.bundleID == now.bundleID
            && at.pid == now.pid
            && at.elementToken == now.elementToken
    }
}
