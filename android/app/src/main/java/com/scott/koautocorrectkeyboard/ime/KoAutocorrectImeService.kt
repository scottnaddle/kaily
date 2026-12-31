package com.scott.koautocorrectkeyboard.ime

import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.inputmethodservice.InputMethodService
import android.os.Handler
import android.os.Looper
import android.text.InputType
import android.util.Log
import android.util.TypedValue
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.view.inputmethod.EditorInfo
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.scott.koautocorrectkeyboard.MainActivity
import com.scott.koautocorrectkeyboard.core.AIEditorModel
import com.scott.koautocorrectkeyboard.core.AIEditorPhase
import com.scott.koautocorrectkeyboard.core.AIEditorPreferencesStore
import com.scott.koautocorrectkeyboard.core.AutoAssistMode
import com.scott.koautocorrectkeyboard.core.AutoCapitalization
import com.scott.koautocorrectkeyboard.core.AutoCapitalizationMode
import com.scott.koautocorrectkeyboard.core.AutoReturnToLetters
import com.scott.koautocorrectkeyboard.core.AutoTranslateController
import com.scott.koautocorrectkeyboard.core.AutoTranslateStatus
import com.scott.koautocorrectkeyboard.core.BackwardDeletion
import com.scott.koautocorrectkeyboard.core.ComposerDelta
import com.scott.koautocorrectkeyboard.core.CoordinatorStatus
import com.scott.koautocorrectkeyboard.core.CorrectionCoordinator
import com.scott.koautocorrectkeyboard.core.CorrectionProvider
import com.scott.koautocorrectkeyboard.core.CursorTrackpad
import com.scott.koautocorrectkeyboard.core.DoubleSpacePeriod
import com.scott.koautocorrectkeyboard.core.HangulComposer
import com.scott.koautocorrectkeyboard.core.HttpURLConnectionTransport
import com.scott.koautocorrectkeyboard.core.InputTraits
import com.scott.koautocorrectkeyboard.core.KeyDefinition
import com.scott.koautocorrectkeyboard.core.KeyGridListener
import com.scott.koautocorrectkeyboard.core.KeyKind
import com.scott.koautocorrectkeyboard.core.KeyboardLayouts
import com.scott.koautocorrectkeyboard.core.KeyboardMetrics
import com.scott.koautocorrectkeyboard.core.KeyboardMode
import com.scott.koautocorrectkeyboard.core.CorrectionException
import com.scott.koautocorrectkeyboard.core.ManagedSubscriptionClient
import com.scott.koautocorrectkeyboard.core.ManagedSubscriptionException
import com.scott.koautocorrectkeyboard.core.ReturnKeyPresentation
import com.scott.koautocorrectkeyboard.core.SentenceCorrectorFactory
import com.scott.koautocorrectkeyboard.core.ShiftBehavior
import com.scott.koautocorrectkeyboard.core.ShiftState
import com.scott.koautocorrectkeyboard.core.TextDocumentProxy
import com.scott.koautocorrectkeyboard.core.TextTransforming
import com.scott.koautocorrectkeyboard.core.TranslationLanguage
import com.scott.koautocorrectkeyboard.core.UnavailableTransformer
import com.scott.koautocorrectkeyboard.settings.SettingsRepository
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlin.math.abs

class KoAutocorrectImeService : InputMethodService() {
    private val composer = HangulComposer()
    private val imeScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val mainHandler = Handler(Looper.getMainLooper())

    private var settingsRepository: SettingsRepository? = null
    private var coordinator: CorrectionCoordinator? = null
    private var autoTranslate: AutoTranslateController? = null
    private var currentInputTraits: InputTraits = InputTraits()
    private var aiEditorModel: AIEditorModel? = null
    private var aiEditorPanel: AIEditorPanelView? = null
    private var contentContainer: FrameLayout? = null
    private var subscriptionClient: ManagedSubscriptionClient? = null
    private var lastUsageRefreshMillis: Long = 0L

    private var mode: KeyboardMode = KeyboardMode.HANGUL
    private var lastLetterMode: KeyboardMode = KeyboardMode.HANGUL
    private var shift: ShiftState = ShiftState.OFF
    private var lastShiftTap: Long? = null
    private var lastSpaceTap: Long? = null
    private var lastSpaceWasPlainInsertion: Boolean = false
    private var shiftFingerDown: Boolean = false
    private var typedWhileShiftHeld: Boolean = false

    private var trackpad = CursorTrackpad()
    private var isTrackpadActive: Boolean = false
    private var lastSpaceDragX: Float = 0f

    private enum class PanelKind { KEYS, SETTINGS, EDITOR }
    private var panelKind: PanelKind = PanelKind.KEYS

    private var rootView: FrameLayout? = null
    private var topBar: TopBarView? = null
    private var keyGrid: MultitouchKeyGridView? = null
    private var settingsPanel: KeyboardSettingsPanelView? = null
    private var previewOverlay: KeyPreviewOverlay? = null
    private var currentPreviewId: String? = null
    private var settingsMessage: String? = null

    override fun onCreate() {
        super.onCreate()
        val repository = SettingsRepository(this)
        settingsRepository = repository
        val proxy = ImeTextDocumentProxy(this)
        val corrector = buildCorrector(repository)
        val transformerFactory: () -> TextTransforming = { buildTransformer(repository) }
        coordinator = CorrectionCoordinator(
            proxy = proxy,
            corrector = corrector,
            settingsProvider = repository,
            scope = imeScope,
            transformerFactory = transformerFactory,
            onFailure = { error -> logFailure("correction", error) }
        ).also { created ->
            created.onStateChanged = { _, _ ->
                mainHandler.post {
                    updateTopBar()
                    updateSettingsPanel()
                }
            }
        }
        autoTranslate = AutoTranslateController(
            proxy = proxy,
            transformerFactory = transformerFactory,
            settingsProvider = repository,
            scope = imeScope,
            isFullAccessEnabled = true,
            onFailure = { error -> logFailure("translation", error) }
        ).also { created ->
            created.onStateChanged = { _, undo ->
                if (undo != null) {
                    coordinator?.adoptUndo(undo)
                }
                mainHandler.post {
                    updateTopBar()
                    updateSettingsPanel()
                }
            }
        }
        aiEditorModel = AIEditorModel(
            preferencesStore = AIEditorPreferencesStore(repository.keyValueStore),
            scope = imeScope
        ).also { model ->
            model.onChanged = {
                mainHandler.post {
                    refreshAIEditorPanel()
                    updateTopBar()
                }
            }
        }
        subscriptionClient = ManagedSubscriptionClient(
            storage = repository,
            transport = HttpURLConnectionTransport()
        )
    }

    override fun onCreateInputView(): View {
        val root = buildRootView()
        rootView = root
        syncKeyGrid()
        refreshAIEditorPanel()
        syncPanelVisibility(animate = false)
        updateSettingsPanel()
        updateTopBar()
        return root
    }

    override fun onStartInput(attribute: EditorInfo?, restarting: Boolean) {
        super.onStartInput(attribute, restarting)
        currentInputTraits = mapInputTraits(attribute)
        if (panelKind == PanelKind.EDITOR) closeAIEditor()
        composer.reset()
        resetDoubleSpaceTracking()
        coordinator?.notifyExternalContextChange()
        autoTranslate?.notifyExternalContextChange()
        reloadCorrectorFromSettings()
        coordinator?.refreshSettings()
        autoTranslate?.refreshSettings()
        updateAutoCapitalizationIfNeeded()
        syncKeyGrid()
        updateTopBar()
        updateSettingsPanel()
    }

    override fun onFinishInput() {
        super.onFinishInput()
        keyGrid?.cancelTouches()
        exitTrackpadMode()
        composer.reset()
        resetDoubleSpaceTracking()
        shift = ShiftState.OFF
        lastShiftTap = null
        shiftFingerDown = false
        typedWhileShiftHeld = false
        coordinator?.cancel()
        autoTranslate?.cancel()
        if (panelKind == PanelKind.EDITOR) closeAIEditor()
        hidePreview()
    }

    override fun onDestroy() {
        mainHandler.removeCallbacksAndMessages(null)
        coordinator?.cancel()
        autoTranslate?.cancel()
        imeScope.cancel()
        super.onDestroy()
    }

    private fun mapInputTraits(attribute: EditorInfo?): InputTraits {
        val info = attribute ?: return InputTraits()
        val inputType = info.inputType
        val inputClass = inputType and InputType.TYPE_MASK_CLASS
        val variation = inputType and InputType.TYPE_MASK_VARIATION
        val secure = when {
            inputClass == InputType.TYPE_CLASS_TEXT && (
                variation == InputType.TYPE_TEXT_VARIATION_PASSWORD ||
                    variation == InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD ||
                    variation == InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD
                ) -> true
            inputClass == InputType.TYPE_CLASS_NUMBER &&
                variation == InputType.TYPE_NUMBER_VARIATION_PASSWORD -> true
            else -> false
        }
        return InputTraits(isSecureTextEntry = secure)
    }

    private fun buildCorrector(repository: SettingsRepository) =
        SentenceCorrectorFactory.create(
            provider = repository.selectedProvider,
            geminiModel = repository.geminiModel,
            openAIModel = repository.openAIModel,
            claudeModel = repository.claudeModel,
            apiKey = repository.getApiKey(repository.selectedProvider),
            proxyBaseUrl = repository.proxyBaseUrl,
            proxyToken = repository.getProxyToken()
        )

    private fun buildTransformer(repository: SettingsRepository): TextTransforming =
        SentenceCorrectorFactory.createTransformer(
            provider = repository.selectedProvider,
            geminiModel = repository.geminiModel,
            openAIModel = repository.openAIModel,
            claudeModel = repository.claudeModel,
            apiKey = repository.getApiKey(repository.selectedProvider),
            proxyBaseUrl = repository.proxyBaseUrl,
            proxyToken = repository.getProxyToken()
        )

    private fun reloadCorrectorFromSettings() {
        val repository = settingsRepository ?: return
        coordinator?.updateCorrector(buildCorrector(repository))
        coordinator?.refreshSettings()
        autoTranslate?.reloadTransformer()
        autoTranslate?.refreshSettings()
    }

    private fun dp(value: Int): Int =
        TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP,
            value.toFloat(),
            resources.displayMetrics
        ).toInt()

    private fun roundedDrawable(color: Int, radiusDp: Float): GradientDrawable {
        return GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            setColor(color)
            cornerRadius = dp(radiusDp.toInt()).toFloat()
        }
    }

    private fun isLandscape(): Boolean =
        resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE

    private fun buildRootView(): FrameLayout {
        val metrics = KeyboardMetrics.spec(isLandscape())
        val root = FrameLayout(this)
        val vertical = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(KeyboardPalette.keyboardBackground)
        }

        val bar = TopBarView(this, isLandscape()).apply {
            onCycleMode = { cycleAutoAssistMode() }
            onUndo = { handleUndo() }
            onCorrect = { handleManualCorrection() }
            onToggleAIEditor = { toggleAIEditor() }
            onToggleSettings = {
                showSettingsPanel(panelKind != PanelKind.SETTINGS)
            }
        }
        topBar = bar
        vertical.addView(
            bar,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                dp(metrics.topBarHeightDp.toInt())
            )
        )

        val content = FrameLayout(this)
        contentContainer = content

        val grid = MultitouchKeyGridView(this).apply {
            listener = createKeyGridListener()
            longPressVariant = { key -> this@KoAutocorrectImeService.longPressVariant(key) }
        }
        keyGrid = grid
        content.addView(
            grid,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        )

        val panel = KeyboardSettingsPanelView(this).apply {
            isLandscape = isLandscape()
            onSelectAutoAssistMode = { selectAutoAssistMode(it) }
            onSelectLanguage = { selectAutoTranslateLanguage(it) }
            onSelectProvider = { selectProvider(it) }
            onPaste = { saveKeyFromClipboard() }
            onDelete = { deleteSelectedProviderKey() }
            onClose = { showSettingsPanel(false) }
            onOpenAppSettings = { openFullSettings() }
            visibility = View.GONE
        }
        settingsPanel = panel
        content.addView(
            panel,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        )

        val model = aiEditorModel
        if (model != null) {
            val editorPanel = AIEditorPanelView(this, model).apply {
                isLandscape = isLandscape()
                onClose = {
                    closeAIEditor()
                    performLightHaptic()
                }
                onRetry = { aiEditorModel?.retry() }
                onApply = { applyAIEditor() }
                visibility = View.GONE
            }
            aiEditorPanel = editorPanel
            content.addView(
                editorPanel,
                FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.MATCH_PARENT,
                    FrameLayout.LayoutParams.MATCH_PARENT
                )
            )
        }

        vertical.addView(
            content,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                dp(metrics.gridHeightDp.toInt())
            )
        )

        root.addView(
            vertical,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT
            )
        )

        val overlay = KeyPreviewOverlay(this)
        previewOverlay = overlay
        root.addView(
            overlay,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT
            )
        )
        return root
    }

    private fun createKeyGridListener(): KeyGridListener {
        return object : KeyGridListener {
            override fun onKey(key: KeyDefinition) = handleKey(key)
            override fun onKeyLongPress(key: KeyDefinition) = handleKeyLongPress(key)
            override fun onPreviewBegan(key: KeyDefinition, previewId: String) {
                if (key.kind == KeyKind.CHARACTER && key.label.length <= 2) {
                    showPreview(key, previewId)
                }
            }
            override fun onPreviewEnded(previewId: String) {
                if (currentPreviewId == previewId) hidePreview()
            }
            override fun onPreviewVariant(label: String) {
                previewOverlay?.showVariant(label)
            }
            override fun onShiftPressBegan() {
                shiftFingerDown = true
                typedWhileShiftHeld = false
            }
            override fun onShiftPressEnded() = endShiftHold()
            override fun onSpacePressBegan() = handleSpacePressBegan()
            override fun onSpaceLongPress() = enterTrackpadMode()
            override fun onSpaceDrag(translationXPx: Float) = handleTrackpadDrag(translationXPx)
            override fun onSpacePressEnded() = handleSpacePressEnded()
            override fun onBackspaceRepeatBegan() = handleBackspaceRepeatBegan()
            override fun onBackspaceRepeat(accelerated: Boolean) =
                handleBackspaceRepeat(accelerated)
            override fun onPressFeedback() = Unit
        }
    }

    private fun longPressVariant(key: KeyDefinition): String? {
        if (key.kind != KeyKind.CHARACTER) return null
        return when (mode) {
            KeyboardMode.HANGUL -> key.shiftedLabel?.takeIf { it != key.label }
            KeyboardMode.NUMBERS, KeyboardMode.SYMBOLS ->
                if (key.label == ".") "…" else null
            KeyboardMode.ENGLISH -> null
        }
    }

    private fun returnKeyPresentation(): Pair<String, Boolean> {
        val action = currentInputEditorInfo?.imeOptions?.and(EditorInfo.IME_MASK_ACTION) ?: 0
        return ReturnKeyPresentation.forImeAction(action)
    }

    private fun syncKeyGrid() {
        val grid = keyGrid ?: return
        grid.setLandscape(isLandscape())
        val (returnLabel, returnIsBlue) = returnKeyPresentation()
        val rows = KeyboardLayouts.rows(mode, shift, lastLetterMode, returnLabel)
        grid.setRows(
            newRows = rows,
            shiftActive = shift.isActive,
            returnIsBlue = returnIsBlue,
            trackpadActive = isTrackpadActive
        )
    }

    private fun handleKey(key: KeyDefinition) {
        when (key.kind) {
            KeyKind.CHARACTER -> handleCharacter(key)
            KeyKind.SHIFT -> handleShiftTap()
            KeyKind.BACKSPACE -> handleBackspaceOnce()
            KeyKind.MODE_SWITCH -> handleModeSwitch(key)
            KeyKind.LANGUAGE -> toggleLetterMode()
            KeyKind.SPACE -> handleSpaceTap()
            KeyKind.RETURN -> handleReturn()
        }
        syncKeyGrid()
    }

    private fun handleCharacter(key: KeyDefinition) {
        val ascii = key.asciiInput ?: return
        resetDoubleSpaceTracking()
        when (mode) {
            KeyboardMode.HANGUL -> {
                applyComposerDelta(composer.process(ascii))
                notifyAssistKeystroke(ascii.toString())
                advanceShiftIfNeeded()
            }
            KeyboardMode.ENGLISH -> {
                currentInputConnection?.commitText(ascii.toString(), 1)
                notifyAssistKeystroke(ascii.toString())
                advanceShiftIfNeeded()
                updateAutoCapitalizationIfNeeded()
            }
            KeyboardMode.NUMBERS, KeyboardMode.SYMBOLS -> {
                currentInputConnection?.commitText(ascii.toString(), 1)
                notifyAssistKeystroke(ascii.toString())
                updateAutoCapitalizationIfNeeded()
            }
        }
    }

    private fun handleKeyLongPress(key: KeyDefinition) {
        if (key.kind != KeyKind.CHARACTER) return
        if (mode == KeyboardMode.HANGUL) {
            val shifted = key.shiftedLabel
            val input = key.asciiInput
            if (shifted != null && shifted != key.label && input != null) {
                val variantInput = input.uppercaseChar()
                composer.backspace()?.let(::applyComposerDelta)
                applyComposerDelta(composer.process(variantInput))
                notifyAssistKeystroke(variantInput.toString())
                advanceShiftIfNeeded()
                resetDoubleSpaceTracking()
                keyGrid?.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                syncKeyGrid()
                return
            }
        }
        if ((mode == KeyboardMode.NUMBERS || mode == KeyboardMode.SYMBOLS) && key.label == ".") {
            val before = currentInputConnection?.getTextBeforeCursor(1, 0)?.toString()
            if (before != ".") return
            replaceTrailing(1, "…")
            notifyAssistKeystroke("…")
            resetDoubleSpaceTracking()
            updateAutoCapitalizationIfNeeded()
            keyGrid?.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
        }
    }

    private fun handleShiftTap() {
        val transition = ShiftBehavior.nextState(
            current = shift,
            lastShiftTap = lastShiftTap,
            now = System.currentTimeMillis()
        )
        shift = transition.state
        lastShiftTap = transition.lastShiftTap
        resetDoubleSpaceTracking()
    }

    private fun advanceShiftIfNeeded() {
        if (shiftFingerDown) {
            typedWhileShiftHeld = true
            return
        }
        if (shift == ShiftState.ONCE) {
            shift = ShiftState.OFF
            lastShiftTap = null
        }
    }

    private fun endShiftHold() {
        shiftFingerDown = false
        if (typedWhileShiftHeld && shift == ShiftState.ONCE) {
            shift = ShiftState.OFF
            lastShiftTap = null
        }
        typedWhileShiftHeld = false
        syncKeyGrid()
    }

    private fun handleBackspaceOnce() {
        val delta = composer.backspace()
        if (delta != null) {
            applyComposerDelta(delta)
        } else {
            currentInputConnection?.deleteSurroundingText(1, 0)
        }
        notifyAssistKeystroke("")
        resetDoubleSpaceTracking()
        updateAutoCapitalizationIfNeeded()
    }

    private fun handleBackspaceRepeatBegan() {
        flushComposer()
        resetDoubleSpaceTracking()
    }

    private fun handleBackspaceRepeat(accelerated: Boolean) {
        if (accelerated) {
            val context = currentInputConnection?.getTextBeforeCursor(1000, 0)?.toString()
            val count = BackwardDeletion.wordDeleteCount(context)
            if (count > 0) {
                currentInputConnection?.deleteSurroundingText(count, 0)
            } else {
                currentInputConnection?.deleteSurroundingText(1, 0)
            }
        } else {
            val delta = composer.backspace()
            if (delta != null) {
                applyComposerDelta(delta)
            } else {
                currentInputConnection?.deleteSurroundingText(1, 0)
            }
        }
        notifyAssistKeystroke("")
        updateAutoCapitalizationIfNeeded()
        syncKeyGrid()
    }

    private fun handleModeSwitch(key: KeyDefinition) {
        flushComposer()
        resetDoubleSpaceTracking()
        when (mode) {
            KeyboardMode.HANGUL, KeyboardMode.ENGLISH -> {
                if (key.label == "123") {
                    mode = KeyboardMode.NUMBERS
                }
            }
            KeyboardMode.NUMBERS -> {
                if (key.label == "#+=") {
                    mode = KeyboardMode.SYMBOLS
                } else if (key.label == "한글" || key.label == "ABC") {
                    returnToLastLetterMode()
                    return
                }
            }
            KeyboardMode.SYMBOLS -> {
                if (key.label == "123") {
                    mode = KeyboardMode.NUMBERS
                } else if (key.label == "한글" || key.label == "ABC") {
                    returnToLastLetterMode()
                    return
                }
            }
        }
        if (shift != ShiftState.LOCKED) {
            shift = ShiftState.OFF
            lastShiftTap = null
        }
        updateAutoCapitalizationIfNeeded()
    }

    private fun toggleLetterMode() {
        flushComposer()
        resetDoubleSpaceTracking()
        mode = if (mode == KeyboardMode.HANGUL) {
            KeyboardMode.ENGLISH
        } else {
            KeyboardMode.HANGUL
        }
        lastLetterMode = mode
        if (shift != ShiftState.LOCKED) {
            shift = ShiftState.OFF
            lastShiftTap = null
        }
        updateAutoCapitalizationIfNeeded()
    }

    private fun returnToLastLetterMode() {
        mode = AutoReturnToLetters.returnToLetterMode(lastLetterMode)
        lastLetterMode = mode
        if (shift != ShiftState.LOCKED) {
            shift = ShiftState.OFF
            lastShiftTap = null
        }
        updateAutoCapitalizationIfNeeded()
    }

    private fun handleSpaceTap() {
        val wasNonLetter = !mode.isLetterMode
        flushComposer()
        val now = System.currentTimeMillis()
        val context = currentInputConnection?.getTextBeforeCursor(4, 0)?.toString()
        if (DoubleSpacePeriod.shouldReplace(
                contextBeforeInput = context,
                lastSpaceTap = lastSpaceTap,
                now = now,
                lastSpaceWasPlainInsertion = lastSpaceWasPlainInsertion
            )
        ) {
            replaceTrailing(1, ". ")
            notifyAssistKeystroke(".")
            resetDoubleSpaceTracking()
            if (wasNonLetter) {
                mode = AutoReturnToLetters.returnToLetterMode(lastLetterMode)
            }
            updateAutoCapitalizationIfNeeded()
            return
        }

        currentInputConnection?.commitText(" ", 1)
        notifyAssistKeystroke(" ")
        lastSpaceTap = now
        lastSpaceWasPlainInsertion = true
        if (wasNonLetter) {
            mode = AutoReturnToLetters.returnToLetterMode(lastLetterMode)
        }
        updateAutoCapitalizationIfNeeded()
    }

    private fun handleReturn() {
        val wasNonLetter = !mode.isLetterMode
        flushComposer()
        currentInputConnection?.commitText("\n", 1)
        notifyAssistKeystroke("\n")
        if (shift == ShiftState.ONCE) {
            shift = ShiftState.OFF
            lastShiftTap = null
        }
        resetDoubleSpaceTracking()
        if (wasNonLetter) {
            mode = AutoReturnToLetters.returnToLetterMode(lastLetterMode)
        }
        updateAutoCapitalizationIfNeeded()
    }

    private fun handleSpacePressBegan() {
        trackpad = CursorTrackpad(stepSize = trackpadStepSize())
        lastSpaceDragX = 0f
        if (isTrackpadActive) {
            isTrackpadActive = false
            syncKeyGrid()
        }
    }

    private fun enterTrackpadMode() {
        if (isTrackpadActive) return
        isTrackpadActive = true
        flushComposer()
        composer.reset()
        resetDoubleSpaceTracking()
        trackpad = CursorTrackpad(stepSize = trackpadStepSize())
        keyGrid?.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
        syncKeyGrid()
    }

    private fun trackpadStepSize(): Float = 11f * resources.displayMetrics.density

    private fun handleTrackpadDrag(translationX: Float) {
        val deltaX = translationX - lastSpaceDragX
        lastSpaceDragX = translationX
        if (!isTrackpadActive) return
        val steps = trackpad.consume(deltaX)
        if (steps == 0) return
        val keyCode = if (steps > 0) {
            KeyEvent.KEYCODE_DPAD_RIGHT
        } else {
            KeyEvent.KEYCODE_DPAD_LEFT
        }
        val connection = currentInputConnection
        repeat(abs(steps)) {
            connection?.sendKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, keyCode))
            connection?.sendKeyEvent(KeyEvent(KeyEvent.ACTION_UP, keyCode))
        }
        composer.reset()
        resetDoubleSpaceTracking()
        coordinator?.notifyExternalContextChange()
        autoTranslate?.notifyExternalContextChange()
        keyGrid?.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
        updateAutoCapitalizationIfNeeded()
        syncKeyGrid()
    }

    private fun handleSpacePressEnded() {
        exitTrackpadMode()
        lastSpaceDragX = 0f
        syncKeyGrid()
    }

    private fun exitTrackpadMode() {
        isTrackpadActive = false
        trackpad.reset()
    }

    private fun handleUndo() {
        composer.reset()
        coordinator?.undo()
        autoTranslate?.acknowledgeUndo()
        resetDoubleSpaceTracking()
        updateAutoCapitalizationIfNeeded()
        syncKeyGrid()
    }

    private fun handleManualCorrection() {
        flushComposer()
        resetDoubleSpaceTracking()
        val mode = settingsRepository?.autoAssistMode ?: AutoAssistMode.CORRECT
        if (mode == AutoAssistMode.TRANSLATE) {
            coordinator?.cancel()
            coordinator?.discardUndo()
            autoTranslate?.requestManualTranslation()
        } else {
            coordinator?.requestManualCorrection()
        }
    }

    private fun notifyAssistKeystroke(text: String) {
        coordinator?.handleKeystroke(text)
        autoTranslate?.handleKeystroke(text)
    }

    private fun cycleAutoAssistMode() {
        val repository = settingsRepository ?: return
        val next = repository.cycleAutoAssistMode()
        applyAssistModeChange(next)
    }

    private fun selectAutoAssistMode(mode: AutoAssistMode) {
        val repository = settingsRepository ?: return
        repository.autoAssistMode = mode
        applyAssistModeChange(mode)
    }

    private fun applyAssistModeChange(mode: AutoAssistMode) {
        coordinator?.refreshSettings()
        autoTranslate?.refreshSettings()
        if (mode != AutoAssistMode.CORRECT) {
            coordinator?.cancel()
        }
        if (mode != AutoAssistMode.TRANSLATE) {
            autoTranslate?.cancel()
        }
        updateTopBar()
        updateSettingsPanel()
    }

    private fun selectAutoTranslateLanguage(language: TranslationLanguage) {
        val repository = settingsRepository ?: return
        repository.autoTranslateLanguage = language
        autoTranslate?.refreshSettings()
        autoTranslate?.cancel()
        updateTopBar()
        updateSettingsPanel()
    }

    private fun toggleAIEditor() {
        val model = aiEditorModel ?: return
        if (panelKind == PanelKind.EDITOR) {
            closeAIEditor()
            performLightHaptic()
            return
        }
        hidePreview()
        flushComposer()
        coordinator?.cancel()
        autoTranslate?.cancel()
        if (coordinator?.isSensitiveInput == true) {
            model.openBlocked("보안 입력창에서는 AI 편집기를 사용할 수 없어요")
        } else {
            val target = coordinator?.aiEditorTarget()
            if (target != null) {
                val transformer = coordinator?.makeAIEditorTransformer()
                    ?: UnavailableTransformer("교정 기능을 사용할 수 없습니다.")
                model.open(target, null, transformer)
            } else {
                model.openBlocked("편집할 문장이 없어요. 먼저 문장을 입력해 주세요.")
            }
        }
        panelKind = PanelKind.EDITOR
        keyGrid?.cancelTouches()
        refreshAIEditorPanel()
        syncPanelVisibility(animate = true)
        updateTopBar()
        performLightHaptic()
    }

    private fun closeAIEditor() {
        aiEditorModel?.close()
        if (panelKind != PanelKind.EDITOR) return
        panelKind = PanelKind.KEYS
        syncPanelVisibility(animate = true)
        updateTopBar()
    }

    private fun applyAIEditor() {
        val model = aiEditorModel ?: return
        val target = model.target ?: return
        val phase = model.phase
        if (phase !is AIEditorPhase.Result) return
        val applied = coordinator?.applyAIEditorResult(target, phase.text) ?: false
        if (applied) {
            closeAIEditor()
            performLightHaptic()
        } else {
            model.showMessage("입력 내용이 바뀌어서 적용하지 않았어요")
        }
    }

    private fun refreshAIEditorPanel() {
        val panel = aiEditorPanel ?: return
        panel.isLandscape = isLandscape()
        panel.refresh()
    }

    private fun performLightHaptic() {
        keyGrid?.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
    }

    private fun flushComposer() {
        val delta = composer.flush()
        applyComposerDelta(delta)
    }

    private fun applyComposerDelta(delta: ComposerDelta) {
        if (delta.deleteCount > 0 || delta.insertText.isNotEmpty()) {
            replaceTrailing(delta.deleteCount, delta.insertText)
        }
    }

    private fun replaceTrailing(deleteCount: Int, text: String) {
        val connection = currentInputConnection ?: return
        connection.beginBatchEdit()
        try {
            if (deleteCount > 0) {
                connection.deleteSurroundingText(deleteCount, 0)
            }
            if (text.isNotEmpty()) {
                connection.commitText(text, 1)
            }
        } finally {
            connection.endBatchEdit()
        }
    }

    private fun resetDoubleSpaceTracking() {
        lastSpaceTap = null
        lastSpaceWasPlainInsertion = false
    }

    private fun updateAutoCapitalizationIfNeeded() {
        if (mode != KeyboardMode.ENGLISH) return
        val context = currentInputConnection?.getTextBeforeCursor(200, 0)?.toString()
        val shouldCapitalize = AutoCapitalization.shouldCapitalize(
            contextBeforeInput = context,
            mode = currentAutoCapitalizationMode()
        )
        if (shouldCapitalize && shift == ShiftState.OFF) {
            shift = ShiftState.ONCE
            lastShiftTap = null
        }
    }

    private fun currentAutoCapitalizationMode(): AutoCapitalizationMode {
        val inputType = currentInputEditorInfo?.inputType ?: 0
        return when {
            inputType and InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS != 0 ->
                AutoCapitalizationMode.ALL_CHARACTERS
            inputType and InputType.TYPE_TEXT_FLAG_CAP_WORDS != 0 ->
                AutoCapitalizationMode.WORDS
            inputType and InputType.TYPE_TEXT_FLAG_CAP_SENTENCES != 0 ->
                AutoCapitalizationMode.SENTENCES
            (inputType and InputType.TYPE_MASK_CLASS) == InputType.TYPE_CLASS_TEXT ->
                AutoCapitalizationMode.SENTENCES
            else -> AutoCapitalizationMode.NONE
        }
    }

    private fun showPreview(key: KeyDefinition, previewId: String) {
        val overlay = previewOverlay ?: return
        val grid = keyGrid ?: return
        val rect = grid.rectForPreview(previewId) ?: return
        val root = rootView ?: return
        val gridLocation = IntArray(2)
        grid.getLocationInWindow(gridLocation)
        val rootLocation = IntArray(2)
        root.getLocationInWindow(rootLocation)
        val offsetX = (gridLocation[0] - rootLocation[0]).toFloat()
        val offsetY = (gridLocation[1] - rootLocation[1]).toFloat()
        val containerWidth = if (root.width > 0) {
            root.width.toFloat()
        } else {
            resources.displayMetrics.widthPixels.toFloat()
        }
        currentPreviewId = previewId
        overlay.show(key.label, rect, offsetX, offsetY, containerWidth)
    }

    private fun hidePreview() {
        currentPreviewId = null
        previewOverlay?.hide()
    }

    private fun showSettingsPanel(show: Boolean) {
        if (show) {
            if (panelKind == PanelKind.EDITOR) {
                aiEditorModel?.close()
            }
            panelKind = PanelKind.SETTINGS
            hidePreview()
            keyGrid?.cancelTouches()
            settingsMessage = null
            updateSettingsPanel()
            syncPanelVisibility(animate = true)
            maybeRefreshManagedUsage()
        } else if (panelKind == PanelKind.SETTINGS) {
            panelKind = PanelKind.KEYS
            syncPanelVisibility(animate = true)
        }
        updateTopBar()
    }

    private fun syncPanelVisibility(animate: Boolean) {
        val grid = keyGrid
        if (grid != null) {
            grid.visibility = View.VISIBLE
            grid.interactionsEnabled = panelKind == PanelKind.KEYS
        }
        val settings = settingsPanel
        if (settings != null) {
            if (panelKind == PanelKind.SETTINGS) {
                if (settings.visibility != View.VISIBLE) {
                    if (animate) {
                        ChromeMotion.panelEnter(settings)
                    } else {
                        settings.visibility = View.VISIBLE
                        settings.alpha = 1f
                        settings.scaleX = 1f
                        settings.scaleY = 1f
                    }
                }
            } else if (settings.visibility == View.VISIBLE) {
                if (animate) {
                    ChromeMotion.panelExit(settings) {}
                } else {
                    settings.visibility = View.GONE
                    settings.alpha = 1f
                    settings.scaleX = 1f
                    settings.scaleY = 1f
                }
            }
        }
        val editor = aiEditorPanel
        if (editor != null) {
            if (panelKind == PanelKind.EDITOR) {
                if (editor.visibility != View.VISIBLE) {
                    if (animate) {
                        ChromeMotion.panelEnter(editor)
                    } else {
                        editor.visibility = View.VISIBLE
                        editor.alpha = 1f
                        editor.scaleX = 1f
                        editor.scaleY = 1f
                    }
                }
            } else if (editor.visibility == View.VISIBLE) {
                if (animate) {
                    ChromeMotion.panelExit(editor) {}
                } else {
                    editor.visibility = View.GONE
                    editor.alpha = 1f
                    editor.scaleX = 1f
                    editor.scaleY = 1f
                }
            }
        }
    }

    private fun maybeRefreshManagedUsage() {
        val repository = settingsRepository ?: return
        val client = subscriptionClient ?: return
        if (repository.selectedProvider != CorrectionProvider.MANAGED_PROXY) return
        if (repository.getProxyToken() == null) return
        val now = System.currentTimeMillis()
        if (now - lastUsageRefreshMillis < 60_000L) return
        lastUsageRefreshMillis = now
        imeScope.launch {
            try {
                client.refreshUsage()
                mainHandler.post { updateSettingsPanel() }
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (error: Exception) {
                logFailure("managed-subscription", error)
            }
        }
    }

    private fun logFailure(operation: String, error: Throwable) {
        val cause = error.cause ?: error
        val status = when (error) {
            is CorrectionException -> error.statusCode
            is ManagedSubscriptionException.HttpStatus -> error.statusCode
            else -> null
        }
        val details = buildString {
            append(operation)
            append(" failed: ")
            append(cause.javaClass.simpleName)
            if (status != null) {
                append(" HTTP ")
                append(status)
            }
        }
        Log.w("HAILY", details)
    }

    private fun updateSettingsPanel() {
        val repository = settingsRepository ?: return
        val panel = settingsPanel ?: return
        val statuses = CorrectionProvider.entries.associateWith { repository.keyStatusText(it) }
        val snapshot = subscriptionClient?.cachedSnapshot()
            ?: repository.loadManagedUsageSnapshot()
        panel.render(
            KeyboardSettingsState(
                mode = repository.autoAssistMode,
                language = repository.autoTranslateLanguage,
                selectedProvider = repository.selectedProvider,
                keyStatuses = statuses,
                managedSnapshot = snapshot,
                settingsMessage = settingsMessage,
                isFullAccessEnabled = true,
                nowMillis = System.currentTimeMillis()
            )
        )
    }

    private fun selectProvider(provider: CorrectionProvider) {
        val repository = settingsRepository ?: return
        repository.selectedProvider = provider
        reloadCorrectorFromSettings()
        settingsMessage = "${provider.displayName} 선택됨"
        updateTopBar()
        updateSettingsPanel()
        maybeRefreshManagedUsage()
    }

    private fun saveKeyFromClipboard() {
        val repository = settingsRepository ?: return
        val candidate = try {
            val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            val clip = clipboard.primaryClip
            if (clip == null || clip.itemCount == 0) {
                null
            } else {
                clip.getItemAt(0).coerceToText(this)?.toString()?.trim()
            }
        } catch (_: Exception) {
            null
        }
        if (candidate.isNullOrEmpty()) {
            settingsMessage = "클립보드에 텍스트가 없습니다"
            updateSettingsPanel()
            return
        }
        if (candidate.any { it.isWhitespace() } || candidate.length < 8) {
            settingsMessage = "클립보드 내용이 API 키 형식이 아닙니다"
            updateSettingsPanel()
            return
        }
        try {
            repository.saveApiKey(repository.selectedProvider, candidate)
            reloadCorrectorFromSettings()
            settingsMessage = "${repository.selectedProvider.shortName} 키 저장됨"
        } catch (error: Exception) {
            settingsMessage = error.message ?: "키 저장에 실패했습니다"
        }
        updateTopBar()
        updateSettingsPanel()
    }

    private fun deleteSelectedProviderKey() {
        val repository = settingsRepository ?: return
        val provider = repository.selectedProvider
        repository.deleteApiKey(provider)
        if (provider == CorrectionProvider.MANAGED_PROXY) {
            repository.clearManagedUsageSnapshot()
        }
        reloadCorrectorFromSettings()
        settingsMessage = "${provider.shortName} 키 삭제됨"
        updateTopBar()
        updateSettingsPanel()
    }

    private fun openFullSettings() {
        startActivity(
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        )
    }

    private fun updateTopBar() {
        val repository = settingsRepository ?: return
        val bar = topBar ?: return
        val mode = repository.autoAssistMode
        val language = repository.autoTranslateLanguage
        val coordinatorStatus = coordinator?.status ?: CoordinatorStatus.Idle
        val translateStatus = autoTranslate?.status ?: AutoTranslateStatus.Idle
        val canUndo = coordinator?.canUndo == true || autoTranslate?.canUndo == true
        bar.render(
            TopBarState(
                mode = mode,
                language = language,
                isFullAccessEnabled = true,
                coordinatorStatus = coordinatorStatus,
                translateStatus = translateStatus,
                canUndo = canUndo,
                isAIEditorPresented = panelKind == PanelKind.EDITOR,
                isSettingsPresented = panelKind == PanelKind.SETTINGS
            )
        )
    }

    private class ImeTextDocumentProxy(
        private val service: KoAutocorrectImeService
    ) : TextDocumentProxy {
        override val inputTraits: InputTraits
            get() = service.currentInputTraits

        override fun getTextBeforeCursor(maxChars: Int): String? {
            val connection = service.currentInputConnection ?: return null
            return connection.getTextBeforeCursor(maxChars, 0)?.toString()
        }

        override fun deleteSurroundingText(beforeLength: Int) {
            if (beforeLength <= 0) return
            service.currentInputConnection?.deleteSurroundingText(beforeLength, 0)
        }

        override fun insertText(text: String) {
            service.currentInputConnection?.commitText(text, 1)
        }

        override fun replaceTrailing(deleteCount: Int, text: String) {
            val connection = service.currentInputConnection ?: return
            connection.beginBatchEdit()
            try {
                if (deleteCount > 0) {
                    connection.deleteSurroundingText(deleteCount, 0)
                }
                if (text.isNotEmpty()) {
                    connection.commitText(text, 1)
                }
            } finally {
                connection.endBatchEdit()
            }
        }
    }

    companion object {
    }
}
