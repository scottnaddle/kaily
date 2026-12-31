package com.scott.koautocorrectkeyboard.core

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch

sealed class AIEditorPhase {
    object Idle : AIEditorPhase()
    object Loading : AIEditorPhase()
    data class Result(val text: String) : AIEditorPhase()
    data class Message(val text: String) : AIEditorPhase()
}

class AIEditorModel(
    private val preferencesStore: AIEditorPreferencesStore,
    private val scope: CoroutineScope,
    private val sleeper: Sleeper = TaskSleeper()
) {
    var tab: AIEditorTab = AIEditorTab.CORRECT
        set(value) {
            if (field == value) return
            field = value
            configurationDidChange()
        }

    var style: StylePreset = StylePreset.BUSINESS
        set(value) {
            if (field == value) return
            field = value
            configurationDidChange()
        }

    var language: TranslationLanguage = TranslationLanguage.ENGLISH
        set(value) {
            if (field == value) return
            field = value
            configurationDidChange()
        }

    var emojify: Boolean = false
        set(value) {
            if (field == value) return
            field = value
            configurationDidChange()
        }

    var remember: Boolean = true
        set(value) {
            if (field == value) return
            field = value
            rememberDidChange()
        }

    @Volatile
    var phase: AIEditorPhase = AIEditorPhase.Idle
        private set

    @Volatile
    var originalText: String = ""
        private set

    @Volatile
    var target: AIEditorTarget? = null
        private set

    var onChanged: (() -> Unit)? = null

    private var hints: CorrectionHints? = null
    private var transformer: TextTransforming? = null
    @Volatile
    private var task: Job? = null
    @Volatile
    private var generation = 0
    private var isSessionOpen = false
    private var suppressConfigurationEffects = false
    private val cache = mutableMapOf<String, String>()

    private val cacheKey: String
        get() = "${tab.rawValue}|${style.rawValue}|${language.rawValue}|$emojify"

    init {
        suppressConfigurationEffects = true
        val config = preferencesStore.initialConfig()
        tab = config.lastTab
        style = config.lastStyle
        language = config.lastLanguage
        emojify = config.lastEmojify
        remember = config.rememberLastAIEditorConfig
        suppressConfigurationEffects = false
    }

    fun open(
        target: AIEditorTarget,
        hints: CorrectionHints?,
        transformer: TextTransforming
    ) {
        loadInitialConfiguration()
        this.target = target
        this.hints = hints
        this.transformer = transformer
        originalText = target.body
        isSessionOpen = true
        cache.clear()
        refetch()
        notifyChanged()
    }

    fun openBlocked(message: String) {
        loadInitialConfiguration()
        cancelTask()
        cache.clear()
        target = null
        hints = null
        transformer = null
        originalText = ""
        isSessionOpen = true
        phase = AIEditorPhase.Message(message)
        notifyChanged()
    }

    fun close() {
        isSessionOpen = false
        cancelTask()
        cache.clear()
        target = null
        hints = null
        transformer = null
        originalText = ""
        phase = AIEditorPhase.Idle
        notifyChanged()
    }

    fun retry() {
        refetch(bypassCache = true)
    }

    fun showMessage(message: String) {
        cancelTask()
        phase = AIEditorPhase.Message(message)
        notifyChanged()
    }

    private fun loadInitialConfiguration() {
        val config = preferencesStore.initialConfig()
        suppressConfigurationEffects = true
        tab = config.lastTab
        style = config.lastStyle
        language = config.lastLanguage
        emojify = config.lastEmojify
        remember = config.rememberLastAIEditorConfig
        suppressConfigurationEffects = false
    }

    private fun configurationDidChange() {
        if (suppressConfigurationEffects) return
        if (remember) {
            preferencesStore.record(
                tab = tab,
                style = style,
                language = language,
                emojify = emojify
            )
        }
        refetch()
        notifyChanged()
    }

    private fun rememberDidChange() {
        if (suppressConfigurationEffects) return
        preferencesStore.setRememberLastAIEditorConfig(remember)
        if (remember) {
            preferencesStore.record(
                tab = tab,
                style = style,
                language = language,
                emojify = emojify
            )
        }
        notifyChanged()
    }

    private fun cancelTask() {
        task?.cancel()
        task = null
        generation++
    }

    private fun refetch(bypassCache: Boolean = false) {
        val currentTarget = target ?: return
        val activeTransformer = transformer ?: return
        if (!isSessionOpen) return
        task?.cancel()
        generation++
        val token = generation
        val key = cacheKey

        if (!bypassCache) {
            val cached = cache[key]
            if (cached != null) {
                phase = AIEditorPhase.Result(cached)
                notifyChanged()
                return
            }
        }
        phase = AIEditorPhase.Loading
        notifyChanged()

        val request = TextTransformRequest(
            text = currentTarget.body,
            mode = tab,
            style = style,
            language = language,
            emojify = emojify,
            hints = hints
        )

        task = scope.launch {
            try {
                sleeper.sleep(250)
                currentCoroutineContext().ensureActive()
                val transformed = activeTransformer.transform(request)
                currentCoroutineContext().ensureActive()
                if (token != generation) return@launch
                cache[key] = transformed
                phase = AIEditorPhase.Result(transformed)
                notifyChanged()
            } catch (cancellation: CancellationException) {
                return@launch
            } catch (error: CorrectionUnavailableException) {
                if (token != generation) return@launch
                val reason = error.message?.trim { it.isWhitespace() } ?: ""
                phase = AIEditorPhase.Message(
                    if (reason.isEmpty()) FALLBACK_ERROR else reason
                )
                notifyChanged()
            } catch (error: CorrectionException) {
                if (token != generation) return@launch
                val description = error.message?.trim { it.isWhitespace() } ?: ""
                phase = AIEditorPhase.Message(
                    if (description.isEmpty()) FALLBACK_ERROR else description
                )
                notifyChanged()
            } catch (error: Exception) {
                if (token != generation) return@launch
                phase = AIEditorPhase.Message(FALLBACK_ERROR)
                notifyChanged()
            }
        }
    }

    private fun notifyChanged() {
        onChanged?.invoke()
    }

    companion object {
        private const val FALLBACK_ERROR = "변환하지 못했어요. 다시 시도해 주세요."
    }
}
