import Foundation

enum UTF16Support {
    static func isValidBoundary(_ offset: Int, in value: String) -> Bool {
        guard offset >= 0, offset <= value.utf16.count else { return false }
        let index = String.Index(utf16Offset: offset, in: value)
        return index.samePosition(in: value.unicodeScalars) != nil
    }

    static func clampedOffset(_ offset: Int, in value: String) -> Int {
        min(max(offset, 0), value.utf16.count)
    }

    static func matches(_ value: String, range: UTF16Range, expected: String) -> Bool {
        guard range.location >= 0, range.length >= 0, range.end <= value.utf16.count else {
            return false
        }
        return Array(slice(value, range: range).utf16) == Array(expected.utf16)
    }

    static func slice(_ value: String, range: UTF16Range) -> String {
        guard range.location >= 0,
              range.length >= 0,
              range.end <= value.utf16.count else {
            return ""
        }
        let start = String.Index(utf16Offset: range.location, in: value)
        let end = String.Index(utf16Offset: range.end, in: value)
        return String(value[start..<end])
    }

    static func prefixUTF16(_ value: String, length: Int) -> [UInt16] {
        guard length > 0 else { return [] }
        let units = Array(value.utf16)
        guard length <= units.count else { return units }
        return Array(units[..<length])
    }

    static func isStandaloneJamo(_ scalar: Unicode.Scalar) -> Bool {
        let value = scalar.value
        return (0x3131...0x318E).contains(value) || (0x1100...0x11FF).contains(value)
    }

    static func hasTrailingStandaloneJamo(_ value: String, beforeUTF16Offset offset: Int) -> Bool {
        guard offset > 0, isValidBoundary(offset, in: value) else { return false }
        let end = String.Index(utf16Offset: offset, in: value)
        let prefix = value[..<end]
        for scalar in prefix.unicodeScalars.reversed() {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                continue
            }
            return isStandaloneJamo(scalar)
        }
        return false
    }
}
