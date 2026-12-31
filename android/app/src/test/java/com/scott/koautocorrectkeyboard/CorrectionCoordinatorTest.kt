package com.scott.koautocorrectkeyboard

import com.scott.koautocorrectkeyboard.core.AIEditorTarget
import com.scott.koautocorrectkeyboard.core.AIEditorTargetExtractor
import com.scott.koautocorrectkeyboard.core.AutoAssistMode
import com.scott.koautocorrectkeyboard.core.CoordinatorStatus
import com.scott.koautocorrectkeyboard.core.CorrectionCoordinator
import com.scott.koautocorrectkeyboard.core.CorrectionException
import com.scott.koautocorrectkeyboard.core.CorrectorAvailability
import com.scott.koautocorrectkeyboard.core.ImmediateSleeper
import com.scott.koautocorrectkeyboard.core.InputTraits
import com.scott.koautocorrectkeyboard.core.SentenceCorrector
import com.scott.koautocorrectkeyboard.core.Sleeper
import com.scott.koautocorrectkeyboard.core.UndoEntry
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CorrectionCoordinatorTest {
    private fun makeCoordinator(
        proxy: MockTextDocumentProxy,
        corrector: SentenceCorrector,
        settingsProvider: FakeSettingsProvider = FakeSettingsProvider(),
        sleeper: Sleeper = ImmediateSleeper()
    ): CorrectionCoordinator {
        return CorrectionCoordinator(
            proxy = proxy,
            corrector = corrector,
            settingsProvider = settingsProvider,
            sleeper = sleeper
        )
    }

    @Test
    fun testAutoTriggersOnPunctuation() = runBlocking {
        for (terminator in listOf(".", "?", "!", "。")) {
            val original = "됬어$terminator"
            val corrected = "됐어$terminator"
            val proxy = MockTextDocumentProxy(original)
            val corrector = MockSentenceCorrector(mapping = mapOf(original to corrected))
            val coordinator = makeCoordinator(proxy, corrector)

            coordinator.handleKeystroke(terminator)
            waitUntil {
                coordinator.status == CoordinatorStatus.Corrected(original, corrected)
            }

            assertEquals(
                CoordinatorStatus.Corrected(original, corrected),
                coordinator.status
            )
            assertEquals(corrected, proxy.text)
            assertEquals(1, corrector.callCount)
            assertEquals(listOf(corrected), proxy.insertedTexts)
        }
    }

    @Test
    fun testAutoTriggerOnReturn() = runBlocking {
        val proxy = MockTextDocumentProxy("됬어\n")
        val corrector = MockSentenceCorrector(mapping = mapOf("됬어" to "됐어"))
        val coordinator = makeCoordinator(proxy, corrector)

        coordinator.handleKeystroke("\n")
        waitUntil {
            coordinator.status == CoordinatorStatus.Corrected("됬어", "됐어")
        }

        assertEquals(
            CoordinatorStatus.Corrected("됬어", "됐어"),
            coordinator.status
        )
        assertEquals("됐어\n", proxy.text)
        assertEquals(1, corrector.callCount)
    }

    @Test
    fun testTriggerTogglesDisableAutoTriggers() = runBlocking {
        val proxy = MockTextDocumentProxy("됬어.")
        val corrector = MockSentenceCorrector(mapping = mapOf("됬어." to "됐어."))
        val settingsProvider = FakeSettingsProvider(
            makeSettings(triggerOnPunctuation = false, triggerOnReturn = false)
        )
        val coordinator = makeCoordinator(proxy, corrector, settingsProvider)

        coordinator.handleKeystroke(".")
        delay(20)
        assertEquals(CoordinatorStatus.Idle, coordinator.status)
        assertEquals(0, corrector.callCount)
        assertEquals("됬어.", proxy.text)

        proxy.text = "됬어\n"
        coordinator.handleKeystroke("\n")
        delay(20)
        assertEquals(CoordinatorStatus.Idle, coordinator.status)
        assertEquals(0, corrector.callCount)
        assertEquals("됬어\n", proxy.text)
    }

    @Test
    fun testAutoCorrectDisabledSkipsAutomaticButAllowsManual() = runBlocking {
        val proxy = MockTextDocumentProxy("됬어.")
        val corrector = MockSentenceCorrector(mapping = mapOf("됬어." to "됐어."))
        val settingsProvider = FakeSettingsProvider(makeSettings(autoAssistMode = com.scott.koautocorrectkeyboard.core.AutoAssistMode.OFF))
        val coordinator = makeCoordinator(proxy, corrector, settingsProvider)

        coordinator.handleKeystroke(".")
        delay(20)
        assertEquals(CoordinatorStatus.Idle, coordinator.status)
        assertEquals(0, corrector.callCount)
        assertEquals("됬어.", proxy.text)

        coordinator.requestManualCorrection()
        waitUntil {
            coordinator.status == CoordinatorStatus.Corrected("됬어.", "됐어.")
        }
        assertEquals(
            CoordinatorStatus.Corrected("됬어.", "됐어."),
            coordinator.status
        )
        assertEquals("됐어.", proxy.text)
        assertEquals(1, corrector.callCount)
    }

    @Test
    fun testRapidTriggersDebounceIntoSingleCorrection() = runBlocking {
        val sleeper = ControlledSleeper()
        val proxy = MockTextDocumentProxy("됬어.")
        val corrector = MockSentenceCorrector(mapping = mapOf("됬어." to "됐어."))
        val settingsProvider = FakeSettingsProvider(makeSettings(debounceMilliseconds = 250))
        val coordinator = makeCoordinator(proxy, corrector, settingsProvider, sleeper)

        coordinator.handleKeystroke(".")
        sleeper.waitForSleepCount(1)
        assertEquals(listOf(250), sleeper.requestedMilliseconds)
        assertEquals(CoordinatorStatus.Waiting, coordinator.status)
        assertEquals(0, corrector.callCount)

        coordinator.handleKeystroke(".")
        sleeper.waitForSleepCount(2)
        delay(10)
        sleeper.waitForPendingCount(1)
        assertEquals(CoordinatorStatus.Waiting, coordinator.status)
        assertEquals(0, corrector.callCount)

        sleeper.resumeAll()
        waitUntil {
            coordinator.status == CoordinatorStatus.Corrected("됬어.", "됐어.")
        }

        assertEquals(
            CoordinatorStatus.Corrected("됬어.", "됐어."),
            coordinator.status
        )
        assertEquals(1, corrector.callCount)
        assertEquals("됐어.", proxy.text)
    }

    @Test
    fun testKeystrokeCancelsPendingDebounce() = runBlocking {
        val sleeper = ControlledSleeper()
        val proxy = MockTextDocumentProxy("됬어.")
        val corrector = MockSentenceCorrector(mapping = mapOf("됬어." to "됐어."))
        val settingsProvider = FakeSettingsProvider(makeSettings(debounceMilliseconds = 250))
        val coordinator = makeCoordinator(proxy, corrector, settingsProvider, sleeper)

        coordinator.handleKeystroke(".")
        sleeper.waitForSleepCount(1)
        sleeper.waitForPendingCount(1)

        coordinator.handleKeystroke("가")
        sleeper.waitForPendingCount(0)
        sleeper.resumeAll()
        delay(20)

        assertEquals(CoordinatorStatus.Idle, coordinator.status)
        assertEquals(0, corrector.callCount)
        assertEquals("됬어.", proxy.text)
    }

    @Test
    fun testTypingCancelsInFlightCorrectionAndDiscardsLateResult() = runBlocking {
        val proxy = MockTextDocumentProxy("됬어.")
        val corrector = MockSentenceCorrector(
            mapping = mapOf("됬어." to "됐어."),
            delayMilliseconds = 100
        )
        val coordinator = makeCoordinator(proxy, corrector)

        coordinator.handleKeystroke(".")
        waitUntil { coordinator.status == CoordinatorStatus.Correcting }
        assertEquals(CoordinatorStatus.Correcting, coordinator.status)
        assertEquals(1, corrector.callCount)

        coordinator.handleKeystroke("가")
        delay(150)

        assertEquals(CoordinatorStatus.Idle, coordinator.status)
        assertEquals("됬어.", proxy.text)
        assertTrue(proxy.insertedTexts.isEmpty())
        assertNull(coordinator.undoEntry)
    }

    @Test
    fun testManualCorrectionSkipsDebounce() = runBlocking {
        val sleeper = ControlledSleeper()
        val proxy = MockTextDocumentProxy("됬어.")
        val corrector = MockSentenceCorrector(mapping = mapOf("됬어." to "됐어."))
        val settingsProvider = FakeSettingsProvider(makeSettings(debounceMilliseconds = 250))
        val coordinator = makeCoordinator(proxy, corrector, settingsProvider, sleeper)

        coordinator.requestManualCorrection()
        waitUntil {
            coordinator.status == CoordinatorStatus.Corrected("됬어.", "됐어.")
        }

        assertEquals(
            CoordinatorStatus.Corrected("됬어.", "됐어."),
            coordinator.status
        )
        assertEquals(0, sleeper.sleepCallCount)
        assertEquals(1, corrector.callCount)
        assertEquals("됐어.", proxy.text)
    }

    @Test
    fun testStaleContextAbortsReplacement() = runBlocking {
        val proxy = MockTextDocumentProxy("됬어.")
        val corrector = MockSentenceCorrector(
            mapping = mapOf("됬어." to "됐어."),
            delayMilliseconds = 150
        )
        val coordinator = makeCoordinator(proxy, corrector)

        coordinator.handleKeystroke(".")
        waitUntil { coordinator.status == CoordinatorStatus.Correcting }
        assertEquals(CoordinatorStatus.Correcting, coordinator.status)

        proxy.text = "다른 문장."
        waitUntil { coordinator.status is CoordinatorStatus.Failed }

        assertTrue(coordinator.status is CoordinatorStatus.Failed)
        assertEquals("다른 문장.", proxy.text)
        assertEquals(0, proxy.deleteCount)
        assertTrue(proxy.insertedTexts.isEmpty())
        assertNull(coordinator.undoEntry)
    }

    @Test
    fun testSafeReplacementAndUndoPreserveTrailingWhitespace() = runBlocking {
        val proxy = MockTextDocumentProxy("됬어. ")
        val corrector = MockSentenceCorrector(mapping = mapOf("됬어." to "됐어."))
        val coordinator = makeCoordinator(proxy, corrector)

        coordinator.handleKeystroke(".")
        waitUntil {
            coordinator.status == CoordinatorStatus.Corrected("됬어.", "됐어.")
        }

        assertEquals("됐어. ", proxy.text)
        assertEquals(4, proxy.deleteCount)
        assertEquals(listOf("됐어. "), proxy.insertedTexts)
        assertEquals(
            UndoEntry("됬어.", "됐어.", " "),
            coordinator.undoEntry
        )
        assertTrue(coordinator.canUndo)

        coordinator.undo()

        assertEquals("됬어. ", proxy.text)
        assertEquals(8, proxy.deleteCount)
        assertEquals(listOf("됐어. ", "됬어. "), proxy.insertedTexts)
        assertNull(coordinator.undoEntry)
        assertFalse(coordinator.canUndo)

        val deletesBeforeSecondUndo = proxy.deleteCount
        coordinator.undo()
        assertEquals(deletesBeforeSecondUndo, proxy.deleteCount)
        assertEquals("됬어. ", proxy.text)
    }

    @Test
    fun testUndoRefusedWhenSuffixChanged() = runBlocking {
        val proxy = MockTextDocumentProxy("됬어.")
        val corrector = MockSentenceCorrector(mapping = mapOf("됬어." to "됐어."))
        val coordinator = makeCoordinator(proxy, corrector)

        coordinator.handleKeystroke(".")
        waitUntil {
            coordinator.status == CoordinatorStatus.Corrected("됬어.", "됐어.")
        }
        assertTrue(coordinator.canUndo)

        proxy.text = "다른 텍스트."
        val deletesBeforeUndo = proxy.deleteCount
        val insertsBeforeUndo = proxy.insertedTexts.toList()

        coordinator.undo()

        assertEquals("다른 텍스트.", proxy.text)
        assertEquals(deletesBeforeUndo, proxy.deleteCount)
        assertEquals(insertsBeforeUndo, proxy.insertedTexts)
        assertNull(coordinator.undoEntry)
        assertFalse(coordinator.canUndo)
    }

    @Test
    fun testAutoCorrectionIncludesMultipleSentencesAndUndoRestoresOriginal() = runBlocking {
        val original = "그런것 같어. 나이 들었는데도 내력이 있어."
        val corrected = "그런 것 같아. 나이 들었는데도 매력이 있어."
        val proxy = MockTextDocumentProxy("$original ")
        val corrector = MockSentenceCorrector(mapping = mapOf(original to corrected))
        val coordinator = makeCoordinator(proxy, corrector)

        coordinator.handleKeystroke(".")
        waitUntil {
            coordinator.status == CoordinatorStatus.Corrected(original, corrected)
        }

        assertEquals(
            CoordinatorStatus.Corrected(original, corrected),
            coordinator.status
        )
        assertEquals(listOf(original), corrector.receivedSentences)
        assertEquals("$corrected ", proxy.text)

        coordinator.undo()

        assertEquals("$original ", proxy.text)
        assertNull(coordinator.undoEntry)
        assertFalse(coordinator.canUndo)
    }

    @Test
    fun testAutomaticUses300CharLimitWhileManualUses500() = runBlocking {
        val sentence = "가나다라마바사아자차카타파하."
        assertEquals(15, sentence.length)
        val sentences = List(20) { sentence }
        val paragraph = sentences.joinToString(" ")
        assertEquals(319, paragraph.length)
        assertTrue(paragraph.length > 300)
        assertTrue(paragraph.length <= 500)

        val autoProxy = MockTextDocumentProxy(paragraph)
        val autoCorrector = MockSentenceCorrector()
        val autoCoordinator = makeCoordinator(autoProxy, autoCorrector)

        autoCoordinator.handleKeystroke(".")
        waitUntil { autoCorrector.callCount == 1 }
        waitUntil { autoCoordinator.status == CoordinatorStatus.Unchanged }

        val expectedAutoBody = sentences.drop(2).joinToString(" ")
        assertEquals(287, expectedAutoBody.length)
        assertEquals(listOf(expectedAutoBody), autoCorrector.receivedSentences)
        assertEquals(287, autoCorrector.receivedSentences.first().length)

        val manualProxy = MockTextDocumentProxy(paragraph)
        val manualCorrector = MockSentenceCorrector()
        val manualCoordinator = makeCoordinator(manualProxy, manualCorrector)

        manualCoordinator.requestManualCorrection()
        waitUntil { manualCorrector.callCount == 1 }
        waitUntil { manualCoordinator.status == CoordinatorStatus.Unchanged }

        assertEquals(listOf(paragraph), manualCorrector.receivedSentences)
        assertEquals(319, manualCorrector.receivedSentences.first().length)
    }


    @Test
    fun testAutomaticCorrectionSkipsTrivialReplyWithoutCallingCorrector() = runBlocking {
        for (text in listOf("응.", "ㅋㅋ.", "123.", "네!")) {
            val proxy = MockTextDocumentProxy(text)
            val corrector = MockSentenceCorrector(mapping = mapOf(text to "바뀐 문장"))
            val coordinator = makeCoordinator(proxy, corrector)

            coordinator.handleKeystroke(text.last().toString())
            waitUntil { coordinator.status == CoordinatorStatus.Unchanged }

            assertEquals(text, CoordinatorStatus.Unchanged, coordinator.status)
            assertEquals(text, 0, corrector.callCount)
            assertEquals(text, text, proxy.text)
            assertNull(text, coordinator.undoEntry)
        }
    }

    @Test
    fun testManualCorrectionStillCallsCorrectorForTrivialReply() = runBlocking {
        val proxy = MockTextDocumentProxy("응.")
        val corrector = MockSentenceCorrector(mapping = mapOf("응." to "응."))
        val coordinator = makeCoordinator(proxy, corrector)

        coordinator.requestManualCorrection()
        waitUntil { corrector.callCount == 1 && coordinator.status == CoordinatorStatus.Unchanged }

        assertEquals(1, corrector.callCount)
        assertEquals(listOf("응."), corrector.receivedSentences)
        assertEquals(CoordinatorStatus.Unchanged, coordinator.status)
        assertEquals("응.", proxy.text)
    }

    @Test
    fun testTypingInvalidatesUndo() = runBlocking {
        val proxy = MockTextDocumentProxy("됬어.")
        val corrector = MockSentenceCorrector(mapping = mapOf("됬어." to "됐어."))
        val coordinator = makeCoordinator(proxy, corrector)

        coordinator.handleKeystroke(".")
        waitUntil {
            coordinator.status == CoordinatorStatus.Corrected("됬어.", "됐어.")
        }
        assertTrue(coordinator.canUndo)

        coordinator.handleKeystroke("가")

        assertNull(coordinator.undoEntry)
        assertFalse(coordinator.canUndo)
        assertEquals(CoordinatorStatus.Idle, coordinator.status)
        assertEquals("됐어.", proxy.text)
    }

    @Test
    fun testUnavailableCorrectorReportsUnavailableWithoutChanges() = runBlocking {
        val cases = listOf(
            CorrectorAvailability.Unavailable(""),
            CorrectorAvailability.Unavailable("테스트 불가")
        )

        for (availability in cases) {
            val proxy = MockTextDocumentProxy("됬어.")
            val corrector = MockSentenceCorrector(
                availability = availability,
                mapping = mapOf("됬어." to "됐어.")
            )
            val coordinator = makeCoordinator(proxy, corrector)

            coordinator.handleKeystroke(".")
            waitUntil { coordinator.status is CoordinatorStatus.Unavailable }

            val status = coordinator.status
            assertTrue(status is CoordinatorStatus.Unavailable)
            assertTrue((status as CoordinatorStatus.Unavailable).message.isNotEmpty())
            assertEquals(0, corrector.callCount)
            assertEquals("됬어.", proxy.text)
            assertTrue(proxy.insertedTexts.isEmpty())
            assertNull(coordinator.undoEntry)
        }
    }

    @Test
    fun testCorrectorFailureReportsFailedStatus() = runBlocking {
        val proxy = MockTextDocumentProxy("됬어.")
        val corrector = MockSentenceCorrector(
            mapping = mapOf("됬어." to "됐어."),
            error = CorrectionException("모델 오류")
        )
        val coordinator = makeCoordinator(proxy, corrector)

        coordinator.handleKeystroke(".")
        waitUntil { coordinator.status is CoordinatorStatus.Failed }

        assertEquals(CoordinatorStatus.Failed("모델 오류"), coordinator.status)
        assertEquals("됬어.", proxy.text)
        assertTrue(proxy.insertedTexts.isEmpty())
        assertNull(coordinator.undoEntry)
    }

    @Test
    fun testRefreshSettingsPicksUpChanges() = runBlocking {
        val proxy = MockTextDocumentProxy("됬어.")
        val corrector = MockSentenceCorrector(mapping = mapOf("됬어." to "됐어."))
        val settingsProvider = FakeSettingsProvider(makeSettings(autoAssistMode = com.scott.koautocorrectkeyboard.core.AutoAssistMode.CORRECT))
        val coordinator = makeCoordinator(proxy, corrector, settingsProvider)

        settingsProvider.settings = makeSettings(autoAssistMode = com.scott.koautocorrectkeyboard.core.AutoAssistMode.OFF)
        coordinator.refreshSettings()
        coordinator.handleKeystroke(".")
        delay(20)
        assertEquals(CoordinatorStatus.Idle, coordinator.status)
        assertEquals(0, corrector.callCount)

        settingsProvider.settings = makeSettings(autoAssistMode = com.scott.koautocorrectkeyboard.core.AutoAssistMode.CORRECT)
        coordinator.refreshSettings()
        coordinator.handleKeystroke(".")
        waitUntil {
            coordinator.status == CoordinatorStatus.Corrected("됬어.", "됐어.")
        }
        assertEquals("됐어.", proxy.text)
    }

    @Test
    fun testCancelAndExternalContextChangeResetState() = runBlocking {
        val sleeper = ControlledSleeper()
        val proxy = MockTextDocumentProxy("됬어.")
        val corrector = MockSentenceCorrector(mapping = mapOf("됬어." to "됐어."))
        val settingsProvider = FakeSettingsProvider(makeSettings(debounceMilliseconds = 250))
        val coordinator = makeCoordinator(proxy, corrector, settingsProvider, sleeper)

        coordinator.handleKeystroke(".")
        sleeper.waitForSleepCount(1)
        assertEquals(CoordinatorStatus.Waiting, coordinator.status)

        coordinator.cancel()
        sleeper.waitForPendingCount(0)
        assertEquals(CoordinatorStatus.Idle, coordinator.status)

        coordinator.handleKeystroke(".")
        sleeper.waitForSleepCount(2)
        coordinator.notifyExternalContextChange()
        sleeper.waitForPendingCount(0)
        assertEquals(CoordinatorStatus.Idle, coordinator.status)
        assertNull(coordinator.undoEntry)
        assertEquals(0, corrector.callCount)
    }

    @Test
    fun testTrailingSpaceDoesNotCancelPendingSentenceCorrection() = runBlocking {
        val sleeper = ControlledSleeper()
        val proxy = MockTextDocumentProxy("됬어.")
        val corrector = MockSentenceCorrector(mapping = mapOf("됬어." to "됐어."))
        val settingsProvider = FakeSettingsProvider(makeSettings(debounceMilliseconds = 250))
        val coordinator = makeCoordinator(proxy, corrector, settingsProvider, sleeper)

        coordinator.handleKeystroke(".")
        sleeper.waitForSleepCount(1)
        assertEquals(CoordinatorStatus.Waiting, coordinator.status)

        proxy.text = "됬어. "
        coordinator.handleKeystroke(" ")
        assertEquals(CoordinatorStatus.Waiting, coordinator.status)
        assertEquals(1, sleeper.pendingCount)

        sleeper.resumeAll()
        waitUntil {
            coordinator.status == CoordinatorStatus.Corrected("됬어.", "됐어.")
        }

        assertEquals(1, corrector.callCount)
        assertEquals("됐어. ", proxy.text)
        assertEquals(
            UndoEntry("됬어.", "됐어.", " "),
            coordinator.undoEntry
        )
    }

    @Test
    fun testTrailingSpaceDoesNotCancelInFlightSentenceCorrection() = runBlocking {
        val proxy = MockTextDocumentProxy("됬어.")
        val corrector = MockSentenceCorrector(
            mapping = mapOf("됬어." to "됐어."),
            delayMilliseconds = 80
        )
        val coordinator = makeCoordinator(proxy, corrector)

        coordinator.handleKeystroke(".")
        waitUntil { coordinator.status == CoordinatorStatus.Correcting }

        proxy.text = "됬어. "
        coordinator.handleKeystroke(" ")
        waitUntil {
            coordinator.status == CoordinatorStatus.Corrected("됬어.", "됐어.")
        }

        assertEquals("됐어. ", proxy.text)
        assertEquals(1, corrector.callCount)
    }

    @Test
    fun testLetterAfterPeriodStillCancelsCorrection() = runBlocking {
        val sleeper = ControlledSleeper()
        val proxy = MockTextDocumentProxy("됬어.")
        val corrector = MockSentenceCorrector(mapping = mapOf("됬어." to "됐어."))
        val settingsProvider = FakeSettingsProvider(makeSettings(debounceMilliseconds = 250))
        val coordinator = makeCoordinator(proxy, corrector, settingsProvider, sleeper)

        coordinator.handleKeystroke(".")
        sleeper.waitForSleepCount(1)
        proxy.text = "됬어.가"
        coordinator.handleKeystroke("가")
        sleeper.waitForPendingCount(0)
        sleeper.resumeAll()
        delay(20)

        assertEquals(CoordinatorStatus.Idle, coordinator.status)
        assertEquals(0, corrector.callCount)
        assertEquals("됬어.가", proxy.text)
    }

    @Test
    fun testAdoptUndoNeverLearnsPersonalization() = runBlocking {
        val proxy = MockTextDocumentProxy("새 문장. ")
        val coordinator = makeCoordinator(proxy, MockSentenceCorrector())

        coordinator.adoptUndo(
            UndoEntry(
                original = "원래 문장.",
                corrected = "새 문장.",
                trailingWhitespace = " ",
                learnsPersonalization = true
            )
        )

        assertTrue(coordinator.canUndo)
        assertEquals(
            UndoEntry("원래 문장.", "새 문장.", " ", learnsPersonalization = false),
            coordinator.undoEntry
        )
        assertEquals(
            CoordinatorStatus.Corrected("원래 문장.", "새 문장."),
            coordinator.status
        )

        coordinator.undo()
        assertEquals("원래 문장. ", proxy.text)
        assertNull(coordinator.undoEntry)
    }

    @Test
    fun testApplyAIEditorResultRejectsStaleContext() = runBlocking {
        val proxy = MockTextDocumentProxy("원래 문장. ")
        val coordinator = makeCoordinator(proxy, MockSentenceCorrector())

        val target = coordinator.aiEditorTarget()!!
        assertEquals(AIEditorTarget("원래 문장.", " "), target)

        assertTrue(coordinator.applyAIEditorResult(target, "새로운 문장."))
        assertEquals("새로운 문장. ", proxy.text)
        assertEquals(
            CoordinatorStatus.Corrected("원래 문장.", "새로운 문장."),
            coordinator.status
        )
        assertEquals(
            UndoEntry(
                original = "원래 문장.",
                corrected = "새로운 문장.",
                trailingWhitespace = " ",
                learnsPersonalization = false
            ),
            coordinator.undoEntry
        )

        coordinator.undo()
        assertEquals("원래 문장. ", proxy.text)
        assertNull(coordinator.undoEntry)

        proxy.text = "다른 문장. "
        val staleTarget = AIEditorTarget("원래 문장.", " ")
        val deletesBefore = proxy.deleteCount
        val insertsBefore = proxy.insertedTexts.toList()
        assertFalse(coordinator.applyAIEditorResult(staleTarget, "새 문장."))
        assertEquals(deletesBefore, proxy.deleteCount)
        assertEquals(insertsBefore, proxy.insertedTexts)
        assertFalse(coordinator.canUndo)
    }

    @Test
    fun testApplyAIEditorResultSkipsIdenticalEdit() = runBlocking {
        val proxy = MockTextDocumentProxy("원래 문장. ")
        val coordinator = makeCoordinator(proxy, MockSentenceCorrector())
        val target = AIEditorTargetExtractor.extract(proxy.text)!!

        assertTrue(coordinator.applyAIEditorResult(target, target.body))
        assertEquals("원래 문장. ", proxy.text)
        assertFalse(coordinator.canUndo)
        assertEquals(CoordinatorStatus.Idle, coordinator.status)
    }

    @Test
    fun testOffModeDoesNotAutoCorrectButManualStillWorks() = runBlocking {
        val proxy = MockTextDocumentProxy("됬어.")
        val corrector = MockSentenceCorrector(mapping = mapOf("됬어." to "됐어."))
        val settingsProvider = FakeSettingsProvider(
            makeSettings(autoAssistMode = AutoAssistMode.OFF)
        )
        val coordinator = makeCoordinator(proxy, corrector, settingsProvider)

        coordinator.handleKeystroke(".")
        delay(20)
        assertEquals(CoordinatorStatus.Idle, coordinator.status)
        assertEquals(0, corrector.callCount)
        assertEquals("됬어.", proxy.text)

        coordinator.requestManualCorrection()
        waitUntil {
            coordinator.status == CoordinatorStatus.Corrected("됬어.", "됐어.")
        }
        assertEquals("됐어.", proxy.text)
        assertEquals(1, corrector.callCount)
    }

    @Test
    fun testSensitiveFieldSkipsAutoCorrection() = runBlocking {
        val proxy = MockTextDocumentProxy(
            "됬어.",
            inputTraits = InputTraits(isSecureTextEntry = true)
        )
        val corrector = MockSentenceCorrector(mapping = mapOf("됬어." to "됐어."))
        val coordinator = makeCoordinator(proxy, corrector)

        coordinator.handleKeystroke(".")
        delay(20)
        assertEquals(CoordinatorStatus.Idle, coordinator.status)
        assertEquals(0, corrector.callCount)
        assertEquals("됬어.", proxy.text)
        assertNull(coordinator.aiEditorTarget())
    }
}
