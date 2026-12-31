package com.scott.koautocorrectkeyboard

import com.scott.koautocorrectkeyboard.core.ExtractedSentence
import com.scott.koautocorrectkeyboard.core.SentenceExtractor
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SentenceExtractorTest {
    private val extractor = SentenceExtractor()

    @Test
    fun testPeriodTerminator() {
        assertEquals(
            ExtractedSentence("", "안녕하세요.", ""),
            extractor.extract("안녕하세요.")
        )
    }

    @Test
    fun testQuestionTerminator() {
        assertEquals(
            ExtractedSentence("", "어디 가요?", ""),
            extractor.extract("어디 가요?")
        )
    }

    @Test
    fun testExclamationTerminator() {
        assertEquals(
            ExtractedSentence("", "빨리!", ""),
            extractor.extract("빨리!")
        )
    }

    @Test
    fun testFullwidthPeriodTerminator() {
        assertEquals(
            ExtractedSentence("", "안녕하세요。", ""),
            extractor.extract("안녕하세요。")
        )
    }

    @Test
    fun testNewlineTriggerPreservesTrailingNewline() {
        assertEquals(
            ExtractedSentence("", "안녕하세요.", "\n"),
            extractor.extract("안녕하세요.\n")
        )
    }

    @Test
    fun testMultipleSentencesReturnsFullParagraph() {
        assertEquals(
            ExtractedSentence(
                "",
                "첫 번째 문장입니다. 두 번째 문장입니다.",
                ""
            ),
            extractor.extract("첫 번째 문장입니다. 두 번째 문장입니다.")
        )
    }

    @Test
    fun testNewlineSeparatedSentences() {
        assertEquals(
            ExtractedSentence("", "둘째 문장", ""),
            extractor.extract("첫 문장.\n둘째 문장")
        )
    }

    @Test
    fun testTrailingSpacesPreserved() {
        assertEquals(
            ExtractedSentence("", "안녕하세요.", "   "),
            extractor.extract("안녕하세요.   ")
        )
    }

    @Test
    fun testPreservedIndentation() {
        assertEquals(
            ExtractedSentence("  ", "안녕하세요.", "  "),
            extractor.extract("  안녕하세요.  ")
        )
        assertEquals(
            ExtractedSentence("    ", "들여쓴 문장.", ""),
            extractor.extract("첫 줄.\n    들여쓴 문장.")
        )
    }

    @Test
    fun testTerminatorRuns() {
        assertEquals(
            ExtractedSentence("", "정말요?!", ""),
            extractor.extract("정말요?!")
        )
        assertEquals(
            ExtractedSentence("", "그래서...", ""),
            extractor.extract("그래서...")
        )
        assertEquals(
            ExtractedSentence("", "뭐야?! 정말?", ""),
            extractor.extract("뭐야?! 정말?")
        )
    }

    @Test
    fun testReportedCaseExtractsFullParagraph() {
        assertEquals(
            ExtractedSentence(
                "",
                "그런것 같어. 나이 들었는데도 내력이 있어.",
                " "
            ),
            extractor.extract("그런것 같어. 나이 들었는데도 내력이 있어. ")
        )
    }

    @Test
    fun testNewlineBoundaryExtractsOnlyCurrentParagraph() {
        assertEquals(
            ExtractedSentence(
                "",
                "그런것 같어. 나이 들었는데도 내력이 있어.",
                " "
            ),
            extractor.extract("첫 줄 문장.\n그런것 같어. 나이 들었는데도 내력이 있어. ")
        )
    }

    @Test
    fun testLongParagraphSnapsToSentenceBoundaryWithParameter() {
        val first = "첫 번째 문장입니다."
        val second = "두 번째 문장입니다."
        val third = "세 번째 문장입니다."
        val paragraph = "$first $second $third"
        val maxLength = "$second $third".length

        assertEquals(
            ExtractedSentence("", "$second $third", ""),
            extractor.extract(paragraph, maxLength = maxLength)
        )
    }

    @Test
    fun testLongParagraphSnapsToSentenceBoundaryWithInitMaxLength() {
        val first = "첫 번째 문장입니다."
        val second = "두 번째 문장입니다."
        val third = "세 번째 문장입니다."
        val paragraph = "$first $second $third"
        val maxLength = "$second $third".length
        val customExtractor = SentenceExtractor(maxLength = maxLength)

        assertEquals(
            ExtractedSentence("", "$second $third", ""),
            customExtractor.extract(paragraph)
        )
    }

    @Test
    fun testSingleSentenceLongerThanMaxLengthIsExtractedInFull() {
        val longSentence = "가나다라마바사아자차카타파하."
        assertTrue(longSentence.length > 5)
        assertEquals(
            ExtractedSentence("", longSentence, ""),
            extractor.extract(longSentence, maxLength = 5)
        )
    }

    @Test
    fun testLastSentenceLongerThanMaxLengthAfterEarlierSentencesIsExtractedInFull() {
        val longSentence = "가나다라마바사아자차카타파하."
        val paragraph = "짧은 문장. $longSentence"
        assertTrue(longSentence.length > 10)
        assertEquals(
            ExtractedSentence("", longSentence, ""),
            extractor.extract(paragraph, maxLength = 10)
        )
    }

    @Test
    fun testCustomMaxLengthParameterOverridesStoredMaxLength() {
        val first = "첫 번째 문장입니다."
        val second = "두 번째 문장입니다."
        val paragraph = "$first $second"
        val customExtractor = SentenceExtractor(maxLength = 1000)

        assertEquals(
            ExtractedSentence("", second, ""),
            customExtractor.extract(paragraph, maxLength = second.length)
        )
    }

    @Test
    fun testMaxLengthClampedToAtLeastOne() {
        assertEquals(1, SentenceExtractor(maxLength = 0).maxLength)
        assertEquals(1, SentenceExtractor(maxLength = -10).maxLength)
        assertEquals(0, SentenceExtractor(minimumLength = -3).minimumLength)
    }

    @Test
    fun testPunctuationOnlyIsRejected() {
        assertNull(extractor.extract("..."))
        assertNull(extractor.extract("?!"))
        assertNull(extractor.extract("!!!"))
        assertNull(extractor.extract("。"))
    }

    @Test
    fun testTooShortIsRejected() {
        assertNull(extractor.extract("가"))
        assertNull(extractor.extract("a"))
        assertNull(SentenceExtractor(minimumLength = 5).extract("짧은."))
    }

    @Test
    fun testNilEmptyAndWhitespaceOnly() {
        assertNull(extractor.extract(null))
        assertNull(extractor.extract(""))
        assertNull(extractor.extract("   "))
        assertNull(extractor.extract("\n\n"))
        assertNull(extractor.extract(" \t "))
    }
}
