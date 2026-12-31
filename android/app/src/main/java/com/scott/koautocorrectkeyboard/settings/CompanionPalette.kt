package com.scott.koautocorrectkeyboard.settings

import android.content.Context
import android.content.res.Configuration

data class CompanionPalette(
    val background: Int,
    val surface: Int,
    val fieldBackground: Int,
    val primaryText: Int,
    val secondaryText: Int,
    val tertiaryText: Int,
    val accent: Int,
    val onAccent: Int,
    val secondaryButton: Int,
    val onSecondaryButton: Int,
    val success: Int,
    val warning: Int,
    val error: Int,
    val divider: Int
) {
    companion object {
        fun light(): CompanionPalette = CompanionPalette(
            background = 0xFFF7F8FA.toInt(),
            surface = 0xFFFFFFFF.toInt(),
            fieldBackground = 0xFFF3F4F6.toInt(),
            primaryText = 0xFF111827.toInt(),
            secondaryText = 0xFF4B5563.toInt(),
            tertiaryText = 0xFF5B6472.toInt(),
            accent = 0xFF2563EB.toInt(),
            onAccent = 0xFFFFFFFF.toInt(),
            secondaryButton = 0xFFE5E7EB.toInt(),
            onSecondaryButton = 0xFF111827.toInt(),
            success = 0xFF15803D.toInt(),
            warning = 0xFFB45309.toInt(),
            error = 0xFFDC2626.toInt(),
            divider = 0xFFE5E7EB.toInt()
        )

        fun dark(): CompanionPalette = CompanionPalette(
            background = 0xFF0F1115.toInt(),
            surface = 0xFF1A1D23.toInt(),
            fieldBackground = 0xFF252932.toInt(),
            primaryText = 0xFFF3F4F6.toInt(),
            secondaryText = 0xFFC2C7D0.toInt(),
            tertiaryText = 0xFF9AA3B2.toInt(),
            accent = 0xFF60A5FA.toInt(),
            onAccent = 0xFF0B1220.toInt(),
            secondaryButton = 0xFF2A2F38.toInt(),
            onSecondaryButton = 0xFFF3F4F6.toInt(),
            success = 0xFF4ADE80.toInt(),
            warning = 0xFFFB923C.toInt(),
            error = 0xFFF87171.toInt(),
            divider = 0xFF323845.toInt()
        )

        fun from(context: Context): CompanionPalette {
            val nightMode = context.resources.configuration.uiMode and
                Configuration.UI_MODE_NIGHT_MASK
            return if (nightMode == Configuration.UI_MODE_NIGHT_YES) dark() else light()
        }

        fun isDark(context: Context): Boolean {
            val nightMode = context.resources.configuration.uiMode and
                Configuration.UI_MODE_NIGHT_MASK
            return nightMode == Configuration.UI_MODE_NIGHT_YES
        }
    }
}
