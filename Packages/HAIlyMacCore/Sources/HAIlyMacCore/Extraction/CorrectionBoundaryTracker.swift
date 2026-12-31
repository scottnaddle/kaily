import Foundation

public struct CorrectionBoundaryTracker: Sendable {
    private struct Key: Hashable, Sendable {
        let elementToken: Int
        let bundleID: String?
        let pid: Int32
    }

    private struct Entry: Sendable {
        let key: Key
        var checkedEnd: Int
        var prefixHash: UInt64
    }

    public let capacity: Int
    private var entries: [Entry] = []

    public init(capacity: Int = 8) {
        self.capacity = max(1, capacity)
    }

    public func boundary(for snapshot: FocusedTextSnapshot) -> Int? {
        let key = Key(
            elementToken: snapshot.elementToken,
            bundleID: snapshot.bundleID,
            pid: snapshot.pid
        )
        guard let entry = entries.first(where: { $0.key == key }) else {
            return nil
        }
        let units = Array(snapshot.value.utf16)
        guard entry.checkedEnd >= 0, entry.checkedEnd <= units.count else {
            return nil
        }
        guard isBoundary(entry.checkedEnd, in: snapshot.value) else {
            return nil
        }
        let hash = Self.fnv1a(units[..<entry.checkedEnd])
        guard hash == entry.prefixHash else {
            return nil
        }
        return entry.checkedEnd
    }

    public mutating func markChecked(
        snapshot: FocusedTextSnapshot,
        checkedEnd: Int
    ) {
        record(
            elementToken: snapshot.elementToken,
            bundleID: snapshot.bundleID,
            pid: snapshot.pid,
            value: snapshot.value,
            checkedEnd: checkedEnd
        )
    }

    public mutating func record(
        elementToken: Int,
        bundleID: String?,
        pid: Int32,
        value: String,
        checkedEnd: Int
    ) {
        let key = Key(elementToken: elementToken, bundleID: bundleID, pid: pid)
        let clampedEnd = min(max(checkedEnd, 0), value.utf16.count)
        guard isBoundary(clampedEnd, in: value) else {
            entries.removeAll { $0.key == key }
            return
        }
        let units = Array(value.utf16)
        let hash = Self.fnv1a(units[..<clampedEnd])
        entries.removeAll { $0.key == key }
        entries.append(Entry(key: key, checkedEnd: clampedEnd, prefixHash: hash))
        if entries.count > capacity {
            entries.removeFirst(entries.count - capacity)
        }
    }

    public mutating func reset() {
        entries.removeAll()
    }

    private func isBoundary(_ offset: Int, in value: String) -> Bool {
        let total = value.utf16.count
        guard offset >= 0, offset <= total else { return false }
        let index = String.Index(utf16Offset: offset, in: value)
        return index.samePosition(in: value.unicodeScalars) != nil
    }

    private static func fnv1a(_ units: ArraySlice<UInt16>) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for unit in units {
            hash ^= UInt64(unit)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return hash
    }
}
