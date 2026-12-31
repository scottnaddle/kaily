public struct ComposerDelta: Equatable, Sendable {
    public let deleteCount: Int
    public let insertText: String

    public init(deleteCount: Int, insertText: String) {
        self.deleteCount = deleteCount
        self.insertText = insertText
    }

    public static let empty = ComposerDelta(deleteCount: 0, insertText: "")
}
