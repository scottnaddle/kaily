package com.scott.koautocorrectkeyboard

import com.scott.koautocorrectkeyboard.core.AutoAssistMode
import com.scott.koautocorrectkeyboard.core.AutoTranslateController
import com.scott.koautocorrectkeyboard.core.AutoTranslateGuardrails
import com.scott.koautocorrectkeyboard.core.AutoTranslateSkipReason
import com.scott.koautocorrectkeyboard.core.AutoTranslateStatus
import com.scott.koautocorrectkeyboard.core.CorrectionCoordinator
import com.scott.koautocorrectkeyboard.core.ImmediateSleeper
import com.scott.koautocorrectkeyboard.core.InputTraits
import com.scott.koautocorrectkeyboard.core.SentenceExtractor
import com.scott.koautocorrectkeyboard.core.Sleeper
import com.scott.koautocorrectkeyboard.core.TargetLanguageGuard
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

class LastSentenceExtractorTest {
    private val extractor = SentenceExtractor()

    @Test
    fun testExtractsOnlyLastSentenceFromParagraph() {
        val extracted = extractor.extractLastCompletedSentence(
            "첫 번째 문장입니다. 두 번째 문장입니다."
        )
        assertEquals("두 번째 문장입니다.", extracted?.body)
        assertEquals("첫 번째 문장입니다. ", extracted?.prefix)
        assertEquals("", extracted?.suffixAfterBody)
    }

    @Test
    fun testPunctuationVariants() {
        assertEquals("어디 가요?", extractor.extractLastCompletedSentence("어디 가요?")?.body)
        assertEquals("빨리!", extractor.extractLastCompletedSentence("빨리!")?.body)
        assertEquals("안녕하세요。", extractor.extractLastCompletedSentence("안녕하세요。")?.body)
        assertEquals("정말요?!", extractor.extractLastCompletedSentence("정말요?!")?.body)
        assertEquals("그래서...", extractor.extractLastCompletedSentence("그래서...")?.body)
    }

    @Test
    fun testMixedTranslatedPrefixAndNewKoreanSentence() {
        val extracted = extractor.extractLastCompletedSentence(
            "Hello world. 오늘 날씨가 좋네요."
        )
        assertEquals("오늘 날씨가 좋네요.", extracted?.body)
        assertEquals("Hello world. ", extracted?.prefix)
    }

    @Test
    fun testTrailingTypingKeepsLastCompletedSentence() {
        val extracted = extractor.extractLastCompletedSentence("안녕하세요. 다음 문장")
        assertEquals("안녕하세요.", extracted?.body)
        assertEquals(" 다음 문장", extracted?.suffixAfterBody)
    }

    @Test
    fun testNewlineBoundaryExtractsCurrentParagraphSentence() {
        val extracted = extractor.extractLastCompletedSentence("첫 문장.\n둘째 문장입니다.\n")
        assertEquals("둘째 문장입니다.", extracted?.body)
        assertEquals("", extracted?.immediateTrailingWhitespace)
        assertEquals("\n", extracted?.suffixAfterBody)
    }

    @Test
    fun testTrailingSpacesPreservedSeparatelyFromBody() {
        val extracted = extractor.extractLastCompletedSentence("안녕하세요.  ")
        assertEquals("안녕하세요.", extracted?.body)
        assertEquals("  ", extracted?.immediateTrailingWhitespace)
        assertEquals("  ", extracted?.suffixAfterBody)
    }

    @Test
    fun testPunctuationOnlyAndTooShortAreRejected() {
        assertNull(extractor.extractLastCompletedSentence("..."))
        assertNull(extractor.extractLastCompletedSentence("안녕"))
        assertNull(extractor.extractLastCompletedSentence(null))
        assertNull(SentenceExtractor(minimumLength = 5).extractLastCompletedSentence("짧다."))
    }
}

class AutoTranslateGuardrailTest {
    @Test
    fun testSecureFieldIsSkipped() {
        assertEquals(
            AutoTranslateSkipReason.SECURE_FIELD,
            AutoTranslateGuardrails.skipReason(
                mode = AutoAssistMode.TRANSLATE,
                isFullAccessEnabled = true,
                inputTraits = InputTraits(isSecureTextEntry = true),
                sentence = "안녕하세요.",
                target = TranslationLanguage.ENGLISH
            )
        )
    }

    @Test
    fun testFullAccessUnavailableIsSkipped() {
        assertEquals(
            AutoTranslateSkipReason.FULL_ACCESS_UNAVAILABLE,
            AutoTranslateGuardrails.skipReason(
                mode = AutoAssistMode.TRANSLATE,
                isFullAccessEnabled = false,
                inputTraits = InputTraits(),
                sentence = "안녕하세요.",
                target = TranslationLanguage.ENGLISH
            )
        )
    }

    @Test
    fun testShortAndPunctuationOnlyAreSkipped() {
        assertEquals(
            AutoTranslateSkipReason.TOO_SHORT,
            AutoTranslateGuardrails.skipReason(
                mode = AutoAssistMode.TRANSLATE,
                isFullAccessEnabled = true,
                inputTraits = InputTraits(),
                sentence = ".",
                target = TranslationLanguage.ENGLISH
            )
        )
        assertEquals(
            AutoTranslateSkipReason.TOO_SHORT,
            AutoTranslateGuardrails.skipReason(
                mode = AutoAssistMode.TRANSLATE,
                isFullAccessEnabled = true,
                inputTraits = InputTraits(),
                sentence = "가",
                target = TranslationLanguage.ENGLISH
            )
        )
    }

    @Test
    fun testAlreadyInTargetLanguageIsSkipped() {
        assertTrue(TargetLanguageGuard.isAlreadyInTargetLanguage("Hello there.", TranslationLanguage.ENGLISH))
        assertFalse(TargetLanguageGuard.isAlreadyInTargetLanguage("안녕하세요.", TranslationLanguage.ENGLISH))
        assertTrue(TargetLanguageGuard.isAlreadyInTargetLanguage("안녕하세요.", TranslationLanguage.KOREAN))
        assertTrue(TargetLanguageGuard.isAlreadyInTargetLanguage("こんにちは。", TranslationLanguage.JAPANESE))
        assertTrue(TargetLanguageGuard.isAlreadyInTargetLanguage("你好。", TranslationLanguage.CHINESE))
        assertTrue(TargetLanguageGuard.isAlreadyInTargetLanguage("Hola.", TranslationLanguage.SPANISH))
        assertEquals(
            AutoTranslateSkipReason.ALREADY_TARGET_LANGUAGE,
            AutoTranslateGuardrails.skipReason(
                mode = AutoAssistMode.TRANSLATE,
                isFullAccessEnabled = true,
                inputTraits = InputTraits(),
                sentence = "Already English.",
                target = TranslationLanguage.ENGLISH
            )
        )
    }
}

class AutoTranslateControllerTest {
    private fun makeController(
        proxy: MockTextDocumentProxy,
        transformer: FakeTransformer,
        settings: FakeSettingsProvider,
        sleeper: Sleeper = ImmediateSleeper(),
        isFullAccessEnabled: Boolean = true,
        scope: CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    ): AutoTranslateController {
        return AutoTranslateController(
            proxy = proxy,
            transformerFactory = { transformer },
            settingsProvider = settings,
            sleeper = sleeper,
            scope = scope,
            isFullAccessEnabled = isFullAccessEnabled
        )
    }

    @Test
    fun testDoesNotTranslateWhenModeIsCorrect() = runBlocking {
        val proxy = MockTextDocumentProxy("안녕하세요.")
        val transformer = FakeTransformer(mapOf("안녕하세요." to "Hello."))
        val controller = makeController(
            proxy,
            transformer,
            FakeSettingsProvider(makeSettings(autoAssistMode = AutoAssistMode.CORRECT))
        )

        controller.handleKeystroke(".")
        delay(20)

        assertEquals(0, transformer.callCount)
        assertNull(controller.undoEntry)
        assertEquals("안녕하세요.", proxy.text)
    }

    @Test
    fun testTranslateModeReplacesSentenceInPlace() = runBlocking {
        val proxy = MockTextDocumentProxy("안녕하세요.")
        val transformer = FakeTransformer(mapOf("안녕하세요." to "Hello."))
        val controller = makeController(
            proxy,
            transformer,
            FakeSettingsProvider(makeSettings(autoAssistMode = AutoAssistMode.TRANSLATE))
        )

        controller.handleKeystroke(".")
        waitUntil { controller.status == AutoTranslateStatus.Translated(TranslationLanguage.ENGLISH) }

        assertEquals("Hello.", proxy.text)
        assertEquals("안녕하세요.", controller.undoEntry?.original)
        assertEquals("Hello.", controller.undoEntry?.corrected)
        assertEquals(false, controller.undoEntry?.learnsPersonalization)
        assertEquals(listOf("안녕하세요."), transformer.receivedTexts)
        assertEquals(TranslationLanguage.ENGLISH, transformer.receivedRequests.first().language)
        assertEquals(com.scott.koautocorrectkeyboard.core.AIEditorTab.TRANSLATE, transformer.receivedRequests.first().mode)
    }

    @Test
    fun testLetterAfterPeriodCancelsInFlightTranslation() = runBlocking {
        val proxy = MockTextDocumentProxy("안녕하세요.")
        val transformer = FakeTransformer(
            mapOf("안녕하세요." to "Hello."),
            delayMilliseconds = 80
        )
        val controller = makeController(
            proxy,
            transformer,
            FakeSettingsProvider(makeSettings(autoAssistMode = AutoAssistMode.TRANSLATE))
        )

        controller.handleKeystroke(".")
        waitUntil { transformer.callCount == 1 }
        proxy.text = "안녕하세요. 다음"
        controller.handleKeystroke("다")
        delay(120)

        assertEquals(1, transformer.callCount)
        assertEquals(AutoTranslateStatus.Idle, controller.status)
        assertNull(controller.undoEntry)
        assertEquals("안녕하세요. 다음", proxy.text)
    }

    @Test
    fun testStaleContextDoesNotApplyTranslation() = runBlocking {
        val proxy = MockTextDocumentProxy("안녕하세요.")
        val transformer = FakeTransformer(
            mapOf("안녕하세요." to "Hello."),
            delayMilliseconds = 80
        )
        val controller = makeController(
            proxy,
            transformer,
            FakeSettingsProvider(makeSettings(autoAssistMode = AutoAssistMode.TRANSLATE))
        )

        controller.handleKeystroke(".")
        waitUntil { transformer.callCount == 1 }
        proxy.text = "다른 문장입니다."
        waitUntil { controller.status is AutoTranslateStatus.Failed }

        assertEquals("다른 문장입니다.", proxy.text)
        assertNull(controller.undoEntry)
        assertEquals(0, proxy.replaceTrailingCallCount)
    }

    @Test
    fun testInPlaceTranslationPreservesTrailingSpaceAndUndoRestoresOriginal() = runBlocking {
        val proxy = MockTextDocumentProxy("Hello. 안녕하세요.")
        val transformer = FakeTransformer(
            mapOf("안녕하세요." to "Hello there."),
            delayMilliseconds = 60
        )
        val controller = makeController(
            proxy,
            transformer,
            FakeSettingsProvider(makeSettings(autoAssistMode = AutoAssistMode.TRANSLATE))
        )
        val coordinator = CorrectionCoordinator(
            proxy = proxy,
            corrector = MockSentenceCorrector(),
            settingsProvider = FakeSettingsProvider(makeSettings(autoAssistMode = AutoAssistMode.TRANSLATE)),
            sleeper = ImmediateSleeper()
        )

        controller.handleKeystroke(".")
        waitUntil { transformer.callCount == 1 }
        proxy.text = "Hello. 안녕하세요. "
        controller.handleKeystroke(" ")
        waitUntil { controller.status == AutoTranslateStatus.Translated(TranslationLanguage.ENGLISH) }

        assertEquals("안녕하세요.", controller.undoEntry?.original)
        assertEquals("Hello there.", controller.undoEntry?.corrected)
        assertEquals(" ", controller.undoEntry?.trailingWhitespace)
        assertEquals(false, controller.undoEntry?.learnsPersonalization)
        assertEquals("Hello. Hello there. ", proxy.text)

        controller.undoEntry?.let { coordinator.adoptUndo(it) }
        assertTrue(coordinator.canUndo)
        coordinator.undo()
        controller.acknowledgeUndo()
        assertEquals("Hello. 안녕하세요. ", proxy.text)
        assertFalse(coordinator.canUndo)
        assertNull(controller.undoEntry)
    }

    @Test
    fun testDoesNotRetranslateAlreadyTranslatedPunctuatedSentence() = runBlocking {
        val proxy = MockTextDocumentProxy("안녕하세요.")
        val transformer = FakeTransformer(
            mapOf(
                "안녕하세요." to "こんにちは。",
                "こんにちは。" to "こんにちは、 again."
            )
        )
        val controller = makeController(
            proxy,
            transformer,
            FakeSettingsProvider(
                makeSettings(
                    autoAssistMode = AutoAssistMode.TRANSLATE,
                    autoTranslateLanguage = TranslationLanguage.JAPANESE
                )
            )
        )

        controller.handleKeystroke(".")
        waitUntil { controller.status == AutoTranslateStatus.Translated(TranslationLanguage.JAPANESE) }
        assertEquals("こんにちは。", proxy.text)
        assertEquals(1, transformer.callCount)

        controller.handleKeystroke(".")
        delay(30)

        assertEquals(1, transformer.callCount)
        assertEquals("こんにちは。", proxy.text)
        assertEquals(AutoTranslateStatus.Skipped, controller.status)
    }

    @Test
    fun testManualShortTapTranslatesCurrentSentence() = runBlocking {
        val proxy = MockTextDocumentProxy("안녕하세요")
        val transformer = FakeTransformer(mapOf("안녕하세요" to "Hello"))
        val controller = makeController(
            proxy,
            transformer,
            FakeSettingsProvider(makeSettings(autoAssistMode = AutoAssistMode.TRANSLATE))
        )

        controller.requestManualTranslation()
        waitUntil { controller.status == AutoTranslateStatus.Translated(TranslationLanguage.ENGLISH) }

        assertEquals("Hello", proxy.text)
        assertEquals("안녕하세요", controller.undoEntry?.original)
        assertEquals(1, transformer.callCount)
    }

    @Test
    fun testSecureFieldDoesNotCallTransformer() = runBlocking {
        val proxy = MockTextDocumentProxy(
            "안녕하세요.",
            inputTraits = InputTraits(isSecureTextEntry = true)
        )
        val transformer = FakeTransformer(mapOf("안녕하세요." to "Hello."))
        val controller = makeController(
            proxy,
            transformer,
            FakeSettingsProvider(makeSettings(autoAssistMode = AutoAssistMode.TRANSLATE))
        )

        controller.handleKeystroke(".")
        delay(30)

        assertEquals(0, transformer.callCount)
        assertNull(controller.undoEntry)
        assertEquals(AutoTranslateStatus.Idle, controller.status)
    }

    @Test
    fun testFullAccessUnavailableDoesNotSpamFailures() = runBlocking {
        val proxy = MockTextDocumentProxy("안녕하세요.")
        val transformer = FakeTransformer(mapOf("안녕하세요." to "Hello."))
        val controller = makeController(
            proxy,
            transformer,
            FakeSettingsProvider(makeSettings(autoAssistMode = AutoAssistMode.TRANSLATE)),
            isFullAccessEnabled = false
        )

        controller.handleKeystroke(".")
        delay(20)
        controller.handleKeystroke(".")
        delay(20)

        assertEquals(0, transformer.callCount)
        assertEquals(AutoTranslateStatus.Idle, controller.status)
        assertNull(controller.undoEntry)
    }

    @Test
    fun testAlreadyEnglishSentenceIsSkipped() = runBlocking {
        val proxy = MockTextDocumentProxy("Hello there.")
        val transformer = FakeTransformer(mapOf("Hello there." to "Hello there."))
        val controller = makeController(
            proxy,
            transformer,
            FakeSettingsProvider(makeSettings(autoAssistMode = AutoAssistMode.TRANSLATE))
        )

        controller.handleKeystroke(".")
        waitUntil { controller.status == AutoTranslateStatus.Skipped }

        assertEquals(0, transformer.callCount)
        assertNull(controller.undoEntry)
        assertEquals("Hello there.", proxy.text)
    }

    @Test
    fun testExternalContextChangeCancelsTranslation() = runBlocking {
        val proxy = MockTextDocumentProxy("안녕하세요.")
        val transformer = FakeTransformer(
            mapOf("안녕하세요." to "Hello."),
            delayMilliseconds = 80
        )
        val controller = makeController(
            proxy,
            transformer,
            FakeSettingsProvider(makeSettings(autoAssistMode = AutoAssistMode.TRANSLATE))
        )

        controller.handleKeystroke(".")
        waitUntil { transformer.callCount == 1 }
        controller.notifyExternalContextChange()
        delay(120)

        assertNull(controller.undoEntry)
        assertEquals(AutoTranslateStatus.Idle, controller.status)
        assertEquals("안녕하세요.", proxy.text)
    }

    @Test
    fun testNewerSentenceCancelsPreviousTranslation() = runBlocking {
        val proxy = MockTextDocumentProxy("안녕하세요.")
        val transformer = FakeTransformer(
            mapOf(
                "안녕하세요." to "Hello.",
                "반가워요." to "Nice to meet you."
            ),
            delayMilliseconds = 80
        )
        val controller = makeController(
            proxy,
            transformer,
            FakeSettingsProvider(makeSettings(autoAssistMode = AutoAssistMode.TRANSLATE))
        )

        controller.handleKeystroke(".")
        waitUntil { transformer.callCount == 1 }
        proxy.text = "안녕하세요. 반가워요."
        controller.handleKeystroke(".")
        waitUntil {
            proxy.text == "안녕하세요. Nice to meet you." && controller.undoEntry != null
        }

        assertEquals("반가워요.", controller.undoEntry?.original)
        assertEquals("Nice to meet you.", controller.undoEntry?.corrected)
        assertEquals("반가워요.", transformer.receivedTexts.last())
        assertEquals("안녕하세요. Nice to meet you.", proxy.text)
    }
}
