import Foundation

public enum KeyCommitPhase: Equatable, Sendable {
    case down
    case up
}

public enum KeyCommitPolicy {
    public enum KeyRole: Equatable, Sendable {
        case character
        case shift
        case backspace
        case modeSwitch
        case globe
        case space
        case returnKey
    }

    public static func commitPhase(for role: KeyRole) -> KeyCommitPhase {
        switch role {
        case .character, .shift, .backspace:
            return .down
        case .modeSwitch, .globe, .space, .returnKey:
            return .up
        }
    }
}
