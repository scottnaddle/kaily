package com.scott.koautocorrectkeyboard

import com.scott.koautocorrectkeyboard.core.Cancellable
import com.scott.koautocorrectkeyboard.core.GridKey
import com.scott.koautocorrectkeyboard.core.KeyDefinition
import com.scott.koautocorrectkeyboard.core.KeyGridListener
import com.scott.koautocorrectkeyboard.core.KeyKind
import com.scott.koautocorrectkeyboard.core.KeyRect
import com.scott.koautocorrectkeyboard.core.KeyTimer
import com.scott.koautocorrectkeyboard.core.MultitouchCommitEngine
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class MultitouchCommitEngineTest {
    private class FakeKeyTimer(startTime: Long = 0L) : KeyTimer {
        private data class Task(
            val due: Long,
            val sequence: Int,
            val block: () -> Unit,
            var cancelled: Boolean = false
        )

        var now: Long = startTime
            private set
        private val tasks = mutableListOf<Task>()
        private var sequence = 0

        override fun schedule(delayMs: Long, block: () -> Unit): Cancellable {
            val task = Task(now + delayMs, sequence++, block)
            tasks.add(task)
            return object : Cancellable {
                override fun cancel() {
                    task.cancelled = true
                }
            }
        }

        fun advanceBy(ms: Long) {
            val target = now + ms
            while (true) {
                val next = tasks
                    .filter { !it.cancelled && it.due <= target }
                    .minWithOrNull(compareBy<Task> { it.due }.thenBy { it.sequence })
                    ?: break
                tasks.remove(next)
                now = next.due
                next.block()
            }
            now = target
        }
    }

    private class RecordingListener : KeyGridListener {
        val events = mutableListOf<String>()

        fun keyEvents(): List<String> = events.filter { it.startsWith("key:") }
        fun repeatEvents(): List<String> = events.filter { it.startsWith("repeat:") }
        fun feedbackCount(): Int = events.count { it == "feedback" }

        override fun onKey(key: KeyDefinition) {
            events.add("key:${key.label}")
        }

        override fun onKeyLongPress(key: KeyDefinition) {
            events.add("longPress:${key.label}")
        }

        override fun onPreviewBegan(key: KeyDefinition, previewId: String) {
            events.add("previewBegan:${key.label}:$previewId")
        }

        override fun onPreviewEnded(previewId: String) {
            events.add("previewEnded:$previewId")
        }

        override fun onPreviewVariant(label: String) {
            events.add("variant:$label")
        }

        override fun onShiftPressBegan() {
            events.add("shiftPressBegan")
        }

        override fun onShiftPressEnded() {
            events.add("shiftPressEnded")
        }

        override fun onSpacePressBegan() {
            events.add("spacePressBegan")
        }

        override fun onSpaceLongPress() {
            events.add("spaceLongPress")
        }

        override fun onSpaceDrag(translationXPx: Float) {
            events.add("drag:$translationXPx")
        }

        override fun onSpacePressEnded() {
            events.add("spacePressEnded")
        }

        override fun onBackspaceRepeatBegan() {
            events.add("repeatBegan")
        }

        override fun onBackspaceRepeat(accelerated: Boolean) {
            events.add("repeat:$accelerated")
        }

        override fun onPressFeedback() {
            events.add("feedback")
        }
    }

    private fun keyDef(
        kind: KeyKind,
        label: String,
        shiftedLabel: String? = label,
        ascii: Char? = null
    ): KeyDefinition = KeyDefinition(
        kind = kind,
        label = label,
        shiftedLabel = shiftedLabel,
        asciiInput = ascii
    )

    private fun gridKey(key: KeyDefinition, index: Int = 0): GridKey =
        GridKey(key, KeyRect(0f, 0f, 100f, 100f), row = 0, index = index)

    private fun engine(
        timer: FakeKeyTimer,
        listener: RecordingListener,
        variants: Map<String, String> = emptyMap()
    ): MultitouchCommitEngine = MultitouchCommitEngine(
        timer = timer,
        clock = { timer.now },
        longPressVariant = { key -> variants[key.label] },
        listener = listener
    )

    @Test
    fun characterCommitsOnDown() {
        val timer = FakeKeyTimer()
        val listener = RecordingListener()
        val engine = engine(timer, listener)
        val key = keyDef(KeyKind.CHARACTER, "ㅂ", "ㅃ", 'q')

        engine.pointerDown(1, gridKey(key), 10f, 10f)

        assertTrue(listener.events.contains("key:ㅂ"))
        assertEquals(1, engine.activePointerCount)
        engine.pointerUp(1)
        assertEquals(listOf("key:ㅂ"), listener.keyEvents())
    }

    @Test
    fun shiftCommitsOnDown() {
        val timer = FakeKeyTimer()
        val listener = RecordingListener()
        val engine = engine(timer, listener)
        val key = keyDef(KeyKind.SHIFT, "⇧")

        engine.pointerDown(1, gridKey(key), 10f, 10f)

        assertTrue(listener.events.contains("shiftPressBegan"))
        assertTrue(listener.events.contains("key:⇧"))
        assertEquals(listOf("key:⇧"), listener.keyEvents())
        engine.pointerUp(1)
        assertTrue(listener.events.contains("shiftPressEnded"))
    }

    @Test
    fun rolloverPreservesFingerDownOrder() {
        val timer = FakeKeyTimer()
        val listener = RecordingListener()
        val engine = engine(timer, listener)
        val keyA = keyDef(KeyKind.CHARACTER, "a", "A", 'a')
        val keyB = keyDef(KeyKind.CHARACTER, "b", "B", 'b')

        engine.pointerDown(1, gridKey(keyA, 0), 10f, 10f)
        engine.pointerDown(2, gridKey(keyB, 1), 20f, 10f)
        engine.pointerUp(1)
        engine.pointerUp(2)

        assertEquals(listOf("key:a", "key:b"), listener.keyEvents())
    }

    @Test
    fun spaceHeldThenCharacterCommitsSpaceFirst() {
        val timer = FakeKeyTimer()
        val listener = RecordingListener()
        val engine = engine(timer, listener)
        val space = keyDef(KeyKind.SPACE, "space")
        val hangul = keyDef(KeyKind.CHARACTER, "ㅎ", "ㅎ", 'g')

        engine.pointerDown(1, gridKey(space, 0), 10f, 10f)
        assertEquals(emptyList<String>(), listener.keyEvents())
        engine.pointerDown(2, gridKey(hangul, 1), 20f, 10f)

        assertEquals(listOf("key:space", "key:ㅎ"), listener.keyEvents())
        val spaceEnded = listener.events.indexOf("spacePressEnded")
        val spaceKey = listener.events.indexOf("key:space")
        val hangulKey = listener.events.indexOf("key:ㅎ")
        assertTrue(spaceEnded >= 0 && spaceEnded < spaceKey && spaceKey < hangulKey)

        engine.pointerUp(1)
        assertEquals(listOf("key:space", "key:ㅎ"), listener.keyEvents())
        engine.pointerUp(2)
        assertEquals(listOf("key:space", "key:ㅎ"), listener.keyEvents())
    }

    @Test
    fun returnHeldThenCharacterCommitsReturnFirst() {
        val timer = FakeKeyTimer()
        val listener = RecordingListener()
        val engine = engine(timer, listener)
        val returnKey = keyDef(KeyKind.RETURN, "리턴")
        val hangul = keyDef(KeyKind.CHARACTER, "ㅎ", "ㅎ", 'g')

        engine.pointerDown(1, gridKey(returnKey, 0), 10f, 10f)
        assertEquals(emptyList<String>(), listener.keyEvents())
        engine.pointerDown(2, gridKey(hangul, 1), 20f, 10f)
        engine.pointerUp(1)
        engine.pointerUp(2)

        assertEquals(listOf("key:리턴", "key:ㅎ"), listener.keyEvents())
    }

    @Test
    fun backspaceCommitsOnDownAndNotAgainOnRollover() {
        val timer = FakeKeyTimer()
        val listener = RecordingListener()
        val engine = engine(timer, listener)
        val backspace = keyDef(KeyKind.BACKSPACE, "⌫")
        val char = keyDef(KeyKind.CHARACTER, "x", "X", 'x')

        engine.pointerDown(1, gridKey(backspace, 0), 10f, 10f)
        assertEquals(listOf("key:⌫"), listener.keyEvents())
        engine.pointerDown(2, gridKey(char, 1), 20f, 10f)
        engine.pointerUp(1)
        engine.pointerUp(2)

        assertEquals(listOf("key:⌫", "key:x"), listener.keyEvents())
        assertEquals(1, listener.keyEvents().count { it == "key:⌫" })
    }

    @Test
    fun backspaceRepeatAndAcceleration() {
        val timer = FakeKeyTimer()
        val listener = RecordingListener()
        val engine = engine(timer, listener)
        val backspace = keyDef(KeyKind.BACKSPACE, "⌫")

        engine.pointerDown(1, gridKey(backspace), 10f, 10f)
        timer.advanceBy(350)
        assertTrue(listener.events.contains("repeatBegan"))
        assertEquals(listOf("repeat:false"), listener.repeatEvents())

        timer.advanceBy(80)
        assertEquals(listOf("repeat:false", "repeat:false"), listener.repeatEvents())

        timer.advanceBy(720)
        assertFalse(listener.repeatEvents().contains("repeat:true"))

        timer.advanceBy(80)
        assertEquals("repeat:true", listener.repeatEvents().last())

        timer.advanceBy(80)
        assertEquals("repeat:true", listener.repeatEvents().last())
        engine.pointerUp(1)
    }

    @Test
    fun backspaceLongPressCancelledByRollover() {
        val timer = FakeKeyTimer()
        val listener = RecordingListener()
        val engine = engine(timer, listener)
        val backspace = keyDef(KeyKind.BACKSPACE, "⌫")
        val char = keyDef(KeyKind.CHARACTER, "x", "X", 'x')

        engine.pointerDown(1, gridKey(backspace, 0), 10f, 10f)
        timer.advanceBy(100)
        engine.pointerDown(2, gridKey(char, 1), 20f, 10f)
        timer.advanceBy(400)
        engine.pointerUp(1)
        engine.pointerUp(2)

        assertFalse(listener.events.contains("repeatBegan"))
        assertEquals(listOf("key:⌫", "key:x"), listener.keyEvents())
    }

    @Test
    fun characterLongPressVariantOnlyIfNothingCommittedSince() {
        val timer = FakeKeyTimer()
        val listener = RecordingListener()
        val engine = engine(timer, listener, mapOf("ㅂ" to "ㅃ", "ㅈ" to "ㅉ"))
        val bieup = keyDef(KeyKind.CHARACTER, "ㅂ", "ㅃ", 'q')
        val jieut = keyDef(KeyKind.CHARACTER, "ㅈ", "ㅉ", 'w')

        engine.pointerDown(1, gridKey(bieup, 0), 10f, 10f)
        timer.advanceBy(300)
        engine.pointerDown(2, gridKey(jieut, 1), 20f, 10f)
        timer.advanceBy(150)

        assertFalse(listener.events.contains("longPress:ㅂ"))
        assertFalse(listener.events.contains("variant:ㅃ"))
        engine.pointerUp(1)
        engine.pointerUp(2)
    }

    @Test
    fun characterLongPressFires() {
        val timer = FakeKeyTimer()
        val listener = RecordingListener()
        val engine = engine(timer, listener, mapOf("ㅂ" to "ㅃ"))
        val bieup = keyDef(KeyKind.CHARACTER, "ㅂ", "ㅃ", 'q')

        engine.pointerDown(1, gridKey(bieup), 10f, 10f)
        timer.advanceBy(400)

        val variantIndex = listener.events.indexOf("variant:ㅃ")
        val longPressIndex = listener.events.indexOf("longPress:ㅂ")
        assertTrue(variantIndex >= 0)
        assertTrue(longPressIndex > variantIndex)
        assertEquals(listOf("key:ㅂ"), listener.keyEvents())
        engine.pointerUp(1)
    }

    @Test
    fun spaceLongPressEntersTrackpadAndSuppressesCommit() {
        val timer = FakeKeyTimer()
        val listener = RecordingListener()
        val engine = engine(timer, listener)
        val space = keyDef(KeyKind.SPACE, "space")

        engine.pointerDown(1, gridKey(space), 100f, 100f)
        timer.advanceBy(350)
        engine.pointerMove(1, 130f, 100f)
        engine.pointerUp(1)

        assertTrue(listener.events.contains("spaceLongPress"))
        assertTrue(listener.events.any { it.startsWith("drag:") })
        assertTrue(listener.events.contains("spacePressEnded"))
        assertEquals(emptyList<String>(), listener.keyEvents())
        val longPress = listener.events.indexOf("spaceLongPress")
        val drag = listener.events.indexOfFirst { it.startsWith("drag:") }
        val ended = listener.events.lastIndexOf("spacePressEnded")
        assertTrue(longPress < drag && drag < ended)
    }

    @Test
    fun modeSwitchCommitsOnUpOnly() {
        val timer = FakeKeyTimer()
        val listener = RecordingListener()
        val engine = engine(timer, listener)
        val modeSwitch = keyDef(KeyKind.MODE_SWITCH, "123")

        engine.pointerDown(1, gridKey(modeSwitch), 10f, 10f)
        assertEquals(emptyList<String>(), listener.keyEvents())
        engine.pointerUp(1)
        assertEquals(listOf("key:123"), listener.keyEvents())
    }

    @Test
    fun cancelAllNeverCommits() {
        val timer = FakeKeyTimer()
        val listener = RecordingListener()
        val engine = engine(timer, listener)
        val returnKey = keyDef(KeyKind.RETURN, "리턴")
        val space = keyDef(KeyKind.SPACE, "space")
        val modeSwitch = keyDef(KeyKind.MODE_SWITCH, "123")

        engine.pointerDown(1, gridKey(returnKey), 10f, 10f)
        engine.cancelAll()
        assertEquals(emptyList<String>(), listener.keyEvents())
        assertEquals(0, engine.activePointerCount)

        engine.pointerDown(2, gridKey(space), 10f, 10f)
        engine.cancelAll()
        assertEquals(emptyList<String>(), listener.keyEvents())
        assertTrue(listener.events.contains("spacePressEnded"))

        engine.pointerDown(3, gridKey(modeSwitch), 10f, 10f)
        engine.cancelAll()
        assertEquals(emptyList<String>(), listener.keyEvents())
        assertEquals(0, engine.activePointerCount)
    }

    @Test
    fun pressFeedbackOnEveryDown() {
        val timer = FakeKeyTimer()
        val listener = RecordingListener()
        val engine = engine(timer, listener)
        val keyA = keyDef(KeyKind.CHARACTER, "a", "A", 'a')
        val keyB = keyDef(KeyKind.CHARACTER, "b", "B", 'b')
        val keyC = keyDef(KeyKind.CHARACTER, "c", "C", 'c')

        engine.pointerDown(1, gridKey(keyA, 0), 10f, 10f)
        engine.pointerDown(2, gridKey(keyB, 1), 20f, 10f)
        assertEquals(2, listener.feedbackCount())
        engine.pointerUp(1)
        engine.pointerUp(2)
        engine.pointerDown(3, gridKey(keyC, 2), 30f, 10f)
        assertEquals(3, listener.feedbackCount())
        engine.pointerUp(3)
    }
}
