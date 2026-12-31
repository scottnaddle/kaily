package com.scott.koautocorrectkeyboard.core

enum class AutoAssistMode(val rawValue: String) {
    CORRECT("correct"),
    TRANSLATE("translate"),
    OFF("off");

    val next: AutoAssistMode
        get() = when (this) {
            CORRECT -> TRANSLATE
            TRANSLATE -> OFF
            OFF -> CORRECT
        }

    val isAutoCorrectEnabled: Boolean
        get() = this == CORRECT

    val isAutoTranslateEnabled: Boolean
        get() = this == TRANSLATE

    fun toolbarLabel(language: TranslationLanguage): String = when (this) {
        CORRECT -> "자동 교정"
        TRANSLATE -> "${language.emoji} 번역"
        OFF -> "끔"
    }

    fun compactToolbarLabel(language: TranslationLanguage): String = when (this) {
        CORRECT -> "교정"
        TRANSLATE -> language.emoji
        OFF -> "끔"
    }

    val accessibilityLabel: String
        get() = when (this) {
            CORRECT -> "자동 교정"
            TRANSLATE -> "자동 번역"
            OFF -> "수동 끔"
        }

    companion object {
        fun fromRaw(raw: String?): AutoAssistMode? =
            entries.firstOrNull { it.rawValue == raw?.lowercase() }
    }
}
