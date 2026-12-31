package com.scott.koautocorrectkeyboard.ime

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.util.TypedValue
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import androidx.core.view.ViewCompat

class TopBarSettingsButton(context: Context) : View(context) {
    var onTap: (() -> Unit)? = null

    var isLandscape: Boolean = false
        set(value) {
            if (field == value) return
            field = value
            requestLayout()
            invalidate()
        }

    var isSettingsPresented: Boolean = false
        set(value) {
            if (field == value) return
            field = value
            ViewCompat.setStateDescription(this, if (value) "열림" else "닫힘")
            invalidate()
        }

    private val circlePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.FILL
    }
    private val iconPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.FILL
        textAlign = Paint.Align.CENTER
        typeface = Typeface.DEFAULT
    }

    private var trackingTouch = false
    private val slopPx: Float
        get() = 16f * resources.displayMetrics.density

    init {
        isClickable = true
        isFocusable = true
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_YES
        contentDescription = "AI 설정"
        ViewCompat.setStateDescription(this, "닫힘")
        setBackgroundColor(Color.TRANSPARENT)
    }

    private fun dp(value: Int): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP,
        value.toFloat(),
        resources.displayMetrics
    ).toInt()

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val width = dp(if (isLandscape) 40 else 48)
        val height = dp(if (isLandscape) 36 else 44)
        setMeasuredDimension(
            resolveSize(width, widthMeasureSpec),
            resolveSize(height, heightMeasureSpec)
        )
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val centerX = width / 2f
        val centerY = height / 2f
        val diameter = dp(if (isLandscape) 28 else 30)
        if (isSettingsPresented) {
            circlePaint.color = Color.argb(36, 37, 99, 235)
        } else {
            circlePaint.color = Color.argb(15, 0, 0, 0)
        }
        canvas.drawCircle(centerX, centerY, diameter / 2f, circlePaint)

        iconPaint.textSize = ChromeMotion.cappedSpPx(
            context,
            if (isLandscape) 15f else 17f
        )
        iconPaint.color = if (isSettingsPresented) KeyboardPalette.accent else KeyboardPalette.keyText
        val metrics = iconPaint.fontMetrics
        val baseline = centerY - (metrics.ascent + metrics.descent) / 2f
        canvas.drawText("⚙", centerX, baseline, iconPaint)
    }

    override fun performClick(): Boolean {
        super.performClick()
        onTap?.invoke()
        return true
    }

    private fun insideForgivingBounds(x: Float, y: Float): Boolean {
        val slop = slopPx
        return x >= -slop && x <= width + slop && y >= -slop && y <= height + slop
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (!isEnabled) return false
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                trackingTouch = true
                ChromeMotion.setPressState(this, true)
                performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                return true
            }
            MotionEvent.ACTION_MOVE -> {
                if (trackingTouch) {
                    ChromeMotion.setPressState(this, insideForgivingBounds(event.x, event.y))
                }
                return true
            }
            MotionEvent.ACTION_UP -> {
                if (trackingTouch) {
                    trackingTouch = false
                    val shouldFire = insideForgivingBounds(event.x, event.y)
                    ChromeMotion.setPressState(this, false)
                    if (shouldFire) performClick()
                }
                return true
            }
            MotionEvent.ACTION_CANCEL -> {
                trackingTouch = false
                ChromeMotion.setPressState(this, false)
                return true
            }
        }
        return super.onTouchEvent(event)
    }
}
