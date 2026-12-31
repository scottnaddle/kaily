package com.scott.koautocorrectkeyboard.ime

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import com.scott.koautocorrectkeyboard.core.Cancellable
import com.scott.koautocorrectkeyboard.core.GridKey
import com.scott.koautocorrectkeyboard.core.KeyDefinition
import com.scott.koautocorrectkeyboard.core.KeyGridLayout
import com.scott.koautocorrectkeyboard.core.KeyGridListener
import com.scott.koautocorrectkeyboard.core.KeyKind
import com.scott.koautocorrectkeyboard.core.KeyRect
import com.scott.koautocorrectkeyboard.core.KeyTimer
import com.scott.koautocorrectkeyboard.core.KeyboardMetrics
import com.scott.koautocorrectkeyboard.core.MultitouchCommitEngine

class MultitouchKeyGridView(context: Context) : View(context) {
    var listener: KeyGridListener = NoOpKeyGridListener
    var longPressVariant: (KeyDefinition) -> String? = { null }
    var interactionsEnabled: Boolean = true

    private val density = resources.displayMetrics.density
    private val handler = Handler(Looper.getMainLooper())
    private val timer = object : KeyTimer {
        override fun schedule(delayMs: Long, block: () -> Unit): Cancellable {
            val runnable = Runnable { block() }
            handler.postDelayed(runnable, delayMs)
            return object : Cancellable {
                override fun cancel() {
                    handler.removeCallbacks(runnable)
                }
            }
        }
    }
    private val engine = MultitouchCommitEngine(
        timer = timer,
        clock = { SystemClock.uptimeMillis() },
        longPressVariant = { key -> longPressVariant(key) },
        listener = EngineListener()
    )

    private var rows: List<List<KeyDefinition>> = emptyList()
    private var shiftActive: Boolean = false
    private var returnIsBlue: Boolean = false
    private var trackpadActive: Boolean = false
    private var landscape: Boolean = false
    private var layoutResult: KeyGridLayout.Result? = null
    private var layoutWidth: Int = 0
    private var layoutHeight: Int = 0

    private val shadowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.FILL
    }
    private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.FILL
    }
    private val overlayPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.FILL
    }
    private val labelPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.FILL
        textAlign = Paint.Align.CENTER
        typeface = Typeface.DEFAULT
    }

    init {
        setWillNotDraw(false)
    }

    fun setLandscape(value: Boolean) {
        if (landscape == value) return
        engine.cancelAll()
        landscape = value
        requestLayout()
        relayout()
        invalidate()
    }

    fun setRows(
        newRows: List<List<KeyDefinition>>,
        shiftActive: Boolean,
        returnIsBlue: Boolean,
        trackpadActive: Boolean
    ) {
        var changed = false
        if (!sameStructure(rows, newRows)) {
            engine.cancelAll()
            rows = newRows
            changed = true
            relayout()
        } else if (newRows != rows) {
            rows = newRows
            changed = true
            relayout()
        }
        if (this.shiftActive != shiftActive) {
            this.shiftActive = shiftActive
            changed = true
        }
        if (this.returnIsBlue != returnIsBlue) {
            this.returnIsBlue = returnIsBlue
            changed = true
        }
        if (this.trackpadActive != trackpadActive) {
            this.trackpadActive = trackpadActive
            changed = true
        }
        if (changed) invalidate()
    }

    fun rectForPreview(id: String): KeyRect? =
        layoutResult?.keys?.firstOrNull { it.id == id }?.rect

    fun cancelTouches() {
        engine.cancelAll()
        invalidate()
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val spec = KeyboardMetrics.spec(landscape)
        val width = MeasureSpec.getSize(widthMeasureSpec)
        val height = (spec.gridHeightDp * density + 0.5f).toInt()
        setMeasuredDimension(width, height)
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        engine.cancelAll()
        layoutWidth = w
        layoutHeight = h
        relayout()
        invalidate()
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (!interactionsEnabled) {
            engine.cancelAll()
            return false
        }
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> {
                val index = event.actionIndex
                val pointerId = event.getPointerId(index)
                val x = event.getX(index)
                val y = event.getY(index)
                var result = layoutResult
                if (result == null) {
                    relayout()
                    result = layoutResult
                }
                val gridKey = result?.hitTest(x, y)
                if (gridKey != null) {
                    engine.pointerDown(pointerId, gridKey, x, y)
                }
                invalidate()
            }
            MotionEvent.ACTION_MOVE -> {
                for (index in 0 until event.pointerCount) {
                    engine.pointerMove(
                        event.getPointerId(index),
                        event.getX(index),
                        event.getY(index)
                    )
                }
            }
            MotionEvent.ACTION_POINTER_UP, MotionEvent.ACTION_UP -> {
                engine.pointerUp(event.getPointerId(event.actionIndex))
                invalidate()
            }
            MotionEvent.ACTION_CANCEL -> {
                engine.cancelAll()
                invalidate()
            }
        }
        return true
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val result = layoutResult ?: return
        val spec = KeyboardMetrics.spec(landscape)
        val cornerRadius = spec.cornerRadiusDp * density
        val shadowOffset = spec.shadowOffsetDp * density
        val textInset = 4f * density
        val accentTrackpadOverlay = (KeyboardPalette.accent and 0x00FFFFFF) or 0x38000000

        for (gridKey in result.keys) {
            val key = gridKey.key
            val rect = gridKey.rect

            shadowPaint.color = KeyboardPalette.keyShadow
            canvas.drawRoundRect(
                rect.left,
                rect.top + shadowOffset,
                rect.right,
                rect.bottom + shadowOffset,
                cornerRadius,
                cornerRadius,
                shadowPaint
            )

            val fillColor = when {
                key.kind == KeyKind.RETURN && returnIsBlue -> KeyboardPalette.accent
                key.kind == KeyKind.CHARACTER || key.kind == KeyKind.SPACE -> KeyboardPalette.letterKey
                else -> KeyboardPalette.functionKey
            }
            fillPaint.color = fillColor
            canvas.drawRoundRect(
                rect.left,
                rect.top,
                rect.right,
                rect.bottom,
                cornerRadius,
                cornerRadius,
                fillPaint
            )

            if (key.kind == KeyKind.SPACE && trackpadActive) {
                overlayPaint.color = accentTrackpadOverlay
                canvas.drawRoundRect(
                    rect.left,
                    rect.top,
                    rect.right,
                    rect.bottom,
                    cornerRadius,
                    cornerRadius,
                    overlayPaint
                )
            }

            val label = key.label
            if (label.isNotEmpty()) {
                val baseSizeDp = when (key.kind) {
                    KeyKind.CHARACTER -> spec.characterLabelSizeDp
                    KeyKind.SHIFT, KeyKind.BACKSPACE -> spec.glyphSizeDp
                    KeyKind.SPACE, KeyKind.MODE_SWITCH, KeyKind.LANGUAGE, KeyKind.RETURN ->
                        spec.functionLabelSizeDp
                }
                var textSize = baseSizeDp * density
                labelPaint.textSize = textSize
                val maxTextWidth = (rect.width - textInset).coerceAtLeast(0f)
                val measuredWidth = labelPaint.measureText(label)
                if (measuredWidth > maxTextWidth && measuredWidth > 0f && maxTextWidth > 0f) {
                    val scale = (maxTextWidth / measuredWidth).coerceAtLeast(spec.minLabelScale)
                    textSize *= scale
                    labelPaint.textSize = textSize
                }
                labelPaint.color = when {
                    key.kind == KeyKind.RETURN && returnIsBlue -> Color.WHITE
                    key.kind == KeyKind.SHIFT && shiftActive -> KeyboardPalette.accent
                    else -> KeyboardPalette.keyText
                }
                val metrics = labelPaint.fontMetrics
                val centerX = (rect.left + rect.right) / 2f
                val baseline = (rect.top + rect.bottom) / 2f -
                    (metrics.ascent + metrics.descent) / 2f
                canvas.drawText(label, centerX, baseline, labelPaint)
            }
        }

        val activeIds = engine.activeKeyIds
        if (activeIds.isNotEmpty()) {
            overlayPaint.color = KeyboardPalette.pressOverlay
            for (gridKey in result.keys) {
                if (gridKey.id in activeIds) {
                    val rect = gridKey.rect
                    canvas.drawRoundRect(
                        rect.left,
                        rect.top,
                        rect.right,
                        rect.bottom,
                        cornerRadius,
                        cornerRadius,
                        overlayPaint
                    )
                }
            }
        }
    }

    private fun relayout() {
        val width = if (layoutWidth > 0) layoutWidth else width
        if (width <= 0 || rows.isEmpty()) {
            layoutResult = null
            return
        }
        layoutResult = KeyGridLayout.layout(
            rows = rows,
            widthPx = width.toFloat(),
            density = density,
            m = KeyboardMetrics.spec(landscape)
        )
    }

    private fun sameStructure(lhs: List<List<KeyDefinition>>, rhs: List<List<KeyDefinition>>): Boolean {
        if (lhs.size != rhs.size) return false
        for (index in lhs.indices) {
            val left = lhs[index]
            val right = rhs[index]
            if (left.size != right.size) return false
            for (keyIndex in left.indices) {
                val a = left[keyIndex]
                val b = right[keyIndex]
                if (a.kind != b.kind || a.widthMultiplier != b.widthMultiplier) return false
            }
        }
        return true
    }

    private inner class EngineListener : KeyGridListener {
        override fun onKey(key: KeyDefinition) = listener.onKey(key)
        override fun onKeyLongPress(key: KeyDefinition) = listener.onKeyLongPress(key)
        override fun onPreviewBegan(key: KeyDefinition, previewId: String) =
            listener.onPreviewBegan(key, previewId)
        override fun onPreviewEnded(previewId: String) = listener.onPreviewEnded(previewId)
        override fun onPreviewVariant(label: String) = listener.onPreviewVariant(label)
        override fun onShiftPressBegan() = listener.onShiftPressBegan()
        override fun onShiftPressEnded() = listener.onShiftPressEnded()
        override fun onSpacePressBegan() = listener.onSpacePressBegan()
        override fun onSpaceLongPress() = listener.onSpaceLongPress()
        override fun onSpaceDrag(translationXPx: Float) = listener.onSpaceDrag(translationXPx)
        override fun onSpacePressEnded() = listener.onSpacePressEnded()
        override fun onBackspaceRepeatBegan() = listener.onBackspaceRepeatBegan()
        override fun onBackspaceRepeat(accelerated: Boolean) =
            listener.onBackspaceRepeat(accelerated)
        override fun onPressFeedback() {
            performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
            listener.onPressFeedback()
        }
    }

    private object NoOpKeyGridListener : KeyGridListener {
        override fun onKey(key: KeyDefinition) = Unit
        override fun onKeyLongPress(key: KeyDefinition) = Unit
        override fun onPreviewBegan(key: KeyDefinition, previewId: String) = Unit
        override fun onPreviewEnded(previewId: String) = Unit
        override fun onPreviewVariant(label: String) = Unit
        override fun onShiftPressBegan() = Unit
        override fun onShiftPressEnded() = Unit
        override fun onSpacePressBegan() = Unit
        override fun onSpaceLongPress() = Unit
        override fun onSpaceDrag(translationXPx: Float) = Unit
        override fun onSpacePressEnded() = Unit
        override fun onBackspaceRepeatBegan() = Unit
        override fun onBackspaceRepeat(accelerated: Boolean) = Unit
        override fun onPressFeedback() = Unit
    }
}
