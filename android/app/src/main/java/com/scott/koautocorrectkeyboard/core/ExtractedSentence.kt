package com.scott.koautocorrectkeyboard.core

data class ExtractedSentence(
    val leadingWhitespace: String,
    val body: String,
    val trailingWhitespace: String
)

data class ExtractedLastSentence(
    val prefix: String,
    val leadingWhitespace: String,
    val body: String,
    val immediateTrailingWhitespace: String,
    val suffixAfterBody: String
) {
    val extractedSentence: ExtractedSentence
        get() = ExtractedSentence(
            leadingWhitespace = leadingWhitespace,
            body = body,
            trailingWhitespace = immediateTrailingWhitespace
        )
}
