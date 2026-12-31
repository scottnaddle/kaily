package com.scott.koautocorrectkeyboard.core

import kotlinx.coroutines.CancellationException
import org.json.JSONArray
import org.json.JSONObject

class ManagedProxySentenceCorrector(
    token: String? = null,
    baseUrl: String? = null,
    private val transport: HttpTransport = HttpURLConnectionTransport(),
    val timeoutMs: Int = DEFAULT_TIMEOUT_MS
) : SentenceCorrector, TextTransforming {
    private val token: String? = normalizedAPIKeyValue(token)
    val baseUrl: String = normalizedBaseUrl(baseUrl)

    val hasToken: Boolean
        get() = token != null

    override val availability: CorrectorAvailability
        get() = if (token != null) {
            CorrectorAvailability.Available
        } else {
            CorrectorAvailability.Unavailable(MISSING_TOKEN_MESSAGE)
        }

    override suspend fun correct(sentence: String): String = correct(sentence, manual = false)

    override suspend fun correct(sentence: String, manual: Boolean): String {
        val bearerToken = token ?: throw CorrectionUnavailableException(MISSING_TOKEN_MESSAGE)
        val trimmedSentence = sentence.trim()
        if (trimmedSentence.isEmpty()) return sentence

        val requestBody = JSONObject().apply {
            put("text", trimmedSentence)
            put("manual", manual)
        }

        val response = execute(
            url = "$baseUrl/v1/correct",
            bearerToken = bearerToken,
            body = requestBody.toString()
        )

        val corrected = try {
            JSONObject(response.body).optString("corrected", "")
        } catch (_: Exception) {
            throw CorrectionException(RESPONSE_ERROR_MESSAGE)
        }
        if (corrected.isEmpty()) {
            return sentence
        }
        return corrected
    }

    override suspend fun transform(request: TextTransformRequest): String {
        val bearerToken = token ?: throw CorrectionUnavailableException(MISSING_TOKEN_MESSAGE)
        val capped = TextTransformPromptBuilder.cappedInput(request.text)
        if (capped.isEmpty()) {
            throw CorrectionException("변환할 문장이 비어 있습니다.")
        }

        val hints = request.hints
        val requestBody = JSONObject().apply {
            put("text", capped)
            put("mode", request.mode.rawValue)
            if (request.mode == AIEditorTab.STYLE) {
                put("style", request.style.rawValue)
            }
            if (request.mode == AIEditorTab.TRANSLATE) {
                put("language", request.language.rawValue)
            }
            put("emojify", request.emojify)
            if (hints != null && hints.protectedWords.isNotEmpty()) {
                put("protectedWords", JSONArray(hints.protectedWords))
            }
            if (hints != null && hints.tone != TonePreference.AUTO) {
                put("tone", hints.tone.rawValue)
            }
        }

        val response = execute(
            url = "$baseUrl/v1/transform",
            bearerToken = bearerToken,
            body = requestBody.toString()
        )

        val result = try {
            JSONObject(response.body).optString("result", "")
        } catch (_: Exception) {
            throw CorrectionException(RESPONSE_ERROR_MESSAGE)
        }
        val cleaned = TextTransformPromptBuilder.cleanOutput(result, original = capped)
        if (!TextTransformPromptBuilder.isAcceptableOutput(cleaned)) {
            throw CorrectionException("변환 결과를 받지 못했어요")
        }
        return cleaned
    }

    private suspend fun execute(
        url: String,
        bearerToken: String,
        body: String
    ): HttpResponse {
        val response = try {
            transport.execute(
                HttpRequest(
                    url = url,
                    method = "POST",
                    headers = mapOf(
                        "Content-Type" to "application/json",
                        "Authorization" to "Bearer $bearerToken"
                    ),
                    body = body,
                    readTimeoutMs = timeoutMs
                )
            )
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (error: Exception) {
            throw CorrectionErrors.transportException(error)
        }

        if (response.statusCode !in 200..299) {
            val serverMessage = try {
                JSONObject(response.body).optString("error").takeIf { it.isNotEmpty() }
            } catch (_: Exception) {
                null
            }
            val cause = serverMessage?.let { IllegalStateException(it) }
            when (response.statusCode) {
                401 -> throw CorrectionException(
                    AUTH_EXPIRED_MESSAGE,
                    cause = cause,
                    statusCode = 401
                )
                404 -> throw CorrectionException(
                    SERVER_NOT_READY_MESSAGE,
                    cause = cause,
                    statusCode = 404
                )
                429 -> throw CorrectionException(
                    QUOTA_EXCEEDED_MESSAGE,
                    cause = cause,
                    statusCode = 429
                )
                else -> throw CorrectionException(
                    CorrectionErrors.httpMessage(
                        engine = "간편구독",
                        statusCode = response.statusCode,
                        apiMessage = serverMessage
                    ),
                    cause = cause,
                    statusCode = response.statusCode
                )
            }
        }
        return response
    }

    companion object {
        const val DEFAULT_TIMEOUT_MS = 15000
        const val defaultBaseUrl = "https://ko-autocorrect-proxy.scottnaddle.workers.dev"
        const val MISSING_TOKEN_MESSAGE =
            "간편구독은 아직 준비 중이에요. 내 API 키를 사용해 주세요."
        const val SERVER_NOT_READY_MESSAGE =
            "간편구독 서버가 아직 준비 중이에요. 내 API 키를 사용해 주세요. (HTTP 404)"
        const val AUTH_EXPIRED_MESSAGE =
            "구독 인증이 만료되었거나 토큰이 올바르지 않습니다. (HTTP 401)"
        const val QUOTA_EXCEEDED_MESSAGE =
            "오늘 또는 이번 달 공정 사용 한도를 모두 사용했습니다. (HTTP 429)"
        const val RESPONSE_ERROR_MESSAGE = "간편 구독 응답을 해석할 수 없습니다."

        fun normalizedBaseUrl(raw: String?): String {
            if (raw == null) return defaultBaseUrl
            var trimmed = raw.trim()
            if (trimmed.isEmpty() || trimmed.startsWith("$") || trimmed.startsWith("\"")) {
                return defaultBaseUrl
            }
            while (trimmed.endsWith("/")) {
                trimmed = trimmed.dropLast(1)
            }
            return trimmed.ifEmpty { defaultBaseUrl }
        }
    }
}
