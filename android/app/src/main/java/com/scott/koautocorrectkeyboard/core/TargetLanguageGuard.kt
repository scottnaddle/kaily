package com.scott.koautocorrectkeyboard.core

object TargetLanguageGuard {
    fun isAlreadyInTargetLanguage(text: String, target: TranslationLanguage): Boolean {
        val counts = scriptCounts(text)
        if (counts.letterCount == 0) return true

        return when (target) {
            TranslationLanguage.KOREAN ->
                counts.hangul > 0 && counts.hangul >= counts.latin && counts.kana == 0
            TranslationLanguage.ENGLISH, TranslationLanguage.SPANISH ->
                counts.latin > 0 && counts.hangul == 0 && counts.kana == 0 && counts.han == 0
            TranslationLanguage.JAPANESE ->
                counts.kana > 0 && counts.hangul == 0
            TranslationLanguage.CHINESE ->
                counts.han > 0 && counts.hangul == 0 && counts.kana == 0 && counts.latin == 0
        }
    }

    private data class ScriptCounts(
        val hangul: Int,
        val latin: Int,
        val kana: Int,
        val han: Int
    ) {
        val letterCount: Int
            get() = hangul + latin + kana + han
    }

    private fun scriptCounts(text: String): ScriptCounts {
        var hangul = 0
        var latin = 0
        var kana = 0
        var han = 0
        var offset = 0
        while (offset < text.length) {
            val cp = text.codePointAt(offset)
            offset += Character.charCount(cp)
            when {
                cp in 0xAC00..0xD7A3 || cp in 0x1100..0x11FF || cp in 0x3130..0x318F ->
                    hangul++
                cp in 0x3040..0x30FF -> kana++
                cp in 0x4E00..0x9FFF -> han++
                cp in 0x41..0x5A || cp in 0x61..0x7A || cp in 0xC0..0x024F -> latin++
            }
        }
        return ScriptCounts(hangul, latin, kana, han)
    }
}
