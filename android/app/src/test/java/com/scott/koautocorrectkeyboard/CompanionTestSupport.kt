package com.scott.koautocorrectkeyboard

import android.graphics.Color
import android.graphics.Typeface
import android.view.View
import android.view.ViewGroup
import android.widget.EditText
import android.widget.TextView
import androidx.core.graphics.Insets
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import java.io.File

object CompanionTestSupport {
    private val regularKorean: Typeface? by lazy {
        val file = File("/usr/share/fonts/truetype/sand-box/google/Nanum Gothic/NanumGothic-Regular.ttf")
        if (file.exists()) Typeface.createFromFile(file) else null
    }
    private val boldKorean: Typeface? by lazy {
        val file = File("/usr/share/fonts/truetype/sand-box/google/Nanum Gothic/NanumGothic-Bold.ttf")
        if (file.exists()) Typeface.createFromFile(file) else null
    }

    fun windowInsets(
        statusBar: Int = 0,
        navBar: Int = 0,
        left: Int = 0,
        right: Int = 0,
        cutoutLeft: Int = 0,
        ime: Int = 0
    ): WindowInsetsCompat {
        val builder = WindowInsetsCompat.Builder()
            .setInsets(
                WindowInsetsCompat.Type.systemBars(),
                Insets.of(left, statusBar, right, navBar)
            )
            .setInsets(
                WindowInsetsCompat.Type.displayCutout(),
                Insets.of(cutoutLeft, 0, 0, 0)
            )
            .setVisible(WindowInsetsCompat.Type.ime(), ime > 0)
        if (ime > 0) {
            builder.setInsets(WindowInsetsCompat.Type.ime(), Insets.of(0, 0, 0, ime))
        }
        return builder.build()
    }

    fun dispatchInsets(
        root: View,
        statusBar: Int = 0,
        navBar: Int = 0,
        left: Int = 0,
        right: Int = 0,
        cutoutLeft: Int = 0,
        ime: Int = 0
    ) {
        val insets = windowInsets(statusBar, navBar, left, right, cutoutLeft, ime)
        ViewCompat.dispatchApplyWindowInsets(root, insets)
    }

    fun layout(root: View, width: Int, height: Int) {
        root.measure(
            View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.EXACTLY)
        )
        root.layout(0, 0, width, height)
    }

    fun allViews(root: View): List<View> {
        val result = mutableListOf<View>()
        fun visit(view: View) {
            result.add(view)
            if (view is ViewGroup) {
                for (i in 0 until view.childCount) visit(view.getChildAt(i))
            }
        }
        visit(root)
        return result
    }

    fun allTextViews(root: View): List<TextView> =
        allViews(root).filterIsInstance<TextView>()

    fun allEditTexts(root: View): List<EditText> =
        allViews(root).filterIsInstance<EditText>()

    fun offsetInRoot(target: View, root: View): Int {
        var y = 0
        var current: View? = target
        while (current != null && current !== root) {
            y += current.top
            val parent = current.parent as? View ?: break
            if (parent is android.widget.ScrollView) {
                y -= parent.scrollY
            }
            current = parent
        }
        return y
    }

    fun contrastRatio(foreground: Int, background: Int): Double {
        val l1 = relativeLuminance(foreground)
        val l2 = relativeLuminance(background)
        val lighter = maxOf(l1, l2)
        val darker = minOf(l1, l2)
        return (lighter + 0.05) / (darker + 0.05)
    }

    private fun relativeLuminance(color: Int): Double {
        fun channel(value: Int): Double {
            val s = value / 255.0
            return if (s <= 0.03928) s / 12.92 else Math.pow((s + 0.055) / 1.055, 2.4)
        }
        val r = channel(Color.red(color))
        val g = channel(Color.green(color))
        val b = channel(Color.blue(color))
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    fun applyKoreanTypeface(root: View) {
        for (view in allTextViews(root)) {
            val bold = view.typeface?.isBold == true
            val typeface = if (bold) boldKorean else regularKorean
            if (typeface != null) {
                view.typeface = typeface
            }
        }
    }
}
