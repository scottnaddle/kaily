package com.scott.koautocorrectkeyboard.core

import kotlin.math.abs

enum class KeyboardMode {
    HANGUL,
    ENGLISH,
    NUMBERS,
    SYMBOLS;

    val isLetterMode: Boolean
        get() = this == HANGUL || this == ENGLISH
}

enum class ShiftState(val isActive: Boolean) {
    OFF(false),
    ONCE(true),
    LOCKED(true)
}

data class ShiftTransition(
    val state: ShiftState,
    val lastShiftTap: Long?
)

object DoubleSpacePeriod {
    const val DEFAULT_INTERVAL_MS = 350L

    private val ineligiblePunctuation = setOf(
        '.', ',', '?', '!', ';', ':', '…', '。'
    )

    fun shouldReplace(
        contextBeforeInput: String?,
        lastSpaceTap: Long?,
        now: Long,
        lastSpaceWasPlainInsertion: Boolean,
        intervalMs: Long = DEFAULT_INTERVAL_MS
    ): Boolean {
        if (!lastSpaceWasPlainInsertion || lastSpaceTap == null) return false
        val elapsed = now - lastSpaceTap
        if (elapsed < 0 || elapsed > intervalMs) return false

        val context = contextBeforeInput ?: return false
        val cps = GraphemeUtils.codePoints(context)
        if (cps.size < 2) return false
        if (cps[cps.size - 1] != ' '.code) return false
        val preceding = cps[cps.size - 2]
        if (GraphemeUtils.isWhitespace(preceding)) return false
        if (preceding.toChar() in ineligiblePunctuation) return false
        return true
    }
}

object ShiftBehavior {
    const val DEFAULT_DOUBLE_TAP_INTERVAL_MS = 350L

    fun nextState(
        current: ShiftState,
        lastShiftTap: Long?,
        now: Long,
        doubleTapIntervalMs: Long = DEFAULT_DOUBLE_TAP_INTERVAL_MS
    ): ShiftTransition {
        return when (current) {
            ShiftState.OFF -> ShiftTransition(ShiftState.ONCE, now)
            ShiftState.ONCE -> {
                if (lastShiftTap != null) {
                    val elapsed = now - lastShiftTap
                    if (elapsed in 0..doubleTapIntervalMs) {
                        return ShiftTransition(ShiftState.LOCKED, null)
                    }
                }
                ShiftTransition(ShiftState.OFF, null)
            }
            ShiftState.LOCKED -> ShiftTransition(ShiftState.OFF, null)
        }
    }
}

enum class AutoCapitalizationMode {
    NONE,
    WORDS,
    SENTENCES,
    ALL_CHARACTERS
}

object AutoCapitalization {
    private val sentenceTerminators = setOf('.', '?', '!')

    fun shouldCapitalize(
        contextBeforeInput: String?,
        mode: AutoCapitalizationMode
    ): Boolean {
        return when (mode) {
            AutoCapitalizationMode.NONE -> false
            AutoCapitalizationMode.ALL_CHARACTERS -> true
            AutoCapitalizationMode.WORDS -> {
                if (contextBeforeInput.isNullOrEmpty()) return true
                val cps = GraphemeUtils.codePoints(contextBeforeInput)
                GraphemeUtils.isWhitespace(cps.last())
            }
            AutoCapitalizationMode.SENTENCES -> {
                if (contextBeforeInput.isNullOrEmpty()) return true
                val cps = GraphemeUtils.codePoints(contextBeforeInput)
                var index = cps.size
                while (index > 0 && GraphemeUtils.isWhitespace(cps[index - 1])) {
                    index--
                }
                if (index == 0) return true
                if (index == cps.size) return false
                var containsNewline = false
                for (i in index until cps.size) {
                    if (GraphemeUtils.isNewline(cps[i])) {
                        containsNewline = true
                        break
                    }
                }
                if (containsNewline) return true
                cps[index - 1].toChar() in sentenceTerminators
            }
        }
    }
}

object BackwardDeletion {
    fun wordDeleteCount(contextBeforeInput: String?): Int {
        val context = contextBeforeInput ?: return 0
        if (context.isEmpty()) return 0
        val graphemes = GraphemeUtils.graphemes(context)
        var index = graphemes.size
        while (index > 0 && isGraphemeWhitespace(graphemes[index - 1])) {
            index--
        }
        while (index > 0 && !isGraphemeWhitespace(graphemes[index - 1])) {
            index--
        }
        return graphemes.size - index
    }

    private fun isGraphemeWhitespace(grapheme: String): Boolean {
        if (grapheme.isEmpty()) return false
        val cp = grapheme.codePointAt(0)
        return GraphemeUtils.isWhitespace(cp)
    }
}

class CursorTrackpad(stepSize: Float = DEFAULT_STEP_SIZE) {
    val stepSize: Float = if (stepSize > 0f) stepSize else DEFAULT_STEP_SIZE
    private var accumulatedTranslation: Float = 0f

    fun consume(translationX: Float): Int {
        accumulatedTranslation += translationX
        val steps = (accumulatedTranslation / stepSize).toInt()
        accumulatedTranslation -= steps * stepSize
        return steps
    }

    fun reset() {
        accumulatedTranslation = 0f
    }

    companion object {
        const val DEFAULT_STEP_SIZE = 11f
    }
}

object ReturnKeyPresentation {
    const val IME_ACTION_GO = 2
    const val IME_ACTION_SEARCH = 3
    const val IME_ACTION_SEND = 4
    const val IME_ACTION_NEXT = 5
    const val IME_ACTION_DONE = 6

    fun forImeAction(action: Int): Pair<String, Boolean> = when (action) {
        IME_ACTION_GO -> "이동" to true
        IME_ACTION_SEARCH -> "검색" to true
        IME_ACTION_SEND -> "보내기" to true
        IME_ACTION_DONE -> "완료" to false
        IME_ACTION_NEXT -> "다음" to false
        else -> "리턴" to false
    }
}

object AutoReturnToLetters {
    fun shouldReturnToLetters(
        mode: KeyboardMode,
        isSpace: Boolean,
        isReturn: Boolean
    ): Boolean {
        if (mode.isLetterMode) return false
        return isSpace || isReturn
    }

    fun returnToLetterMode(lastLetterMode: KeyboardMode): KeyboardMode {
        return if (lastLetterMode == KeyboardMode.ENGLISH) {
            KeyboardMode.ENGLISH
        } else {
            KeyboardMode.HANGUL
        }
    }
}
