package com.scott.koautocorrectkeyboard.core

internal object GraphemeUtils {
    fun graphemes(text: String): List<String> {
        val cps = text.codePoints().toArray()
        val result = ArrayList<String>()
        var i = 0
        while (i < cps.size) {
            val start = i
            val first = cps[i++]
            if (first == 0x0D && i < cps.size && cps[i] == 0x0A) {
                i++
            } else if (isRegionalIndicator(first) && i < cps.size && isRegionalIndicator(cps[i])) {
                i++
            }
            while (i < cps.size) {
                val cp = cps[i]
                if (isExtender(cp) || cp == 0x20E3) {
                    i++
                } else if (cp == 0x200D) {
                    i++
                    if (i < cps.size) i++
                } else {
                    break
                }
            }
            result.add(String(cps, start, i - start))
        }
        return result
    }

    fun codePoints(text: String): IntArray = text.codePoints().toArray()

    fun stringFrom(cps: IntArray, start: Int, end: Int): String = String(cps, start, end - start)

    fun codePointLength(text: String): Int = text.codePointCount(0, text.length)

    fun codePointLength(cps: IntArray, start: Int, end: Int): Int = end - start

    fun isWhitespace(cp: Int): Boolean =
        Character.isWhitespace(cp) || Character.isSpaceChar(cp) || cp == 0xFEFF

    fun isNewline(cp: Int): Boolean =
        cp == 0x0A || cp == 0x0D || cp == 0x0B || cp == 0x0C || cp == 0x85 ||
            cp == 0x2028 || cp == 0x2029

    fun containsNewline(text: String): Boolean {
        var i = 0
        while (i < text.length) {
            val cp = text.codePointAt(i)
            if (isNewline(cp)) return true
            i += Character.charCount(cp)
        }
        return false
    }

    fun isLetterOrDigit(cp: Int): Boolean =
        Character.isLetter(cp) || Character.isDigit(cp)

    private fun isRegionalIndicator(cp: Int): Boolean = cp in 0x1F1E6..0x1F1FF

    private fun isExtender(cp: Int): Boolean {
        if (cp in 0xFE00..0xFE0F) return true
        if (cp in 0xE0100..0xE01EF) return true
        if (cp in 0x1F3FB..0x1F3FF) return true
        if (cp in 0xE0020..0xE007F) return true
        return when (Character.getType(cp)) {
            Character.NON_SPACING_MARK.toInt(),
            Character.COMBINING_SPACING_MARK.toInt(),
            Character.ENCLOSING_MARK.toInt() -> true
            else -> false
        }
    }
}
