package com.scott.koautocorrectkeyboard.core

class SentenceExtractor(
    minimumLength: Int = 2,
    maxLength: Int = 300
) {
    val minimumLength: Int = minimumLength.coerceAtLeast(0)
    val maxLength: Int = maxLength.coerceAtLeast(1)

    fun extract(from: String?, maxLength: Int? = null): ExtractedSentence? {
        if (from.isNullOrEmpty()) return null

        val cps = GraphemeUtils.codePoints(from)
        var trailingStart = cps.size
        while (trailingStart > 0 && GraphemeUtils.isWhitespace(cps[trailingStart - 1])) {
            trailingStart--
        }
        if (trailingStart == 0) return null

        val trailingWhitespace = GraphemeUtils.stringFrom(cps, trailingStart, cps.size)
        val coreEnd = trailingStart

        val paragraphStart = paragraphStart(cps, coreEnd)
        val effectiveMaxLength = (maxLength ?: this.maxLength).coerceAtLeast(1)

        var start = paragraphStart
        if (coreEnd - paragraphStart > effectiveMaxLength) {
            val starts = sentenceStarts(cps, paragraphStart, coreEnd)
            val candidate = starts.firstOrNull {
                it > paragraphStart && coreEnd - it <= effectiveMaxLength
            }
            if (candidate != null) {
                start = candidate
            } else {
                val last = starts.lastOrNull()
                if (last != null && last > paragraphStart) {
                    start = last
                }
            }
        }

        var leadingEnd = start
        while (leadingEnd < coreEnd && (cps[leadingEnd] == ' '.code || cps[leadingEnd] == '\t'.code)) {
            leadingEnd++
        }

        val leadingWhitespace = GraphemeUtils.stringFrom(cps, start, leadingEnd)
        val body = GraphemeUtils.stringFrom(cps, leadingEnd, coreEnd)

        if (body.isEmpty()) return null
        if (GraphemeUtils.codePointLength(body) < minimumLength) return null
        if (!containsMeaningfulCharacter(body)) return null

        return ExtractedSentence(
            leadingWhitespace = leadingWhitespace,
            body = body,
            trailingWhitespace = trailingWhitespace
        )
    }

    fun extractLastCompletedSentence(before: String?): ExtractedLastSentence? {
        if (before.isNullOrEmpty()) return null

        val cps = GraphemeUtils.codePoints(before)
        var contentEnd = cps.size
        while (contentEnd > 0 && GraphemeUtils.isWhitespace(cps[contentEnd - 1])) {
            contentEnd--
        }
        if (contentEnd == 0) return null

        var endedByNewline = false
        for (i in contentEnd until cps.size) {
            if (GraphemeUtils.isNewline(cps[i])) {
                endedByNewline = true
                break
            }
        }

        val sentenceEnd: Int = when {
            isTerminator(cps[contentEnd - 1]) -> contentEnd
            endedByNewline -> contentEnd
            else -> {
                val terminatorIndex = lastTerminatorIndex(cps, contentEnd) ?: return null
                var runEnd = terminatorIndex + 1
                while (runEnd < contentEnd && isTerminator(cps[runEnd])) {
                    runEnd++
                }
                runEnd
            }
        }

        var sentenceStart = 0
        var index = sentenceEnd - 1
        while (index >= 0 && isTerminator(cps[index])) {
            index--
        }
        while (index >= 0) {
            if (GraphemeUtils.isNewline(cps[index])) {
                sentenceStart = index + 1
                break
            }
            if (isTerminator(cps[index])) {
                var after = index + 1
                while (after < sentenceEnd && isTerminator(cps[after])) {
                    after++
                }
                sentenceStart = after
                break
            }
            index--
        }

        var leadingEnd = sentenceStart
        while (leadingEnd < sentenceEnd &&
            (cps[leadingEnd] == ' '.code || cps[leadingEnd] == '\t'.code)
        ) {
            leadingEnd++
        }

        val body = GraphemeUtils.stringFrom(cps, leadingEnd, sentenceEnd)
        if (body.isEmpty()) return null
        if (GraphemeUtils.codePointLength(body) < minimumLength) return null
        if (!containsMeaningfulCharacter(body)) return null

        var immediateEnd = sentenceEnd
        while (immediateEnd < cps.size &&
            (cps[immediateEnd] == ' '.code || cps[immediateEnd] == '\t'.code)
        ) {
            immediateEnd++
        }

        return ExtractedLastSentence(
            prefix = GraphemeUtils.stringFrom(cps, 0, leadingEnd),
            leadingWhitespace = GraphemeUtils.stringFrom(cps, sentenceStart, leadingEnd),
            body = body,
            immediateTrailingWhitespace = GraphemeUtils.stringFrom(cps, sentenceEnd, immediateEnd),
            suffixAfterBody = GraphemeUtils.stringFrom(cps, sentenceEnd, cps.size)
        )
    }

    private fun lastTerminatorIndex(cps: IntArray, coreEnd: Int): Int? {
        var index = coreEnd - 1
        while (index >= 0) {
            if (isTerminator(cps[index])) return index
            index--
        }
        return null
    }

    private fun paragraphStart(cps: IntArray, coreEnd: Int): Int {
        var index = coreEnd - 1
        while (index >= 0) {
            if (GraphemeUtils.isNewline(cps[index])) {
                return index + 1
            }
            index--
        }
        return 0
    }

    private fun sentenceStarts(cps: IntArray, paragraphStart: Int, coreEnd: Int): List<Int> {
        val starts = ArrayList<Int>()
        starts.add(paragraphStart)
        var index = paragraphStart
        while (index < coreEnd) {
            if (!isTerminator(cps[index])) {
                index++
                continue
            }
            while (index < coreEnd && isTerminator(cps[index])) {
                index++
            }
            while (index < coreEnd &&
                (cps[index] == ' '.code || cps[index] == '\t'.code)
            ) {
                index++
            }
            if (index < coreEnd) {
                starts.add(index)
            }
        }
        return starts
    }

    private fun isTerminator(cp: Int): Boolean =
        cp == '.'.code || cp == '?'.code || cp == '!'.code || cp == '。'.code

    private fun containsMeaningfulCharacter(body: String): Boolean {
        val cps = GraphemeUtils.codePoints(body)
        for (cp in cps) {
            if (GraphemeUtils.isLetterOrDigit(cp)) return true
        }
        return false
    }
}
