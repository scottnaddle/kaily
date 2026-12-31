package com.scott.koautocorrectkeyboard

import com.scott.koautocorrectkeyboard.core.ComposerDelta
import com.scott.koautocorrectkeyboard.core.HangulComposer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class HangulComposerTest {
    private fun apply(delta: ComposerDelta, buffer: StringBuilder) {
        if (delta.deleteCount > 0) {
            buffer.setLength(buffer.length - delta.deleteCount)
        }
        buffer.append(delta.insertText)
    }

    private fun type(keys: String, composer: HangulComposer, buffer: StringBuilder) {
        for (key in keys) {
            apply(composer.process(key), buffer)
        }
    }

    @Test
    fun testGanada() {
        val composer = HangulComposer()
        val buffer = StringBuilder()
        type("rkskek", composer, buffer)
        assertEquals("가나다", buffer.toString())
    }

    @Test
    fun testAnnyeonghaseyo() {
        val composer = HangulComposer()
        val buffer = StringBuilder()
        type("dkssudgktpdy", composer, buffer)
        assertEquals("안녕하세요", buffer.toString())
    }

    @Test
    fun testDoubleConsonant() {
        val composer = HangulComposer()
        val buffer = StringBuilder()
        type("Rk", composer, buffer)
        assertEquals("까", buffer.toString())
        assertEquals("까", composer.preedit)
    }

    @Test
    fun testDoubleVowel() {
        val composer = HangulComposer()
        val buffer = StringBuilder()
        type("dO", composer, buffer)
        assertEquals("얘", buffer.toString())
    }

    @Test
    fun testShiftedKeys() {
        val cases = mapOf(
            "Rk" to "까",
            "Wk" to "짜",
            "Ek" to "따",
            "Qk" to "빠",
            "Tk" to "싸",
            "dO" to "얘",
            "dP" to "예"
        )
        for ((keys, expected) in cases) {
            val composer = HangulComposer()
            val buffer = StringBuilder()
            type(keys, composer, buffer)
            assertEquals(expected, buffer.toString())
        }
    }

    @Test
    fun testCompoundVowelWa() {
        val composer = HangulComposer()
        val buffer = StringBuilder()
        type("rhk", composer, buffer)
        assertEquals("과", buffer.toString())
    }

    @Test
    fun testAllCompoundVowels() {
        val cases = mapOf(
            "rhk" to "과", // ㅘ
            "rho" to "괘", // ㅙ
            "rhl" to "괴", // ㅚ
            "rnj" to "궈", // ㅝ
            "rnp" to "궤", // ㅞ
            "rnl" to "귀", // ㅟ
            "rml" to "긔"  // ㅢ
        )
        for ((keys, expected) in cases) {
            val composer = HangulComposer()
            val buffer = StringBuilder()
            type(keys, composer, buffer)
            assertEquals("keys=$keys", expected, buffer.toString())
        }
    }

    @Test
    fun testFinalConsonantMovesToNextSyllable() {
        val composer = HangulComposer()
        val buffer = StringBuilder()
        type("ekfr", composer, buffer)
        assertEquals("닭", buffer.toString())
        type("k", composer, buffer)
        assertEquals("달가", buffer.toString())
    }

    @Test
    fun testCompoundFinalConsonantGS() {
        val composer = HangulComposer()
        val buffer = StringBuilder()
        type("rkrt", composer, buffer)
        assertEquals("갃", buffer.toString())
    }

    @Test
    fun testCompoundFinalConsonantBS() {
        val composer = HangulComposer()
        val buffer = StringBuilder()
        type("rkqt", composer, buffer)
        assertEquals("값", buffer.toString())
    }

    @Test
    fun testAllCompoundFinals() {
        val cases = mapOf(
            "rkrt" to "갃", // ㄳ
            "dksw" to "앉", // ㄵ
            "dksg" to "않", // ㄶ
            "ekfr" to "닭", // ㄺ
            "tkfa" to "삶", // ㄻ
            "ekfq" to "닯", // ㄼ
            "ekft" to "닰", // ㄽ
            "ekfx" to "닱", // ㄾ
            "ekfv" to "닲", // ㄿ
            "ekfg" to "닳", // ㅀ
            "djqt" to "없", // ㅄ
            "sjt" to "넛",
            "sjrt" to "넋"
        )
        for ((keys, expected) in cases) {
            val composer = HangulComposer()
            val buffer = StringBuilder()
            type(keys, composer, buffer)
            assertEquals("keys=$keys", expected, buffer.toString())
        }
    }

    @Test
    fun testFineGrainedBackspace() {
        val composer = HangulComposer()
        val buffer = StringBuilder()
        type("rks", composer, buffer)
        assertEquals("간", buffer.toString())
        assertEquals("간", composer.preedit)

        val first = composer.backspace()
        assertNotNull(first)
        apply(first!!, buffer)
        assertEquals("가", composer.preedit)
        assertEquals("가", buffer.toString())

        val second = composer.backspace()
        assertNotNull(second)
        apply(second!!, buffer)
        assertEquals("ㄱ", composer.preedit)
        assertEquals("ㄱ", buffer.toString())

        val third = composer.backspace()
        assertNotNull(third)
        apply(third!!, buffer)
        assertEquals("", composer.preedit)
        assertEquals("", buffer.toString())

        assertNull(composer.backspace())
    }

    @Test
    fun testCompoundFinalBackspaceDecomposition() {
        val composer = HangulComposer()
        val buffer = StringBuilder()
        type("ekfr", composer, buffer)
        assertEquals("닭", buffer.toString())

        apply(composer.backspace()!!, buffer)
        assertEquals("달", buffer.toString())
        apply(composer.backspace()!!, buffer)
        assertEquals("다", buffer.toString())
        apply(composer.backspace()!!, buffer)
        assertEquals("ㄷ", buffer.toString())
        apply(composer.backspace()!!, buffer)
        assertEquals("", buffer.toString())
        assertNull(composer.backspace())
    }

    @Test
    fun testCompoundVowelBackspaceDecomposition() {
        val composer = HangulComposer()
        val buffer = StringBuilder()
        type("rhk", composer, buffer)
        assertEquals("과", buffer.toString())

        apply(composer.backspace()!!, buffer)
        assertEquals("고", buffer.toString())
        apply(composer.backspace()!!, buffer)
        assertEquals("ㄱ", buffer.toString())
        apply(composer.backspace()!!, buffer)
        assertEquals("", buffer.toString())
    }

    @Test
    fun testComposerDeltaOnMockBuffer() {
        val composer = HangulComposer()
        val buffer = StringBuilder()

        val first = composer.process('r')
        assertEquals(ComposerDelta(0, "ㄱ"), first)
        apply(first, buffer)
        assertEquals("ㄱ", buffer.toString())

        val second = composer.process('k')
        assertEquals(ComposerDelta(1, "가"), second)
        apply(second, buffer)
        assertEquals("가", buffer.toString())

        val third = composer.process('s')
        assertEquals(ComposerDelta(1, "간"), third)
        apply(third, buffer)
        assertEquals("간", buffer.toString())

        val fourth = composer.process('k')
        apply(fourth, buffer)
        assertEquals("가나", buffer.toString())
    }

    @Test
    fun testFlushAndReset() {
        val composer = HangulComposer()
        val buffer = StringBuilder()
        type("rkskek", composer, buffer)
        assertEquals("가나다", buffer.toString())
        assertFalse(composer.preedit.isEmpty())

        val flushed = composer.flush()
        apply(flushed, buffer)
        assertEquals("가나다", buffer.toString())
        assertEquals("", composer.preedit)
        assertEquals(ComposerDelta.EMPTY, composer.flush())
        assertNull(composer.backspace())

        val secondBuffer = StringBuilder()
        type("rk", composer, secondBuffer)
        assertEquals("가", composer.preedit)
        composer.reset()
        assertEquals("", composer.preedit)
        assertNull(composer.backspace())

        val thirdBuffer = StringBuilder()
        type("rk", composer, thirdBuffer)
        assertEquals("가", thirdBuffer.toString())
    }

    @Test
    fun testNonHangulFlushesPreedit() {
        val composer = HangulComposer()
        val buffer = StringBuilder()
        type("rk", composer, buffer)
        assertEquals("가", buffer.toString())

        val space = composer.process(' ')
        apply(space, buffer)
        assertEquals("가 ", buffer.toString())
        assertEquals("", composer.preedit)
        assertNull(composer.backspace())

        type("rk", composer, buffer)
        assertEquals("가 가", buffer.toString())

        val punctuation = composer.process('.')
        apply(punctuation, buffer)
        assertEquals("가 가.", buffer.toString())
        assertEquals("", composer.preedit)
    }

    @Test
    fun testStandaloneJamoRendering() {
        val composer = HangulComposer()
        val buffer = StringBuilder()
        type("h", composer, buffer)
        assertEquals("ㅗ", buffer.toString())
        type("k", composer, buffer)
        assertEquals("ㅘ", buffer.toString())
        apply(composer.backspace()!!, buffer)
        assertEquals("ㅗ", buffer.toString())
        apply(composer.backspace()!!, buffer)
        assertEquals("", buffer.toString())

        composer.reset()
        buffer.setLength(0)
        type("r", composer, buffer)
        assertEquals("ㄱ", buffer.toString())
        type("h", composer, buffer)
        assertEquals("고", buffer.toString())
        apply(composer.backspace()!!, buffer)
        assertEquals("ㄱ", buffer.toString())
        apply(composer.backspace()!!, buffer)
        assertEquals("", buffer.toString())
    }

    @Test
    fun testConcurrentProcessCalls() {
        val composer = HangulComposer()
        val threads = (1..8).map {
            Thread {
                repeat(50) { composer.process('r') }
            }
        }
        threads.forEach { it.start() }
        threads.forEach { it.join() }
        // Serialized externally in the IME; just verify the composer stays functional here.
        composer.reset()
        composer.process('r')
        composer.process('k')
        assertTrue(composer.preedit == "가")
        composer.reset()
        assertTrue(composer.preedit.isEmpty())
    }
}
