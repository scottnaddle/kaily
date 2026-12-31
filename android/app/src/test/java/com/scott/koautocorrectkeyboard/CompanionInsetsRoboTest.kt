package com.scott.koautocorrectkeyboard

import android.os.Looper
import android.view.View
import android.widget.ScrollView
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], qualifiers = "w360dp-h800dp")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class CompanionInsetsRoboTest {

    private fun launch(): AppCompatActivity =
        Robolectric.buildActivity(MainActivity::class.java).setup().get()

    @Test
    fun systemBarsAndCutoutPadRootOnce() {
        val activity = launch()
        val root = activity.findViewById<View>(R.id.companion_root)
        CompanionTestSupport.dispatchInsets(root, statusBar = 63, navBar = 48)
        assertTrue("top padding should include status bar", root.paddingTop >= 63)
        assertTrue("bottom padding should include navigation bar", root.paddingBottom >= 48)

        val before = listOf(root.paddingLeft, root.paddingTop, root.paddingRight, root.paddingBottom)
        CompanionTestSupport.dispatchInsets(root, statusBar = 63, navBar = 48)
        val after = listOf(root.paddingLeft, root.paddingTop, root.paddingRight, root.paddingBottom)
        assertEquals("repeated inset passes must not accumulate", before, after)
    }

    @Test
    fun navBarInsetKeepsClearButtonReachable() {
        val activity = launch()
        val root = activity.findViewById<View>(R.id.companion_root)
        val tabs = activity.findViewById<com.google.android.material.tabs.TabLayout>(R.id.companion_tabs)
        tabs.getTabAt(2)?.select()
        shadowOf(Looper.getMainLooper()).idle()
        CompanionTestSupport.dispatchInsets(root, statusBar = 63, navBar = 48)
        CompanionTestSupport.layout(root, 360, 800)
        shadowOf(Looper.getMainLooper()).idle()

        val scroll = activity.findViewById<ScrollView>(R.id.companion_tab_playground)
        val clear = activity.findViewById<View>(R.id.playground_clear)
        assertTrue("playground scroll should be visible", scroll.visibility == View.VISIBLE)
        val content = scroll.getChildAt(0)
        scroll.scrollTo(0, (content.height - scroll.height).coerceAtLeast(0))
        shadowOf(Looper.getMainLooper()).idle()

        val top = CompanionTestSupport.offsetInRoot(clear, root)
        val bottom = top + clear.height
        val visibleBottom = root.height - root.paddingBottom
        assertTrue(
            "clear button bottom ($bottom) should be above nav inset viewport ($visibleBottom)",
            bottom <= visibleBottom + 1
        )
    }

    @Test
    fun imeInsetShrinksViewportAndLiftsContent() {
        val activity = launch()
        val root = activity.findViewById<View>(R.id.companion_root)
        val tabs = activity.findViewById<com.google.android.material.tabs.TabLayout>(R.id.companion_tabs)
        tabs.getTabAt(2)?.select()
        shadowOf(Looper.getMainLooper()).idle()
        CompanionTestSupport.dispatchInsets(root, statusBar = 63, navBar = 48, ime = 300)
        assertTrue("ime inset should pad the root", root.paddingBottom >= 300)

        CompanionTestSupport.layout(root, 360, 800)
        val input = activity.findViewById<View>(R.id.playground_input)
        val top = CompanionTestSupport.offsetInRoot(input, root)
        val visibleBottom = root.height - root.paddingBottom
        assertTrue("input should remain above the keyboard", top < visibleBottom)
    }

    @Test
    fun focusedFieldScrollsAboveKeyboard() {
        val activity = launch()
        val root = activity.findViewById<View>(R.id.companion_root)
        val tabs = activity.findViewById<com.google.android.material.tabs.TabLayout>(R.id.companion_tabs)
        tabs.getTabAt(1)?.select()
        shadowOf(Looper.getMainLooper()).idle()
        val apiKey = CompanionTestSupport.allEditTexts(root)
            .first { it.hint?.toString() == "API 키 입력" }
        CompanionTestSupport.layout(root, 360, 800)
        apiKey.requestFocus()
        CompanionTestSupport.dispatchInsets(root, statusBar = 63, navBar = 48, ime = 300)
        CompanionTestSupport.layout(root, 360, 800)
        shadowOf(Looper.getMainLooper()).idle()

        val top = CompanionTestSupport.offsetInRoot(apiKey, root)
        val bottom = top + apiKey.height
        val visibleBottom = root.height - root.paddingBottom
        assertTrue(
            "focused field bottom ($bottom) should be above keyboard viewport ($visibleBottom)",
            bottom <= visibleBottom + 1
        )
    }

    @Test
    fun landscapeCutoutPadsSides() {
        val activity = launch()
        val root = activity.findViewById<View>(R.id.companion_root)
        CompanionTestSupport.dispatchInsets(root, cutoutLeft = 80)
        assertTrue("left cutout inset should pad root", root.paddingLeft >= 80)
    }

    @Test
    fun longKoreanErrorTextWrapsInsideCard() {
        val activity = launch()
        val root = activity.findViewById<View>(R.id.companion_root)
        val tabs = activity.findViewById<com.google.android.material.tabs.TabLayout>(R.id.companion_tabs)
        tabs.getTabAt(1)?.select()
        shadowOf(Looper.getMainLooper()).idle()
        val result = activity.findViewById<TextView>(R.id.test_result)
        result.text = "연결에 실패했습니다. ".repeat(20)
        CompanionTestSupport.layout(root, 360, 800)
        assertTrue(
            "long Korean text should wrap: lines=${result.lineCount} w=${result.width} h=${result.height} rootW=${root.width} vis=${result.visibility}",
            result.lineCount > 1
        )
        assertTrue("result width should fit inside root", result.width <= root.width)
    }
}
