package com.scott.koautocorrectkeyboard.core

enum class TonePreference(val rawValue: String) {
    AUTO("auto"),
    CASUAL("casual"),
    POLITE("polite");

    companion object {
        fun fromRaw(raw: String?): TonePreference? =
            entries.firstOrNull { it.rawValue == raw?.lowercase() }
    }
}

data class CorrectionHints(
    val protectedWords: List<String> = emptyList(),
    val tone: TonePreference = TonePreference.AUTO
)

enum class AIEditorTab(val rawValue: String) {
    CORRECT("correct"),
    STYLE("style"),
    TRANSLATE("translate");

    val displayName: String
        get() = when (this) {
            CORRECT -> "수정"
            STYLE -> "스타일"
            TRANSLATE -> "번역"
        }

    val iconName: String
        get() = when (this) {
            CORRECT -> "wand.and.stars"
            STYLE -> "sparkles"
            TRANSLATE -> "globe"
        }

    val iconGlyph: String
        get() = when (this) {
            CORRECT -> "🪄"
            STYLE -> "✨"
            TRANSLATE -> "🌐"
        }

    companion object {
        fun fromRaw(raw: String?): AIEditorTab? =
            entries.firstOrNull { it.rawValue == raw?.lowercase() }
    }
}

enum class StylePreset(
    val rawValue: String,
    val displayName: String,
    val promptDescription: String,
    val emoji: String
) {
    BUSINESS("business", "비즈니스", "격식 있고 전문적인 업무 문체", "💼"),
    FRIENDLY("friendly", "친근하게", "부드럽고 친근한 말투", "😊"),
    CONCISE("concise", "간결하게", "핵심만 짧고 명확하게", "🎯"),
    POLITE("polite", "정중하게", "예의 바르고 공손한 표현", "🙇"),
    WITTY("witty", "유머", "가볍고 재치 있는 표현", "😄");

    companion object {
        fun fromRaw(raw: String?): StylePreset? =
            entries.firstOrNull { it.rawValue == raw?.lowercase() }
    }
}

enum class TranslationLanguage(
    val rawValue: String,
    val displayName: String,
    val promptName: String,
    val emoji: String,
    val shortCode: String
) {
    ENGLISH("english", "영어", "English", "🇺🇸", "EN"),
    JAPANESE("japanese", "일본어", "Japanese", "🇯🇵", "JA"),
    CHINESE("chinese", "중국어", "Simplified Chinese", "🇨🇳", "ZH"),
    KOREAN("korean", "한국어", "Korean", "🇰🇷", "KO"),
    SPANISH("spanish", "스페인어", "Spanish", "🇪🇸", "ES");

    val flag: String
        get() = emoji

    companion object {
        fun fromRaw(raw: String?): TranslationLanguage? =
            entries.firstOrNull { it.rawValue == raw?.lowercase() }
    }
}

data class TextTransformRequest(
    val text: String,
    val mode: AIEditorTab,
    val style: StylePreset = StylePreset.BUSINESS,
    val language: TranslationLanguage = TranslationLanguage.ENGLISH,
    val emojify: Boolean = false,
    val hints: CorrectionHints? = null
)

interface TextTransforming {
    suspend fun transform(request: TextTransformRequest): String
}

class UnavailableTransformer(val reason: String) : TextTransforming {
    override suspend fun transform(request: TextTransformRequest): String {
        throw CorrectionUnavailableException(reason)
    }
}
