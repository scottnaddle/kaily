package com.scott.koautocorrectkeyboard.core

object KeyboardSettingsPresentation {
    const val UNSET_STATUS = "미설정"
    const val MANAGED_SUBSCRIPTION_UNSET_LINE = "간편구독 · 준비 중"
    const val MANAGED_SUBSCRIPTION_CONFIGURED_LINE = "간편구독 · 설정됨"
    const val MANAGED_SUBSCRIPTION_NOTICE =
        "간편구독 서버는 아직 준비 중이에요. 내 API 키를 사용해 주세요."

    fun credentialTitle(provider: CorrectionProvider): String = when (provider) {
        CorrectionProvider.GEMINI -> "Gemini 키"
        CorrectionProvider.OPENAI -> "GPT 키"
        CorrectionProvider.CLAUDE -> "Claude 키"
        CorrectionProvider.MANAGED_PROXY -> "간편구독 토큰"
    }

    fun isCredentialConfigured(status: String): Boolean {
        val trimmed = status.trim()
        return trimmed.isNotEmpty() && trimmed != UNSET_STATUS
    }

    fun maskedPreview(from: String): String? {
        val index = from.indexOf("••••")
        if (index < 0) return null
        val remainder = from.substring(index)
        val preview = remainder.takeWhile { it != ')' && it != ' ' }
        return preview.ifEmpty { null }
    }

    fun credentialStatusLabel(from: String): String {
        if (!isCredentialConfigured(from)) return UNSET_STATUS
        return maskedPreview(from) ?: from
    }

    fun showsReadyIndicator(provider: CorrectionProvider, keyStatus: String): Boolean {
        return isCredentialConfigured(keyStatus)
    }

    fun showsDeleteButton(provider: CorrectionProvider, status: String): Boolean {
        return isCredentialConfigured(status)
    }

    fun showsLanguageChips(mode: AutoAssistMode): Boolean = mode == AutoAssistMode.TRANSLATE

    fun translateSegmentTitle(language: TranslationLanguage): String =
        "${language.flag} 번역"

    fun autoModeSegmentTitle(mode: AutoAssistMode, language: TranslationLanguage): String =
        when (mode) {
            AutoAssistMode.CORRECT -> "자동 교정"
            AutoAssistMode.TRANSLATE -> translateSegmentTitle(language)
            AutoAssistMode.OFF -> "끔"
        }

    fun languageChipTitle(language: TranslationLanguage): String =
        "${language.flag} ${language.displayName}"

    fun managedSubscriptionStatusLine(
        hasToken: Boolean,
        snapshot: ManagedUsageSnapshot?,
        now: Long = System.currentTimeMillis()
    ): String {
        if (!hasToken) return MANAGED_SUBSCRIPTION_UNSET_LINE
        if (snapshot != null) return snapshot.compactKeyboardStatus(now)
        return MANAGED_SUBSCRIPTION_CONFIGURED_LINE
    }
}
