package com.scott.koautocorrectkeyboard.ime

import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.annotation.VisibleForTesting
import com.scott.koautocorrectkeyboard.core.AutoAssistMode
import com.scott.koautocorrectkeyboard.core.CorrectionProvider
import com.scott.koautocorrectkeyboard.core.KeyboardSettingsPresentation
import com.scott.koautocorrectkeyboard.core.ManagedUsageSnapshot
import com.scott.koautocorrectkeyboard.core.TranslationLanguage

data class KeyboardSettingsState(
    val mode: AutoAssistMode,
    val language: TranslationLanguage,
    val selectedProvider: CorrectionProvider,
    val keyStatuses: Map<CorrectionProvider, String> = emptyMap(),
    val managedSnapshot: ManagedUsageSnapshot? = null,
    val settingsMessage: String? = null,
    val isFullAccessEnabled: Boolean = true,
    val nowMillis: Long = System.currentTimeMillis()
)

class KeyboardSettingsPanelView(context: Context) : ScrollView(context) {
    var onSelectAutoAssistMode: ((AutoAssistMode) -> Unit)? = null
    var onSelectLanguage: ((TranslationLanguage) -> Unit)? = null
    var onSelectProvider: ((CorrectionProvider) -> Unit)? = null
    var onPaste: ((CorrectionProvider) -> Unit)? = null
    var onDelete: (() -> Unit)? = null
    var onClose: (() -> Unit)? = null
    var onOpenAppSettings: (() -> Unit)? = null

    var isLandscape: Boolean = false
        set(value) {
            if (field == value) return
            field = value
            rebuild()
            currentState?.let { render(it, force = true) }
        }

    private var currentState: KeyboardSettingsState? = null
    private var hasRendered = false
    private var lastLanguageShown: Boolean? = null

    private lateinit var content: LinearLayout
    @VisibleForTesting
    internal val autoModeChips = linkedMapOf<AutoAssistMode, TextView>()
    private val autoModeDrawables = linkedMapOf<AutoAssistMode, GradientDrawable>()
    private lateinit var languageRow: HorizontalScrollView
    private val languageChips = linkedMapOf<TranslationLanguage, TextView>()
    private val languageChipDrawables = linkedMapOf<TranslationLanguage, GradientDrawable>()
    private val engineChips = linkedMapOf<CorrectionProvider, EngineChip>()
    private lateinit var cardDot: View
    private lateinit var statusContainer: FrameLayout
    private lateinit var managedStatusText: TextView
    private lateinit var managedNoticeText: TextView
    private lateinit var standardStatusRow: LinearLayout
    private lateinit var standardTitleText: TextView
    private lateinit var standardValueText: TextView
    private lateinit var pasteButton: TextView
    private lateinit var deleteButton: TextView
    private lateinit var feedbackLine: TextView

    private data class EngineChip(
        val container: LinearLayout,
        val label: TextView,
        val dot: View,
        val dotDrawable: GradientDrawable,
        val background: GradientDrawable
    )

    init {
        isVerticalScrollBarEnabled = false
        overScrollMode = OVER_SCROLL_IF_CONTENT_SCROLLS
        isFillViewport = false
        setBackgroundColor(KeyboardPalette.panelBackground)
        rebuild()
    }

    private fun dp(value: Int): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP,
        value.toFloat(),
        resources.displayMetrics
    ).toInt()

    private fun roundedDrawable(color: Int, radiusDp: Int): GradientDrawable {
        return GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            setColor(color)
            cornerRadius = dp(radiusDp).toFloat()
        }
    }

    private fun capsuleDrawable(color: Int): GradientDrawable {
        return GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            setColor(color)
            cornerRadius = dp(999).toFloat()
        }
    }

    private fun ovalDrawable(color: Int): GradientDrawable {
        return GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(color)
        }
    }

    private fun withAlpha(color: Int, alpha: Float): Int {
        return Color.argb(
            (alpha * 255f).toInt().coerceIn(0, 255),
            Color.red(color),
            Color.green(color),
            Color.blue(color)
        )
    }

    private fun semibold(): Typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
    private fun medium(): Typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)

    private fun addSpaced(view: View, topMarginDp: Int) {
        content.addView(
            view,
            LinearLayout.LayoutParams(
                LayoutParams.MATCH_PARENT,
                LayoutParams.WRAP_CONTENT
            ).apply { topMargin = dp(topMarginDp) }
        )
    }

    private fun rebuild() {
        removeAllViews()
        autoModeChips.clear()
        autoModeDrawables.clear()
        languageChips.clear()
        languageChipDrawables.clear()
        engineChips.clear()
        hasRendered = false
        lastLanguageShown = null

        content = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(
                dp(10),
                dp(if (isLandscape) 2 else 5),
                dp(10),
                dp(if (isLandscape) 3 else 6)
            )
        }
        addView(
            content,
            LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT)
        )

        val itemSpacing = if (isLandscape) 3 else 7
        val sectionSpacing = if (isLandscape) 2 else 4

        addSpaced(buildHeader(), 0)
        addSpaced(buildSectionLabel("자동 모드"), itemSpacing)
        addSpaced(buildAutoModeSegment(), sectionSpacing)
        languageRow = buildLanguageRow()
        addSpaced(languageRow, sectionSpacing)
        addSpaced(buildSectionLabel("AI 엔진"), itemSpacing)
        addSpaced(buildEngineSegment(), sectionSpacing)
        addSpaced(buildSelectedEngineCard(), itemSpacing)
        managedNoticeText = TextView(context).apply {
            text = KeyboardSettingsPresentation.MANAGED_SUBSCRIPTION_NOTICE
            setTextColor(KeyboardPalette.secondaryText)
            ChromeMotion.applyCappedTextSize(this, 11f)
            maxLines = 2
            includeFontPadding = false
            visibility = GONE
        }
        addSpaced(managedNoticeText, sectionSpacing)
        feedbackLine = TextView(context).apply {
            setTextColor(KeyboardPalette.accent)
            ChromeMotion.applyCappedTextSize(this, 11f)
            maxLines = 2
            includeFontPadding = false
            visibility = GONE
        }
        addSpaced(feedbackLine, sectionSpacing)
    }

    private fun buildHeader(): View {
        val row = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val title = TextView(context).apply {
            text = "⚙ AI 설정"
            setTextColor(KeyboardPalette.keyText)
            typeface = semibold()
            ChromeMotion.applyCappedTextSize(
                this,
                if (isLandscape) 13f else 14f,
                autoShrink = true,
                minAutoScale = 0.8f
            )
            includeFontPadding = false
        }
        row.addView(
            title,
            LinearLayout.LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f).apply {
                gravity = Gravity.CENTER_VERTICAL
            }
        )

        val appSettings = TextView(context).apply {
            text = "앱 설정"
            gravity = Gravity.CENTER
            setTextColor(KeyboardPalette.secondaryText)
            typeface = semibold()
            background = capsuleDrawable(0x14000000)
            setPadding(dp(8), 0, dp(8), 0)
            ChromeMotion.applyCappedTextSize(this, 11f)
            contentDescription = "앱 설정"
            isClickable = true
            isFocusable = true
            setOnClickListener {
                performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                onOpenAppSettings?.invoke()
            }
            ChromeMotion.applyPress(this)
        }
        row.addView(
            appSettings,
            LinearLayout.LayoutParams(
                LayoutParams.WRAP_CONTENT,
                dp(if (isLandscape) 24 else 26)
            ).apply { leftMargin = dp(8) }
        )

        val done = TextView(context).apply {
            text = "완료"
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            typeface = semibold()
            background = capsuleDrawable(KeyboardPalette.accent)
            setPadding(dp(12), 0, dp(12), 0)
            ChromeMotion.applyCappedTextSize(this, 13f)
            contentDescription = "완료"
            isClickable = true
            isFocusable = true
            setOnClickListener {
                performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                onClose?.invoke()
            }
            ChromeMotion.applyPress(this)
        }
        row.addView(
            done,
            LinearLayout.LayoutParams(
                LayoutParams.WRAP_CONTENT,
                dp(if (isLandscape) 24 else 26)
            ).apply { leftMargin = dp(8) }
        )
        return row
    }

    private fun buildSectionLabel(title: String): TextView {
        return TextView(context).apply {
            text = title
            setTextColor(KeyboardPalette.secondaryText)
            typeface = semibold()
            ChromeMotion.applyCappedTextSize(this, if (isLandscape) 10f else 11f)
            includeFontPadding = false
        }
    }

    private fun buildAutoModeSegment(): View {
        val container = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(3), dp(3), dp(3), dp(3))
            background = roundedDrawable(0x0A000000, 9)
        }
        val height = dp(if (isLandscape) 20 else 24)
        AutoAssistMode.entries.forEachIndexed { index, mode ->
            val defaultTitle =
                KeyboardSettingsPresentation.autoModeSegmentTitle(mode, TranslationLanguage.ENGLISH)
            val chip = TextView(context).apply {
                text = defaultTitle
                contentDescription = defaultTitle
                gravity = Gravity.CENTER
                setTextColor(KeyboardPalette.keyText)
                maxLines = 1
                includeFontPadding = false
                setPadding(dp(2), 0, dp(2), 0)
                ChromeMotion.applyCappedTextSize(
                    this,
                    if (isLandscape) 12f else 13f
                )
                isClickable = true
                isFocusable = true
                background = roundedDrawable(0x0F000000, 7)
                setOnClickListener {
                    performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                    onSelectAutoAssistMode?.invoke(mode)
                }
                ChromeMotion.applyPress(this)
            }
            val drawable = chip.background as GradientDrawable
            autoModeChips[mode] = chip
            autoModeDrawables[mode] = drawable
            val params = LinearLayout.LayoutParams(0, height, 1f)
            if (index > 0) params.leftMargin = dp(2)
            container.addView(chip, params)
        }
        return container
    }

    private fun buildLanguageRow(): HorizontalScrollView {
        val scroller = HorizontalScrollView(context).apply {
            isHorizontalScrollBarEnabled = false
            overScrollMode = OVER_SCROLL_IF_CONTENT_SCROLLS
            clipToPadding = false
            visibility = GONE
        }
        val row = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val height = dp(if (isLandscape) 20 else 24)
        TranslationLanguage.entries.forEachIndexed { index, language ->
            val chip = TextView(context).apply {
                text = KeyboardSettingsPresentation.languageChipTitle(language)
                gravity = Gravity.CENTER
                setTextColor(KeyboardPalette.keyText)
                maxLines = 1
                includeFontPadding = false
                setPadding(dp(8), 0, dp(8), 0)
                ChromeMotion.applyCappedTextSize(this, if (isLandscape) 11f else 12f)
                isClickable = true
                isFocusable = true
                background = capsuleDrawable(0x12000000)
                setOnClickListener {
                    performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                    onSelectLanguage?.invoke(language)
                }
                ChromeMotion.applyPress(this)
            }
            val drawable = chip.background as GradientDrawable
            languageChips[language] = chip
            languageChipDrawables[language] = drawable
            val params = LinearLayout.LayoutParams(LayoutParams.WRAP_CONTENT, height)
            if (index > 0) params.leftMargin = dp(4)
            row.addView(chip, params)
        }
        scroller.addView(
            row,
            FrameLayout.LayoutParams(
                LayoutParams.WRAP_CONTENT,
                LayoutParams.WRAP_CONTENT
            )
        )
        return scroller
    }

    private fun buildEngineSegment(): View {
        val container = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(3), dp(3), dp(3), dp(3))
            background = roundedDrawable(0x0A000000, 9)
        }
        val height = dp(if (isLandscape) 20 else 24)
        CorrectionProvider.entries.forEachIndexed { index, provider ->
            val chipBackground = roundedDrawable(0x0F000000, 7)
            val label = TextView(context).apply {
                text = provider.shortName
                setTextColor(KeyboardPalette.keyText)
                maxLines = 1
                includeFontPadding = false
                ChromeMotion.applyCappedTextSize(
                    this,
                    if (isLandscape) 11f else 12f,
                    autoShrink = true,
                    minAutoScale = 0.65f
                )
            }
            val dotDrawable = ovalDrawable(KeyboardPalette.green)
            val dot = View(context).apply {
                this.background = dotDrawable
                importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
            }
            val chipContainer = LinearLayout(context).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER
                this.background = chipBackground
                isClickable = true
                isFocusable = true
                setOnClickListener {
                    performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                    onSelectProvider?.invoke(provider)
                }
                ChromeMotion.applyPress(this)
            }
            chipContainer.addView(
                label,
                LinearLayout.LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT)
            )
            chipContainer.addView(
                dot,
                LinearLayout.LayoutParams(dp(6), dp(6)).apply {
                    leftMargin = dp(3)
                }
            )
            engineChips[provider] = EngineChip(
                container = chipContainer,
                label = label,
                dot = dot,
                dotDrawable = dotDrawable,
                background = chipBackground
            )
            val params = LinearLayout.LayoutParams(0, height, 1f)
            if (index > 0) params.leftMargin = dp(2)
            container.addView(chipContainer, params)
        }
        return container
    }

    private fun buildSelectedEngineCard(): View {
        val card = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(8), 0, dp(8), 0)
            minimumHeight = dp(if (isLandscape) 24 else 32)
            background = roundedDrawable(0x0F000000, 8)
        }
        val dotDrawable = ovalDrawable(withAlpha(KeyboardPalette.green, 0.9f))
        cardDot = View(context).apply {
            background = dotDrawable
            importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
        }
        card.addView(
            cardDot,
            LinearLayout.LayoutParams(dp(6), dp(6)).apply { rightMargin = dp(6) }
        )

        statusContainer = FrameLayout(context).apply {
            minimumWidth = 0
        }
        card.addView(
            statusContainer,
            LinearLayout.LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f)
        )

        managedStatusText = TextView(context).apply {
            setTextColor(KeyboardPalette.keyText)
            typeface = medium()
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            includeFontPadding = false
            setSingleLine(true)
            ChromeMotion.applyCappedTextSize(
                this,
                if (isLandscape) 11f else 12f,
                autoShrink = true
            )
        }
        statusContainer.addView(
            managedStatusText,
            FrameLayout.LayoutParams(
                LayoutParams.MATCH_PARENT,
                LayoutParams.WRAP_CONTENT,
                Gravity.CENTER_VERTICAL
            )
        )

        standardStatusRow = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        standardTitleText = TextView(context).apply {
            setTextColor(KeyboardPalette.keyText)
            typeface = medium()
            maxLines = 1
            includeFontPadding = false
            ChromeMotion.applyCappedTextSize(this, if (isLandscape) 11f else 12f)
        }
        standardStatusRow.addView(
            standardTitleText,
            LinearLayout.LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT).apply {
                rightMargin = dp(6)
            }
        )
        standardValueText = TextView(context).apply {
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.MIDDLE
            includeFontPadding = false
            setSingleLine(true)
            ChromeMotion.applyCappedTextSize(this, 11f)
        }
        standardStatusRow.addView(
            standardValueText,
            LinearLayout.LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f)
        )
        statusContainer.addView(
            standardStatusRow,
            FrameLayout.LayoutParams(
                LayoutParams.MATCH_PARENT,
                LayoutParams.WRAP_CONTENT,
                Gravity.CENTER_VERTICAL
            )
        )

        pasteButton = buildKeyCardButton("붙여넣기", KeyboardPalette.accent) {
            performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
            onPaste?.invoke(currentState?.selectedProvider ?: CorrectionProvider.GEMINI)
        }
        card.addView(
            pasteButton,
            LinearLayout.LayoutParams(LayoutParams.WRAP_CONTENT, dp(22)).apply {
                leftMargin = dp(6)
            }
        )

        deleteButton = buildKeyCardButton("삭제", KeyboardPalette.red) {
            performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
            onDelete?.invoke()
        }
        card.addView(
            deleteButton,
            LinearLayout.LayoutParams(LayoutParams.WRAP_CONTENT, dp(22)).apply {
                leftMargin = dp(6)
            }
        )
        return card
    }

    private fun buildKeyCardButton(
        label: String,
        color: Int,
        onClick: () -> Unit
    ): TextView {
        return TextView(context).apply {
            text = label
            gravity = Gravity.CENTER
            setTextColor(color)
            typeface = semibold()
            background = capsuleDrawable(withAlpha(color, 0.12f))
            setPadding(dp(8), 0, dp(8), 0)
            maxLines = 1
            setHorizontallyScrolling(false)
            includeFontPadding = false
            minWidth = 0
            minimumWidth = 0
            contentDescription = label
            isClickable = true
            isFocusable = true
            ChromeMotion.applyCappedTextSize(this, 11f)
            setOnClickListener { onClick() }
            ChromeMotion.applyPress(this)
        }
    }

    fun render(state: KeyboardSettingsState, force: Boolean = false) {
        currentState = state
        val initial = force || !hasRendered

        AutoAssistMode.entries.forEach { mode ->
            val chip = autoModeChips[mode] ?: return@forEach
            val selected = state.mode == mode
            val drawable = autoModeDrawables[mode]
            if (drawable != null) {
                drawable.setColor(if (selected) KeyboardPalette.accent else 0x0F000000)
            }
            val title = KeyboardSettingsPresentation.autoModeSegmentTitle(mode, state.language)
            chip.text = title
            chip.contentDescription = title
            chip.setTextColor(if (selected) Color.WHITE else KeyboardPalette.keyText)
            chip.typeface = if (selected) semibold() else Typeface.DEFAULT
        }

        val showLanguage = KeyboardSettingsPresentation.showsLanguageChips(state.mode)
        if (initial) {
            languageRow.visibility = if (showLanguage) VISIBLE else GONE
            languageRow.alpha = 1f
            languageRow.translationY = 0f
            lastLanguageShown = showLanguage
        } else if (lastLanguageShown != showLanguage) {
            if (showLanguage) {
                ChromeMotion.chipRowEnter(languageRow)
            } else {
                ChromeMotion.chipRowExit(languageRow) {}
            }
            lastLanguageShown = showLanguage
        }

        TranslationLanguage.entries.forEach { language ->
            val chip = languageChips[language] ?: return@forEach
            val selected = state.language == language
            languageChipDrawables[language]?.setColor(
                if (selected) KeyboardPalette.accent else 0x12000000
            )
            chip.setTextColor(if (selected) Color.WHITE else KeyboardPalette.keyText)
            chip.typeface = if (selected) semibold() else Typeface.DEFAULT
        }

        CorrectionProvider.entries.forEach { provider ->
            val chip = engineChips[provider] ?: return@forEach
            val selected = state.selectedProvider == provider
            chip.background.setColor(if (selected) KeyboardPalette.accent else 0x0F000000)
            chip.label.setTextColor(if (selected) Color.WHITE else KeyboardPalette.keyText)
            chip.label.typeface = if (selected) semibold() else Typeface.DEFAULT
            val status = state.keyStatuses[provider] ?: KeyboardSettingsPresentation.UNSET_STATUS
            val ready = KeyboardSettingsPresentation.showsReadyIndicator(provider, status)
            chip.dot.visibility = if (ready) VISIBLE else GONE
            chip.dot.alpha = if (selected) 0.95f else 0.85f
            chip.container.contentDescription = "${provider.shortName}, ${if (ready) "준비됨" else "미설정"}"
        }

        val provider = state.selectedProvider
        val status = state.keyStatuses[provider] ?: KeyboardSettingsPresentation.UNSET_STATUS
        val configured = KeyboardSettingsPresentation.isCredentialConfigured(status)
        cardDot.visibility = if (configured) VISIBLE else GONE

        if (provider == CorrectionProvider.MANAGED_PROXY) {
            managedStatusText.visibility = VISIBLE
            managedNoticeText.visibility = VISIBLE
            standardStatusRow.visibility = GONE
            managedStatusText.text = KeyboardSettingsPresentation.managedSubscriptionStatusLine(
                hasToken = configured,
                snapshot = state.managedSnapshot,
                now = state.nowMillis
            )
            managedStatusText.setTextColor(
                if (configured) KeyboardPalette.keyText else KeyboardPalette.orange
            )
        } else {
            managedStatusText.visibility = GONE
            managedNoticeText.visibility = GONE
            standardStatusRow.visibility = VISIBLE
            standardTitleText.text = KeyboardSettingsPresentation.credentialTitle(provider)
            standardValueText.text = KeyboardSettingsPresentation.credentialStatusLabel(status)
            standardValueText.typeface = if (configured) Typeface.MONOSPACE else Typeface.DEFAULT
            standardValueText.setTextColor(
                if (configured) KeyboardPalette.secondaryText else KeyboardPalette.orange
            )
        }

        deleteButton.visibility = if (
            KeyboardSettingsPresentation.showsDeleteButton(provider, status)
        ) {
            VISIBLE
        } else {
            GONE
        }

        val message = state.settingsMessage ?: if (
            !state.isFullAccessEnabled && provider != CorrectionProvider.MANAGED_PROXY
        ) {
            "클립보드 키 저장은 전체 접근 허용이 필요합니다"
        } else {
            null
        }
        if (message.isNullOrEmpty()) {
            feedbackLine.visibility = GONE
            feedbackLine.text = ""
        } else {
            feedbackLine.visibility = VISIBLE
            feedbackLine.text = message
            feedbackLine.setTextColor(
                if (state.settingsMessage != null) KeyboardPalette.accent
                else KeyboardPalette.secondaryText
            )
        }

        hasRendered = true
    }
}
