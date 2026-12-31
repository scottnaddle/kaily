package com.scott.koautocorrectkeyboard.core

import kotlinx.coroutines.CancellationException
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale

class ClaudeSentenceCorrector(
    apiKey: String? = null,
    model: String? = null,
    private val transport: HttpTransport = HttpURLConnectionTransport(),
    val timeoutMs: Int = 12_000
) : SentenceCorrector, TextTransforming {
    private val apiKey: String? = normalizedAPIKey(apiKey)
    val model: String = normalizedModel(model)

    val hasAPIKey: Boolean
        get() = apiKey != null

    override val availability: CorrectorAvailability
        get() = if (apiKey != null) {
            CorrectorAvailability.Available
        } else {
            CorrectorAvailability.Unavailable(MISSING_KEY_MESSAGE)
        }

    override suspend fun correct(sentence: String): String {
        apiKey ?: throw CorrectionUnavailableException(MISSING_KEY_MESSAGE)
        val trimmedSentence = sentence.trim()
        if (trimmedSentence.isEmpty()) return sentence

        val rawText = send(
            systemPrompt = KOREAN_CORRECTION_INSTRUCTIONS,
            userPrompt = userCorrectionPrompt(trimmedSentence),
            maxOutputTokens = 1024
        )
        val cleaned = cleanCorrectedText(rawText, original = trimmedSentence)
        if (!isValidCorrectedText(original = trimmedSentence, corrected = cleaned)) {
            return sentence
        }
        return cleaned
    }

    override suspend fun transform(request: TextTransformRequest): String {
        apiKey ?: throw CorrectionUnavailableException(MISSING_KEY_MESSAGE)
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
        val key = apiKey ?: throw CorrectionUnavailableException(MISSING_KEY_MESSAGE)
        val requestBody = JSONObject().apply {
            put("model", model)
            put("max_tokens", maxOutputTokens ?: 1024)
            put("system", systemPrompt)
            put(
                "messages",
                JSONArray().put(
                    JSONObject()
                        .put("role", "user")
                        .put("content", userPrompt)
                )
            )
            put(
                "thinking",
                JSONObject().put("type", "disabled")
            )
        }

        val response = try {
            transport.execute(
                HttpRequest(
                    url = ENDPOINT,
                    method = "POST",
                    headers = mapOf(
                        "Content-Type" to "application/json",
                        "x-api-key" to key,
                        "anthropic-version" to ANTHROPIC_VERSION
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
                engine = "Claude",
                statusCode = response.statusCode,
                apiMessage = CorrectionErrors.apiErrorMessage(response.body)
            )
        }

        return try {
            val json = JSONObject(response.body)
            val content = json.optJSONArray("content")
            val builder = StringBuilder()
            if (content != null) {
                for (i in 0 until content.length()) {
                    val block = content.optJSONObject(i) ?: continue
                    if (block.optString("type") == "text") {
                        builder.append(block.optString("text", ""))
                    }
                }
            }
            builder.toString()
        } catch (error: Exception) {
            throw CorrectionException("Claude 응답을 해석할 수 없습니다.")
        }
    }

    companion object {
        const val defaultModel = "claude-haiku-5-5"
        const val ENDPOINT = "https://api.anthropic.com/v1/messages"
        private const val ANTHROPIC_VERSION = "2023-06-01"
        private const val MISSING_KEY_MESSAGE = "Claude API 키가 설정되지 않았습니다."

        fun normalizedAPIKey(raw: String?): String? = normalizedAPIKeyValue(raw)

        fun normalizedModel(raw: String?): String {
            if (raw == null) return defaultModel
            val trimmed = raw.trim()
            if (trimmed.isEmpty() ||
                trimmed.startsWith("\"") ||
                trimmed.startsWith("$") ||
                trimmed.lowercase(Locale.ROOT) == ""
            ) {
                return defaultModel
            }
            return trimmed
        }

        fun clean(raw: String, original: String): String =
            cleanCorrectedText(raw, original)

        fun isValid(original: String, corrected: String): Boolean =
            isValidCorrectedText(original, corrected)
    }
}
