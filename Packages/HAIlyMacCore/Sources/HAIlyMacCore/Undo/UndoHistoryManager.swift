import Foundation

public struct UndoRecord: Equatable, Sendable, Codable {
    public var original: String
    public var corrected: String
    public var bundleID: String?
    public var range: UTF16Range
    public var timestamp: Date
    public var elementToken: Int

    public init(
        original: String,
        corrected: String,
        bundleID: String? = nil,
        range: UTF16Range,
        timestamp: Date = Date(),
        elementToken: Int = 0
    ) {
        self.original = original
        self.corrected = corrected
        self.bundleID = bundleID
        self.range = range
        self.timestamp = timestamp
        self.elementToken = elementToken
    }
}

public enum UndoFailure: Error, Equatable, Sendable {
    case expired
    case textChanged
    case otherApp
}

public final class UndoHistoryManager: @unchecked Sendable {
    private static let searchRadius = 200

    private let window: TimeInterval
    private let capacity: Int
    private let clock: @Sendable () -> Date
    private let lock = NSLock()
    private var records: [UndoRecord] = []

    public init(
        window: TimeInterval = 30,
        capacity: Int = 10,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.window = max(0, window)
        self.capacity = max(1, capacity)
        self.clock = clock
    }

    public func record(_ record: UndoRecord) {
        lock.lock()
        defer { lock.unlock() }

        let now = clock()
        pruneExpiredLocked(now: now)
        records.append(record)
        if records.count > capacity {
            records.removeFirst(records.count - capacity)
        }
    }

    public func record(
        original: String,
        corrected: String,
        bundleID: String?,
        range: UTF16Range,
        elementToken: Int
    ) {
        record(
            UndoRecord(
                original: original,
                corrected: corrected,
                bundleID: bundleID,
                range: range,
                timestamp: clock(),
                elementToken: elementToken
            )
        )
    }

    public func latest(for bundleID: String?) -> UndoRecord? {
        lock.lock()
        defer { lock.unlock() }

        let now = clock()
        pruneExpiredLocked(now: now)
        return records
            .filter { $0.bundleID == bundleID }
            .max { $0.timestamp < $1.timestamp }
    }

    public func reversePlan(
        for record: UndoRecord,
        current: FocusedTextSnapshot
    ) -> Result<ReplacementPlan, UndoFailure> {
        let now = clock()
        if now.timeIntervalSince(record.timestamp) >= window {
            return .failure(.expired)
        }
        guard record.bundleID == current.bundleID else {
            return .failure(.otherApp)
        }

        let originalUnits = Array(record.original.utf16)
        let correctedUnits = Array(record.corrected.utf16)
        guard !correctedUnits.isEmpty else {
            return .failure(.textChanged)
        }

        let currentUnits = Array(current.value.utf16)
        guard correctedUnits.count <= currentUnits.count else {
            return .failure(.textChanged)
        }

        let targetStart = record.range.location
        let minStart = max(0, targetStart - Self.searchRadius)
        let maxStart = min(
            currentUnits.count - correctedUnits.count,
            targetStart + Self.searchRadius
        )
        guard minStart <= maxStart else {
            return .failure(.textChanged)
        }

        var candidates: [Int] = []
        for start in minStart...maxStart {
            let end = start + correctedUnits.count
            guard UTF16Support.isValidBoundary(start, in: current.value),
                  UTF16Support.isValidBoundary(end, in: current.value) else {
                continue
            }
            if currentUnits[start..<end].elementsEqual(correctedUnits) {
                candidates.append(start)
            }
        }
        guard !candidates.isEmpty else {
            return .failure(.textChanged)
        }

        let nearestDistance = candidates
            .map { abs($0 - targetStart) }
            .min() ?? Int.max
        let nearest = candidates.filter { abs($0 - targetStart) == nearestDistance }
        guard nearest.count == 1, let start = nearest.first else {
            return .failure(.textChanged)
        }

        let range = UTF16Range(location: start, length: correctedUnits.count)
        let restoreSelection = CaretMath.shift(
            current.selection,
            replacing: range,
            newLength: originalUnits.count
        )
        return .success(
            ReplacementPlan(
                range: range,
                restoreSelection: restoreSelection
            )
        )
    }

    public func consume(_ record: UndoRecord) {
        lock.lock()
        defer { lock.unlock() }
        if let index = records.lastIndex(of: record) {
            records.remove(at: index)
        }
    }

    private func pruneExpiredLocked(now: Date) {
        records.removeAll { now.timeIntervalSince($0.timestamp) >= window }
    }
}
