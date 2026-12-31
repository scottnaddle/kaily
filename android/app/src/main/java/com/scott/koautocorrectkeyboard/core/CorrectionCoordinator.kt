package com.scott.koautocorrectkeyboard.core

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

sealed class CoordinatorStatus {
    object Idle : CoordinatorStatus()
    object Waiting : CoordinatorStatus()
    object Correcting : CoordinatorStatus()
    data class Corrected(val original: String, val corrected: String) : CoordinatorStatus()
    object Unchanged : CoordinatorStatus()
    data class Unavailable(val message: String) : CoordinatorStatus()
    data class Failed(val message: String) : CoordinatorStatus()
}

interface TextDocumentProxy {
    fun getTextBeforeCursor(maxChars: Int): String?
    fun deleteSurroundingText(beforeLength: Int)
    fun insertText(text: String)

    val inputTraits: InputTraits
        get() = InputTraits()

    fun replaceTrailing(deleteCount: Int, text: String) {
        if (deleteCount > 0) {
            deleteSurroundingText(deleteCount)
        }
        insertText(text)
    }
}

interface Sleeper {
    suspend fun sleep(milliseconds: Int)
}

class TaskSleeper : Sleeper {
    override suspend fun sleep(milliseconds: Int) {
        if (milliseconds > 0) delay(milliseconds.toLong())
    }
}

class ImmediateSleeper : Sleeper {
    override suspend fun sleep(milliseconds: Int) {
        kotlinx.coroutines.currentCoroutineContext().ensureActive()
    }
}

class CorrectionCoordinator(
    private val proxy: TextDocumentProxy,
    private var corrector: SentenceCorrector,
    private val settingsProvider: CorrectionSettingsProvider = DefaultCorrectionSettingsProvider(),
    private val sleeper: Sleeper = TaskSleeper(),
    private val extractor: SentenceExtractor = SentenceExtractor(),
    private val scope: CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.Default),
    private val transformerFactory: (() -> TextTransforming)? = null,
    private val onFailure: ((Throwable) -> Unit)? = null
) {
    @Volatile
    var status: CoordinatorStatus = CoordinatorStatus.Idle
        private set

    @Volatile
    var undoEntry: UndoEntry? = null
        private set

    var onStateChanged: ((CoordinatorStatus, UndoEntry?) -> Unit)? = null

    private var settings: CorrectionSettings = settingsProvider.loadCorrectionSettings()
    @Volatile
    private var inFlight: Job? = null
    @Volatile
    private var generation: Int = 0

    val canUndo: Boolean
        get() = undoEntry != null

    val correctorAvailability: CorrectorAvailability
        get() = corrector.availability

    val isSensitiveInput: Boolean
        get() = SensitiveInputDetector.isSensitive(proxy.inputTraits)

    fun handleKeystroke(text: String) {
        val currentSettings = settingsProvider.loadCorrectionSettings()
        settings = currentSettings
        if (shouldPreservePendingSentenceEndCorrection(currentSettings, text)) {
            return
        }

        cancelInFlight()
        setUndoEntry(null)

        if (isSensitiveInput) {
            updateStatus(CoordinatorStatus.Idle)
            return
        }

        if (currentSettings.autoAssistMode != AutoAssistMode.CORRECT) {
            updateStatus(CoordinatorStatus.Idle)
            return
        }

        val triggersPunctuation = currentSettings.triggerOnPunctuation &&
            text.any { isPunctuationTrigger(it) }
        val triggersReturn = currentSettings.triggerOnReturn &&
            text.any { isNewline(it) }

        if (triggersPunctuation || triggersReturn) {
            schedule(
                currentSettings.debounceMilliseconds.coerceAtLeast(0),
                maxLength = null,
                manual = false
            )
        } else {
            updateStatus(CoordinatorStatus.Idle)
        }
    }

    fun requestManualCorrection() {
        settings = settingsProvider.loadCorrectionSettings()
        setUndoEntry(null)
        schedule(delayMilliseconds = 0, maxLength = 500, manual = true)
    }

    fun cancel() {
        cancelInFlight()
        updateStatus(CoordinatorStatus.Idle)
    }

    fun notifyExternalContextChange() {
        cancelInFlight()
        setUndoEntry(null)
        updateStatus(CoordinatorStatus.Idle)
    }

    fun discardUndo() {
        setUndoEntry(null)
        if (status is CoordinatorStatus.Corrected) {
            updateStatus(CoordinatorStatus.Idle)
        }
    }

    fun adoptUndo(entry: UndoEntry) {
        cancelInFlight()
        setUndoEntry(
            UndoEntry(
                original = entry.original,
                corrected = entry.corrected,
                trailingWhitespace = entry.trailingWhitespace,
                learnsPersonalization = false
            )
        )
        updateStatus(
            CoordinatorStatus.Corrected(
                original = entry.original,
                corrected = entry.corrected
            )
        )
    }

    fun refreshSettings() {
        settings = settingsProvider.loadCorrectionSettings()
    }

    fun updateCorrector(newCorrector: SentenceCorrector) {
        cancelInFlight()
        corrector = newCorrector
        if (status is CoordinatorStatus.Correcting || status is CoordinatorStatus.Waiting) {
            updateStatus(CoordinatorStatus.Idle)
        }
    }

    fun aiEditorTarget(): AIEditorTarget? {
        if (isSensitiveInput) return null
        return AIEditorTargetExtractor.extract(proxy.getTextBeforeCursor(CONTEXT_READ_LIMIT))
    }

    fun makeAIEditorTransformer(): TextTransforming {
        transformerFactory?.let { return it() }
        val direct = corrector as? TextTransforming
        if (direct != null) return direct
        val reason = (corrector.availability as? CorrectorAvailability.Unavailable)?.reason
        return UnavailableTransformer(
            reason?.takeIf { it.isNotEmpty() } ?: "교정 기능을 사용할 수 없습니다."
        )
    }

    fun applyAIEditorResult(target: AIEditorTarget, transformed: String): Boolean {
        cancelInFlight()

        val currentContext = proxy.getTextBeforeCursor(CONTEXT_READ_LIMIT)
        if (currentContext == null ||
            !currentContext.endsWith(target.body + target.trailingWhitespace)
        ) {
            return false
        }

        if (transformed == target.body) {
            return true
        }

        val deleteCount = target.body.length + target.trailingWhitespace.length
        proxy.replaceTrailing(deleteCount, transformed + target.trailingWhitespace)

        setUndoEntry(
            UndoEntry(
                original = target.body,
                corrected = transformed,
                trailingWhitespace = target.trailingWhitespace,
                learnsPersonalization = false
            )
        )
        updateStatus(
            CoordinatorStatus.Corrected(
                original = target.body,
                corrected = transformed
            )
        )
        return true
    }

    fun undo() {
        val entry = undoEntry ?: return
        cancelInFlight()
        val context = proxy.getTextBeforeCursor(CONTEXT_READ_LIMIT)
        if (context == null || !context.endsWith(entry.corrected + entry.trailingWhitespace)) {
            setUndoEntry(null)
            updateStatus(CoordinatorStatus.Idle)
            return
        }
        val deleteCount = entry.corrected.length + entry.trailingWhitespace.length
        proxy.replaceTrailing(deleteCount, entry.original + entry.trailingWhitespace)
        setUndoEntry(null)
        updateStatus(CoordinatorStatus.Idle)
        if (entry.learnsPersonalization) {
            // Commit 4: personalization learnFromUndo
        }
    }

    private fun cancelInFlight() {
        inFlight?.cancel()
        inFlight = null
        generation++
    }

    private fun schedule(delayMilliseconds: Int, maxLength: Int?, manual: Boolean) {
        cancelInFlight()
        generation++
        val token = generation
        updateStatus(CoordinatorStatus.Waiting)

        inFlight = scope.launch {
            try {
                if (delayMilliseconds > 0) {
                    sleeper.sleep(delayMilliseconds)
                }
                kotlinx.coroutines.currentCoroutineContext().ensureActive()
                performCorrection(token, maxLength, manual)
            } catch (cancellation: CancellationException) {
                // Cancelled by a newer keystroke or cancel().
            } catch (error: Exception) {
                if (token == generation && isActive) {
                    onFailure?.invoke(error)
                    updateStatus(CoordinatorStatus.Failed(error.message ?: "교정에 실패했습니다."))
                }
            }
        }
    }

    private suspend fun performCorrection(token: Int, maxLength: Int?, manual: Boolean) {
        if (token != generation) return
        kotlinx.coroutines.currentCoroutineContext().ensureActive()

        if (isSensitiveInput) {
            updateStatus(CoordinatorStatus.Idle)
            return
        }

        val availability = corrector.availability
        if (availability !is CorrectorAvailability.Available) {
            val reason = (availability as? CorrectorAvailability.Unavailable)?.reason
            updateStatus(
                CoordinatorStatus.Unavailable(
                    if (reason.isNullOrEmpty()) "교정 기능을 사용할 수 없습니다." else reason
                )
            )
            return
        }

        val sentence = extractor.extract(
            proxy.getTextBeforeCursor(CONTEXT_READ_LIMIT),
            maxLength
        )
        if (sentence == null) {
            updateStatus(CoordinatorStatus.Unchanged)
            return
        }

        if (!manual && CorrectionSkipFilter.shouldSkip(sentence.body)) {
            updateStatus(CoordinatorStatus.Unchanged)
            return
        }

        updateStatus(CoordinatorStatus.Correcting)

        try {
            val correctedBody = corrector.correct(sentence.body, manual)
            kotlinx.coroutines.currentCoroutineContext().ensureActive()
            if (token != generation) return

            if (correctedBody == sentence.body) {
                updateStatus(CoordinatorStatus.Unchanged)
                return
            }

            val currentContext = proxy.getTextBeforeCursor(CONTEXT_READ_LIMIT)
            if (currentContext == null) {
                updateStatus(CoordinatorStatus.Failed("문서 내용을 읽을 수 없습니다."))
                return
            }

            val trailingWhitespace = trailingWhitespaceIfBodyStillPresent(
                currentContext,
                sentence.body,
                sentence.trailingWhitespace
            )
            if (trailingWhitespace == null) {
                updateStatus(CoordinatorStatus.Failed("문맥이 변경되어 교정을 적용하지 않았습니다."))
                return
            }

            if (token != generation) return
            val deleteCount = sentence.body.length + trailingWhitespace.length
            proxy.replaceTrailing(deleteCount, correctedBody + trailingWhitespace)

            setUndoEntry(
                UndoEntry(
                    original = sentence.body,
                    corrected = correctedBody,
                    trailingWhitespace = trailingWhitespace
                )
            )
            updateStatus(
                CoordinatorStatus.Corrected(
                    original = sentence.body,
                    corrected = correctedBody
                )
            )
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (error: CorrectionUnavailableException) {
            if (token == generation) {
                updateStatus(
                    CoordinatorStatus.Unavailable(
                        error.message?.takeIf { it.isNotEmpty() }
                            ?: "교정 기능을 사용할 수 없습니다."
                    )
                )
            }
        } catch (error: CorrectionException) {
            if (token == generation) {
                onFailure?.invoke(error)
                updateStatus(
                    CoordinatorStatus.Failed(error.message ?: "교정에 실패했습니다.")
                )
            }
        } catch (error: Exception) {
            if (token == generation) {
                onFailure?.invoke(error)
                updateStatus(
                    CoordinatorStatus.Failed(error.message ?: "교정에 실패했습니다.")
                )
            }
        }
    }

    private fun setUndoEntry(entry: UndoEntry?) {
        undoEntry = entry
        onStateChanged?.invoke(status, undoEntry)
    }

    private fun updateStatus(newStatus: CoordinatorStatus) {
        status = newStatus
        onStateChanged?.invoke(status, undoEntry)
    }

    private fun shouldPreservePendingSentenceEndCorrection(
        currentSettings: CorrectionSettings,
        text: String
    ): Boolean {
        if (inFlight == null) return false
        if (currentSettings.autoAssistMode != AutoAssistMode.CORRECT) return false
        if (text.isEmpty() || !text.all { it == ' ' }) return false
        val context = proxy.getTextBeforeCursor(CONTEXT_READ_LIMIT) ?: return false
        return contextEndsWithSentenceTerminatorThenSpaces(context)
    }

    companion object {
        internal const val CONTEXT_READ_LIMIT = 10_000

        internal fun trailingWhitespaceIfBodyStillPresent(
            context: String,
            body: String,
            originalTrailing: String
        ): String? {
            var trailingStart = context.length
            while (trailingStart > 0 && context[trailingStart - 1].isWhitespace()) {
                trailingStart--
            }
            val withoutTrailing = context.substring(0, trailingStart)
            if (!withoutTrailing.endsWith(body)) return null

            val currentTrailing = context.substring(trailingStart)
            if (originalTrailing.isEmpty()) {
                return currentTrailing
            }
            if (currentTrailing.startsWith(originalTrailing) ||
                originalTrailing.startsWith(currentTrailing)
            ) {
                return currentTrailing
            }
            if (context.endsWith(body + originalTrailing)) {
                return originalTrailing
            }
            return null
        }

        internal fun contextEndsWithSentenceTerminatorThenSpaces(context: String): Boolean {
            var end = context.length
            var sawSpace = false
            while (end > 0 && context[end - 1] == ' ') {
                sawSpace = true
                end--
            }
            if (!sawSpace || end == 0) return false
            return isPunctuationTrigger(context[end - 1])
        }

        internal fun isPunctuationTrigger(character: Char): Boolean =
            character == '.' || character == '?' || character == '!' || character == '。'

        internal fun isNewline(character: Char): Boolean =
            character == '\n' || character == '\r' ||
                character == '\u2028' || character == '\u2029'
    }
}
