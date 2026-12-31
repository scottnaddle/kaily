import Foundation

public protocol Sleeper: Sendable {
    func sleep(milliseconds: Int) async throws
}

public struct TaskSleeper: Sleeper {
    public init() {}

    public func sleep(milliseconds: Int) async throws {
        guard milliseconds > 0 else { return }
        try await Task.sleep(for: .milliseconds(milliseconds))
    }
}

public struct ImmediateSleeper: Sleeper {
    public init() {}

    public func sleep(milliseconds: Int) async throws {
        try Task.checkCancellation()
    }
}
