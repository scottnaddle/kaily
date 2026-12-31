package com.scott.koautocorrectkeyboard.core

import kotlinx.coroutines.CancellationException
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale

class OpenAISentenceCorrector(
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
            maxOutputTokens = null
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
        val lowerModel = model.lowercase(Locale.ROOT)
        val reasoningEffort: String?
        val temperature: Int?
        if (lowerModel.startsWith("gpt-6-astra") || lowerModel.startsWith("gpt-6.1-sol")) {
            reasoningEffort = "low"
            temperature = null
        } else if (lowerModel.startsWith("gpt-6")) {
            reasoningEffort = "none"
            temperature = 0
        } else {
            reasoningEffort = null
            temperature = 0
        }

        val requestBody = JSONObject().apply {
            put("model", model)
            if (temperature != null) {
                put("temperature", temperature)
            }
            if (reasoningEffort != null) {
                put("reasoning_effort", reasoningEffort)
            }
            put(
                "messages",
                JSONArray()
                    .put(
                        JSONObject()
                            .put("role", "system")
                            .put("content", systemPrompt)
                    )
                    .put(
                        JSONObject()
                            .put("role", "user")
                            .put("content", userPrompt)
                    )
            )
        }

        val response = try {
            transport.execute(
                HttpRequest(
                    url = ENDPOINT,
                    method = "POST",
                    headers = mapOf(
                        "Content-Type" to "application/json",
                        "Authorization" to "Bearer $key"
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
                engine = "OpenAI",
                statusCode = response.statusCode,
                apiMessage = CorrectionErrors.apiErrorMessage(response.body)
            )
        }

        return try {
            val json = JSONObject(response.body)
            val choices = json.optJSONArray("choices")
            if (choices == null || choices.length() == 0) {
                ""
            } else {
                val choice = choices.optJSONObject(0)
                val message = choice?.optJSONObject("message")
                message?.optString("content", "") ?: ""
            }
        } catch (error: Exception) {
            throw CorrectionException("OpenAI 응답을 해석할 수 없습니다.")
        }
    }

    companion object {
        const val defaultModel = "gpt-6-luna"
        const val ENDPOINT = "https://api.openai.com/v1/chat/completions"
        private const val MISSING_KEY_MESSAGE = "OpenAI API 키가 설정되지 않았습니다."

        fun normalizedAPIKey(raw: String?): String? = normalizedAPIKeyValue(raw)

        fun normalizedModel(raw: String?): String {
            if (raw == null) return defaultModel
            val trimmed = raw.trim()
            if (trimmed.isEmpty() ||
                trimmed.startsWith("\"") ||
                trimmed.startsWith("$") ||
                trimmed.lowercase(Locale.ROOT) == "gpt-4.1-nano"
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
