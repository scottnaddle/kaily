package com.scott.koautocorrectkeyboard.ime

import android.animation.ArgbEvaluator
import android.animation.ValueAnimator
import android.content.Context
import android.graphics.drawable.GradientDrawable
import android.util.TypedValue
import android.view.MotionEvent
import android.view.View
import android.view.animation.AccelerateDecelerateInterpolator
import android.view.animation.PathInterpolator
import android.widget.TextView
import androidx.core.widget.TextViewCompat
import androidx.dynamicanimation.animation.DynamicAnimation
import androidx.dynamicanimation.animation.SpringAnimation
import androidx.dynamicanimation.animation.SpringForce
import com.scott.koautocorrectkeyboard.R
import java.util.WeakHashMap

object ChromeMotion {
    const val SNAPPY_STIFFNESS = 685f
    const val PRESS_STIFFNESS = 1542f
    const val DAMPING = SpringForce.DAMPING_RATIO_NO_BOUNCY
    const val PRESS_SCALE = 0.97f
    const val PRESS_ALPHA = 0.78f
    const val REDUCED_FADE_MS = 160L
    const val REDUCED_PRESS_FADE_MS = 120L
    const val PANEL_ENTER_SCALE = 0.98f
    const val UNDO_ENTER_SCALE = 0.96f
    const val PULSE_ALPHA = 0.35f
    const val PULSE_HALF_MS = 550L
    const val FADE_MS = 160L

    private val fadeAnimators = WeakHashMap<View, ValueAnimator>()
    private val pulseAnimators = WeakHashMap<View, ValueAnimator>()

    private val easeOut = PathInterpolator(0.23f, 1f, 0.32f, 1f)

    fun reduceMotion(): Boolean = !ValueAnimator.areAnimatorsEnabled()

    fun cappedSpPx(context: Context, baseSp: Float, maxScale: Float = 1.3f): Float {
        val metrics = context.resources.displayMetrics
        val fontScale = minOf(context.resources.configuration.fontScale, maxScale)
        return baseSp * metrics.density * fontScale
    }

    fun applyCappedTextSize(
        view: TextView,
        baseSp: Float,
        maxScale: Float = 1.3f,
        autoShrink: Boolean = false,
        minAutoScale: Float = 0.7f
    ) {
        val px = cappedSpPx(view.context, baseSp, maxScale)
        view.setTextSize(TypedValue.COMPLEX_UNIT_PX, px)
        view.maxLines = 1
        view.includeFontPadding = false
        if (autoShrink) {
            val minPx = maxOf(1f, px * minAutoScale)
            TextViewCompat.setAutoSizeTextTypeUniformWithConfiguration(
                view,
                maxOf(1, minPx.toInt()),
                maxOf(2, px.toInt()),
                1,
                TypedValue.COMPLEX_UNIT_PX
            )
        }
    }

    private fun springTagId(prop: DynamicAnimation.ViewProperty): Int {
        return when (prop) {
            DynamicAnimation.SCALE_X -> R.id.chrome_spring_scale_x
            DynamicAnimation.SCALE_Y -> R.id.chrome_spring_scale_y
            DynamicAnimation.ALPHA -> R.id.chrome_spring_alpha
            DynamicAnimation.TRANSLATION_X -> R.id.chrome_spring_translation_x
            DynamicAnimation.TRANSLATION_Y -> R.id.chrome_spring_translation_y
            DynamicAnimation.ROTATION -> R.id.chrome_spring_rotation
            else -> 0
        }
    }

    fun spring(
        view: View,
        prop: DynamicAnimation.ViewProperty,
        target: Float,
        stiffness: Float = SNAPPY_STIFFNESS
    ) {
        if (reduceMotion()) {
            prop.setValue(view, target)
            return
        }
        val tagId = springTagId(prop)
        val existing = if (tagId != 0) view.getTag(tagId) as? SpringAnimation else null
        val animation = existing ?: SpringAnimation(view, prop).apply {
            spring = SpringForce().apply {
                this.stiffness = stiffness
                dampingRatio = DAMPING
            }
            if (tagId != 0) view.setTag(tagId, this)
        }
        animation.spring.stiffness = stiffness
        animation.spring.dampingRatio = DAMPING
        animation.animateToFinalPosition(target)
    }

    fun setPressState(
        view: View,
        pressed: Boolean,
        scale: Float = PRESS_SCALE,
        alpha: Float = PRESS_ALPHA,
        restAlpha: Float = 1f
    ) {
        val targetScale = if (pressed) scale else 1f
        val targetAlpha = if (pressed) restAlpha * alpha else restAlpha
        if (reduceMotion()) {
            view.scaleX = 1f
            view.scaleY = 1f
            view.alpha = targetAlpha
            return
        }
        spring(view, DynamicAnimation.SCALE_X, targetScale, PRESS_STIFFNESS)
        spring(view, DynamicAnimation.SCALE_Y, targetScale, PRESS_STIFFNESS)
        spring(view, DynamicAnimation.ALPHA, targetAlpha, PRESS_STIFFNESS)
    }

    fun applyPress(view: View, scale: Float = PRESS_SCALE, alpha: Float = PRESS_ALPHA) {
        view.setOnTouchListener { v, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> setPressState(v, true, scale, alpha)
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL ->
                    setPressState(v, false, scale, alpha)
            }
            false
        }
    }

    private fun cancelFade(view: View) {
        fadeAnimators.remove(view)?.cancel()
    }

    fun panelEnter(view: View) {
        val midFade = view.visibility == View.VISIBLE && view.alpha > 0.01f && view.alpha < 0.99f
        cancelFade(view)
        view.visibility = View.VISIBLE
        if (reduceMotion()) {
            view.alpha = 1f
            view.scaleX = 1f
            view.scaleY = 1f
            return
        }
        view.pivotY = 0f
        if (!midFade) {
            view.alpha = 0f
            view.scaleX = PANEL_ENTER_SCALE
            view.scaleY = PANEL_ENTER_SCALE
        }
        spring(view, DynamicAnimation.ALPHA, 1f)
        spring(view, DynamicAnimation.SCALE_X, 1f)
        spring(view, DynamicAnimation.SCALE_Y, 1f)
    }

    fun panelExit(view: View, onEnd: () -> Unit) {
        if (reduceMotion()) {
            cancelFade(view)
            view.alpha = 0f
            view.scaleX = 1f
            view.scaleY = 1f
            view.visibility = View.GONE
            onEnd()
            return
        }
        cancelFade(view)
        val animator = ValueAnimator.ofFloat(view.alpha, 0f).apply {
            duration = FADE_MS
            interpolator = easeOut
            addUpdateListener { view.alpha = it.animatedValue as Float }
            addListener(object : android.animation.AnimatorListenerAdapter() {
                override fun onAnimationEnd(animation: android.animation.Animator) {
                    if (fadeAnimators[view] === animation) {
                        fadeAnimators.remove(view)
                        view.visibility = View.GONE
                        view.scaleX = 1f
                        view.scaleY = 1f
                        onEnd()
                    }
                }
            })
            start()
        }
        fadeAnimators[view] = animator
    }

    fun undoEnter(view: View) {
        val midFade = view.visibility == View.VISIBLE && view.alpha > 0.01f && view.alpha < 0.99f
        cancelFade(view)
        view.visibility = View.VISIBLE
        if (reduceMotion()) {
            view.alpha = 1f
            view.scaleX = 1f
            view.scaleY = 1f
            return
        }
        view.pivotX = if (view.layoutDirection == View.LAYOUT_DIRECTION_RTL) view.width.toFloat() else 0f
        if (!midFade) {
            view.alpha = 0f
            view.scaleX = UNDO_ENTER_SCALE
            view.scaleY = UNDO_ENTER_SCALE
        }
        spring(view, DynamicAnimation.ALPHA, 1f)
        spring(view, DynamicAnimation.SCALE_X, 1f)
        spring(view, DynamicAnimation.SCALE_Y, 1f)
    }

    fun undoExit(view: View, onEnd: () -> Unit) {
        if (reduceMotion()) {
            cancelFade(view)
            view.alpha = 0f
            view.scaleX = 1f
            view.scaleY = 1f
            view.visibility = View.GONE
            onEnd()
            return
        }
        cancelFade(view)
        val animator = ValueAnimator.ofFloat(view.alpha, 0f).apply {
            duration = FADE_MS
            interpolator = easeOut
            addUpdateListener { view.alpha = it.animatedValue as Float }
            addListener(object : android.animation.AnimatorListenerAdapter() {
                override fun onAnimationEnd(animation: android.animation.Animator) {
                    if (fadeAnimators[view] === animation) {
                        fadeAnimators.remove(view)
                        view.visibility = View.GONE
                        view.scaleX = 1f
                        view.scaleY = 1f
                        onEnd()
                    }
                }
            })
            start()
        }
        fadeAnimators[view] = animator
    }

    fun chipRowEnter(view: View) {
        val midFade = view.visibility == View.VISIBLE && view.alpha > 0.01f && view.alpha < 0.99f
        cancelFade(view)
        view.visibility = View.VISIBLE
        if (reduceMotion()) {
            view.alpha = 1f
            view.translationY = 0f
            return
        }
        val offset = 4f * view.resources.displayMetrics.density
        if (!midFade) {
            view.alpha = 0f
            view.translationY = -offset
        }
        spring(view, DynamicAnimation.ALPHA, 1f)
        spring(view, DynamicAnimation.TRANSLATION_Y, 0f)
    }

    fun chipRowExit(view: View, onEnd: () -> Unit) {
        if (reduceMotion()) {
            cancelFade(view)
            view.alpha = 0f
            view.translationY = 0f
            view.visibility = View.GONE
            onEnd()
            return
        }
        cancelFade(view)
        val animator = ValueAnimator.ofFloat(view.alpha, 0f).apply {
            duration = FADE_MS
            interpolator = easeOut
            addUpdateListener { view.alpha = it.animatedValue as Float }
            addListener(object : android.animation.AnimatorListenerAdapter() {
                override fun onAnimationEnd(animation: android.animation.Animator) {
                    if (fadeAnimators[view] === animation) {
                        fadeAnimators.remove(view)
                        view.visibility = View.GONE
                        view.translationY = 0f
                        onEnd()
                    }
                }
            })
            start()
        }
        fadeAnimators[view] = animator
    }

    fun crossfadeColor(drawable: GradientDrawable, from: Int, to: Int) {
        if (from == to) {
            drawable.setColor(to)
            return
        }
        if (reduceMotion()) {
            drawable.setColor(to)
            return
        }
        val evaluator = ArgbEvaluator()
        ValueAnimator.ofObject(evaluator, from, to).apply {
            duration = FADE_MS
            interpolator = easeOut
            addUpdateListener { animator ->
                drawable.setColor(evaluator.evaluate(animator.animatedFraction, from, to) as Int)
            }
            start()
        }
    }

    fun startPulse(view: View) {
        if (reduceMotion()) {
            stopPulse(view)
            return
        }
        val existing = pulseAnimators[view]
        if (existing != null && existing.isRunning) return
        val animator = ValueAnimator.ofFloat(1f, PULSE_ALPHA).apply {
            duration = PULSE_HALF_MS
            repeatCount = ValueAnimator.INFINITE
            repeatMode = ValueAnimator.REVERSE
            interpolator = AccelerateDecelerateInterpolator()
            addUpdateListener { view.alpha = it.animatedValue as Float }
            start()
        }
        pulseAnimators[view] = animator
    }

    fun stopPulse(view: View) {
        val animator = pulseAnimators.remove(view)
        if (animator != null) {
            animator.cancel()
            view.alpha = 1f
        }
    }
}
