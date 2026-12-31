package com.scott.koautocorrectkeyboard.ime

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.scott.koautocorrectkeyboard.core.AIEditorModel
import com.scott.koautocorrectkeyboard.core.AIEditorPhase
import com.scott.koautocorrectkeyboard.core.AIEditorTab
import com.scott.koautocorrectkeyboard.core.StylePreset
import com.scott.koautocorrectkeyboard.core.TranslationLanguage

class AIEditorPanelView(
    context: Context,
    private val model: AIEditorModel
) : LinearLayout(context) {
    var isLandscape: Boolean = false
        set(value) {
            if (field == value) return
            field = value
            rebuild()
        }

    var onClose: (() -> Unit)? = null
    var onRetry: (() -> Unit)? = null
    var onApply: (() -> Unit)? = null

    private var copied = false
    private var lastPhase: AIEditorPhase? = null
    private val copyResetRunnable = Runnable {
        copied = false
        rebuild()
    }

    init {
        orientation = VERTICAL
        setBackgroundColor(KeyboardPalette.panelBackground)
        rebuild()
    }

    fun refresh() {
        val phase = model.phase
        if (phase != lastPhase) {
            lastPhase = phase
            removeCallbacks(copyResetRunnable)
            copied = false
        }
        rebuild()
    }

    override fun onDetachedFromWindow() {
        removeCallbacks(copyResetRunnable)
        super.onDetachedFromWindow()
    }

    private fun dp(value: Int): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP,
        value.toFloat(),
        resources.displayMetrics
    ).toInt()

    private fun cappedTextSize(baseSp: Float) =
        ChromeMotion.cappedSpPx(context, baseSp)

    private fun capsule(fill: Int, radiusPx: Int = -1, stroke: Int? = null): GradientDrawable {
        return GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            setColor(fill)
            cornerRadius = if (radiusPx >= 0) radiusPx.toFloat() else dp(999).toFloat()
            stroke?.let {
                setStroke(dp(1), it)
            }
        }
    }

    private fun rounded(fill: Int, radiusDp: Int): GradientDrawable {
        return GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            setColor(fill)
            cornerRadius = dp(radiusDp).toFloat()
        }
    }

    private fun rebuild() {
        removeAllViews()
        setPadding(dp(8), dp(if (isLandscape) 1 else 2), dp(8), dp(if (isLandscape) 1 else 2))

        addView(
            buildTopRow(),
            LayoutParams(LayoutParams.MATCH_PARENT, dp(if (isLandscape) 32 else 36))
        )
        addView(
            buildControlStrip(),
            LayoutParams(LayoutParams.MATCH_PARENT, dp(if (isLandscape) 30 else 34))
        )
        addView(
            buildPreviewArea(),
            LayoutParams(LayoutParams.MATCH_PARENT, 0, 1f)
        )
        addView(
            buildBottomBar(),
            LayoutParams(LayoutParams.MATCH_PARENT, dp(if (isLandscape) 36 else 40))
        )
    }

    private fun buildTopRow(): View {
        val row = LinearLayout(context).apply {
            orientation = HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }

        val closeButton = circularButton("⌨︎", "키보드로 돌아가기") {
            onClose?.invoke()
        }
        row.addView(
            closeButton,
            LayoutParams(dp(if (isLandscape) 32 else 36), dp(if (isLandscape) 32 else 36))
        )

        val pill = LinearLayout(context).apply {
            orientation = HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(dp(2), dp(2), dp(2), dp(2))
            background = capsule(0x12000000)
        }
        AIEditorTab.entries.forEach { tab ->
            val selected = model.tab == tab
            val tabView = TextView(context).apply {
                text = "${tab.iconGlyph} ${tab.displayName}"
                ChromeMotion.applyCappedTextSize(this, if (isLandscape) 11f else 12f, autoShrink = true, minAutoScale = 0.75f)
                typeface = Typeface.DEFAULT_BOLD
                setTextColor(if (selected) Color.WHITE else KeyboardPalette.keyText)
                gravity = Gravity.CENTER
                maxLines = 1
                ellipsize = TextUtils.TruncateAt.END
                setPadding(dp(if (isLandscape) 7 else 9), 0, dp(if (isLandscape) 7 else 9), 0)
                background = if (selected) {
                    capsule(KeyboardPalette.accent)
                } else {
                    capsule(Color.TRANSPARENT)
                }
                isClickable = true
                isFocusable = false
                isSelected = selected
                setOnClickListener { model.tab = tab }
            }
            pill.addView(
                tabView,
                LayoutParams(LayoutParams.WRAP_CONTENT, dp(if (isLandscape) 24 else 26)).apply {
                    setMargins(dp(1), 0, dp(1), 0)
                }
            )
        }
        row.addView(
            pill,
            LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f).apply {
                gravity = Gravity.CENTER
            }
        )

        val retry = circularButton("↻", "다시 시도") {
            onRetry?.invoke()
        }
        row.addView(
            retry,
            LayoutParams(dp(if (isLandscape) 32 else 36), dp(if (isLandscape) 32 else 36))
        )
        return row
    }

    private fun circularButton(
        glyph: String,
        contentDescription: String,
        onClick: () -> Unit
    ): View {
        val circleSize = dp(if (isLandscape) 28 else 30)
        val tapSize = dp(if (isLandscape) 32 else 36)
        val circle = TextView(context).apply {
            text = glyph
            this.contentDescription = contentDescription
            gravity = Gravity.CENTER
            setTextColor(KeyboardPalette.keyText)
            setTextSize(TypedValue.COMPLEX_UNIT_PX, cappedTextSize(if (isLandscape) 12f else 13f))
            background = capsule(0x14000000, circleSize / 2, 0x14000000)
            isClickable = true
            isFocusable = false
            setOnClickListener { onClick() }
        }
        return FrameLayout(context).apply {
            this.contentDescription = contentDescription
            layoutParams = LayoutParams(tapSize, tapSize)
            setOnClickListener { onClick() }
            addView(
                circle,
                FrameLayout.LayoutParams(circleSize, circleSize).apply {
                    gravity = Gravity.CENTER
                }
            )
        }
    }

    private fun buildControlStrip(): View {
        val row = LinearLayout(context).apply {
            orientation = HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }

        if (model.tab == AIEditorTab.CORRECT) {
            row.addView(View(context), LayoutParams(0, 1, 1f))
        } else {
            val scroller = HorizontalScrollView(context).apply {
                isHorizontalScrollBarEnabled = false
            }
            val chips = LinearLayout(context).apply {
                orientation = HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
            }
            when (model.tab) {
                AIEditorTab.STYLE -> StylePreset.entries.forEach { preset ->
                    chips.addView(
                        chip(
                            emoji = preset.emoji,
                            title = preset.displayName,
                            selected = model.style == preset
                        ) { model.style = preset }
                    )
                }
                AIEditorTab.TRANSLATE -> TranslationLanguage.entries.forEach { language ->
                    chips.addView(
                        chip(
                            emoji = language.flag,
                            title = language.displayName,
                            selected = model.language == language
                        ) { model.language = language }
                    )
                }
                AIEditorTab.CORRECT -> Unit
            }
            scroller.addView(
                chips,
                FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT
                )
            )
            row.addView(
                scroller,
                LayoutParams(0, LayoutParams.MATCH_PARENT, 1f)
            )
        }

        val emojiToggle = chip(
            emoji = "✨",
            title = "이모지",
            selected = model.emojify,
            showCheck = true
        ) { model.emojify = !model.emojify }
        emojiToggle.contentDescription = "이모지 추가"
        row.addView(emojiToggle)
        return row
    }

    private fun chip(
        emoji: String,
        title: String,
        selected: Boolean,
        showCheck: Boolean = false,
        onClick: () -> Unit
    ): TextView {
        return TextView(context).apply {
            text = if (showCheck) {
                "$emoji $title ${if (selected) "✓" else "○"}"
            } else {
                "$emoji $title"
            }
            setTextSize(TypedValue.COMPLEX_UNIT_PX, cappedTextSize(if (isLandscape) 11f else 12f))
            typeface = if (selected) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
            setTextColor(if (selected) KeyboardPalette.accent else KeyboardPalette.keyText)
            gravity = Gravity.CENTER
            maxLines = 1
            setPadding(dp(if (isLandscape) 8 else 10), 0, dp(if (isLandscape) 8 else 10), 0)
            background = capsule(
                if (selected) 0x2E2563EB else 0x12000000,
                -1,
                if (selected) KeyboardPalette.accent else 0x14000000
            )
            isClickable = true
            isFocusable = false
            isSelected = selected
            setOnClickListener { onClick() }
            layoutParams = LayoutParams(
                LayoutParams.WRAP_CONTENT,
                dp(if (isLandscape) 24 else 26)
            ).apply {
                setMargins(dp(2), 0, dp(2), 0)
            }
        }
    }

    private fun buildPreviewArea(): View {
        val preview = LinearLayout(context).apply {
            orientation = VERTICAL
            setPadding(
                dp(if (isLandscape) 8 else 10),
                dp(if (isLandscape) 4 else 8),
                dp(if (isLandscape) 8 else 10),
                dp(if (isLandscape) 4 else 8)
            )
            background = rounded(0x0E000000, 14)
            isClickable = true
            setOnClickListener { onClose?.invoke() }
            minimumHeight = dp(if (isLandscape) 36 else 76)
        }

        val showsHint = model.phase != AIEditorPhase.Loading
        if (isLandscape) {
            val header = LinearLayout(context).apply {
                orientation = HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
            }
            if (model.originalText.isNotEmpty()) {
                header.addView(
                    TextView(context).apply {
                        text = model.originalText
                        setTextSize(TypedValue.COMPLEX_UNIT_PX, cappedTextSize(11f))
                        setTextColor(KeyboardPalette.secondaryText)
                        maxLines = 1
                        ellipsize = TextUtils.TruncateAt.END
                    },
                    LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f)
                )
            } else {
                header.addView(View(context), LayoutParams(0, 1, 1f))
            }
            if (showsHint) {
                header.addView(
                    TextView(context).apply {
                        text = "탭하여 키보드로"
                        setTextSize(TypedValue.COMPLEX_UNIT_PX, cappedTextSize(9f))
                        setTextColor(KeyboardPalette.secondaryText)
                        maxLines = 1
                    }
                )
            }
            preview.addView(header, LayoutParams(LayoutParams.MATCH_PARENT, dp(14)))
        } else {
            if (showsHint) {
                preview.addView(
                    TextView(context).apply {
                        text = "탭하여 키보드로"
                        setTextSize(TypedValue.COMPLEX_UNIT_PX, cappedTextSize(10f))
                        setTextColor(KeyboardPalette.secondaryText)
                        maxLines = 1
                    },
                    LayoutParams(LayoutParams.MATCH_PARENT, dp(12))
                )
            }
            if (model.originalText.isNotEmpty()) {
                preview.addView(
                    TextView(context).apply {
                        text = model.originalText
                        setTextSize(TypedValue.COMPLEX_UNIT_PX, cappedTextSize(12f))
                        setTextColor(KeyboardPalette.secondaryText)
                        maxLines = 1
                        ellipsize = TextUtils.TruncateAt.END
                    },
                    LayoutParams(LayoutParams.MATCH_PARENT, dp(15)).apply {
                        topMargin = dp(4)
                    }
                )
            }
        }

        when (val phase = model.phase) {
            is AIEditorPhase.Idle -> {
                preview.addView(
                    centeredText("변환 준비 중…", if (isLandscape) 13f else 14f, KeyboardPalette.secondaryText),
                    LayoutParams(LayoutParams.MATCH_PARENT, 0, 1f)
                )
            }
            is AIEditorPhase.Loading -> {
                preview.addView(
                    centeredText("변환 중…", if (isLandscape) 13f else 14f, KeyboardPalette.secondaryText),
                    LayoutParams(LayoutParams.MATCH_PARENT, 0, 1f)
                )
            }
            is AIEditorPhase.Result -> {
                val scroll = ScrollView(context).apply {
                    isVerticalScrollBarEnabled = false
                }
                scroll.addView(
                    TextView(context).apply {
                        text = phase.text
                        setTextSize(TypedValue.COMPLEX_UNIT_PX, cappedTextSize(if (isLandscape) 14f else 15f))
                        setTextColor(KeyboardPalette.keyText)
                    },
                    FrameLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT,
                        ViewGroup.LayoutParams.WRAP_CONTENT
                    )
                )
                preview.addView(
                    scroll,
                    LayoutParams(LayoutParams.MATCH_PARENT, 0, 1f).apply {
                        topMargin = dp(4)
                    }
                )
            }
            is AIEditorPhase.Message -> {
                preview.addView(
                    centeredText(phase.text, if (isLandscape) 13f else 14f, KeyboardPalette.secondaryText),
                    LayoutParams(LayoutParams.MATCH_PARENT, 0, 1f)
                )
            }
        }

        return FrameLayout(context).apply {
            setPadding(0, dp(if (isLandscape) 2 else 3), 0, dp(if (isLandscape) 2 else 3))
            addView(preview, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT))
        }
    }

    private fun centeredText(text: String, sizeSp: Float, color: Int): TextView {
        return TextView(context).apply {
            this.text = text
            setTextSize(TypedValue.COMPLEX_UNIT_PX, cappedTextSize(sizeSp))
            setTextColor(color)
            gravity = Gravity.CENTER
            textAlignment = View.TEXT_ALIGNMENT_CENTER
        }
    }

    private fun buildBottomBar(): View {
        val row = LinearLayout(context).apply {
            orientation = HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }

        val rememberButton = TextView(context).apply {
            text = "${if (model.remember) "☑" else "○"} 설정 기억"
            setTextSize(TypedValue.COMPLEX_UNIT_PX, cappedTextSize(if (isLandscape) 11f else 12f))
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(if (model.remember) KeyboardPalette.accent else KeyboardPalette.secondaryText)
            gravity = Gravity.CENTER
            setPadding(dp(8), 0, dp(8), 0)
            background = capsule(if (model.remember) 0x1F2563EB else 0x1A6B7280)
            maxLines = 1
            setHorizontallyScrolling(false)
            contentDescription = "설정 기억"
            isClickable = true
            isFocusable = false
            setOnClickListener { model.remember = !model.remember }
        }
        row.addView(
            rememberButton,
            LayoutParams(LayoutParams.WRAP_CONTENT, dp(if (isLandscape) 28 else 30))
        )

        row.addView(View(context), LayoutParams(0, 1, 1f))

        val resultText = (model.phase as? AIEditorPhase.Result)?.text
        val copyButton = circularButton(
            glyph = if (copied) "✓" else "⧉",
            contentDescription = if (copied) "복사됨" else "복사"
        ) {
            copyResult()
        }
        copyButton.alpha = if (resultText != null) 1f else 0.4f
        copyButton.isEnabled = resultText != null
        row.addView(
            copyButton,
            LayoutParams(dp(if (isLandscape) 32 else 36), dp(if (isLandscape) 32 else 36))
        )

        val canApply = model.phase is AIEditorPhase.Result
        val applyButton = TextView(context).apply {
            text = "적용"
            setTextSize(TypedValue.COMPLEX_UNIT_PX, cappedTextSize(if (isLandscape) 12f else 13f))
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            setPadding(dp(16), 0, dp(16), 0)
            background = capsule(if (canApply) KeyboardPalette.accent else 0x592563EB)
            maxLines = 1
            setHorizontallyScrolling(false)
            contentDescription = "적용"
            isEnabled = canApply
            isClickable = canApply
            isFocusable = false
            alpha = if (canApply) 1f else 0.7f
            setOnClickListener { onApply?.invoke() }
        }
        row.addView(
            applyButton,
            LayoutParams(LayoutParams.WRAP_CONTENT, dp(if (isLandscape) 28 else 30)).apply {
                leftMargin = dp(8)
                rightMargin = dp(4)
            }
        )

        return row
    }

    private fun copyResult() {
        val text = (model.phase as? AIEditorPhase.Result)?.text ?: return
        try {
            val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            clipboard.setPrimaryClip(ClipData.newPlainText("AIEditor", text))
        } catch (_: Exception) {
            return
        }
        copied = true
        rebuild()
        removeCallbacks(copyResetRunnable)
        postDelayed(copyResetRunnable, 1200)
    }
}
