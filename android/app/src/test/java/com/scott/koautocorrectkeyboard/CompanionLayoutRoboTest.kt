package com.scott.koautocorrectkeyboard

import android.graphics.drawable.ColorDrawable
import android.os.Looper
import android.view.View
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.TextView
import com.google.android.material.tabs.TabLayout
import com.scott.koautocorrectkeyboard.settings.CompanionPalette
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], qualifiers = "w360dp-h800dp")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class CompanionLayoutRoboTest {

    private fun layoutRoot(activity: MainActivity): View {
        val root = activity.findViewById<View>(R.id.companion_root)
        val metrics = activity.resources.displayMetrics
        CompanionTestSupport.layout(root, metrics.widthPixels, metrics.heightPixels)
        shadowOf(Looper.getMainLooper()).idle()
        return root
    }

    private fun noEllipsis(tv: TextView) {
        val layout = tv.layout ?: throw AssertionError("no layout for ${tv.text}")
        for (line in 0 until layout.lineCount) {
            assertEquals(
                "text should not be ellipsized: ${tv.text}",
                0,
                layout.getEllipsisCount(line)
            )
        }
    }

    @Test
    fun sampleRowsShowFullSentencesAt360dpAndLargeFont() {
        RuntimeEnvironment.setFontScale(1.3f)
        try {
            val activity = Robolectric.buildActivity(MainActivity::class.java).setup().get()
            activity.findViewById<TabLayout>(R.id.companion_tabs).getTabAt(2)?.select()
            shadowOf(Looper.getMainLooper()).idle()
            val root = layoutRoot(activity)
            val samples = activity.findViewById<LinearLayout>(R.id.playground_samples)
            assertEquals(4, samples.childCount)
            val expected = listOf(
                "오늘 날씨가 너무 조아서 산책을 갔다",
                "회의가 몇시 인지 알려주세여",
                "그거 됬어? 아직 않됬으면 말해줘",
                "감사합니닼 좋은 하루 되세요"
            )
            for (i in 0 until samples.childCount) {
                val tv = samples.getChildAt(i) as TextView
                assertEquals(expected[i], tv.text.toString())
                assertTrue("sample width should be positive", tv.width > 0)
                assertTrue("sample should fit within screen", tv.width <= root.width)
                noEllipsis(tv)
            }
        } finally {
            RuntimeEnvironment.setFontScale(1f)
        }
    }

    @Test
    fun playgroundInputIsReasonableHeight() {
        val activity = Robolectric.buildActivity(MainActivity::class.java).setup().get()
        activity.findViewById<TabLayout>(R.id.companion_tabs).getTabAt(2)?.select()
        shadowOf(Looper.getMainLooper()).idle()
        val root = layoutRoot(activity)
        val input = activity.findViewById<EditText>(R.id.playground_input)
        assertTrue("input should be at least 160dp tall", input.height >= 160)
        assertTrue("input should not fill the screen", input.height < root.height * 0.5f)
    }

    @Test
    fun autoModeButtonsDoNotEllipsizeAtLargeFont() {
        RuntimeEnvironment.setFontScale(1.3f)
        try {
            val activity = Robolectric.buildActivity(MainActivity::class.java).setup().get()
            activity.findViewById<TabLayout>(R.id.companion_tabs).getTabAt(1)?.select()
            shadowOf(Looper.getMainLooper()).idle()
            layoutRoot(activity)
            val labels = setOf("자동 교정", "자동 번역", "끔")
            val buttons = CompanionTestSupport.allTextViews(activity.findViewById(R.id.companion_root))
                .filter { it.text.toString() in labels }
            assertEquals(3, buttons.size)
            for (button in buttons) {
                assertTrue("button width should be positive", button.width > 0)
                noEllipsis(button)
            }
        } finally {
            RuntimeEnvironment.setFontScale(1f)
        }
    }

    @Test
    fun selectedTabAndPlaygroundTextSurviveRecreate() {
        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()
        var activity = controller.get()
        activity.findViewById<TabLayout>(R.id.companion_tabs).getTabAt(2)?.select()
        shadowOf(Looper.getMainLooper()).idle()
        activity.findViewById<EditText>(R.id.playground_input).setText("오늘 날씨가 너무 조아서")
        controller.recreate()
        shadowOf(Looper.getMainLooper()).idle()
        activity = controller.get()
        val tabLayout = activity.findViewById<TabLayout>(R.id.companion_tabs)
        assertEquals(2, tabLayout.selectedTabPosition)
        assertEquals(
            View.VISIBLE,
            activity.findViewById<View>(R.id.companion_tab_playground).visibility
        )
        val input = activity.findViewById<EditText>(R.id.playground_input)
        assertEquals("오늘 날씨가 너무 조아서", input.text.toString())
    }

    @Test
    fun subscriptionSectionIsPresentWithUserFriendlyCopy() {
        val activity = Robolectric.buildActivity(MainActivity::class.java).setup().get()
        activity.findViewById<TabLayout>(R.id.companion_tabs).getTabAt(1)?.select()
        shadowOf(Looper.getMainLooper()).idle()
        layoutRoot(activity)
        val texts = CompanionTestSupport.allTextViews(activity.findViewById(R.id.companion_root))
            .map { it.text.toString() }
        assertTrue(texts.contains("간편구독"))
        assertTrue(texts.any { it.contains("간편구독은 별도 키 없이") })
    }

    @Test
    @Config(sdk = [35], qualifiers = "w360dp-h800dp-night")
    fun darkModeUsesDarkPaletteWithReadableContrast() {
        val activity = Robolectric.buildActivity(MainActivity::class.java).setup().get()
        val root = activity.findViewById<View>(R.id.companion_root)
        val background = (root.background as ColorDrawable).color
        assertEquals(CompanionPalette.dark().background, background)
        val dark = CompanionPalette.dark()
        assertTrue(
            "selected tab contrast should be >= 4.5",
            CompanionTestSupport.contrastRatio(dark.accent, dark.surface) >= 4.5
        )
        assertTrue(
            "secondary text contrast should be >= 4.5",
            CompanionTestSupport.contrastRatio(dark.secondaryText, dark.surface) >= 4.5
        )
        assertTrue(
            "tertiary text contrast should be >= 4.5",
            CompanionTestSupport.contrastRatio(dark.tertiaryText, dark.surface) >= 4.5
        )
        val light = CompanionPalette.light()
        assertTrue(
            "light selected tab contrast should be >= 4.5",
            CompanionTestSupport.contrastRatio(light.accent, light.surface) >= 4.5
        )
        assertTrue(
            "light tertiary text contrast should be >= 4.5",
            CompanionTestSupport.contrastRatio(light.tertiaryText, light.surface) >= 4.5
        )
    }

    @Test
    fun subscriptionBadgeWrapsInsteadOfEllipsizing() {
        val activity = Robolectric.buildActivity(MainActivity::class.java).setup().get()
        activity.findViewById<TabLayout>(R.id.companion_tabs).getTabAt(1)?.select()
        shadowOf(Looper.getMainLooper()).idle()
        val root = layoutRoot(activity)
        val badge = activity.findViewById<TextView>(R.id.subscription_badge)
        assertNotNull(badge)
        badge.text = "7일 무료체험 D-7 · 아주 긴 상태 텍스트가 들어가는 경우"
        CompanionTestSupport.layout(root, root.width, root.height)
        noEllipsis(badge)
        assertTrue("badge should wrap", badge.lineCount >= 1)
    }
}
