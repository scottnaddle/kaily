import Foundation

public enum AssistStage: String, CaseIterable, Sendable {
    case keyDown
    case triggerReceived
    case snapshotCommitted
    case extracted
    case preflightDone
    case requestStart
    case responseEnd
    case revalidated
    case applied
    case caretVerified
}

public struct AssistLatencyTrace: Sendable {
    private var marks: [AssistStage: ContinuousClock.Instant] = [:]
    private var order: [AssistStage] = []

    public init() {}

    public mutating func mark(
        _ stage: AssistStage,
        at instant: ContinuousClock.Instant = ContinuousClock().now
    ) {
        if marks[stage] == nil {
            order.append(stage)
        }
        marks[stage] = instant
    }

    public func totalMilliseconds() -> Double? {
        guard let first = order.first,
              let last = order.last,
              let start = marks[first],
              let end = marks[last] else {
            return nil
        }
        return Self.milliseconds(from: start, to: end)
    }

    public func durationMilliseconds(from: AssistStage, to: AssistStage) -> Double? {
        guard let start = marks[from], let end = marks[to] else {
            return nil
        }
        return Self.milliseconds(from: start, to: end)
    }

    public func summary() -> String {
        guard let first = order.first,
              let start = marks[first] else {
            return ""
        }
        var parts: [String] = []
        var previous = start
        for stage in order.dropFirst() {
            guard let instant = marks[stage] else { continue }
            let value = Self.milliseconds(from: previous, to: instant)
            parts.append("\(stage.rawValue)=\(Self.format(value))ms")
            previous = instant
        }
        if let last = order.last, let end = marks[last] {
            let total = Self.milliseconds(from: start, to: end)
            parts.append("total=\(Self.format(total))ms")
        }
        return parts.joined(separator: " ")
    }

    private static func milliseconds(
        from start: ContinuousClock.Instant,
        to end: ContinuousClock.Instant
    ) -> Double {
        let duration = start.duration(to: end)
        let components = duration.components
        return Double(components.seconds) * 1000.0
            + Double(components.attoseconds) / 1_000_000_000_000_000.0
    }

    private static func format(_ value: Double) -> String {
        String(format: "%.1f", value)
    }
}
