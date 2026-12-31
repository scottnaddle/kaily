import Foundation

public enum AutoCapitalizationMode: Equatable, Sendable {
    case none
    case words
    case sentences
    case allCharacters
}

public enum AutoCapitalization {
    private static let sentenceTerminators: Set<Character> = [".", "?", "!"]

    public static func shouldCapitalize(
        contextBeforeInput: String?,
        mode: AutoCapitalizationMode
    ) -> Bool {
        switch mode {
        case .none:
            return false
        case .allCharacters:
            return true
        case .words:
            guard let context = contextBeforeInput, !context.isEmpty else {
                return true
            }
            return context.last?.isWhitespace == true
        case .sentences:
            guard let context = contextBeforeInput, !context.isEmpty else {
                return true
            }

            var index = context.endIndex
            while index > context.startIndex {
                let previous = context.index(before: index)
                guard context[previous].isWhitespace else { break }
                index = previous
            }

            if index == context.startIndex {
                return true
            }
            guard index < context.endIndex else {
                return false
            }

            let trailingWhitespace = context[index...]
            if trailingWhitespace.contains(where: { $0.isNewline }) {
                return true
            }
            return sentenceTerminators.contains(context[context.index(before: index)])
        }
    }
}
