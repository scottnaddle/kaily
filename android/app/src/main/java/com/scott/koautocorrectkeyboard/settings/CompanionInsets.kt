package com.scott.koautocorrectkeyboard.settings

import android.view.View
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat

object CompanionInsets {
    val SYSTEM: Int =
        WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout()

    fun install(
        root: View,
        onInsetsChanged: (imeBottom: Int, systemBottom: Int) -> Unit = { _, _ -> }
    ) {
        val baseLeft = root.paddingLeft
        val baseTop = root.paddingTop
        val baseRight = root.paddingRight
        val baseBottom = root.paddingBottom
        ViewCompat.setOnApplyWindowInsetsListener(root) { view, insets ->
            val system = insets.getInsets(SYSTEM)
            val ime = insets.getInsets(WindowInsetsCompat.Type.ime())
            view.setPadding(
                baseLeft + system.left,
                baseTop + system.top,
                baseRight + system.right,
                baseBottom + maxOf(system.bottom, ime.bottom)
            )
            onInsetsChanged(ime.bottom, system.bottom)
            WindowInsetsCompat.CONSUMED
        }
    }
}
