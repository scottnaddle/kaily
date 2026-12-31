import Foundation

/// Last completed sentence plus the text that sits before it.
/// `suffixAfterBody` is everything after `body` in the original context,
/// including immediate trailing whitespace and any later typing.
public struct ExtractedLastSentence: Equatable, Sendable {
    public let prefix: String
    public let leadingWhitespace: String
    public let body: String
    public let immediateTrailingWhitespace: String
    public let suffixAfterBody: String

    public init(
        prefix: String,
        leadingWhitespace: String,
        body: String,
        immediateTrailingWhitespace: String,
        suffixAfterBody: String
    ) {
        self.prefix = prefix
        self.leadingWhitespace = leadingWhitespace
        self.body = body
        self.immediateTrailingWhitespace = immediateTrailingWhitespace
        self.suffixAfterBody = suffixAfterBody
    }

    public var extractedSentence: ExtractedSentence {
        ExtractedSentence(
            leadingWhitespace: leadingWhitespace,
            body: body,
            trailingWhitespace: immediateTrailingWhitespace
        )
    }
}
