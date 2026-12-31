import Foundation

public enum ReplacementVerificationResult: Equatable, Sendable {
    case matchesExpected
    case matchesOld
    case other
}

public enum ReplacementVerification {
    public static func classify(
        read: String?,
        expected: String,
        old: String?
    ) -> ReplacementVerificationResult {
        guard let read else {
            return .other
        }
        if normalizedEquals(read, expected) {
            return .matchesExpected
        }
        if let old, normalizedEquals(read, old) {
            return .matchesOld
        }
        return .other
    }

    public static func normalizedEquals(_ lhs: String, _ rhs: String) -> Bool {
        if lhs == rhs {
            return true
        }
        let left = normalize(lhs)
        let right = normalize(rhs)
        if left == right {
            return true
        }
        return droppingSingleTrailingNewline(left) == droppingSingleTrailingNewline(right)
    }

    private static func normalize(_ value: String) -> String {
        var result = value
        result = result.replacingOccurrences(of: "\r\n", with: "\n")
        result = result.replacingOccurrences(of: "\r", with: "\n")
        result = result.replacingOccurrences(of: "\u{00A0}", with: " ")
        return result
    }

    private static func droppingSingleTrailingNewline(_ value: String) -> String {
        if value.hasSuffix("\n") {
            return String(value.dropLast())
        }
        return value
    }
}
