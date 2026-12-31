package com.scott.koautocorrectkeyboard

import com.scott.koautocorrectkeyboard.core.AutoAssistMode
import com.scott.koautocorrectkeyboard.core.AutoTranslateStatus
import com.scott.koautocorrectkeyboard.core.CoordinatorStatus
import com.scott.koautocorrectkeyboard.core.DotColor
import com.scott.koautocorrectkeyboard.core.GraphemeUtils
import com.scott.koautocorrectkeyboard.core.StatusPresentation
import com.scott.koautocorrectkeyboard.core.TopBarAIShortTap
import com.scott.koautocorrectkeyboard.core.TopBarMiddleSlot
import com.scott.koautocorrectkeyboard.core.TopBarPresentation
import com.scott.koautocorrectkeyboard.core.TranslationLanguage
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class TopBarPresentationTest {
    @Test
    fun compactToolbarLabelsStayShort() {
        assertEquals(
            "교정",
            AutoAssistMode.CORRECT.compactToolbarLabel(TranslationLanguage.ENGLISH)
        )
        assertEquals(
            "🇺🇸",
            AutoAssistMode.TRANSLATE.compactToolbarLabel(TranslationLanguage.ENGLISH)
        )
        assertEquals(
            "🇯🇵",
            AutoAssistMode.TRANSLATE.compactToolbarLabel(TranslationLanguage.JAPANESE)
        )
        assertEquals("끔", AutoAssistMode.OFF.compactToolbarLabel(TranslationLanguage.ENGLISH))
        assertEquals(
            "🇺🇸 번역",
            AutoAssistMode.TRANSLATE.toolbarLabel(TranslationLanguage.ENGLISH)
        )
        assertTrue(
            GraphemeUtils.graphemes(
                AutoAssistMode.CORRECT.compactToolbarLabel(TranslationLanguage.ENGLISH)
            ).size <= 2
        )
        assertTrue(
            GraphemeUtils.graphemes(
                AutoAssistMode.TRANSLATE.compactToolbarLabel(TranslationLanguage.ENGLISH)
            ).size <= 2
        )
        assertTrue(
            GraphemeUtils.graphemes(
                AutoAssistMode.TRANSLATE.compactToolbarLabel(TranslationLanguage.JAPANESE)
            ).size <= 2
        )
        assertTrue(
            GraphemeUtils.graphemes(
                AutoAssistMode.OFF.compactToolbarLabel(TranslationLanguage.ENGLISH)
            ).size <= 2
        )
    }

    @Test
    fun idleHintsMatchAssistMode() {
        assertEquals(
            "문장 끝에서 자동 교정",
            TopBarPresentation.idleHint(AutoAssistMode.CORRECT, isFullAccessEnabled = true)
        )
        assertEquals(
            "문장 끝에서 자동 번역",
            TopBarPresentation.idleHint(AutoAssistMode.TRANSLATE, isFullAccessEnabled = true)
        )
        assertEquals(
            "수동 교정은 AI 버튼으로 실행",
            TopBarPresentation.idleHint(AutoAssistMode.OFF, isFullAccessEnabled = true)
        )
        assertEquals(
            "전체 접근을 허용하면 설정이 동기화됩니다",
            TopBarPresentation.idleHint(AutoAssistMode.TRANSLATE, isFullAccessEnabled = false)
        )
    }

    @Test
    fun middleSlotPrefersUndoThenTranslatingThenStatus() {
        assertEquals(
            TopBarMiddleSlot.Undo,
            TopBarPresentation.middleSlot(
                canUndo = true,
                isTranslating = true,
                translatedStatus = null,
                statusPreview = "교정할 내용이 없습니다"
            )
        )
        assertEquals(
            TopBarMiddleSlot.TranslatedUndo("🇺🇸 번역됨"),
            TopBarPresentation.middleSlot(
                canUndo = true,
                isTranslating = false,
                translatedStatus = "🇺🇸 번역됨",
                statusPreview = ""
            )
        )
        assertEquals(
            TopBarMiddleSlot.Translating("번역 중…"),
            TopBarPresentation.middleSlot(
                canUndo = false,
                isTranslating = true,
                translatedStatus = null,
                statusPreview = "마지막 문장을 번역하고 있습니다"
            )
        )
        assertEquals(
            TopBarMiddleSlot.Status("교정할 내용이 없습니다"),
            TopBarPresentation.middleSlot(
                canUndo = false,
                isTranslating = false,
                translatedStatus = null,
                statusPreview = "교정할 내용이 없습니다"
            )
        )
        assertEquals(
            TopBarMiddleSlot.Status("공백 제거"),
            TopBarPresentation.middleSlot(
                canUndo = false,
                isTranslating = false,
                translatedStatus = null,
                statusPreview = "  공백 제거  "
            )
        )
        assertEquals(
            TopBarMiddleSlot.Empty,
            TopBarPresentation.middleSlot(
                canUndo = false,
                isTranslating = false,
                translatedStatus = null,
                statusPreview = "   "
            )
        )
    }

    @Test
    fun translatedAndTranslatingStatusCopy() {
        assertEquals("번역 중…", TopBarPresentation.translatingStatus)
        assertEquals(
            "🇺🇸 번역됨",
            TopBarPresentation.translatedStatus(TranslationLanguage.ENGLISH)
        )
        assertEquals(
            "🇯🇵 번역됨",
            TopBarPresentation.translatedStatus(TranslationLanguage.JAPANESE)
        )
        assertEquals("문장 끝에서 자동 번역", TopBarPresentation.translateIdleHint)
        assertEquals("문장 끝에서 자동 교정", TopBarPresentation.correctIdleHint)
    }

    @Test
    fun aiShortTapClosesEditorCorrectsTranslatesOrOpensEditor() {
        assertEquals(
            TopBarAIShortTap.CLOSE_EDITOR,
            TopBarPresentation.aiShortTap(
                isAIEditorPresented = true,
                isUnavailable = false,
                isCorrecting = false
            )
        )
        assertEquals(
            TopBarAIShortTap.CORRECT,
            TopBarPresentation.aiShortTap(
                isAIEditorPresented = false,
                isUnavailable = false,
                isCorrecting = false
            )
        )
        assertEquals(
            TopBarAIShortTap.TRANSLATE,
            TopBarPresentation.aiShortTap(
                isAIEditorPresented = false,
                isUnavailable = false,
                isCorrecting = false,
                autoAssistMode = AutoAssistMode.TRANSLATE
            )
        )
        assertEquals(
            TopBarAIShortTap.NONE,
            TopBarPresentation.aiShortTap(
                isAIEditorPresented = false,
                isUnavailable = false,
                isCorrecting = true
            )
        )
        assertEquals(
            TopBarAIShortTap.NONE,
            TopBarPresentation.aiShortTap(
                isAIEditorPresented = false,
                isUnavailable = false,
                isCorrecting = false,
                autoAssistMode = AutoAssistMode.TRANSLATE,
                isTranslating = true
            )
        )
        assertEquals(
            TopBarAIShortTap.OPEN_EDITOR,
            TopBarPresentation.aiShortTap(
                isAIEditorPresented = false,
                isUnavailable = true,
                isCorrecting = false
            )
        )
    }

    @Test
    fun statusPresentationCopyAndDots() {
        val idle = TopBarPresentation.status(
            AutoAssistMode.CORRECT,
            CoordinatorStatus.Idle,
            AutoTranslateStatus.Idle,
            isFullAccessEnabled = true
        )
        assertEquals(DotColor.GRAY, idle.dot)
        assertEquals("문장 끝에서 자동 교정", idle.preview)
        assertFalse(idle.dimmed)
        assertFalse(idle.isUnavailable)

        val waiting = TopBarPresentation.status(
            AutoAssistMode.CORRECT,
            CoordinatorStatus.Waiting,
            AutoTranslateStatus.Idle,
            isFullAccessEnabled = true
        )
        assertEquals(DotColor.BLUE, waiting.dot)
        assertEquals("문장을 확인하는 중입니다", waiting.preview)
        assertTrue(waiting.dimmed)

        val correcting = TopBarPresentation.status(
            AutoAssistMode.CORRECT,
            CoordinatorStatus.Correcting,
            AutoTranslateStatus.Idle,
            isFullAccessEnabled = true
        )
        assertEquals(DotColor.BLUE, correcting.dot)
        assertEquals("문장을 교정하고 있습니다", correcting.preview)
        assertTrue(correcting.dimmed)

        val corrected = TopBarPresentation.status(
            AutoAssistMode.CORRECT,
            CoordinatorStatus.Corrected("원문", "교정"),
            AutoTranslateStatus.Idle,
            isFullAccessEnabled = true
        )
        assertEquals(DotColor.GREEN, corrected.dot)
        assertEquals("", corrected.preview)

        val unchanged = TopBarPresentation.status(
            AutoAssistMode.CORRECT,
            CoordinatorStatus.Unchanged,
            AutoTranslateStatus.Idle,
            isFullAccessEnabled = true
        )
        assertEquals(DotColor.GRAY, unchanged.dot)
        assertEquals("교정할 내용이 없습니다", unchanged.preview)

        val correctionUnavailable = TopBarPresentation.status(
            AutoAssistMode.CORRECT,
            CoordinatorStatus.Unavailable(""),
            AutoTranslateStatus.Idle,
            isFullAccessEnabled = true
        )
        assertEquals(DotColor.ORANGE, correctionUnavailable.dot)
        assertEquals("교정 기능을 사용할 수 없습니다", correctionUnavailable.preview)
        assertTrue(correctionUnavailable.isUnavailable)

        val correctionUnavailableWithReason = TopBarPresentation.status(
            AutoAssistMode.CORRECT,
            CoordinatorStatus.Unavailable("키를 확인하세요"),
            AutoTranslateStatus.Idle,
            isFullAccessEnabled = true
        )
        assertEquals("키를 확인하세요", correctionUnavailableWithReason.preview)

        val failed = TopBarPresentation.status(
            AutoAssistMode.CORRECT,
            CoordinatorStatus.Failed("네트워크 오류"),
            AutoTranslateStatus.Idle,
            isFullAccessEnabled = true
        )
        assertEquals(DotColor.RED, failed.dot)
        assertEquals("네트워크 오류", failed.preview)

        val translating = TopBarPresentation.status(
            AutoAssistMode.TRANSLATE,
            CoordinatorStatus.Idle,
            AutoTranslateStatus.Translating,
            isFullAccessEnabled = true
        )
        assertEquals(DotColor.BLUE, translating.dot)
        assertEquals("", translating.preview)
        assertTrue(translating.dimmed)

        val translated = TopBarPresentation.status(
            AutoAssistMode.TRANSLATE,
            CoordinatorStatus.Idle,
            AutoTranslateStatus.Translated(TranslationLanguage.JAPANESE),
            isFullAccessEnabled = true
        )
        assertEquals(DotColor.GREEN, translated.dot)
        assertEquals("", translated.preview)

        val skipped = TopBarPresentation.status(
            AutoAssistMode.TRANSLATE,
            CoordinatorStatus.Idle,
            AutoTranslateStatus.Skipped,
            isFullAccessEnabled = true
        )
        assertEquals(DotColor.GRAY, skipped.dot)
        assertEquals("번역할 내용이 없습니다", skipped.preview)

        val translationUnavailable = TopBarPresentation.status(
            AutoAssistMode.TRANSLATE,
            CoordinatorStatus.Idle,
            AutoTranslateStatus.Unavailable(""),
            isFullAccessEnabled = true
        )
        assertEquals(DotColor.ORANGE, translationUnavailable.dot)
        assertEquals("번역 기능을 사용할 수 없습니다", translationUnavailable.preview)
        assertTrue(translationUnavailable.isUnavailable)

        val translationUnavailableReason = TopBarPresentation.status(
            AutoAssistMode.TRANSLATE,
            CoordinatorStatus.Idle,
            AutoTranslateStatus.Unavailable("번역 오류"),
            isFullAccessEnabled = true
        )
        assertEquals("번역 오류", translationUnavailableReason.preview)

        val translationFailed = TopBarPresentation.status(
            AutoAssistMode.TRANSLATE,
            CoordinatorStatus.Idle,
            AutoTranslateStatus.Failed("타임아웃"),
            isFullAccessEnabled = true
        )
        assertEquals(DotColor.RED, translationFailed.dot)
        assertEquals("타임아웃", translationFailed.preview)

        val translateIdleFallsThrough = TopBarPresentation.status(
            AutoAssistMode.TRANSLATE,
            CoordinatorStatus.Idle,
            AutoTranslateStatus.Idle,
            isFullAccessEnabled = true
        )
        assertEquals("문장 끝에서 자동 번역", translateIdleFallsThrough.preview)

        val offIdle = TopBarPresentation.status(
            AutoAssistMode.OFF,
            CoordinatorStatus.Idle,
            AutoTranslateStatus.Idle,
            isFullAccessEnabled = true
        )
        assertEquals("수동 교정은 AI 버튼으로 실행", offIdle.preview)

        val noFullAccess = TopBarPresentation.status(
            AutoAssistMode.CORRECT,
            CoordinatorStatus.Idle,
            AutoTranslateStatus.Idle,
            isFullAccessEnabled = false
        )
        assertEquals("전체 접근을 허용하면 설정이 동기화됩니다", noFullAccess.preview)
    }

    @Test
    fun correctedStatusHasEmptyPreview() {
        val corrected = TopBarPresentation.status(
            AutoAssistMode.CORRECT,
            CoordinatorStatus.Corrected("원문 문장", "교정 문장"),
            AutoTranslateStatus.Idle,
            isFullAccessEnabled = true
        )
        assertEquals("", corrected.preview)
        assertFalse(corrected.preview.contains("→"))
        assertEquals(
            TopBarMiddleSlot.Undo,
            TopBarPresentation.middleSlot(
                canUndo = true,
                isTranslating = false,
                translatedStatus = null,
                statusPreview = corrected.preview
            )
        )
    }

    @Test
    fun modeBadgeDotPriority() {
        val busyStatus = TopBarPresentation.status(
            AutoAssistMode.OFF,
            CoordinatorStatus.Waiting,
            AutoTranslateStatus.Idle,
            isFullAccessEnabled = true
        )
        assertEquals(
            DotColor.BLUE,
            TopBarPresentation.modeBadgeDot(
                AutoAssistMode.OFF,
                busyStatus,
                CoordinatorStatus.Waiting,
                AutoTranslateStatus.Idle
            )
        )
        assertEquals(
            DotColor.BLUE,
            TopBarPresentation.modeBadgeDot(
                AutoAssistMode.OFF,
                busyStatus.copy(dot = DotColor.GRAY),
                CoordinatorStatus.Waiting,
                AutoTranslateStatus.Idle
            )
        )

        val unavailableStatus = TopBarPresentation.status(
            AutoAssistMode.CORRECT,
            CoordinatorStatus.Unavailable(""),
            AutoTranslateStatus.Idle,
            isFullAccessEnabled = true
        )
        assertEquals(
            DotColor.ORANGE,
            TopBarPresentation.modeBadgeDot(
                AutoAssistMode.CORRECT,
                unavailableStatus,
                CoordinatorStatus.Unavailable(""),
                AutoTranslateStatus.Idle
            )
        )

        val failedStatus = TopBarPresentation.status(
            AutoAssistMode.CORRECT,
            CoordinatorStatus.Failed("오류"),
            AutoTranslateStatus.Idle,
            isFullAccessEnabled = true
        )
        assertEquals(
            DotColor.RED,
            TopBarPresentation.modeBadgeDot(
                AutoAssistMode.CORRECT,
                failedStatus,
                CoordinatorStatus.Failed("오류"),
                AutoTranslateStatus.Idle
            )
        )
        val translateFailedStatus = TopBarPresentation.status(
            AutoAssistMode.TRANSLATE,
            CoordinatorStatus.Idle,
            AutoTranslateStatus.Failed("오류"),
            isFullAccessEnabled = true
        )
        assertEquals(
            DotColor.RED,
            TopBarPresentation.modeBadgeDot(
                AutoAssistMode.TRANSLATE,
                translateFailedStatus,
                CoordinatorStatus.Idle,
                AutoTranslateStatus.Failed("오류")
            )
        )

        val correctedStatus = TopBarPresentation.status(
            AutoAssistMode.OFF,
            CoordinatorStatus.Corrected("원문", "교정"),
            AutoTranslateStatus.Idle,
            isFullAccessEnabled = true
        )
        assertEquals(
            DotColor.GREEN,
            TopBarPresentation.modeBadgeDot(
                AutoAssistMode.OFF,
                correctedStatus,
                CoordinatorStatus.Corrected("원문", "교정"),
                AutoTranslateStatus.Idle
            )
        )

        val translatedStatus = TopBarPresentation.status(
            AutoAssistMode.TRANSLATE,
            CoordinatorStatus.Idle,
            AutoTranslateStatus.Translated(TranslationLanguage.ENGLISH),
            isFullAccessEnabled = true
        )
        assertEquals(
            DotColor.GREEN,
            TopBarPresentation.modeBadgeDot(
                AutoAssistMode.TRANSLATE,
                translatedStatus,
                CoordinatorStatus.Idle,
                AutoTranslateStatus.Translated(TranslationLanguage.ENGLISH)
            )
        )

        val idleStatus = StatusPresentation(DotColor.GRAY, "", false, false)
        assertEquals(
            DotColor.GREEN,
            TopBarPresentation.modeBadgeDot(
                AutoAssistMode.CORRECT,
                idleStatus,
                CoordinatorStatus.Idle,
                AutoTranslateStatus.Idle
            )
        )
        assertEquals(
            DotColor.ACCENT,
            TopBarPresentation.modeBadgeDot(
                AutoAssistMode.TRANSLATE,
                idleStatus,
                CoordinatorStatus.Idle,
                AutoTranslateStatus.Idle
            )
        )
        assertEquals(
            DotColor.MUTED,
            TopBarPresentation.modeBadgeDot(
                AutoAssistMode.OFF,
                idleStatus,
                CoordinatorStatus.Idle,
                AutoTranslateStatus.Idle
            )
        )
    }
}
