package com.scott.koautocorrectkeyboard

import com.scott.koautocorrectkeyboard.core.AutoAssistMode
import com.scott.koautocorrectkeyboard.core.CorrectionProvider
import com.scott.koautocorrectkeyboard.core.KeyboardSettingsPresentation
import com.scott.koautocorrectkeyboard.core.ManagedSubscriptionPlan
import com.scott.koautocorrectkeyboard.core.ManagedUsageSnapshot
import com.scott.koautocorrectkeyboard.core.TranslationLanguage
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class KeyboardSettingsPresentationTest {
    @Test
    fun credentialTitles() {
        assertEquals(
            "Gemini 키",
            KeyboardSettingsPresentation.credentialTitle(CorrectionProvider.GEMINI)
        )
        assertEquals(
            "GPT 키",
            KeyboardSettingsPresentation.credentialTitle(CorrectionProvider.OPENAI)
        )
        assertEquals(
            "Claude 키",
            KeyboardSettingsPresentation.credentialTitle(CorrectionProvider.CLAUDE)
        )
        assertEquals(
            "간편구독 토큰",
            KeyboardSettingsPresentation.credentialTitle(CorrectionProvider.MANAGED_PROXY)
        )
        assertEquals("미설정", KeyboardSettingsPresentation.UNSET_STATUS)
    }

    @Test
    fun maskedPreviewAndConfiguredStatus() {
        assertFalse(KeyboardSettingsPresentation.isCredentialConfigured("미설정"))
        assertFalse(KeyboardSettingsPresentation.isCredentialConfigured("  "))
        assertTrue(
            KeyboardSettingsPresentation.isCredentialConfigured("저장됨 (••••1234)")
        )
        assertTrue(KeyboardSettingsPresentation.isCredentialConfigured("기본 키"))

        assertEquals(
            "••••1234",
            KeyboardSettingsPresentation.maskedPreview("저장됨 (••••1234)")
        )
        assertNull(KeyboardSettingsPresentation.maskedPreview("기본 키"))
        assertEquals(
            "••••abcd",
            KeyboardSettingsPresentation.credentialStatusLabel("저장됨 (••••abcd)")
        )
        assertEquals(
            "기본 키",
            KeyboardSettingsPresentation.credentialStatusLabel("기본 키")
        )
        assertEquals(
            "미설정",
            KeyboardSettingsPresentation.credentialStatusLabel("미설정")
        )
    }

    @Test
    fun readyIndicatorAndDeleteVisibility() {
        assertTrue(
            KeyboardSettingsPresentation.showsReadyIndicator(
                CorrectionProvider.GEMINI,
                "저장됨 (••••1234)"
            )
        )
        assertFalse(
            KeyboardSettingsPresentation.showsReadyIndicator(
                CorrectionProvider.OPENAI,
                "미설정"
            )
        )
        assertTrue(
            KeyboardSettingsPresentation.showsReadyIndicator(
                CorrectionProvider.MANAGED_PROXY,
                "저장됨 (••••9999)"
            )
        )

        assertTrue(
            KeyboardSettingsPresentation.showsDeleteButton(
                CorrectionProvider.CLAUDE,
                "저장됨 (••••9999)"
            )
        )
        assertFalse(
            KeyboardSettingsPresentation.showsDeleteButton(
                CorrectionProvider.CLAUDE,
                "미설정"
            )
        )
        assertTrue(
            KeyboardSettingsPresentation.showsDeleteButton(
                CorrectionProvider.MANAGED_PROXY,
                "저장됨 (••••1111)"
            )
        )
        assertFalse(
            KeyboardSettingsPresentation.showsDeleteButton(
                CorrectionProvider.MANAGED_PROXY,
                "  "
            )
        )
    }

    @Test
    fun autoModeAndLanguageChipCopy() {
        assertFalse(
            KeyboardSettingsPresentation.showsLanguageChips(AutoAssistMode.CORRECT)
        )
        assertTrue(
            KeyboardSettingsPresentation.showsLanguageChips(AutoAssistMode.TRANSLATE)
        )
        assertFalse(
            KeyboardSettingsPresentation.showsLanguageChips(AutoAssistMode.OFF)
        )
        assertEquals(
            "🇯🇵 번역",
            KeyboardSettingsPresentation.translateSegmentTitle(TranslationLanguage.JAPANESE)
        )
        assertEquals(
            "🇺🇸 영어",
            KeyboardSettingsPresentation.languageChipTitle(TranslationLanguage.ENGLISH)
        )
        assertEquals("🇰🇷", TranslationLanguage.KOREAN.flag)
        assertEquals(
            listOf(AutoAssistMode.CORRECT, AutoAssistMode.TRANSLATE, AutoAssistMode.OFF),
            AutoAssistMode.entries
        )
    }

    @Test
    fun autoModeSegmentTitlesForEveryModeAndLanguage() {
        for (language in TranslationLanguage.entries) {
            for (mode in AutoAssistMode.entries) {
                val title = KeyboardSettingsPresentation.autoModeSegmentTitle(mode, language)
                assertTrue(title.isNotBlank())
                when (mode) {
                    AutoAssistMode.CORRECT -> assertEquals("자동 교정", title)
                    AutoAssistMode.TRANSLATE -> assertEquals(
                        KeyboardSettingsPresentation.translateSegmentTitle(language),
                        title
                    )
                    AutoAssistMode.OFF -> assertEquals("끔", title)
                }
            }
        }
        assertEquals(
            "자동 교정",
            KeyboardSettingsPresentation.autoModeSegmentTitle(
                AutoAssistMode.CORRECT,
                TranslationLanguage.KOREAN
            )
        )
        assertEquals(
            "🇺🇸 번역",
            KeyboardSettingsPresentation.autoModeSegmentTitle(
                AutoAssistMode.TRANSLATE,
                TranslationLanguage.ENGLISH
            )
        )
        assertEquals(
            "끔",
            KeyboardSettingsPresentation.autoModeSegmentTitle(
                AutoAssistMode.OFF,
                TranslationLanguage.JAPANESE
            )
        )
    }

    @Test
    fun managedSubscriptionCompactStatusLines() {
        val now = 1_800_000_000_000L
        assertEquals(
            "간편구독 · 준비 중",
            KeyboardSettingsPresentation.managedSubscriptionStatusLine(
                hasToken = false,
                snapshot = null,
                now = now
            )
        )
        assertEquals(
            "간편구독 · 설정됨",
            KeyboardSettingsPresentation.managedSubscriptionStatusLine(
                hasToken = true,
                snapshot = null,
                now = now
            )
        )
        val trial = ManagedUsageSnapshot(
            plan = "trial",
            expiresAtMillis = now + (6.1 * 86_400_000.0).toLong(),
            dailyUsed = 12,
            dailyLimit = 50,
            monthlyUsed = 12,
            monthlyLimit = 350
        )
        assertEquals(
            "간편구독 · 체험 D-7 · 12/50",
            KeyboardSettingsPresentation.managedSubscriptionStatusLine(
                hasToken = true,
                snapshot = trial,
                now = now
            )
        )
        val pro = ManagedUsageSnapshot(
            plan = "pro",
            dailyUsed = 12,
            dailyLimit = 150,
            monthlyUsed = 20,
            monthlyLimit = 3000
        )
        assertEquals(
            "간편구독 · Pro · 12/150",
            KeyboardSettingsPresentation.managedSubscriptionStatusLine(
                hasToken = true,
                snapshot = pro,
                now = now
            )
        )
        val expired = ManagedUsageSnapshot(
            plan = "trial",
            expiresAtMillis = now - 1_000L,
            dailyUsed = 0,
            dailyLimit = 50,
            monthlyUsed = 0,
            monthlyLimit = 350
        )
        assertEquals(
            "간편구독 · 만료됨",
            KeyboardSettingsPresentation.managedSubscriptionStatusLine(
                hasToken = true,
                snapshot = expired,
                now = now
            )
        )
        assertEquals(
            "간편구독 · 준비 중",
            KeyboardSettingsPresentation.MANAGED_SUBSCRIPTION_UNSET_LINE
        )
        assertEquals(7, ManagedSubscriptionPlan.trialDays)
    }
}
