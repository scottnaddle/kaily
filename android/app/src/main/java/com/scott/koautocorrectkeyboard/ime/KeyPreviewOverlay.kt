package com.scott.koautocorrectkeyboard.ime

import android.content.Context
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.view.Gravity
import android.view.View
import android.widget.TextView
import com.scott.koautocorrectkeyboard.core.KeyRect
import com.scott.koautocorrectkeyboard.core.KeyboardMetrics

class KeyPreviewOverlay(context: Context) : TextView(context) {
    private val density = resources.displayMetrics.density

    init {
        gravity = Gravity.CENTER
        includeFontPadding = false
        maxLines = 1
        setPadding(0, 0, 0, 0)
        setTextColor(KeyboardPalette.keyPreviewText)
        textSize = KeyboardMetrics.portrait.previewLabelSizeSp
        background = GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            setColor(KeyboardPalette.keyPreviewFill)
            cornerRadius = dp(KeyboardMetrics.portrait.previewCornerRadiusDp).toFloat()
        }
        elevation = dp(KeyboardMetrics.portrait.previewElevationDp).toFloat()
        visibility = View.GONE
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        setMeasuredDimension(
            dp(KeyboardMetrics.portrait.previewWidthDp),
            dp(KeyboardMetrics.portrait.previewHeightDp)
        )
    }

    fun show(
        label: String,
        rect: KeyRect,
        gridOffsetX: Float,
        gridOffsetY: Float,
        containerWidth: Float
    ) {
        val spec = KeyboardMetrics.portrait
        val widthPx = spec.previewWidthDp * density
        val heightPx = spec.previewHeightDp * density
        val halfWidth = widthPx / 2f
        val halfHeight = heightPx / 2f
        val margin = 4f * density

        val midX = gridOffsetX + (rect.left + rect.right) / 2f
        val minCenterX = halfWidth + margin
        val maxCenterX = maxOf(minCenterX, containerWidth - halfWidth - margin)
        val centerX = midX.coerceIn(minCenterX, maxCenterX)
        val centerY = maxOf(
            halfHeight + margin,
            gridOffsetY + rect.top - halfHeight - margin
        )

        text = label
        x = centerX - halfWidth
        y = centerY - halfHeight
        visibility = View.VISIBLE
    }

    fun showVariant(label: String) {
        text = label
    }

    fun hide() {
        visibility = View.GONE
    }

    private fun dp(value: Float): Int =
        (value * density + 0.5f).toInt()
}
