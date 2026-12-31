package com.scott.koautocorrectkeyboard

import com.scott.koautocorrectkeyboard.core.AIEditorModel
import com.scott.koautocorrectkeyboard.core.AIEditorPhase
import com.scott.koautocorrectkeyboard.core.AIEditorPreferences
import com.scott.koautocorrectkeyboard.core.AIEditorPreferencesStore
import com.scott.koautocorrectkeyboard.core.AIEditorTab
import com.scott.koautocorrectkeyboard.core.AIEditorTarget
import com.scott.koautocorrectkeyboard.core.AIEditorTargetExtractor
import com.scott.koautocorrectkeyboard.core.CorrectionException
import com.scott.koautocorrectkeyboard.core.CorrectionUnavailableException
import com.scott.koautocorrectkeyboard.core.ImmediateSleeper
import com.scott.koautocorrectkeyboard.core.InMemoryKeyValueStore
import com.scott.koautocorrectkeyboard.core.StylePreset
import com.scott.koautocorrectkeyboard.core.TranslationLanguage
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AIEditorTargetExtractorTest {
    @Test
    fun testTargetExtractionTakesCurrentParagraphAndTrailingWhitespace() {
        assertEquals(
            AIEditorTarget(body = "둘째 문장", trailingWhitespace = "  "),
            AIEditorTargetExtractor.extract("첫 줄\n둘째 문장  ")
        )
        assertEquals(
            AIEditorTarget(body = "안녕하세요", trailingWhitespace = " "),
            AIEditorTargetExtractor.extract("안녕하세요 ")
        )
        assertEquals(
            AIEditorTarget(body = "둘째 문장", trailingWhitespace = "  "),
            AIEditorTargetExtractor.extract("첫 줄\n  \t둘째 문장  ")
        )
        assertNull(AIEditorTargetExtractor.extract("   \t"))
        assertNull(AIEditorTargetExtractor.extract("첫 줄\n"))
        assertNull(AIEditorTargetExtractor.extract(null))
        assertNull(AIEditorTargetExtractor.extract(""))
        assertNull(AIEditorTargetExtractor.extract("   \n\t "))
    }

    @Test
    fun testTargetExtractionCapsAtFiveHundredCharacters() {
        val long = "가".repeat(600)
        val capped = AIEditorTargetExtractor.extract("$long ")
        assertEquals(500, capped?.body?.length)
        assertEquals("가".repeat(500), capped?.body)
        assertEquals(" ", capped?.trailingWhitespace)

        val withBoundary = "a".repeat(100) + "b".repeat(10) + " " + "c".repeat(489)
        assertEquals(600, withBoundary.length)
        val boundaryTarget = AIEditorTargetExtractor.extract(withBoundary)
        assertEquals("c".repeat(489), boundaryTarget?.body)

        val boundaryPastSearchWindow = "a".repeat(100) + "b".repeat(50) + " " + "c".repeat(449)
        val pastWindow = AIEditorTargetExtractor.extract(boundaryPastSearchWindow)
        assertEquals(500, pastWindow?.body?.length)
        assertTrue(pastWindow?.body?.startsWith("bbbb") == true)
    }
}

class AIEditorPreferencesTest {
    @Test
    fun testPreferencesPersistenceRememberOnAndOff() {
        val store = InMemoryKeyValueStore()
        val prefs = AIEditorPreferencesStore(store)
        assertEquals(AIEditorPreferences(), prefs.load())
        assertEquals(AIEditorPreferences(), prefs.initialConfig())

        prefs.record(
            tab = AIEditorTab.STYLE,
            style = StylePreset.WITTY,
            language = TranslationLanguage.SPANISH,
            emojify = true
        )
        val saved = AIEditorPreferences(
            rememberLastAIEditorConfig = true,
            lastTab = AIEditorTab.STYLE,
            lastStyle = StylePreset.WITTY,
            lastLanguage = TranslationLanguage.SPANISH,
            lastEmojify = true
        )
        assertEquals(saved, prefs.load())
        assertEquals(saved, prefs.initialConfig())

        val reloaded = AIEditorPreferencesStore(store)
        assertEquals(saved, reloaded.load())

        reloaded.setRememberLastAIEditorConfig(false)
        reloaded.record(
            tab = AIEditorTab.TRANSLATE,
            style = StylePreset.POLITE,
            language = TranslationLanguage.KOREAN,
            emojify = false
        )
        assertEquals(AIEditorTab.STYLE, reloaded.load().lastTab)
        assertEquals(
            AIEditorPreferences(rememberLastAIEditorConfig = false),
            reloaded.initialConfig()
        )

        reloaded.setRememberLastAIEditorConfig(true)
        assertEquals(saved, reloaded.initialConfig())

        reloaded.record(
            tab = AIEditorTab.TRANSLATE,
            style = StylePreset.POLITE,
            language = TranslationLanguage.KOREAN,
            emojify = false
        )
        assertEquals(AIEditorTab.TRANSLATE, reloaded.load().lastTab)
        assertEquals(TranslationLanguage.KOREAN, reloaded.load().lastLanguage)

        reloaded.reset()
        assertEquals(AIEditorPreferences(), reloaded.load())
    }

    @Test
    fun testInvalidStoredRawValuesFallBackToDefaults() {
        val store = InMemoryKeyValueStore()
        store.putString(AIEditorPreferencesStore.lastTabKey, "invalid-tab")
        store.putString(AIEditorPreferencesStore.lastStyleKey, "invalid-style")
        store.putString(AIEditorPreferencesStore.lastLanguageKey, "invalid-language")
        store.putBoolean(AIEditorPreferencesStore.rememberKey, false)
        val prefs = AIEditorPreferencesStore(store)
        val loaded = prefs.load()
        assertEquals(AIEditorTab.CORRECT, loaded.lastTab)
        assertEquals(StylePreset.BUSINESS, loaded.lastStyle)
        assertEquals(TranslationLanguage.ENGLISH, loaded.lastLanguage)
        assertFalse(loaded.lastEmojify)
        assertFalse(loaded.rememberLastAIEditorConfig)
    }
}

class AIEditorModelTest {
    private fun newScope(): CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    private fun newModel(
        prefsStore: AIEditorPreferencesStore = AIEditorPreferencesStore(InMemoryKeyValueStore()),
        scope: CoroutineScope = newScope()
    ): AIEditorModel = AIEditorModel(prefsStore, scope, ImmediateSleeper())

    @Test
    fun testOpenGoesFromLoadingToResult() = runBlocking {
        val transformer = FakeTransformer(
            mapOf("원래 문장." to "변환된 문장."),
            delayMilliseconds = 50
        )
        val model = newModel()
        val target = AIEditorTarget(body = "원래 문장.", trailingWhitespace = " ")

        model.open(target, null, transformer)
        assertEquals(AIEditorPhase.Loading, model.phase)
        assertEquals("원래 문장.", model.originalText)
        assertEquals(target, model.target)

        waitUntil { transformer.callCount == 1 }
        assertEquals(AIEditorPhase.Loading, model.phase)
        waitUntil { model.phase == AIEditorPhase.Result("변환된 문장.") }
        assertEquals(AIEditorPhase.Result("변환된 문장."), model.phase)
    }

    @Test
    fun testCacheHitAvoidsSecondTransformerCall() = runBlocking {
        val transformer = FakeTransformer(
            mapOf("원래 문장." to "변환된 문장."),
            delayMilliseconds = 10
        )
        val model = newModel()
        val target = AIEditorTarget(body = "원래 문장.", trailingWhitespace = "")

        model.open(target, null, transformer)
        waitUntil { model.phase == AIEditorPhase.Result("변환된 문장.") }
        assertEquals(1, transformer.callCount)

        model.tab = AIEditorTab.STYLE
        waitUntil { transformer.callCount == 2 }
        waitUntil { model.phase is AIEditorPhase.Result }

        model.tab = AIEditorTab.CORRECT
        waitUntil { model.phase == AIEditorPhase.Result("변환된 문장.") }
        delay(60)
        assertEquals(2, transformer.callCount)
    }

    @Test
    fun testRetryBypassesCache() = runBlocking {
        val transformer = FakeTransformer(
            mapOf("원래 문장." to "변환된 문장."),
            delayMilliseconds = 10
        )
        val model = newModel()
        val target = AIEditorTarget(body = "원래 문장.", trailingWhitespace = "")

        model.open(target, null, transformer)
        waitUntil { model.phase == AIEditorPhase.Result("변환된 문장.") }
        assertEquals(1, transformer.callCount)

        model.retry()
        waitUntil { transformer.callCount == 2 }
        waitUntil { model.phase == AIEditorPhase.Result("변환된 문장.") }
        assertEquals(2, transformer.callCount)
    }

    @Test
    fun testConfigurationChangeRefetchesAndRecordsPreferences() = runBlocking {
        val prefsStore = AIEditorPreferencesStore(InMemoryKeyValueStore())
        val transformer = FakeTransformer(
            mapOf("원래 문장." to "변환된 문장."),
            delayMilliseconds = 10
        )
        val model = newModel(prefsStore)
        val target = AIEditorTarget(body = "원래 문장.", trailingWhitespace = "")

        model.open(target, null, transformer)
        waitUntil { model.phase == AIEditorPhase.Result("변환된 문장.") }
        assertEquals(1, transformer.callCount)

        model.style = StylePreset.WITTY
        waitUntil { transformer.callCount == 2 }
        waitUntil { model.phase is AIEditorPhase.Result }
        model.tab = AIEditorTab.STYLE
        waitUntil { transformer.callCount == 3 }
        waitUntil { model.phase is AIEditorPhase.Result }

        val stored = prefsStore.load()
        assertEquals(AIEditorTab.STYLE, stored.lastTab)
        assertEquals(StylePreset.WITTY, stored.lastStyle)
    }

    @Test
    fun testOpenBlockedShowsMessage() {
        val model = newModel()
        model.openBlocked("편집할 문장이 없어요.")
        assertEquals(AIEditorPhase.Message("편집할 문장이 없어요."), model.phase)
        assertTrue(model.originalText.isEmpty())
        assertNull(model.target)
    }

    @Test
    fun testErrorsMapToCopy() = runBlocking {
        val cases = listOf(
            CorrectionUnavailableException("사용할 수 없어요") to "사용할 수 없어요",
            CorrectionException("변환 실패") to "변환 실패",
            RuntimeException("boom") to "변환하지 못했어요. 다시 시도해 주세요."
        )
        for ((error, expected) in cases) {
            val transformer = FakeTransformer(
                mapOf("원래 문장." to "변환된 문장."),
                error = error
            )
            val model = newModel()
            model.open(AIEditorTarget("원래 문장.", ""), null, transformer)
            waitUntil { model.phase is AIEditorPhase.Message }
            assertEquals(AIEditorPhase.Message(expected), model.phase)
        }
    }

    @Test
    fun testCloseCancelsAndIgnoresLateResult() = runBlocking {
        val transformer = FakeTransformer(
            mapOf("원래 문장." to "변환된 문장."),
            delayMilliseconds = 100
        )
        val model = newModel()
        model.open(AIEditorTarget("원래 문장.", " "), null, transformer)
        waitUntil { transformer.callCount == 1 }
        assertEquals(AIEditorPhase.Loading, model.phase)

        model.close()
        delay(150)

        assertEquals(AIEditorPhase.Idle, model.phase)
        assertEquals(1, transformer.callCount)
        assertNull(model.target)
        assertTrue(model.originalText.isEmpty())
    }
}
