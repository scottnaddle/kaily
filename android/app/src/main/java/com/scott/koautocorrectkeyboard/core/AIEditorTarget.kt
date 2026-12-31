package com.scott.koautocorrectkeyboard.core

data class AIEditorTarget(
    val body: String,
    val trailingWhitespace: String
)

object AIEditorTargetExtractor {
    const val maxBodyCharacters = 500
    private const val boundarySearchCharacters = 40

    fun extract(from: String?): AIEditorTarget? {
        if (from.isNullOrEmpty()) return null

        var lastNewline = -1
        for (i in from.indices) {
            if (isNewline(from[i])) lastNewline = i
        }
        val paragraph = if (lastNewline >= 0) from.substring(lastNewline + 1) else from

        var trailingStart = paragraph.length
        while (trailingStart > 0 && paragraph[trailingStart - 1].isWhitespace()) {
            trailingStart--
        }
        if (trailingStart == 0) return null

        val trailingWhitespace = paragraph.substring(trailingStart)
        var body = paragraph.substring(0, trailingStart)
        var bodyStart = 0
        while (bodyStart < body.length && (body[bodyStart] == ' ' || body[bodyStart] == '\t')) {
            bodyStart++
        }
        body = body.substring(bodyStart)
        if (body.isEmpty()) return null

        if (body.length > maxBodyCharacters) {
            var window = body.takeLast(maxBodyCharacters)
            val searchLimit = minOf(boundarySearchCharacters, window.length)
            var boundary = -1
            for (i in 0 until searchLimit) {
                if (window[i].isWhitespace()) {
                    boundary = i
                    break
                }
            }
            if (boundary >= 0) {
                window = window.substring(boundary + 1)
                var start = 0
                while (start < window.length && window[start].isWhitespace()) start++
                window = window.substring(start)
            }
            body = window
        }

        if (body.isEmpty()) return null
        return AIEditorTarget(body = body, trailingWhitespace = trailingWhitespace)
    }

    private fun isNewline(character: Char): Boolean =
        character == '\n' || character == '\r' ||
            character == '\u2028' || character == '\u2029'
}
