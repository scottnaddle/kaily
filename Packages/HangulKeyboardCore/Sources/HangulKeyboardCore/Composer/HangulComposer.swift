import LibHangul
import os

public final class HangulComposer: @unchecked Sendable {
    private struct State {
        var context: HangulInputContext
        var displayedPreedit: String = ""
    }

    private let lock: OSAllocatedUnfairLock<State>

    public init() {
        let context = HangulInputContext(keyboard: "2")
        lock = OSAllocatedUnfairLock(uncheckedState: State(context: context))
    }

    public var preedit: String {
        lock.withLockUnchecked { state in
            state.displayedPreedit
        }
    }

    public func process(_ ascii: Character) -> ComposerDelta {
        lock.withLockUnchecked { state in
            _ = state.context.process(ascii)
            let commit = Self.ucsToString(state.context.getCommitString())
            let newPreedit = Self.ucsToString(state.context.getPreeditString())
            let target = commit + newPreedit
            let delta = Self.delta(from: state.displayedPreedit, to: target)
            state.displayedPreedit = newPreedit
            return delta
        }
    }

    public func backspace() -> ComposerDelta? {
        lock.withLockUnchecked { state in
            guard !state.displayedPreedit.isEmpty else { return nil }
            _ = state.context.backspace()
            let newPreedit = Self.ucsToString(state.context.getPreeditString())
            let delta = Self.delta(from: state.displayedPreedit, to: newPreedit)
            state.displayedPreedit = newPreedit
            return delta
        }
    }

    public func flush() -> ComposerDelta {
        lock.withLockUnchecked { state in
            guard !state.displayedPreedit.isEmpty else { return .empty }
            let flushed = Self.ucsToString(state.context.flush())
            let delta = Self.delta(from: state.displayedPreedit, to: flushed)
            state.displayedPreedit = ""
            return delta
        }
    }

    public func reset() {
        lock.withLockUnchecked { state in
            state.context.reset()
            state.displayedPreedit = ""
        }
    }

    private static func delta(from old: String, to new: String) -> ComposerDelta {
        let oldCharacters = Array(old)
        let newCharacters = Array(new)
        var commonCount = 0
        while commonCount < oldCharacters.count,
              commonCount < newCharacters.count,
              oldCharacters[commonCount] == newCharacters[commonCount] {
            commonCount += 1
        }
        let deleteCount = oldCharacters.count - commonCount
        let insertText = String(newCharacters[commonCount...])
        return ComposerDelta(deleteCount: deleteCount, insertText: insertText)
    }

    private static func ucsToString(_ scalars: [UCSChar]) -> String {
        String(String.UnicodeScalarView(scalars.compactMap { scalar in
            UnicodeScalar(HangulCharacter.jamoToCJamo(scalar))
        }))
    }
}
