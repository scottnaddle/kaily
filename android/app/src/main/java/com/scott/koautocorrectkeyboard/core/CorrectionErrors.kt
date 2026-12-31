package com.scott.koautocorrectkeyboard.core

import org.json.JSONObject
import java.util.Locale

object CorrectionErrors {
    const val TIMEOUT_MESSAGE = "응답 시간이 초과됐어요. 다시 시도해 주세요."
    const val NO_INTERNET_MESSAGE = "인터넷에 연결할 수 없어요."
    const val BLOCKED_MESSAGE = "앱의 네트워크 사용이 차단돼 있어요(설정 확인)."
    const val TLS_MESSAGE = "보안 연결 실패(기기 시간·VPN 확인)."

    fun otherNetworkMessage(className: String): String = "네트워크 오류 ($className)"

    fun transportMessage(error: Throwable): String =
        transportMessage(TransportFailure.from(error))

    private fun transportMessage(failure: TransportFailure): String = when (failure) {
        is TransportFailure.Timeout -> TIMEOUT_MESSAGE
        is TransportFailure.NoInternet -> NO_INTERNET_MESSAGE
        is TransportFailure.Blocked -> BLOCKED_MESSAGE
        is TransportFailure.Tls -> TLS_MESSAGE
        is TransportFailure.Other -> otherNetworkMessage(failure.className)
    }

    fun transportException(error: Throwable): CorrectionException {
        val failure = TransportFailure.from(error)
        val cause = if (error is TransportFailure) {
            error.cause ?: error
        } else {
            error
        }
        return CorrectionException(
            message = transportMessage(failure),
            cause = cause
        )
    }

    fun httpMessage(
        engine: String,
        statusCode: Int,
        apiMessage: String? = null
    ): String {
        return when (statusCode) {
            400 -> {
                if (engine == "Gemini" && isGeminiInvalidKey(apiMessage)) {
                    "$engine API 키가 올바르지 않거나 만료됐어요. (HTTP 400)"
                } else {
                    "$engine 요청 오류(400): 키·모델 확인"
                }
            }
            401, 403 -> "$engine API 키가 올바르지 않거나 만료됐어요. (HTTP $statusCode)"
            402 -> "$engine 결제·크레딧이 부족해요. (HTTP 402)"
            404 -> "$engine 모델을 찾을 수 없어요. (HTTP 404)"
            429 -> "$engine 사용 한도 초과 (HTTP 429)"
            in 500..599 -> "$engine 서버 오류(HTTP $statusCode)"
            else -> "$engine 요청 실패(HTTP $statusCode)"
        }
    }

    fun httpException(
        engine: String,
        statusCode: Int,
        apiMessage: String? = null
    ): CorrectionException = CorrectionException(
        message = httpMessage(engine, statusCode, apiMessage),
        cause = apiMessage?.let { ApiErrorMessage(it) },
        statusCode = statusCode
    )

    fun apiErrorMessage(body: String): String? {
        return try {
            val error = JSONObject(body).optJSONObject("error")
            val message = error?.optString("message")
            if (message.isNullOrEmpty()) null else message
        } catch (_: Exception) {
            null
        }
    }

    private fun isGeminiInvalidKey(apiMessage: String?): Boolean {
        val normalized = apiMessage?.lowercase(Locale.ROOT) ?: return false
        return normalized.contains("api key not valid") ||
            normalized.contains("api_key_invalid") ||
            normalized.contains("api key is invalid") ||
            normalized.contains("api key expired")
    }

    private class ApiErrorMessage(detail: String) : Exception(detail)
}
