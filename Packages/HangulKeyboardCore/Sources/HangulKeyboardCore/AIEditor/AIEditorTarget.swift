import Foundation

public struct AIEditorTarget: Equatable, Sendable {
    public let body: String
    public let trailingWhitespace: String

    public init(body: String, trailingWhitespace: String) {
        self.body = body
        self.trailingWhitespace = trailingWhitespace
    }
}

public enum AIEditorTargetExtractor {
    public static let maxBodyCharacters = 500
    private static let boundarySearchCharacters = 40

    public static func extract(from before: String?) -> AIEditorTarget? {
        guard let before, !before.isEmpty else { return nil }

        let paragraph: String
        if let lastNewline = before.lastIndex(where: { $0.isNewline }) {
            paragraph = String(before[before.index(after: lastNewline)...])
        } else {
            paragraph = before
        }

        let characters = Array(paragraph)
        var trailingStart = characters.count
        while trailingStart > 0, characters[trailingStart - 1].isWhitespace {
            trailingStart -= 1
        }
        guard trailingStart > 0 else { return nil }

        let trailingWhitespace = String(characters[trailingStart...])
        var bodyCharacters = Array(characters[..<trailingStart])
        while let first = bodyCharacters.first, first == " " || first == "\t" {
            bodyCharacters.removeFirst()
        }
        guard !bodyCharacters.isEmpty else { return nil }

        if bodyCharacters.count > maxBodyCharacters {
            var window = Array(bodyCharacters.suffix(maxBodyCharacters))
            let searchLimit = min(boundarySearchCharacters, window.count)
            if let boundary = window[..<searchLimit].firstIndex(where: { $0.isWhitespace }) {
                window = Array(window[(boundary + 1)...])
                while let first = window.first, first.isWhitespace {
                    window.removeFirst()
                }
            }
            bodyCharacters = window
        }

        let body = String(bodyCharacters)
        guard !body.isEmpty else { return nil }
        return AIEditorTarget(body: body, trailingWhitespace: trailingWhitespace)
    }
}
