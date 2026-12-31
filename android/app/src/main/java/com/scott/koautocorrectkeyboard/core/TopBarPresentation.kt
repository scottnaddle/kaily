package com.scott.koautocorrectkeyboard.core

sealed class TopBarMiddleSlot {
    object Undo : TopBarMiddleSlot()
    data class TranslatedUndo(val status: String) : TopBarMiddleSlot()
    data class Translating(val label: String) : TopBarMiddleSlot()
    data class Status(val text: String) : TopBarMiddleSlot()
    object Empty : TopBarMiddleSlot()
}

enum class TopBarAIShortTap {
    CLOSE_EDITOR,
    CORRECT,
    TRANSLATE,
    OPEN_EDITOR,
    NONE
}

enum class DotColor {
    GRAY,
    BLUE,
    GREEN,
    ORANGE,
    RED,
    ACCENT,
    MUTED
}

data class StatusPresentation(
    val dot: DotColor,
    val preview: String,
    val dimmed: Boolean,
    val isUnavailable: Boolean
)

object TopBarPresentation {
    const val translatingStatus = "번역 중…"
    const val translateIdleHint = "문장 끝에서 자동 번역"
    const val correctIdleHint = "문장 끝에서 자동 교정"
    const val fullAccessHint = "전체 접근을 허용하면 설정이 동기화됩니다"
    const val manualOffHint = "수동 교정은 AI 버튼으로 실행"
    const val checkingStatus = "문장을 확인하는 중입니다"
    const val correctingStatus = "문장을 교정하고 있습니다"
    const val nothingToCorrectStatus = "교정할 내용이 없습니다"
    const val nothingToTranslateStatus = "번역할 내용이 없습니다"
    const val correctionUnavailableStatus = "교정 기능을 사용할 수 없습니다"
    const val translationUnavailableStatus = "번역 기능을 사용할 수 없습니다"

    fun translatedStatus(language: TranslationLanguage): String =
        "${language.emoji} 번역됨"

    fun idleHint(mode: AutoAssistMode, isFullAccessEnabled: Boolean): String {
        if (!isFullAccessEnabled) return fullAccessHint
        return when (mode) {
            AutoAssistMode.CORRECT -> correctIdleHint
            AutoAssistMode.TRANSLATE -> translateIdleHint
            AutoAssistMode.OFF -> manualOffHint
        }
    }

    fun middleSlot(
        canUndo: Boolean,
        isTranslating: Boolean,
        translatedStatus: String?,
        statusPreview: String
    ): TopBarMiddleSlot {
        if (canUndo) {
            if (!translatedStatus.isNullOrEmpty()) {
                return TopBarMiddleSlot.TranslatedUndo(translatedStatus)
            }
            return TopBarMiddleSlot.Undo
        }
        if (isTranslating) {
            return TopBarMiddleSlot.Translating(translatingStatus)
        }
        val trimmed = statusPreview.trim()
        if (trimmed.isNotEmpty()) {
            return TopBarMiddleSlot.Status(trimmed)
        }
        return TopBarMiddleSlot.Empty
    }

    fun aiShortTap(
        isAIEditorPresented: Boolean,
        isUnavailable: Boolean,
        isCorrecting: Boolean,
        autoAssistMode: AutoAssistMode = AutoAssistMode.CORRECT,
        isTranslating: Boolean = false
    ): TopBarAIShortTap {
        if (isAIEditorPresented) return TopBarAIShortTap.CLOSE_EDITOR
        if (isUnavailable) return TopBarAIShortTap.OPEN_EDITOR
        if (isCorrecting || isTranslating) return TopBarAIShortTap.NONE
        if (autoAssistMode == AutoAssistMode.TRANSLATE) return TopBarAIShortTap.TRANSLATE
        return TopBarAIShortTap.CORRECT
    }

    fun status(
        mode: AutoAssistMode,
        coordinatorStatus: CoordinatorStatus,
        translateStatus: AutoTranslateStatus,
        isFullAccessEnabled: Boolean
    ): StatusPresentation {
        if (mode == AutoAssistMode.TRANSLATE) {
            when (translateStatus) {
                is AutoTranslateStatus.Translating -> return StatusPresentation(
                    dot = DotColor.BLUE,
                    preview = "",
                    dimmed = true,
                    isUnavailable = false
                )
                is AutoTranslateStatus.Translated -> return StatusPresentation(
                    dot = DotColor.GREEN,
                    preview = "",
                    dimmed = false,
                    isUnavailable = false
                )
                is AutoTranslateStatus.Skipped -> return StatusPresentation(
                    dot = DotColor.GRAY,
                    preview = nothingToTranslateStatus,
                    dimmed = false,
                    isUnavailable = false
                )
                is AutoTranslateStatus.Unavailable -> return StatusPresentation(
                    dot = DotColor.ORANGE,
                    preview = translateStatus.message.ifEmpty { translationUnavailableStatus },
                    dimmed = false,
                    isUnavailable = true
                )
                is AutoTranslateStatus.Failed -> return StatusPresentation(
                    dot = DotColor.RED,
                    preview = translateStatus.message,
                    dimmed = false,
                    isUnavailable = false
                )
                is AutoTranslateStatus.Idle -> Unit
            }
        }
        return when (coordinatorStatus) {
            is CoordinatorStatus.Idle -> StatusPresentation(
                dot = DotColor.GRAY,
                preview = idleHint(mode, isFullAccessEnabled),
                dimmed = false,
                isUnavailable = false
            )
            is CoordinatorStatus.Waiting -> StatusPresentation(
                dot = DotColor.BLUE,
                preview = checkingStatus,
                dimmed = true,
                isUnavailable = false
            )
            is CoordinatorStatus.Correcting -> StatusPresentation(
                dot = DotColor.BLUE,
                preview = correctingStatus,
                dimmed = true,
                isUnavailable = false
            )
            is CoordinatorStatus.Corrected -> StatusPresentation(
                dot = DotColor.GREEN,
                preview = "",
                dimmed = false,
                isUnavailable = false
            )
            is CoordinatorStatus.Unchanged -> StatusPresentation(
                dot = DotColor.GRAY,
                preview = nothingToCorrectStatus,
                dimmed = false,
                isUnavailable = false
            )
            is CoordinatorStatus.Unavailable -> StatusPresentation(
                dot = DotColor.ORANGE,
                preview = coordinatorStatus.message.ifEmpty { correctionUnavailableStatus },
                dimmed = false,
                isUnavailable = true
            )
            is CoordinatorStatus.Failed -> StatusPresentation(
                dot = DotColor.RED,
                preview = coordinatorStatus.message,
                dimmed = false,
                isUnavailable = false
            )
        }
    }

    fun modeBadgeDot(
        mode: AutoAssistMode,
        status: StatusPresentation,
        coordinatorStatus: CoordinatorStatus,
        translateStatus: AutoTranslateStatus
    ): DotColor {
        val isBusy = coordinatorStatus is CoordinatorStatus.Waiting ||
            coordinatorStatus is CoordinatorStatus.Correcting ||
            translateStatus is AutoTranslateStatus.Translating
        if (isBusy) {
            return if (status.dot == DotColor.GRAY) DotColor.BLUE else status.dot
        }
        if (status.isUnavailable) return DotColor.ORANGE
        if (coordinatorStatus is CoordinatorStatus.Failed ||
            translateStatus is AutoTranslateStatus.Failed
        ) {
            return DotColor.RED
        }
        if (coordinatorStatus is CoordinatorStatus.Corrected ||
            translateStatus is AutoTranslateStatus.Translated
        ) {
            return DotColor.GREEN
        }
        return when (mode) {
            AutoAssistMode.CORRECT -> DotColor.GREEN
            AutoAssistMode.TRANSLATE -> DotColor.ACCENT
            AutoAssistMode.OFF -> DotColor.MUTED
        }
    }
}
