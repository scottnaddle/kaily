package com.scott.koautocorrectkeyboard

import com.scott.koautocorrectkeyboard.core.CorrectionSkipFilter
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class CorrectionSkipFilterTest {
    @Test
    fun testSkipsEmptyAndWhitespaceAndPunctuationOnly() {
        for (text in listOf("", "   ", "\n\t", ".", "?", "!", "~", "。", "...", "?!")) {
            assertTrue("Expected skip for [$text]", CorrectionSkipFilter.shouldSkip(text))
        }
    }

    @Test
    fun testSkipsPureJamoLaughterCryingAndFillers() {
        for (text in listOf(
            "ㅋㅋ", "ㅋㅋㅋ", "ㅎㅎ", "ㅠㅠ", "ㅜㅜ", "ㅇㅇ", "ㅇㅋ",
            "ㄱㅅ", "ㄴㄴ", "ㅋㅋㅋㅋ!", "ㅎㅎ...", "ㅠㅠ ", "ㅁㅁ"
        )) {
            assertTrue("Expected skip for [$text]", CorrectionSkipFilter.shouldSkip(text))
        }
    }

    @Test
    fun testSkipsNumbersPunctuationSymbolsAndEmoji() {
        for (text in listOf("123", "123.456", "😂", "👍👍", "ㅋㅋ😂", "!!!", "#@\$", "2026-12-26")) {
            assertTrue("Expected skip for [$text]", CorrectionSkipFilter.shouldSkip(text))
        }
    }

    @Test
    fun testSkipsExactTrivialAcknowledgements() {
        for (text in listOf(
            "응", "네", "예", "넵", "넹", "어", "웅", "음", "헉", "앗",
            "헐", "와", "굿", "오키", "감사", "고마워", "알겠어", "좋아", "안녕", "수고",
            " 응 ", "응.", "네!", "고마워~", "좋아。"
        )) {
            assertTrue("Expected skip for [$text]", CorrectionSkipFilter.shouldSkip(text))
        }
    }

    @Test
    fun testDoesNotSkipRealWordsAndSentences() {
        for (text in listOf(
            "바",
            "그런것 같어.",
            "웅 알겠어 이따 7시에 역 앞에서 바",
            "오늘 날씨가 좋아요.",
            "네네 알겠습니다",
            "응 응",
            "Hello",
            "응 그래서?"
        )) {
            assertFalse("Expected not to skip [$text]", CorrectionSkipFilter.shouldSkip(text))
        }
    }
}
