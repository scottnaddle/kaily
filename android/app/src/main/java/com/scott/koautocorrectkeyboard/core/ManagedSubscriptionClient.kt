package com.scott.koautocorrectkeyboard.core

import kotlinx.coroutines.CancellationException
import org.json.JSONObject
import java.net.URL
import java.time.Instant
import java.time.OffsetDateTime

sealed class ManagedSubscriptionException(
    message: String,
    cause: Throwable? = null
) : Exception(message, cause) {
    class MissingToken : ManagedSubscriptionException(
        ManagedProxySentenceCorrector.MISSING_TOKEN_MESSAGE
    )
    class InvalidURL : ManagedSubscriptionException("간편구독 서버 주소를 확인할 수 없습니다.")
    class InvalidResponse : ManagedSubscriptionException("간편구독 응답을 해석할 수 없습니다.")
    class DecodingFailed : ManagedSubscriptionException("간편구독 응답을 해석할 수 없습니다.")
    class Network(
        message: String = "네트워크 오류로 간편구독 요청에 실패했습니다.",
        cause: Throwable? = null
    ) : ManagedSubscriptionException(message, cause)
    class HttpStatus(
        val statusCode: Int,
        message: String,
        cause: Throwable? = null
    ) : ManagedSubscriptionException(message, cause)
}

data class ManagedAuthResponse(
    val token: String,
    val plan: String,
    val expiresAtMillis: Long?,
    val dailyLimit: Int,
    val monthlyLimit: Int
)

class ManagedSubscriptionClient(
    private val storage: ManagedSubscriptionStorage,
    private val transport: HttpTransport,
    private val timeoutMs: Int = 15000
) {
    suspend fun startFreeTrial(): ManagedUsageSnapshot {
        val deviceId = storage.managedDeviceId()
        val payload = JSONObject().put("deviceId", deviceId).toString()
        val data = send(path = "/v1/auth/trial", method = "POST", body = payload, authorized = false)
        val auth = decodeAuth(data)
        persist(auth)
        return refreshUsage()
    }

    // TODO(play-billing): add activatePlaySubscription(purchaseToken) once Play Billing is integrated.

    suspend fun refreshUsage(): ManagedUsageSnapshot {
        val token = normalizedAPIKeyValue(storage.getProxyToken())
        if (token == null) throw ManagedSubscriptionException.MissingToken()
        val data = send(path = "/v1/usage", method = "GET", body = null, authorized = true)
        val snapshot = decodeUsage(data)
        storage.saveManagedUsageSnapshot(snapshot)
        return snapshot
    }

    fun cachedSnapshot(): ManagedUsageSnapshot? = storage.loadManagedUsageSnapshot()

    private fun persist(auth: ManagedAuthResponse) {
        storage.saveProxyToken(auth.token)
        storage.saveManagedUsageSnapshot(
            ManagedUsageSnapshot(
                plan = auth.plan,
                expiresAtMillis = auth.expiresAtMillis,
                dailyUsed = 0,
                dailyLimit = auth.dailyLimit,
                monthlyUsed = 0,
                monthlyLimit = auth.monthlyLimit
            )
        )
    }

    private suspend fun send(
        path: String,
        method: String,
        body: String?,
        authorized: Boolean
    ): String {
        val base = storage.proxyBaseUrl.trimEnd('/')
        val url = "$base$path"
        try {
            URL(url)
        } catch (_: Exception) {
            throw ManagedSubscriptionException.InvalidURL()
        }

        val headers = mutableMapOf("Content-Type" to "application/json")
        if (authorized) {
            val token = normalizedAPIKeyValue(storage.getProxyToken())
                ?: throw ManagedSubscriptionException.MissingToken()
            headers["Authorization"] = "Bearer $token"
        }

        val response = try {
            transport.execute(
                HttpRequest(
                    url = url,
                    method = method,
                    headers = headers,
                    body = body,
                    readTimeoutMs = timeoutMs
                )
            )
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (error: Exception) {
            throw ManagedSubscriptionException.Network(
                message = CorrectionErrors.transportMessage(error),
                cause = error
            )
        }

        if (response.statusCode !in 200..299) {
            val serverMessage = errorMessage(response.body)
            val message = localizedErrorMessage(
                status = response.statusCode,
                serverMessage = serverMessage
            )
            throw ManagedSubscriptionException.HttpStatus(
                statusCode = response.statusCode,
                message = message,
                cause = serverMessage?.let { IllegalStateException(it) }
            )
        }
        return response.body
    }

    private fun decodeAuth(data: String): ManagedAuthResponse {
        val json = try {
            JSONObject(data)
        } catch (_: Exception) {
            throw ManagedSubscriptionException.DecodingFailed()
        }
        if (!json.has("token") || !json.has("plan")) {
            throw ManagedSubscriptionException.DecodingFailed()
        }
        val token = json.optString("token")
        val plan = json.optString("plan")
        val limits = json.optJSONObject("limits")
        return ManagedAuthResponse(
            token = token,
            plan = plan,
            expiresAtMillis = parseDate(json.opt("expiresAt")),
            dailyLimit = intValue(limits?.opt("daily")) ?: 0,
            monthlyLimit = intValue(limits?.opt("monthly")) ?: 0
        )
    }

    private fun decodeUsage(data: String): ManagedUsageSnapshot {
        val json = try {
            JSONObject(data)
        } catch (_: Exception) {
            throw ManagedSubscriptionException.DecodingFailed()
        }
        val daily = json.optJSONObject("daily")
        val monthly = json.optJSONObject("monthly")
        return ManagedUsageSnapshot(
            plan = json.optString("plan", "none"),
            expiresAtMillis = parseDate(json.opt("expiresAt")),
            dailyUsed = intValue(daily?.opt("used")) ?: intValue(json.opt("dailyUsed")) ?: 0,
            dailyLimit = intValue(daily?.opt("limit")) ?: intValue(json.opt("dailyLimit")) ?: 0,
            monthlyUsed = intValue(monthly?.opt("used")) ?: intValue(json.opt("monthlyUsed")) ?: 0,
            monthlyLimit = intValue(monthly?.opt("limit")) ?: intValue(json.opt("monthlyLimit")) ?: 0
        )
    }

    companion object {
        private fun errorMessage(body: String): String? {
            return try {
                val error = JSONObject(body).optString("error")
                if (error.isEmpty()) null else error
            } catch (_: Exception) {
                null
            }
        }

        private fun localizedErrorMessage(status: Int, serverMessage: String?): String {
            if (status == 404) {
                return ManagedProxySentenceCorrector.SERVER_NOT_READY_MESSAGE
            }
            return when (status) {
                401 -> ManagedProxySentenceCorrector.AUTH_EXPIRED_MESSAGE
                429 -> ManagedProxySentenceCorrector.QUOTA_EXCEEDED_MESSAGE
                else -> "간편구독 요청에 실패했습니다. (HTTP $status)"
            }
        }

        private fun parseDate(raw: Any?): Long? {
            if (raw == null || raw == JSONObject.NULL) return null
            if (raw is String) {
                return try {
                    Instant.parse(raw).toEpochMilli()
                } catch (_: Exception) {
                    try {
                        OffsetDateTime.parse(raw).toInstant().toEpochMilli()
                    } catch (_: Exception) {
                        null
                    }
                }
            }
            if (raw is Number) {
                val value = raw.toDouble()
                return if (value > 1_000_000_000_000.0) {
                    value.toLong()
                } else {
                    (value * 1000.0).toLong()
                }
            }
            return null
        }

        private fun intValue(raw: Any?): Int? = when (raw) {
            is Number -> raw.toInt()
            is String -> raw.toIntOrNull()
            else -> null
        }
    }
}
