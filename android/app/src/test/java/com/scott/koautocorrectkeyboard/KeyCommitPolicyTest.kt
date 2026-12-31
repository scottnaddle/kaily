package com.scott.koautocorrectkeyboard

import com.scott.koautocorrectkeyboard.core.KeyCommitPhase
import com.scott.koautocorrectkeyboard.core.KeyCommitPolicy
import com.scott.koautocorrectkeyboard.core.KeyKind
import com.scott.koautocorrectkeyboard.core.ReturnKeyPresentation
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class KeyCommitPolicyTest {
    @Test
    fun keyCommitPolicy() {
        assertEquals(KeyCommitPhase.DOWN, KeyCommitPolicy.commitPhase(KeyKind.CHARACTER))
        assertEquals(KeyCommitPhase.DOWN, KeyCommitPolicy.commitPhase(KeyKind.SHIFT))
        assertEquals(KeyCommitPhase.DOWN, KeyCommitPolicy.commitPhase(KeyKind.BACKSPACE))
        assertEquals(KeyCommitPhase.UP, KeyCommitPolicy.commitPhase(KeyKind.MODE_SWITCH))
        assertEquals(KeyCommitPhase.UP, KeyCommitPolicy.commitPhase(KeyKind.LANGUAGE))
        assertEquals(KeyCommitPhase.UP, KeyCommitPolicy.commitPhase(KeyKind.SPACE))
        assertEquals(KeyCommitPhase.UP, KeyCommitPolicy.commitPhase(KeyKind.RETURN))
    }

    @Test
    fun returnKeyPresentation() {
        assertEquals("이동" to true, ReturnKeyPresentation.forImeAction(2))
        assertEquals("검색" to true, ReturnKeyPresentation.forImeAction(3))
        assertEquals("보내기" to true, ReturnKeyPresentation.forImeAction(4))
        assertEquals("다음" to false, ReturnKeyPresentation.forImeAction(5))
        assertEquals("완료" to false, ReturnKeyPresentation.forImeAction(6))
        assertEquals("리턴" to false, ReturnKeyPresentation.forImeAction(0))
        assertEquals("리턴" to false, ReturnKeyPresentation.forImeAction(1))
        assertEquals("리턴" to false, ReturnKeyPresentation.forImeAction(7))

        val (goLabel, goBlue) = ReturnKeyPresentation.forImeAction(2)
        assertTrue(goBlue)
        assertEquals("이동", goLabel)
        val (doneLabel, doneBlue) = ReturnKeyPresentation.forImeAction(6)
        assertFalse(doneBlue)
        assertEquals("완료", doneLabel)
    }
}
