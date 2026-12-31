package com.scott.koautocorrectkeyboard.core

data class InputTraits(
    val isSecureTextEntry: Boolean = false,
    val textContentType: String? = null,
    val keyboardType: String? = null
)

object SensitiveInputDetector {
    private val sensitiveTextContentTypes = setOf(
        "password",
        "newpassword",
        "creditcardnumber",
        "creditcardexpiration",
        "creditcardexpirationmonth",
        "creditcardexpirationyear",
        "creditcardsecuritycode",
        "creditcardtype",
        "creditcardname",
        "creditcardgivenname",
        "creditcardmiddlename",
        "creditcardfamilyname",
        "onetimecode",
        "new-password",
        "one-time-code",
        "cc-number",
        "cc-exp",
        "cc-exp-month",
        "cc-exp-year",
        "cc-csc",
        "cc-type",
        "cc-name",
        "cc-given-name",
        "cc-additional-name",
        "cc-family-name"
    )

    fun isSensitive(traits: InputTraits): Boolean {
        if (traits.isSecureTextEntry) return true
        val contentType = traits.textContentType?.lowercase()
        return contentType != null && contentType in sensitiveTextContentTypes
    }
}

enum class AutoTranslateSkipReason {
    DISABLED,
    FULL_ACCESS_UNAVAILABLE,
    SECURE_FIELD,
    TOO_SHORT,
    ALREADY_TARGET_LANGUAGE,
    UNAVAILABLE
}

object AutoTranslateGuardrails {
    fun skipReason(
        mode: AutoAssistMode,
        isFullAccessEnabled: Boolean,
        inputTraits: InputTraits,
        sentence: String,
        target: TranslationLanguage
    ): AutoTranslateSkipReason? {
        if (mode != AutoAssistMode.TRANSLATE) return AutoTranslateSkipReason.DISABLED
        if (!isFullAccessEnabled) return AutoTranslateSkipReason.FULL_ACCESS_UNAVAILABLE
        if (inputTraits.isSecureTextEntry || SensitiveInputDetector.isSensitive(inputTraits)) {
            return AutoTranslateSkipReason.SECURE_FIELD
        }

        val trimmed = sentence.trim { it.isWhitespace() }
        if (trimmed.length < 2 || !containsMeaningfulCharacter(trimmed)) {
            return AutoTranslateSkipReason.TOO_SHORT
        }
        if (TargetLanguageGuard.isAlreadyInTargetLanguage(trimmed, target)) {
            return AutoTranslateSkipReason.ALREADY_TARGET_LANGUAGE
        }
        return null
    }

    private fun containsMeaningfulCharacter(body: String): Boolean {
        var offset = 0
        while (offset < body.length) {
            val cp = body.codePointAt(offset)
            offset += Character.charCount(cp)
            if (Character.isLetterOrDigit(cp)) return true
        }
        return false
    }
}
