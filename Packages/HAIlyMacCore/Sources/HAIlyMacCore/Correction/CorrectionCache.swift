import Foundation
import HangulKeyboardCore

public struct CorrectionCacheKey: Hashable, Sendable {
    public let provider: CorrectionProvider
    public let model: String
    public let mode: String
    public let targetLanguage: String?
    public let text: String

    public init(
        provider: CorrectionProvider,
        model: String,
        mode: String = "correct",
        targetLanguage: String? = nil,
        text: String
    ) {
        self.provider = provider
        self.model = model
        self.mode = mode
        self.targetLanguage = targetLanguage
        self.text = text
    }
}

public final class CorrectionCache: @unchecked Sendable {
    private struct Entry {
        let value: String
        let createdAt: Date
    }

    public let capacity: Int
    public let ttl: TimeInterval
    private let clock: @Sendable () -> Date
    private let lock = NSLock()
    private var entries: [CorrectionCacheKey: Entry] = [:]
    private var order: [CorrectionCacheKey] = []

    public init(
        capacity: Int = 64,
        ttl: TimeInterval = 600,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.capacity = max(1, capacity)
        self.ttl = max(0, ttl)
        self.clock = clock
    }

    public func get(_ key: CorrectionCacheKey) -> String? {
        lock.lock()
        defer { lock.unlock() }
        pruneExpiredLocked()
        guard let entry = entries[key] else {
            return nil
        }
        touchLocked(key)
        return entry.value
    }

    public func set(_ value: String, for key: CorrectionCacheKey) {
        lock.lock()
        defer { lock.unlock() }
        pruneExpiredLocked()
        entries[key] = Entry(value: value, createdAt: clock())
        touchLocked(key)
        while order.count > capacity, let oldest = order.first {
            order.removeFirst()
            entries[oldest] = nil
        }
    }

    public func removeAll() {
        lock.lock()
        entries.removeAll()
        order.removeAll()
        lock.unlock()
    }

    private func touchLocked(_ key: CorrectionCacheKey) {
        order.removeAll { $0 == key }
        order.append(key)
    }

    private func pruneExpiredLocked() {
        let now = clock()
        let expired = order.filter { key in
            guard let entry = entries[key] else { return true }
            return now.timeIntervalSince(entry.createdAt) >= ttl
        }
        for key in expired {
            entries[key] = nil
        }
        order.removeAll { entries[$0] == nil }
    }
}
