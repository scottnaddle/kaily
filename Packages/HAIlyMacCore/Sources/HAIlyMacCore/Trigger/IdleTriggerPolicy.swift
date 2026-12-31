import Foundation

public enum IdleTriggerPolicy {
    private static let epsilon: TimeInterval = 1e-6

    public static func shouldFire(
        delay: TimeInterval,
        now: TimeInterval,
        lastKeyTime: TimeInterval,
        lastKeyIsCharacter: Bool,
        lastTriggerTime: TimeInterval?
    ) -> Bool {
        guard delay > 0 else { return false }
        guard lastKeyIsCharacter else { return false }
        guard now - lastKeyTime >= delay - Self.epsilon else { return false }
        if let lastTriggerTime, lastTriggerTime >= lastKeyTime {
            return false
        }
        return true
    }
}
