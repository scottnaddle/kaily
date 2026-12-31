package com.scott.koautocorrectkeyboard.core

object CorrectionSkipFilter {
    private val trailingPunctuation = setOf('.', '?', '!', '~', '。')

    private val jamoSet = setOf(
        'ㅋ', 'ㅎ', 'ㅠ', 'ㅜ', 'ㅇ', 'ㄱ', 'ㅅ', 'ㄷ', 'ㅈ', 'ㅂ', 'ㄴ', 'ㅁ'
    )

    private val trivialAcknowledgements = setOf(
        "응", "네", "예", "넵", "넹", "어", "웅", "음", "헉", "앗",
        "헐", "와", "굿", "오키", "감사", "고마워", "알겠어", "좋아", "안녕", "수고"
    )

    fun shouldSkip(text: String): Boolean {
        var trimmed = text.trim()
        while (trimmed.isNotEmpty() && trimmed.last() in trailingPunctuation) {
            trimmed = trimmed.dropLast(1)
        }
        trimmed = trimmed.trim()

        if (trimmed.isEmpty()) return true

        val effectiveCharacters = trimmed.filter { character ->
            !character.isWhitespace() && !isPunctuationOrSymbol(character)
        }
        if (effectiveCharacters.isNotEmpty() && effectiveCharacters.all { it in jamoSet }) {
            return true
        }

        val hasHangulSyllable = trimmed.any { it in '\uAC00'..'\uD7A3' }
        val hasASCIILetter = trimmed.any {
            it in 'a'..'z' || it in 'A'..'Z'
        }
        if (!hasHangulSyllable && !hasASCIILetter) {
            return true
        }

        if (trimmed in trivialAcknowledgements) {
            return true
        }

        return false
    }

    private fun isPunctuationOrSymbol(character: Char): Boolean {
        return when (Character.getType(character)) {
            Character.CONNECTOR_PUNCTUATION.toInt(),
            Character.DASH_PUNCTUATION.toInt(),
            Character.START_PUNCTUATION.toInt(),
            Character.END_PUNCTUATION.toInt(),
            Character.INITIAL_QUOTE_PUNCTUATION.toInt(),
            Character.FINAL_QUOTE_PUNCTUATION.toInt(),
            Character.OTHER_PUNCTUATION.toInt(),
            Character.MATH_SYMBOL.toInt(),
            Character.CURRENCY_SYMBOL.toInt(),
            Character.MODIFIER_SYMBOL.toInt(),
            Character.OTHER_SYMBOL.toInt() -> true
            else -> false
        }
    }
}
