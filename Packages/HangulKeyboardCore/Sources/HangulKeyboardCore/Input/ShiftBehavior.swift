import Foundation

public enum ShiftState: Equatable, Sendable {
    case off
    case once
    case locked

    public var isActive: Bool {
        self != .off
    }
}

public enum ShiftBehavior {
    public static let defaultDoubleTapInterval: TimeInterval = 0.35

    public static func nextState(
        current: ShiftState,
        lastShiftTap: Date?,
        now: Date,
        doubleTapInterval: TimeInterval = defaultDoubleTapInterval
    ) -> (state: ShiftState, lastShiftTap: Date?) {
        switch current {
        case .off:
            return (.once, now)
        case .once:
            if let lastShiftTap {
                let elapsed = now.timeIntervalSince(lastShiftTap)
                if elapsed >= 0, elapsed <= doubleTapInterval + 0.000001 {
                    return (.locked, nil)
                }
            }
            return (.off, nil)
        case .locked:
            return (.off, nil)
        }
    }
}
