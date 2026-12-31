import Foundation

public enum DoubleSpacePeriod {
    public static let defaultInterval: TimeInterval = 0.35

    private static let ineligiblePunctuation: Set<Character> = [
        ".", ",", "?", "!", ";", ":", "…", "。"
    ]

    public static func shouldReplace(
        contextBeforeInput: String?,
        lastSpaceTap: Date?,
        now: Date,
        lastSpaceWasPlainInsertion: Bool,
        interval: TimeInterval = defaultInterval
    ) -> Bool {
        guard lastSpaceWasPlainInsertion, let lastSpaceTap else {
            return false
        }

        let elapsed = now.timeIntervalSince(lastSpaceTap)
        guard elapsed >= 0, elapsed <= interval + 0.000001 else {
            return false
        }

        guard let context = contextBeforeInput, context.last == " " else {
            return false
        }

        let spaceIndex = context.index(before: context.endIndex)
        guard spaceIndex > context.startIndex else {
            return false
        }

        let preceding = context[context.index(before: spaceIndex)]
        guard !preceding.isWhitespace else {
            return false
        }
        guard !ineligiblePunctuation.contains(preceding) else {
            return false
        }

        return true
    }
}
