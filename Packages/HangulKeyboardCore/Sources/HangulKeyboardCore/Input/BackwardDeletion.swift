import Foundation

public enum BackwardDeletion {
    public static func wordDeleteCount(contextBeforeInput: String?) -> Int {
        guard let context = contextBeforeInput, !context.isEmpty else {
            return 0
        }

        let characters = Array(context)
        var index = characters.count

        while index > 0 && characters[index - 1].isWhitespace {
            index -= 1
        }
        while index > 0 && !characters[index - 1].isWhitespace {
            index -= 1
        }

        return characters.count - index
    }
}
