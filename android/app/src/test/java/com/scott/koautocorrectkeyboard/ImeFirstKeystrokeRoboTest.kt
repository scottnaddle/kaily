package com.scott.koautocorrectkeyboard

import android.app.Activity
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Looper
import android.os.SystemClock
import android.text.InputType
import android.view.MotionEvent
import android.view.View
import android.view.View.MeasureSpec
import android.view.ViewGroup
import android.view.inputmethod.BaseInputConnection
import android.view.inputmethod.EditorInfo
import android.widget.EditText
import com.scott.koautocorrectkeyboard.ime.KeyPreviewOverlay
import com.scott.koautocorrectkeyboard.ime.KoAutocorrectImeService
import com.scott.koautocorrectkeyboard.ime.MultitouchKeyGridView
import java.time.Duration
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class ImeFirstKeystrokeRoboTest {

    private inner class Harness {
        val controller = Robolectric.buildService(KoAutocorrectImeService::class.java).create()
        val service: KoAutocorrectImeService = controller.get()
        val activity: Activity = Robolectric.buildActivity(Activity::class.java).setup().get()
        val root: View
        val grid: MultitouchKeyGridView
        val overlay: KeyPreviewOverlay

        init {
            val editorInfo = EditorInfo().apply {
                inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
            }
            service.onStartInput(editorInfo, false)
            root = service.onCreateInputView()
            activity.setContentView(root)
            root.measure(
                MeasureSpec.makeMeasureSpec(1080, MeasureSpec.EXACTLY),
                MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED)
            )
            root.layout(0, 0, root.measuredWidth, root.measuredHeight)
            idleMainLooper()
            grid = findDescendant(root, MultitouchKeyGridView::class.java)
                ?: throw AssertionError("MultitouchKeyGridView not found")
            overlay = findDescendant(root, KeyPreviewOverlay::class.java)
                ?: throw AssertionError("KeyPreviewOverlay not found")
        }

        fun attachFakeInputConnection(): BaseInputConnection {
            val editor = EditText(activity).apply { setText("") }
            val connection = BaseInputConnection(editor, true)
            val fields = mutableMapOf<String, java.lang.reflect.Field>()
            var cls: Class<*>? = service.javaClass
            while (cls != null) {
                for (field in cls.declaredFields) {
                    if (field.name == "mInputConnection" || field.name == "mStartedInputConnection") {
                        fields[field.name] = field
                    }
                }
                cls = cls.superclass
            }
            val inputConnection = fields["mInputConnection"]
                ?: throw AssertionError("mInputConnection field not found")
            inputConnection.isAccessible = true
            inputConnection.set(service, connection)
            fields["mStartedInputConnection"]?.let { field ->
                field.isAccessible = true
                field.set(service, null)
            }
            if (service.currentInputConnection !== connection) {
                throw AssertionError("currentInputConnection was not replaced with fake connection")
            }
            return connection
        }

        private fun centerOf(keyId: String): Pair<Float, Float> {
            val rect = grid.rectForPreview(keyId)
                ?: throw AssertionError("No key rect for id $keyId")
            return (rect.left + rect.right) / 2f to (rect.top + rect.bottom) / 2f
        }

        fun tap(keyId: String, drawAfterDown: Boolean): Boolean {
            val (x, y) = centerOf(keyId)
            val downTime = SystemClock.uptimeMillis()
            val down = MotionEvent.obtain(downTime, downTime, MotionEvent.ACTION_DOWN, x, y, 0)
            try {
                grid.dispatchTouchEvent(down)
            } finally {
                down.recycle()
            }
            val previewVisible = overlay.visibility == View.VISIBLE
            if (drawAfterDown) {
                drawRoot()
            }
            idleMainLooper()
            val up = MotionEvent.obtain(downTime, SystemClock.uptimeMillis(), MotionEvent.ACTION_UP, x, y, 0)
            try {
                grid.dispatchTouchEvent(up)
            } finally {
                up.recycle()
            }
            idleMainLooper()
            return previewVisible
        }

        fun hold(keyId: String, holdMillis: Long): Boolean {
            val (x, y) = centerOf(keyId)
            val downTime = SystemClock.uptimeMillis()
            val down = MotionEvent.obtain(downTime, downTime, MotionEvent.ACTION_DOWN, x, y, 0)
            try {
                grid.dispatchTouchEvent(down)
            } finally {
                down.recycle()
            }
            val previewVisible = overlay.visibility == View.VISIBLE
            shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(holdMillis))
            val up = MotionEvent.obtain(downTime, SystemClock.uptimeMillis(), MotionEvent.ACTION_UP, x, y, 0)
            try {
                grid.dispatchTouchEvent(up)
            } finally {
                up.recycle()
            }
            idleMainLooper()
            return previewVisible
        }

        fun drawRoot() {
            val width = root.width.coerceAtLeast(1)
            val height = root.height.coerceAtLeast(1)
            val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            root.draw(canvas)
        }

        fun assertHealthy() {
            assertTrue("root height should be > 0, was ${root.height}", root.height > 0)
            assertEquals("grid should be visible", View.VISIBLE, grid.visibility)
            assertTrue("grid width should be > 0, was ${grid.width}", grid.width > 0)
            assertTrue("grid height should be > 0, was ${grid.height}", grid.height > 0)
        }
    }

    private fun idleMainLooper() {
        try {
            shadowOf(Looper.getMainLooper()).idle()
        } catch (throwable: Throwable) {
            fail("Exception on main looper: ${throwable.javaClass.name}: ${throwable.message}\n${throwable.stackTraceToString()}")
        }
    }

    private fun <T : View> findDescendant(view: View, type: Class<T>): T? {
        if (type.isInstance(view)) return type.cast(view)
        if (view is ViewGroup) {
            for (index in 0 until view.childCount) {
                val found = findDescendant(view.getChildAt(index), type)
                if (found != null) return found
            }
        }
        return null
    }

    private fun runScenario(
        name: String,
        keyIds: List<String>,
        expectPreviewOnFirst: Boolean = false,
        expectedText: String? = null
    ) {
        try {
            val harness = Harness()
            val connection = harness.attachFakeInputConnection()
            var firstPreviewVisible = false
            keyIds.forEachIndexed { index, keyId ->
                val previewVisible = harness.tap(keyId, drawAfterDown = index == 0)
                if (index == 0) firstPreviewVisible = previewVisible
            }
            harness.assertHealthy()
            if (expectPreviewOnFirst) {
                assertTrue("preview overlay should be visible after DOWN on $name", firstPreviewVisible)
            }
            if (expectedText != null) {
                assertEquals("committed text for $name", expectedText, connection.editable.toString())
            }
        } catch (throwable: Throwable) {
            if (throwable is AssertionError) throw throwable
            fail("Scenario '$name' threw ${throwable.javaClass.name}: ${throwable.message}\n${throwable.stackTraceToString()}")
        }
    }

    @Test
    fun firstKeyTap_hangulRow0Col0() {
        runScenario("first key 0-0", listOf("0-0"), expectPreviewOnFirst = true, expectedText = "ㅂ")
    }

    @Test
    fun secondKeyTap() {
        runScenario("second key 0-1", listOf("0-1"), expectPreviewOnFirst = true, expectedText = "ㅈ")
    }

    @Test
    fun shiftThenLetter() {
        runScenario("shift then letter", listOf("2-0", "0-0"), expectedText = "ㅃ")
    }

    @Test
    fun backspace() {
        runScenario("backspace", listOf("2-8"), expectedText = "")
    }

    @Test
    fun space() {
        runScenario("space", listOf("3-2"), expectedText = " ")
    }

    @Test
    fun modeSwitch123ThenKey() {
        runScenario("123 then key", listOf("3-0", "0-0"), expectedText = "1")
    }

    @Test
    fun keyInRow2() {
        runScenario("row2 key", listOf("1-2"), expectPreviewOnFirst = true, expectedText = "ㅇ")
    }

    @Test
    fun keyInRow3() {
        runScenario("row3 key", listOf("2-2"), expectPreviewOnFirst = true, expectedText = "ㅌ")
    }

    @Test
    fun longPressHangulKey() {
        val harness = Harness()
        val connection = harness.attachFakeInputConnection()
        val previewVisible = harness.hold("0-0", 500L)
        harness.assertHealthy()
        assertTrue("preview overlay should be visible while holding key", previewVisible)
        assertEquals("long press should commit shifted variant", "ㅃ", connection.editable.toString())
    }
}
