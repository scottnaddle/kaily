package com.scott.koautocorrectkeyboard.ime

import android.content.Context
import android.graphics.Color
import android.graphics.Rect
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Handler
import android.os.Looper
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.TouchDelegate
import android.view.View
import android.view.ViewGroup
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.view.ViewCompat
import com.scott.koautocorrectkeyboard.R
import com.scott.koautocorrectkeyboard.core.AutoAssistMode
import com.scott.koautocorrectkeyboard.core.AutoTranslateStatus
import com.scott.koautocorrectkeyboard.core.CoordinatorStatus
import com.scott.koautocorrectkeyboard.core.DotColor
import com.scott.koautocorrectkeyboard.core.StatusPresentation
import com.scott.koautocorrectkeyboard.core.TopBarAIShortTap
import com.scott.koautocorrectkeyboard.core.TopBarMiddleSlot
import com.scott.koautocorrectkeyboard.core.TopBarPresentation
import com.scott.koautocorrectkeyboard.core.TranslationLanguage

data class TopBarState(
    val mode: AutoAssistMode,
    val language: TranslationLanguage,
    val isFullAccessEnabled: Boolean = true,
    val coordinatorStatus: CoordinatorStatus = CoordinatorStatus.Idle,
    val translateStatus: AutoTranslateStatus = AutoTranslateStatus.Idle,
    val canUndo: Boolean = false,
    val isAIEditorPresented: Boolean = false,
    val isSettingsPresented: Boolean = false
)

class TopBarView(
    context: Context,
    private val isLandscape: Boolean
) : LinearLayout(context) {
    var onCycleMode: (() -> Unit)? = null
    var onUndo: (() -> Unit)? = null
    var onCorrect: (() -> Unit)? = null
    var onToggleAIEditor: (() -> Unit)? = null
    var onToggleSettings: (() -> Unit)? = null

    private val capsuleHeight: Int = dp(if (isLandscape) 28 else 30)
    private val chromeBaseSp: Float = if (isLandscape) 13f else 14f

    private lateinit var modeBadge: LinearLayout
    private lateinit var badgeLabel: TextView
    private lateinit var badgeDot: View
    private lateinit var badgeDotDrawable: GradientDrawable
    private lateinit var badgeDrawable: GradientDrawable
    private lateinit var middleSlotContainer: FrameLayout
    private lateinit var aiPill: AIPillView
    private lateinit var settingsButton: TopBarSettingsButton

    private var lastBadgeFillColor: Int? = null
    private var lastBadgeDotColor: DotColor? = null
    private var lastBadgeLabel: String? = null
    private var lastBadgeTextColor: Int? = null
    private var hasRenderedBadge = false

    private var renderedSlot: TopBarMiddleSlot? = null
    private var middleChild: View? = null
    private var hasRenderedMiddle = false
    private var lastState: TopBarState? = null
    private var lastStatus: StatusPresentation? = null

    init {
        orientation = HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        setPadding(dp(8), 0, dp(10), 0)
        setBackgroundColor(KeyboardPalette.topBarBackground)
        clipChildren = true

        buildModeBadge()
        buildMiddleSlot()
        buildAIPill()
        buildSettingsButton()
    }

    private fun dp(value: Int): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP,
        value.toFloat(),
        resources.displayMetrics
    ).toInt()

    private fun capsuleDrawable(color: Int): GradientDrawable {
        return GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dp(999).toFloat()
            setColor(color)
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

    private fun dotBaseColor(dot: DotColor): Int = when (dot) {
        DotColor.GRAY -> 0xFF8E8E93.toInt()
        DotColor.BLUE -> 0xFF2563EB.toInt()
        DotColor.GREEN -> KeyboardPalette.green
        DotColor.ORANGE -> KeyboardPalette.orange
        DotColor.RED -> KeyboardPalette.red
        DotColor.ACCENT -> KeyboardPalette.accent
        DotColor.MUTED -> 0xFF9CA3AF.toInt()
    }

    private fun semiboldTypeface(): Typeface =
        Typeface.create("sans-serif-medium", Typeface.NORMAL)

    private fun buildModeBadge() {
        modeBadge = LinearLayout(context).apply {
            orientation = HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(7), 0, dp(7), 0)
            isClickable = true
            isFocusable = true
            importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_YES
            badgeDrawable = capsuleDrawable(Color.TRANSPARENT)
            background = badgeDrawable
            setOnClickListener {
                performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                onCycleMode?.invoke()
            }
            ChromeMotion.applyPress(this)
        }
        badgeDotDrawable = ovalDrawable(dotBaseColor(DotColor.MUTED))
        badgeDot = View(context).apply {
            background = badgeDotDrawable
            importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
        }
        modeBadge.addView(
            badgeDot,
            LayoutParams(dp(6), dp(6)).apply { rightMargin = dp(4) }
        )
        badgeLabel = TextView(context).apply {
            gravity = Gravity.CENTER_VERTICAL
            setTextColor(KeyboardPalette.secondaryText)
            ChromeMotion.applyCappedTextSize(this, chromeBaseSp, autoShrink = true)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            includeFontPadding = false
            typeface = semiboldTypeface()
            importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
        }
        modeBadge.addView(
            badgeLabel,
            LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT)
        )
        addView(
            modeBadge,
            LayoutParams(LayoutParams.WRAP_CONTENT, capsuleHeight).apply {
                gravity = Gravity.CENTER_VERTICAL
            }
        )
    }

    private fun buildMiddleSlot() {
        middleSlotContainer = FrameLayout(context).apply {
            minimumWidth = 0
            clipChildren = false
            clipToPadding = false
        }
        addView(
            middleSlotContainer,
            LayoutParams(0, LayoutParams.MATCH_PARENT, 1f).apply {
                leftMargin = dp(6)
                gravity = Gravity.CENTER_VERTICAL
            }
        )
    }

    private fun buildAIPill() {
        aiPill = AIPillView(context, isLandscape).apply {
            onShortTap = { handleAIShortTap() }
            onLongPress = { onToggleAIEditor?.invoke() }
        }
        addView(
            aiPill,
            LayoutParams(LayoutParams.WRAP_CONTENT, capsuleHeight).apply {
                leftMargin = dp(6)
                gravity = Gravity.CENTER_VERTICAL
            }
        )
    }

    private fun buildSettingsButton() {
        settingsButton = TopBarSettingsButton(context).apply {
            isLandscape = this@TopBarView.isLandscape
            onTap = { onToggleSettings?.invoke() }
        }
        addView(
            settingsButton,
            LayoutParams(
                dp(if (isLandscape) 40 else 48),
                dp(if (isLandscape) 36 else 44)
            ).apply {
                leftMargin = dp(6)
                gravity = Gravity.CENTER_VERTICAL
            }
        )
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        super.onLayout(changed, l, t, r, b)
        val button = settingsButton
        val left = (button.left - dp(4)).coerceAtLeast(0)
        val rect = Rect(left, 0, width, height)
        if (rect.width() > 0 && rect.height() > 0) {
            touchDelegate = TouchDelegate(rect, button)
        }
    }

    fun render(state: TopBarState) {
        val status = TopBarPresentation.status(
            mode = state.mode,
            coordinatorStatus = state.coordinatorStatus,
            translateStatus = state.translateStatus,
            isFullAccessEnabled = state.isFullAccessEnabled
        )
        lastState = state
        lastStatus = status
        val busy = state.coordinatorStatus is CoordinatorStatus.Waiting ||
            state.coordinatorStatus is CoordinatorStatus.Correcting ||
            state.translateStatus is AutoTranslateStatus.Translating
        val badgeDot = TopBarPresentation.modeBadgeDot(
            mode = state.mode,
            status = status,
            coordinatorStatus = state.coordinatorStatus,
            translateStatus = state.translateStatus
        )
        updateModeBadge(state, badgeDot, busy)
        updateMiddleSlot(state, status)
        val highlighted = state.isAIEditorPresented || busy
        val looksDisabled = status.isUnavailable && !state.isAIEditorPresented && !busy
        aiPill.updateVisual(highlighted, looksDisabled)
        val aiState = if (state.isAIEditorPresented) "편집기 열림" else "편집기 닫힘"
        ViewCompat.setStateDescription(aiPill, aiState)
        aiPill.contentDescription = "AI"
        settingsButton.isSettingsPresented = state.isSettingsPresented
    }

    private fun updateModeBadge(state: TopBarState, dotColor: DotColor, busy: Boolean) {
        val base = dotBaseColor(dotColor)
        if (lastBadgeDotColor != dotColor) {
            badgeDotDrawable.setColor(base)
            lastBadgeDotColor = dotColor
        }
        if (busy) ChromeMotion.startPulse(badgeDot) else ChromeMotion.stopPulse(badgeDot)

        val fillAlpha = if (state.mode == AutoAssistMode.OFF) 0.08f else 0.14f
        val fill = withAlpha(base, fillAlpha)
        val previousFill = lastBadgeFillColor
        if (previousFill == null) {
            badgeDrawable.setColor(fill)
        } else if (previousFill != fill) {
            if (hasRenderedBadge) {
                ChromeMotion.crossfadeColor(badgeDrawable, previousFill, fill)
            } else {
                badgeDrawable.setColor(fill)
            }
        }
        lastBadgeFillColor = fill

        val label = state.mode.compactToolbarLabel(state.language)
        if (lastBadgeLabel != label) {
            badgeLabel.text = label
            lastBadgeLabel = label
        }
        val textColor = when (state.mode) {
            AutoAssistMode.CORRECT -> withAlpha(KeyboardPalette.green, 0.95f)
            AutoAssistMode.TRANSLATE -> KeyboardPalette.accent
            AutoAssistMode.OFF -> KeyboardPalette.secondaryText
        }
        if (lastBadgeTextColor != textColor) {
            badgeLabel.setTextColor(textColor)
            lastBadgeTextColor = textColor
        }
        val description = if (state.mode == AutoAssistMode.TRANSLATE) {
            "${state.mode.accessibilityLabel}, ${state.language.displayName}"
        } else {
            state.mode.accessibilityLabel
        }
        modeBadge.contentDescription = description
        ViewCompat.setStateDescription(modeBadge, "탭하여 자동 교정, 자동 번역, 끔을 전환")
        hasRenderedBadge = true
    }

    private fun translatedMiddleStatus(state: TopBarState): String? {
        if (!state.canUndo) return null
        val translate = state.translateStatus
        if (translate is AutoTranslateStatus.Translated) {
            return TopBarPresentation.translatedStatus(translate.language)
        }
        return null
    }

    private fun updateMiddleSlot(state: TopBarState, status: StatusPresentation) {
        val slot = TopBarPresentation.middleSlot(
            canUndo = state.canUndo,
            isTranslating = state.translateStatus is AutoTranslateStatus.Translating,
            translatedStatus = translatedMiddleStatus(state),
            statusPreview = status.preview
        )
        val previous = renderedSlot
        if (slot == previous) {
            updateExistingMiddle(slot, state, status)
            return
        }
        val old = middleChild
        val previousWasUndo = previous is TopBarMiddleSlot.Undo ||
            previous is TopBarMiddleSlot.TranslatedUndo
        renderedSlot = slot
        if (old != null) {
            stopMiddlePulses(old)
            old.isClickable = false
            old.isEnabled = false
            if (hasRenderedMiddle && previousWasUndo) {
                ChromeMotion.undoExit(old) {
                    if (old.parent === middleSlotContainer) middleSlotContainer.removeView(old)
                }
            } else {
                middleSlotContainer.removeView(old)
            }
        }
        val built = buildMiddleView(slot, state, status)
        middleChild = built
        if (built != null) {
            val params = if (slot is TopBarMiddleSlot.Undo) {
                FrameLayout.LayoutParams(
                    LayoutParams.WRAP_CONTENT,
                    capsuleHeight,
                    Gravity.START or Gravity.CENTER_VERTICAL
                )
            } else {
                FrameLayout.LayoutParams(
                    LayoutParams.MATCH_PARENT,
                    LayoutParams.WRAP_CONTENT,
                    Gravity.START or Gravity.CENTER_VERTICAL
                )
            }
            middleSlotContainer.addView(built, params)
            val animateEnter = hasRenderedMiddle &&
                (slot is TopBarMiddleSlot.Undo || slot is TopBarMiddleSlot.TranslatedUndo)
            if (animateEnter) ChromeMotion.undoEnter(built)
        }
        hasRenderedMiddle = true
    }

    private fun updateExistingMiddle(
        slot: TopBarMiddleSlot,
        state: TopBarState,
        status: StatusPresentation
    ) {
        val child = middleChild ?: return
        when (slot) {
            is TopBarMiddleSlot.Undo -> updateUndoPillEnabled(child, state)
            is TopBarMiddleSlot.TranslatedUndo -> {
                val statusText = child.findViewWithTag<TextView>(TAG_MIDDLE_STATUS)
                statusText?.text = slot.status
                val pill = child.findViewWithTag<TextView>(TAG_UNDO_PILL)
                if (pill != null) updateUndoPillEnabled(pill, state)
            }
            is TopBarMiddleSlot.Translating -> {
                val tv = child as? TextView
                if (tv != null) {
                    tv.text = slot.label
                    tv.alpha = 0.85f
                    ChromeMotion.startPulse(tv)
                }
            }
            is TopBarMiddleSlot.Status -> {
                val tv = child as? TextView
                if (tv != null) {
                    ChromeMotion.stopPulse(tv)
                    tv.text = slot.text
                    tv.alpha = if (status.dimmed) 0.65f else 1f
                }
            }
            is TopBarMiddleSlot.Empty -> Unit
        }
    }

    private fun updateUndoPillEnabled(view: View, state: TopBarState) {
        val enabled = !state.isAIEditorPresented
        view.isEnabled = enabled
        view.isClickable = enabled
        view.alpha = if (enabled) 1f else 0.45f
    }

    private fun buildUndoPill(state: TopBarState): TextView {
        val pill = TextView(context).apply {
            text = "↩ 원문"
            gravity = Gravity.CENTER
            typeface = semiboldTypeface()
            setTextColor(KeyboardPalette.accent)
            background = capsuleDrawable(withAlpha(KeyboardPalette.accent, 0.12f))
            setPadding(dp(8), 0, dp(8), 0)
            maxLines = 1
            includeFontPadding = false
            ChromeMotion.applyCappedTextSize(this, chromeBaseSp, autoShrink = true)
            contentDescription = "원문 되돌리기"
            tag = TAG_UNDO_PILL
            isFocusable = true
            setOnClickListener {
                performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                onUndo?.invoke()
            }
            ChromeMotion.applyPress(this)
        }
        updateUndoPillEnabled(pill, state)
        return pill
    }

    private fun buildMiddleView(
        slot: TopBarMiddleSlot,
        state: TopBarState,
        status: StatusPresentation
    ): View? {
        return when (slot) {
            is TopBarMiddleSlot.Undo -> buildUndoPill(state)
            is TopBarMiddleSlot.TranslatedUndo -> {
                val row = LinearLayout(context).apply {
                    orientation = HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                }
                val statusText = TextView(context).apply {
                    text = slot.status
                    setTextColor(KeyboardPalette.secondaryText)
                    setSingleLine(true)
                    ellipsize = TextUtils.TruncateAt.END
                    includeFontPadding = false
                    typeface = semiboldTypeface()
                    tag = TAG_MIDDLE_STATUS
                    ChromeMotion.applyCappedTextSize(this, chromeBaseSp, autoShrink = true)
                }
                row.addView(
                    statusText,
                    LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f).apply {
                        gravity = Gravity.CENTER_VERTICAL
                    }
                )
                val pill = buildUndoPill(state)
                row.addView(
                    pill,
                    LayoutParams(LayoutParams.WRAP_CONTENT, capsuleHeight).apply {
                        leftMargin = dp(6)
                    }
                )
                row
            }
            is TopBarMiddleSlot.Translating -> {
                TextView(context).apply {
                    text = slot.label
                    setTextColor(KeyboardPalette.secondaryText)
                    setSingleLine(true)
                    ellipsize = TextUtils.TruncateAt.END
                    includeFontPadding = false
                    typeface = semiboldTypeface()
                    ChromeMotion.applyCappedTextSize(this, chromeBaseSp, autoShrink = true)
                    alpha = 0.85f
                    ChromeMotion.startPulse(this)
                }
            }
            is TopBarMiddleSlot.Status -> {
                TextView(context).apply {
                    text = slot.text
                    setTextColor(KeyboardPalette.secondaryText)
                    setSingleLine(true)
                    ellipsize = TextUtils.TruncateAt.END
                    includeFontPadding = false
                    ChromeMotion.applyCappedTextSize(this, chromeBaseSp, autoShrink = true)
                    alpha = if (status.dimmed) 0.65f else 1f
                }
            }
            is TopBarMiddleSlot.Empty -> null
        }
    }

    private fun stopMiddlePulses(view: View) {
        if (view is TextView) ChromeMotion.stopPulse(view)
        if (view is ViewGroup) {
            for (i in 0 until view.childCount) stopMiddlePulses(view.getChildAt(i))
        }
    }

    private fun handleAIShortTap() {
        val state = lastState ?: return
        val status = lastStatus ?: return
        val isCorrecting = state.coordinatorStatus is CoordinatorStatus.Waiting ||
            state.coordinatorStatus is CoordinatorStatus.Correcting
        val action = TopBarPresentation.aiShortTap(
            isAIEditorPresented = state.isAIEditorPresented,
            isUnavailable = status.isUnavailable,
            isCorrecting = isCorrecting,
            autoAssistMode = state.mode,
            isTranslating = state.translateStatus is AutoTranslateStatus.Translating
        )
        when (action) {
            TopBarAIShortTap.CLOSE_EDITOR, TopBarAIShortTap.OPEN_EDITOR ->
                onToggleAIEditor?.invoke()
            TopBarAIShortTap.CORRECT, TopBarAIShortTap.TRANSLATE ->
                onCorrect?.invoke()
            TopBarAIShortTap.NONE -> Unit
        }
    }

    private fun aiAccessibilityHint(state: TopBarState, status: StatusPresentation): String {
        if (state.isAIEditorPresented) return "탭하여 키보드로 돌아가기"
        if (status.isUnavailable) return "탭하거나 길게 눌러 AI 편집기 열기"
        if (state.mode == AutoAssistMode.TRANSLATE) {
            return "탭하여 바로 번역, 길게 눌러 AI 편집기 열기"
        }
        return "탭하여 바로 교정, 길게 눌러 AI 편집기 열기"
    }

    private inner class AIPillView(
        context: Context,
        private val landscape: Boolean
    ) : TextView(context) {
        var onShortTap: (() -> Unit)? = null
        var onLongPress: (() -> Unit)? = null

        private val handler = Handler(Looper.getMainLooper())
        private val slopPx = 16f * resources.displayMetrics.density
        private var tracking = false
        private var didLongPress = false
        private var highlighted = false
        private var looksDisabled = false
        private val pillDrawable: GradientDrawable = capsuleDrawable(Color.TRANSPARENT)
        private val longPressRunnable = Runnable {
            if (tracking) {
                didLongPress = true
                onLongPress?.invoke()
            }
        }

        init {
            text = "✨ AI"
            gravity = Gravity.CENTER
            typeface = semiboldTypeface()
            maxLines = 1
            includeFontPadding = false
            setPadding(dp(7), 0, dp(7), 0)
            background = pillDrawable
            isClickable = true
            isFocusable = true
            importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_YES
            ChromeMotion.applyCappedTextSize(this, chromeBaseSp, autoShrink = true)
            updateVisual(false, false)
        }

        private fun restAlpha(): Float = if (looksDisabled) 0.7f else 1f

        fun updateVisual(highlighted: Boolean, looksDisabled: Boolean) {
            this.highlighted = highlighted
            this.looksDisabled = looksDisabled
            when {
                highlighted -> {
                    pillDrawable.setColor(KeyboardPalette.accent)
                    setTextColor(Color.WHITE)
                }
                looksDisabled -> {
                    pillDrawable.setColor(withAlpha(KeyboardPalette.secondaryText, 0.08f))
                    setTextColor(withAlpha(KeyboardPalette.secondaryText, 0.55f))
                }
                else -> {
                    pillDrawable.setColor(withAlpha(KeyboardPalette.accent, 0.12f))
                    setTextColor(KeyboardPalette.accent)
                }
            }
            alpha = restAlpha()
        }

        private fun insideForgivingBounds(x: Float, y: Float): Boolean {
            return x >= -slopPx && x <= width + slopPx && y >= -slopPx && y <= height + slopPx
        }

        override fun performClick(): Boolean {
            super.performClick()
            onShortTap?.invoke()
            return true
        }

        override fun onTouchEvent(event: MotionEvent): Boolean {
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    tracking = true
                    didLongPress = false
                    ChromeMotion.setPressState(this, true, restAlpha = restAlpha())
                    handler.postDelayed(longPressRunnable, 350)
                    return true
                }
                MotionEvent.ACTION_MOVE -> {
                    if (tracking) {
                        val inside = insideForgivingBounds(event.x, event.y)
                        if (!inside) handler.removeCallbacks(longPressRunnable)
                        ChromeMotion.setPressState(this, inside, restAlpha = restAlpha())
                    }
                    return true
                }
                MotionEvent.ACTION_UP -> {
                    if (tracking) {
                        tracking = false
                        handler.removeCallbacks(longPressRunnable)
                        val inside = insideForgivingBounds(event.x, event.y)
                        ChromeMotion.setPressState(this, false, restAlpha = restAlpha())
                        if (didLongPress) {
                            didLongPress = false
                        } else if (inside) {
                            performClick()
                        }
                    }
                    return true
                }
                MotionEvent.ACTION_CANCEL -> {
                    tracking = false
                    didLongPress = false
                    handler.removeCallbacks(longPressRunnable)
                    ChromeMotion.setPressState(this, false, restAlpha = restAlpha())
                    return true
                }
            }
            return super.onTouchEvent(event)
        }

        override fun onInitializeAccessibilityNodeInfo(info: AccessibilityNodeInfo) {
            super.onInitializeAccessibilityNodeInfo(info)
            info.addAction(
                AccessibilityNodeInfo.AccessibilityAction(
                    R.id.accessibility_action_ai_editor,
                    "AI 편집기"
                )
            )
            info.isClickable = true
            val state = lastState
            val status = lastStatus
            if (state != null && status != null) {
                info.contentDescription = "AI"
                info.hintText = aiAccessibilityHint(state, status)
            }
        }

        override fun performAccessibilityAction(action: Int, arguments: android.os.Bundle?): Boolean {
            if (action == R.id.accessibility_action_ai_editor) {
                onLongPress?.invoke()
                return true
            }
            return super.performAccessibilityAction(action, arguments)
        }

        override fun onDetachedFromWindow() {
            handler.removeCallbacks(longPressRunnable)
            super.onDetachedFromWindow()
        }
    }

    companion object {
        private const val TAG_UNDO_PILL = "topbar_undo_pill"
        private const val TAG_MIDDLE_STATUS = "topbar_middle_status"
    }
}
