package com.scott.koautocorrectkeyboard.core

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

sealed class AutoTranslateStatus {
    object Idle : AutoTranslateStatus()
    object Translating : AutoTranslateStatus()
    data class Translated(val language: TranslationLanguage) : AutoTranslateStatus()
    object Skipped : AutoTranslateStatus()
    data class Unavailable(val message: String) : AutoTranslateStatus()
    data class Failed(val message: String) : AutoTranslateStatus()
}

class AutoTranslateController(
    private val proxy: TextDocumentProxy,
    private val transformerFactory: () -> TextTransforming,
    private val settingsProvider: CorrectionSettingsProvider,
    private val sleeper: Sleeper = TaskSleeper(),
    private val extractor: SentenceExtractor = SentenceExtractor(),
    private val scope: CoroutineScope,
    var isFullAccessEnabled: Boolean = true,
    private val onFailure: ((Throwable) -> Unit)? = null
) {
    @Volatile
    var status: AutoTranslateStatus = AutoTranslateStatus.Idle
        private set

    @Volatile
    var undoEntry: UndoEntry? = null
        private set

    var onStateChanged: ((AutoTranslateStatus, UndoEntry?) -> Unit)? = null

    private var settings: CorrectionSettings = settingsProvider.loadCorrectionSettings()
    private var transformer: TextTransforming? = null
    @Volatile
    private var inFlight: Job? = null
    @Volatile
    private var generation: Int = 0
    @Volatile
    private var lastAppliedTranslatedBody: String? = null

    val isTranslating: Boolean
        get() = status == AutoTranslateStatus.Translating

    val canUndo: Boolean
        get() = undoEntry != null

    fun handleKeystroke(text: String) {
        settings = settingsProvider.loadCorrectionSettings()
        if (settings.autoAssistMode != AutoAssistMode.TRANSLATE) {
            cancelInFlight()
            clearUndo()
            lastAppliedTranslatedBody = null
            setIdleIfNeeded()
            return
        }

        if (shouldPreservePendingSentenceEndTranslation(text)) {
            return
        }

        cancelInFlight()
        clearUndo()
        if (status is AutoTranslateStatus.Translated) {
            setStatus(AutoTranslateStatus.Idle)
        }

        val triggersPunctuation = settings.triggerOnPunctuation &&
            text.any { CorrectionCoordinator.isPunctuationTrigger(it) }
        val triggersReturn = settings.triggerOnReturn &&
            text.any { CorrectionCoordinator.isNewline(it) }

        if (triggersPunctuation || triggersReturn) {
            schedule(settings.debounceMilliseconds, isManual = false)
        } else {
            setIdleIfNeeded()
        }
    }

    fun requestManualTranslation() {
        settings = settingsProvider.loadCorrectionSettings()
        clearUndo()
        lastAppliedTranslatedBody = null
        schedule(delayMilliseconds = 0, isManual = true)
    }

    fun notifyExternalContextChange() {
        cancelInFlight()
        clearUndo()
        lastAppliedTranslatedBody = null
        setStatus(AutoTranslateStatus.Idle)
    }

    fun cancel() {
        cancelInFlight()
        clearUndo()
        lastAppliedTranslatedBody = null
        setStatus(AutoTranslateStatus.Idle)
    }

    fun acknowledgeUndo() {
        clearUndo()
        lastAppliedTranslatedBody = null
        if (status is AutoTranslateStatus.Translated) {
            setStatus(AutoTranslateStatus.Idle)
        }
    }

    fun refreshSettings() {
        settings = settingsProvider.loadCorrectionSettings()
        if (settings.autoAssistMode != AutoAssistMode.TRANSLATE) {
            cancel()
        }
    }

    fun reloadTransformer() {
        transformer = null
        settings = settingsProvider.loadCorrectionSettings()
    }

    private fun schedule(delayMilliseconds: Int, isManual: Boolean) {
        cancelInFlight()
        generation++
        val token = generation
        setStatus(AutoTranslateStatus.Translating)

        inFlight = scope.launch {
            try {
                if (delayMilliseconds > 0) {
                    sleeper.sleep(delayMilliseconds)
                }
                kotlinx.coroutines.currentCoroutineContext().ensureActive()
                performTranslation(token, isManual)
            } catch (cancellation: CancellationException) {
                return@launch
            } catch (error: Exception) {
                if (token == generation && currentCoroutineContext().isActive) {
                    onFailure?.invoke(error)
                    setStatus(
                        AutoTranslateStatus.Failed(
                            error.message?.takeIf { it.isNotEmpty() } ?: "번역에 실패했습니다."
                        )
                    )
                }
            }
        }
    }

    private suspend fun performTranslation(token: Int, isManual: Boolean) {
        if (token != generation) return
        kotlinx.coroutines.currentCoroutineContext().ensureActive()

        settings = settingsProvider.loadCorrectionSettings()
        if (settings.autoAssistMode != AutoAssistMode.TRANSLATE) {
            setStatus(AutoTranslateStatus.Idle)
            return
        }

        val context = proxy.getTextBeforeCursor(CorrectionCoordinator.CONTEXT_READ_LIMIT)
        val extracted: ExtractedSentence = if (isManual) {
            extractor.extract(context, maxLength = 500) ?: run {
                setStatus(AutoTranslateStatus.Skipped)
                return
            }
        } else {
            val last = extractor.extractLastCompletedSentence(context) ?: run {
                setStatus(AutoTranslateStatus.Skipped)
                return
            }
            last.extractedSentence
        }

        if (!isManual && extracted.body == lastAppliedTranslatedBody) {
            setStatus(AutoTranslateStatus.Skipped)
            return
        }

        val reason = AutoTranslateGuardrails.skipReason(
            mode = settings.autoAssistMode,
            isFullAccessEnabled = isFullAccessEnabled,
            inputTraits = proxy.inputTraits,
            sentence = extracted.body,
            target = settings.autoTranslateLanguage
        )
        if (reason != null) {
            when (reason) {
                AutoTranslateSkipReason.FULL_ACCESS_UNAVAILABLE,
                AutoTranslateSkipReason.SECURE_FIELD,
                AutoTranslateSkipReason.DISABLED -> setStatus(AutoTranslateStatus.Idle)
                AutoTranslateSkipReason.TOO_SHORT,
                AutoTranslateSkipReason.ALREADY_TARGET_LANGUAGE -> setStatus(AutoTranslateStatus.Skipped)
                AutoTranslateSkipReason.UNAVAILABLE ->
                    setStatus(AutoTranslateStatus.Unavailable("번역 기능을 사용할 수 없습니다."))
            }
            return
        }

        val activeTransformer = resolveTransformer()
        setStatus(AutoTranslateStatus.Translating)

        try {
            val request = TextTransformRequest(
                text = extracted.body,
                mode = AIEditorTab.TRANSLATE,
                language = settings.autoTranslateLanguage
            )
            val translated = activeTransformer.transform(request)
            kotlinx.coroutines.currentCoroutineContext().ensureActive()
            if (token != generation) return

            val cleaned = translated.trim { it.isWhitespace() }
            if (cleaned.isEmpty() || cleaned == extracted.body) {
                setStatus(AutoTranslateStatus.Skipped)
                return
            }

            applyInPlace(
                original = extracted,
                translated = cleaned,
                isManual = isManual,
                token = token
            )
        } catch (cancellation: CancellationException) {
            return
        } catch (error: CorrectionUnavailableException) {
            if (token == generation && currentCoroutineContext().isActive) {
                setStatus(
                    AutoTranslateStatus.Unavailable(
                        error.message?.takeIf { it.isNotEmpty() }
                            ?: "번역 기능을 사용할 수 없습니다."
                    )
                )
            }
        } catch (error: CorrectionException) {
            if (token == generation && currentCoroutineContext().isActive) {
                onFailure?.invoke(error)
                setStatus(
                    AutoTranslateStatus.Failed(
                        error.message?.takeIf { it.isNotEmpty() } ?: "번역에 실패했습니다."
                    )
                )
            }
        } catch (error: Exception) {
            if (token == generation && currentCoroutineContext().isActive) {
                onFailure?.invoke(error)
                setStatus(
                    AutoTranslateStatus.Failed(
                        error.message?.takeIf { it.isNotEmpty() } ?: "번역에 실패했습니다."
                    )
                )
            }
        }
    }

    private fun applyInPlace(
        original: ExtractedSentence,
        translated: String,
        isManual: Boolean,
        token: Int
    ): Boolean {
        val currentContext = proxy.getTextBeforeCursor(CorrectionCoordinator.CONTEXT_READ_LIMIT)
        if (currentContext == null) {
            setStatus(AutoTranslateStatus.Failed("문서 내용을 읽을 수 없습니다."))
            return false
        }

        val trailingWhitespace: String
        if (isManual) {
            val trailing = CorrectionCoordinator.trailingWhitespaceIfBodyStillPresent(
                currentContext,
                original.body,
                original.trailingWhitespace
            )
            if (trailing == null) {
                setStatus(AutoTranslateStatus.Failed("문맥이 변경되어 번역을 적용하지 않았습니다."))
                return false
            }
            trailingWhitespace = trailing
        } else {
            val last = extractor.extractLastCompletedSentence(currentContext)
            if (last == null ||
                last.body != original.body ||
                !last.suffixAfterBody.all { it.isWhitespace() }
            ) {
                setStatus(AutoTranslateStatus.Failed("문맥이 변경되어 번역을 적용하지 않았습니다."))
                return false
            }
            trailingWhitespace = last.suffixAfterBody
        }

        if (token != generation) return false
        proxy.replaceTrailing(
            original.body.length + trailingWhitespace.length,
            translated + trailingWhitespace
        )

        undoEntry = UndoEntry(
            original = original.body,
            corrected = translated,
            trailingWhitespace = trailingWhitespace,
            learnsPersonalization = false
        )
        lastAppliedTranslatedBody = translated
        status = AutoTranslateStatus.Translated(settings.autoTranslateLanguage)
        onStateChanged?.invoke(status, undoEntry)
        return true
    }

    private fun resolveTransformer(): TextTransforming {
        transformer?.let { return it }
        val built = transformerFactory()
        transformer = built
        return built
    }

    private fun cancelInFlight() {
        inFlight?.cancel()
        inFlight = null
        generation++
    }

    private fun clearUndo() {
        if (undoEntry != null) {
            undoEntry = null
            onStateChanged?.invoke(status, undoEntry)
        }
    }

    private fun setIdleIfNeeded() {
        if (status != AutoTranslateStatus.Idle) {
            setStatus(AutoTranslateStatus.Idle)
        }
    }

    private fun setStatus(newStatus: AutoTranslateStatus) {
        status = newStatus
        onStateChanged?.invoke(status, undoEntry)
    }

    private fun shouldPreservePendingSentenceEndTranslation(text: String): Boolean {
        if (inFlight == null) return false
        if (settings.autoAssistMode != AutoAssistMode.TRANSLATE) return false
        if (text.isEmpty() || !text.all { it == ' ' }) return false
        val context = proxy.getTextBeforeCursor(CorrectionCoordinator.CONTEXT_READ_LIMIT)
            ?: return false
        return CorrectionCoordinator.contextEndsWithSentenceTerminatorThenSpaces(context)
    }
}
