import Foundation

public struct UTF16Range: Equatable, Hashable, Sendable, Codable {
    public var location: Int
    public var length: Int

    public static let zero = UTF16Range(location: 0, length: 0)

    public init(location: Int, length: Int) {
        self.location = location
        self.length = length
    }

    public var end: Int {
        location + length
    }

    public var isEmpty: Bool {
        length == 0
    }

    public var nsRange: NSRange {
        NSRange(location: location, length: length)
    }

    public init(nsRange: NSRange) {
        self.location = nsRange.location
        self.length = nsRange.length
    }

    public func contains(_ offset: Int) -> Bool {
        offset >= location && offset < end
    }

    public func clamped(toUTF16Length totalLength: Int) -> UTF16Range {
        let total = max(0, totalLength)
        let start = min(max(location, 0), total)
        let rawEnd = location + max(0, length)
        let end = min(max(rawEnd, start), total)
        return UTF16Range(location: start, length: end - start)
    }
}
