package com.scott.koautocorrectkeyboard

import android.content.Context
import android.graphics.Color
import android.view.View
import androidx.test.core.app.ApplicationProvider
import com.scott.koautocorrectkeyboard.core.AutoAssistMode
import com.scott.koautocorrectkeyboard.core.CorrectionProvider
import com.scott.koautocorrectkeyboard.core.KeyboardSettingsPresentation
import com.scott.koautocorrectkeyboard.core.TranslationLanguage
import com.scott.koautocorrectkeyboard.ime.KeyboardPalette
import com.scott.koautocorrectkeyboard.ime.KeyboardSettingsPanelView
import com.scott.koautocorrectkeyboard.ime.KeyboardSettingsState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class KeyboardSettingsPanelViewTest {
    private fun panel(): KeyboardSettingsPanelView {
        val context = ApplicationProvider.getApplicationContext<Context>()
        return KeyboardSettingsPanelView(context)
    }

    private fun state(
        mode: AutoAssistMode,
        language: TranslationLanguage = TranslationLanguage.ENGLISH
    ) = KeyboardSettingsState(
        mode = mode,
        language = language,
        selectedProvider = CorrectionProvider.GEMINI
    )

    private fun assertChipsRendered(
        panel: KeyboardSettingsPanelView,
        selectedMode: AutoAssistMode,
        language: TranslationLanguage
    ) {
        for (mode in AutoAssistMode.entries) {
            val chip = panel.autoModeChips[mode]
                ?: throw AssertionError("Missing auto mode chip for $mode")
            val expected = KeyboardSettingsPresentation.autoModeSegmentTitle(mode, language)
            val text = chip.text.toString()
            assertTrue(text.isNotBlank())
            assertEquals(expected, text)
            assertEquals(expected, chip.contentDescription.toString())
            assertEquals(View.VISIBLE, chip.visibility)
            val expectedColor = if (mode == selectedMode) Color.WHITE else KeyboardPalette.keyText
            assertEquals(expectedColor, chip.currentTextColor)
        }
    }

    @Test
    fun chipsRenderForEachModeOnInitialForceRender() {
        val panel = panel()
        for (mode in AutoAssistMode.entries) {
            panel.render(state(mode), force = true)
            assertChipsRendered(panel, mode, TranslationLanguage.ENGLISH)
        }
    }

    @Test
    fun chipsRemainRenderedOnIncrementalRenderAndLanguageChange() {
        val panel = panel()
        panel.render(state(AutoAssistMode.TRANSLATE), force = true)
        assertChipsRendered(panel, AutoAssistMode.TRANSLATE, TranslationLanguage.ENGLISH)

        panel.render(state(AutoAssistMode.TRANSLATE), force = false)
        assertChipsRendered(panel, AutoAssistMode.TRANSLATE, TranslationLanguage.ENGLISH)

        panel.render(
            state(AutoAssistMode.TRANSLATE, TranslationLanguage.JAPANESE),
            force = false
        )
        assertChipsRendered(panel, AutoAssistMode.TRANSLATE, TranslationLanguage.JAPANESE)
        assertEquals(
            "자동 교정",
            panel.autoModeChips[AutoAssistMode.CORRECT]?.text.toString()
        )
        assertEquals("끔", panel.autoModeChips[AutoAssistMode.OFF]?.text.toString())
        assertEquals(
            "🇯🇵 번역",
            panel.autoModeChips[AutoAssistMode.TRANSLATE]?.text.toString()
        )
    }

    @Test
    fun modeSwitchUpdatesSelectedChipColors() {
        val panel = panel()
        for (mode in AutoAssistMode.entries) {
            panel.render(state(mode), force = false)
            assertChipsRendered(panel, mode, TranslationLanguage.ENGLISH)
        }
    }
}
