public struct ExtractedSentence: Equatable, Sendable {
    public let leadingWhitespace: String
    public let body: String
    public let trailingWhitespace: String

    public init(
        leadingWhitespace: String,
        body: String,
        trailingWhitespace: String
    ) {
        self.leadingWhitespace = leadingWhitespace
        self.body = body
        self.trailingWhitespace = trailingWhitespace
    }
}
