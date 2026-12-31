public struct UndoEntry: Equatable, Sendable {
    public let original: String
    public let corrected: String
    public let trailingWhitespace: String
    public let learnsPersonalization: Bool

    public init(
        original: String,
        corrected: String,
        trailingWhitespace: String,
        learnsPersonalization: Bool = true
    ) {
        self.original = original
        self.corrected = corrected
        self.trailingWhitespace = trailingWhitespace
        self.learnsPersonalization = learnsPersonalization
    }
}
