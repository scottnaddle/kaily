package com.scott.koautocorrectkeyboard.core

import kotlinx.coroutines.CancellationException
import org.json.JSONArray
import org.json.JSONObject

class GeminiSentenceCorrector(
    apiKey: String? = null,
    model: String? = null,
    private val transport: HttpTransport = HttpURLConnectionTransport(),
    val timeoutMs: Int = 12_000
) : SentenceCorrector, TextTransforming {
    private val normalizedKey: String? = normalizedAPIKey(apiKey)
    private val invalidAPIKey: Boolean =
        normalizedKey != null && !isHeaderSafeAPIKey(normalizedKey)
    private val apiKey: String? = if (invalidAPIKey) null else normalizedKey
    val model: String = normalizedModel(model)

    val hasAPIKey: Boolean
        get() = apiKey != null

    override val availability: CorrectorAvailability
        get() = when {
            invalidAPIKey -> CorrectorAvailability.Unavailable(INVALID_KEY_MESSAGE)
            apiKey != null -> CorrectorAvailability.Available
            else -> CorrectorAvailability.Unavailable(MISSING_KEY_MESSAGE)
        }

    override suspend fun correct(sentence: String): String {
        apiKey ?: throw CorrectionUnavailableException(
            if (invalidAPIKey) INVALID_KEY_MESSAGE else MISSING_KEY_MESSAGE
        )
        val trimmedSentence = sentence.trim()
        if (trimmedSentence.isEmpty()) return sentence

        val rawText = send(
            systemPrompt = KOREAN_CORRECTION_INSTRUCTIONS,
            userPrompt = userCorrectionPrompt(trimmedSentence),
            maxOutputTokens = null
        )
        val cleaned = cleanCorrectedText(rawText, original = trimmedSentence)
        if (!isValidCorrectedText(original = trimmedSentence, corrected = cleaned)) {
            return sentence
        }
        return cleaned
    }

    override suspend fun transform(request: TextTransformRequest): String {
        apiKey ?: throw CorrectionUnavailableException(
            if (invalidAPIKey) INVALID_KEY_MESSAGE else MISSING_KEY_MESSAGE
        )
        val capped = TextTransformPromptBuilder.cappedInput(request.text)
        if (capped.isEmpty()) {
            throw CorrectionException("변환할 문장이 비어 있습니다.")
        }
        val rawText = send(
            systemPrompt = TextTransformPromptBuilder.systemPrompt(request),
            userPrompt = TextTransformPromptBuilder.userPrompt(request),
            maxOutputTokens = TextTransformPromptBuilder.maxOutputTokens(request)
        )
        val cleaned = TextTransformPromptBuilder.cleanOutput(rawText, original = capped)
        if (!TextTransformPromptBuilder.isAcceptableOutput(cleaned)) {
            throw CorrectionException("변환 결과를 받지 못했어요")
        }
        return cleaned
    }

    private suspend fun send(
        systemPrompt: String,
        userPrompt: String,
        maxOutputTokens: Int?
    ): String {
        val key = apiKey ?: throw CorrectionUnavailableException(
            if (invalidAPIKey) INVALID_KEY_MESSAGE else MISSING_KEY_MESSAGE
        )
        val url = "https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent"

        val generationConfig = JSONObject()
            .put("temperature", 0)
            .put(
                "thinkingConfig",
                JSONObject().put("thinkingLevel", "minimal")
            )
        if (maxOutputTokens != null) {
            generationConfig.put("maxOutputTokens", maxOutputTokens)
        }

        val requestBody = JSONObject().apply {
            put(
                "systemInstruction",
                JSONObject().put(
                    "parts",
                    JSONArray().put(JSONObject().put("text", systemPrompt))
                )
            )
            put(
                "contents",
                JSONArray().put(
                    JSONObject()
                        .put("role", "user")
                        .put(
                            "parts",
                            JSONArray().put(
                                JSONObject().put("text", userPrompt)
                            )
                        )
                )
            )
            put("generationConfig", generationConfig)
        }

        val response = try {
            transport.execute(
                HttpRequest(
                    url = url,
                    method = "POST",
                    headers = mapOf(
                        "Content-Type" to "application/json",
                        "x-goog-api-key" to key
                    ),
                    body = requestBody.toString(),
                    readTimeoutMs = timeoutMs
                )
            )
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (error: Exception) {
            throw CorrectionErrors.transportException(error)
        }

        if (response.statusCode !in 200..299) {
            throw CorrectionErrors.httpException(
                engine = "Gemini",
                statusCode = response.statusCode,
                apiMessage = CorrectionErrors.apiErrorMessage(response.body)
            )
        }

        return try {
            val json = JSONObject(response.body)
            val candidates = json.optJSONArray("candidates")
            if (candidates == null || candidates.length() == 0) {
                ""
            } else {
                val candidate = candidates.optJSONObject(0)
                val content = candidate?.optJSONObject("content")
                val parts = content?.optJSONArray("parts")
                val builder = StringBuilder()
                if (parts != null) {
                    for (i in 0 until parts.length()) {
                        val part = parts.optJSONObject(i)
                        val text = part?.optString("text", "") ?: ""
                        builder.append(text)
                    }
                }
                builder.toString()
            }
        } catch (error: Exception) {
            throw CorrectionException("Gemini 응답을 해석할 수 없습니다.")
        }
    }

    companion object {
        const val defaultModel = "gemini-3.5-flash-lite"
        private const val MISSING_KEY_MESSAGE = "Gemini API 키가 설정되지 않았습니다."
        const val INVALID_KEY_MESSAGE = "Gemini API 키 형식이 올바르지 않습니다."

        private fun isHeaderSafeAPIKey(key: String): Boolean =
            key.all { ch -> ch.code in 0x21..0x7E }

        fun normalizedAPIKey(raw: String?): String? = normalizedAPIKeyValue(raw)

        fun normalizedModel(raw: String?): String {
            if (raw == null) return defaultModel
            val trimmed = raw.trim()
            if (trimmed.isEmpty() || trimmed.startsWith("\"") || trimmed.startsWith("$")) {
                return defaultModel
            }
            return trimmed
        }
    }
}
