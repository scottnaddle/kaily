package com.scott.koautocorrectkeyboard

import com.scott.koautocorrectkeyboard.core.AutoCapitalization
import com.scott.koautocorrectkeyboard.core.AutoCapitalizationMode
import com.scott.koautocorrectkeyboard.core.AutoReturnToLetters
import com.scott.koautocorrectkeyboard.core.BackwardDeletion
import com.scott.koautocorrectkeyboard.core.CursorTrackpad
import com.scott.koautocorrectkeyboard.core.DoubleSpacePeriod
import com.scott.koautocorrectkeyboard.core.KeyboardMode
import com.scott.koautocorrectkeyboard.core.ShiftBehavior
import com.scott.koautocorrectkeyboard.core.ShiftState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class KeyboardUXLogicTest {
    private val baseTime = 1_000_000L

    @Test
    fun testDoubleSpacePeriodEligibleCases() {
        assertTrue(
            DoubleSpacePeriod.shouldReplace(
                contextBeforeInput = "hello ",
                lastSpaceTap = baseTime,
                now = baseTime + 200,
                lastSpaceWasPlainInsertion = true
            )
        )
        assertTrue(
            DoubleSpacePeriod.shouldReplace(
                contextBeforeInput = "안녕 ",
                lastSpaceTap = baseTime,
                now = baseTime + 100,
                lastSpaceWasPlainInsertion = true
            )
        )
        assertTrue(
            DoubleSpacePeriod.shouldReplace(
                contextBeforeInput = "hello ",
                lastSpaceTap = baseTime,
                now = baseTime + 350,
                lastSpaceWasPlainInsertion = true
            )
        )
    }

    @Test
    fun testDoubleSpacePeriodIneligibleCases() {
        val now = baseTime + 100
        val ineligibleContexts: List<String?> = listOf(
            null,
            "",
            " ",
            "hello",
            "hello  ",
            ". ",
            "hello. ",
            "a, ",
            "a; ",
            "a: ",
            "a? ",
            "a! ",
            "a… ",
            "a。 ",
            "hello\t"
        )

        for (context in ineligibleContexts) {
            assertFalse(
                "Expected ineligible context: $context",
                DoubleSpacePeriod.shouldReplace(
                    contextBeforeInput = context,
                    lastSpaceTap = baseTime,
                    now = now,
                    lastSpaceWasPlainInsertion = true
                )
            )
        }

        assertFalse(
            DoubleSpacePeriod.shouldReplace(
                contextBeforeInput = "hello ",
                lastSpaceTap = baseTime,
                now = baseTime + 351,
                lastSpaceWasPlainInsertion = true
            )
        )
        assertFalse(
            DoubleSpacePeriod.shouldReplace(
                contextBeforeInput = "hello ",
                lastSpaceTap = null,
                now = now,
                lastSpaceWasPlainInsertion = true
            )
        )
        assertFalse(
            DoubleSpacePeriod.shouldReplace(
                contextBeforeInput = "hello ",
                lastSpaceTap = baseTime,
                now = now,
                lastSpaceWasPlainInsertion = false
            )
        )
        assertFalse(
            DoubleSpacePeriod.shouldReplace(
                contextBeforeInput = "hello ",
                lastSpaceTap = baseTime,
                now = baseTime - 10,
                lastSpaceWasPlainInsertion = true
            )
        )
    }

    @Test
    fun testCursorTrackpadAccumulatesRemainder() {
        val trackpad = CursorTrackpad()
        assertEquals(0, trackpad.consume(6f))
        assertEquals(1, trackpad.consume(6f))
        assertEquals(1, trackpad.consume(10f))
        assertEquals(0, trackpad.consume(0f))
    }

    @Test
    fun testCursorTrackpadThresholdAndNegativeMovement() {
        val trackpad = CursorTrackpad()
        assertEquals(0, trackpad.consume(10f))
        assertEquals(1, trackpad.consume(1f))
        assertEquals(0, trackpad.consume(-5f))
        assertEquals(-1, trackpad.consume(-6f))
        assertEquals(-2, trackpad.consume(-22f))

        trackpad.reset()
        assertEquals(1, trackpad.consume(21.9f))
    }

    @Test
    fun testCursorTrackpadCustomStepSize() {
        val trackpad = CursorTrackpad(stepSize = 20f)
        assertEquals(0, trackpad.consume(19f))
        assertEquals(1, trackpad.consume(1f))
    }

    @Test
    fun testBackwardDeletionWordDeleteCount() {
        assertEquals(0, BackwardDeletion.wordDeleteCount(null))
        assertEquals(0, BackwardDeletion.wordDeleteCount(""))
        assertEquals(5, BackwardDeletion.wordDeleteCount("hello"))
        assertEquals(5, BackwardDeletion.wordDeleteCount("hello world"))
        assertEquals(8, BackwardDeletion.wordDeleteCount("hello world   "))
        assertEquals(8, BackwardDeletion.wordDeleteCount("hello   "))
        assertEquals(3, BackwardDeletion.wordDeleteCount("   "))
        assertEquals(2, BackwardDeletion.wordDeleteCount("안녕하세요 세계"))
        assertEquals(6, BackwardDeletion.wordDeleteCount("안녕하세요\n"))
        assertEquals(2, BackwardDeletion.wordDeleteCount("x \uD83D\uDC68\u200D\uD83D\uDC69\u200D\uD83D\uDC67\u200D\uD83D\uDC66 "))
    }

    @Test
    fun testAutoCapitalizationNone() {
        assertFalse(AutoCapitalization.shouldCapitalize(null, AutoCapitalizationMode.NONE))
        assertFalse(AutoCapitalization.shouldCapitalize("", AutoCapitalizationMode.NONE))
        assertFalse(AutoCapitalization.shouldCapitalize("hello. ", AutoCapitalizationMode.NONE))
    }

    @Test
    fun testAutoCapitalizationAllCharacters() {
        assertTrue(AutoCapitalization.shouldCapitalize(null, AutoCapitalizationMode.ALL_CHARACTERS))
        assertTrue(AutoCapitalization.shouldCapitalize("", AutoCapitalizationMode.ALL_CHARACTERS))
        assertTrue(AutoCapitalization.shouldCapitalize("hello", AutoCapitalizationMode.ALL_CHARACTERS))
        assertTrue(AutoCapitalization.shouldCapitalize("hello ", AutoCapitalizationMode.ALL_CHARACTERS))
    }

    @Test
    fun testAutoCapitalizationWords() {
        assertTrue(AutoCapitalization.shouldCapitalize(null, AutoCapitalizationMode.WORDS))
        assertTrue(AutoCapitalization.shouldCapitalize("", AutoCapitalizationMode.WORDS))
        assertTrue(AutoCapitalization.shouldCapitalize("hello ", AutoCapitalizationMode.WORDS))
        assertTrue(AutoCapitalization.shouldCapitalize("hello\n", AutoCapitalizationMode.WORDS))
        assertTrue(AutoCapitalization.shouldCapitalize("   ", AutoCapitalizationMode.WORDS))
        assertFalse(AutoCapitalization.shouldCapitalize("hello", AutoCapitalizationMode.WORDS))
        assertFalse(AutoCapitalization.shouldCapitalize("hello.", AutoCapitalizationMode.WORDS))
    }

    @Test
    fun testAutoCapitalizationSentences() {
        assertTrue(AutoCapitalization.shouldCapitalize(null, AutoCapitalizationMode.SENTENCES))
        assertTrue(AutoCapitalization.shouldCapitalize("", AutoCapitalizationMode.SENTENCES))
        assertTrue(AutoCapitalization.shouldCapitalize("hello. ", AutoCapitalizationMode.SENTENCES))
        assertTrue(AutoCapitalization.shouldCapitalize("hello? ", AutoCapitalizationMode.SENTENCES))
        assertTrue(AutoCapitalization.shouldCapitalize("hello!  ", AutoCapitalizationMode.SENTENCES))
        assertTrue(AutoCapitalization.shouldCapitalize("hello.\n", AutoCapitalizationMode.SENTENCES))
        assertTrue(AutoCapitalization.shouldCapitalize("\n", AutoCapitalizationMode.SENTENCES))
        assertTrue(AutoCapitalization.shouldCapitalize("   ", AutoCapitalizationMode.SENTENCES))
        assertTrue(AutoCapitalization.shouldCapitalize("hello. \n", AutoCapitalizationMode.SENTENCES))

        assertFalse(AutoCapitalization.shouldCapitalize("hello", AutoCapitalizationMode.SENTENCES))
        assertFalse(AutoCapitalization.shouldCapitalize("hello.", AutoCapitalizationMode.SENTENCES))
        assertFalse(AutoCapitalization.shouldCapitalize("hello ", AutoCapitalizationMode.SENTENCES))
        assertFalse(AutoCapitalization.shouldCapitalize("hello, ", AutoCapitalizationMode.SENTENCES))
    }

    @Test
    fun testShiftBehaviorTransitions() {
        val first = ShiftBehavior.nextState(ShiftState.OFF, null, baseTime)
        assertEquals(ShiftState.ONCE, first.state)
        assertEquals(baseTime, first.lastShiftTap)

        val locked = ShiftBehavior.nextState(ShiftState.ONCE, baseTime, baseTime + 350)
        assertEquals(ShiftState.LOCKED, locked.state)
        assertNull(locked.lastShiftTap)

        val turnedOff = ShiftBehavior.nextState(ShiftState.ONCE, baseTime, baseTime + 351)
        assertEquals(ShiftState.OFF, turnedOff.state)
        assertNull(turnedOff.lastShiftTap)

        val noPreviousTap = ShiftBehavior.nextState(ShiftState.ONCE, null, baseTime)
        assertEquals(ShiftState.OFF, noPreviousTap.state)
        assertNull(noPreviousTap.lastShiftTap)

        val unlocked = ShiftBehavior.nextState(ShiftState.LOCKED, baseTime, baseTime)
        assertEquals(ShiftState.OFF, unlocked.state)
        assertNull(unlocked.lastShiftTap)
    }

    @Test
    fun testAutoReturnToLetters() {
        assertTrue(
            AutoReturnToLetters.shouldReturnToLetters(
                KeyboardMode.NUMBERS,
                isSpace = true,
                isReturn = false
            )
        )
        assertTrue(
            AutoReturnToLetters.shouldReturnToLetters(
                KeyboardMode.SYMBOLS,
                isSpace = false,
                isReturn = true
            )
        )
        assertFalse(
            AutoReturnToLetters.shouldReturnToLetters(
                KeyboardMode.HANGUL,
                isSpace = true,
                isReturn = true
            )
        )
        assertFalse(
            AutoReturnToLetters.shouldReturnToLetters(
                KeyboardMode.ENGLISH,
                isSpace = true,
                isReturn = true
            )
        )
        assertFalse(
            AutoReturnToLetters.shouldReturnToLetters(
                KeyboardMode.NUMBERS,
                isSpace = false,
                isReturn = false
            )
        )
        assertEquals(
            KeyboardMode.ENGLISH,
            AutoReturnToLetters.returnToLetterMode(KeyboardMode.ENGLISH)
        )
        assertEquals(
            KeyboardMode.HANGUL,
            AutoReturnToLetters.returnToLetterMode(KeyboardMode.HANGUL)
        )
    }
}
