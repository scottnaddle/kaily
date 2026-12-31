package com.scott.koautocorrectkeyboard

import com.scott.koautocorrectkeyboard.core.CorrectionException
import com.scott.koautocorrectkeyboard.core.CorrectionProvider
import com.scott.koautocorrectkeyboard.core.CorrectorAvailability
import com.scott.koautocorrectkeyboard.core.HttpRequest
import com.scott.koautocorrectkeyboard.core.HttpResponse
import com.scott.koautocorrectkeyboard.core.HttpTransport
import com.scott.koautocorrectkeyboard.core.ManagedProxySentenceCorrector
import com.scott.koautocorrectkeyboard.core.SentenceCorrectorFactory
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class ManagedProxySentenceCorrectorTest {
    private class CaptureTransport(
        private val status: Int = 200,
        private val responseBody: String
    ) : HttpTransport {
        var request: HttpRequest? = null
        var callCount: Int = 0
            private set

        override suspend fun execute(request: HttpRequest): HttpResponse {
            callCount++
            this.request = request
            return HttpResponse(status, responseBody)
        }
    }

    private fun responseBody(corrected: String, skipped: Boolean = false): String {
        return JSONObject()
            .put("corrected", corrected)
            .put("skipped", skipped)
            .put(
                "usage",
                JSONObject()
                    .put("dailyUsed", 1)
                    .put("dailyLimit", 250)
                    .put("monthlyUsed", 1)
                    .put("monthlyLimit", 5000)
                    .put("dailyResetAt", "2026-12-27T00:00:00+09:00")
                    .put("monthlyResetAt", "2027-01-01T00:00:00+09:00")
            )
            .toString()
    }

    @Test
    fun testValidRequestSendsBearerTokenAndPayload() = runBlocking {
        val transport = CaptureTransport(
            responseBody = responseBody("오늘 점심 뭐 먹지.")
        )
        val corrector = ManagedProxySentenceCorrector(
            token = "sub_user-1.signature",
            baseUrl = "https://proxy.example.com/",
            transport = transport,
            timeoutMs = 15000
        )

        assertEquals(CorrectorAvailability.Available, corrector.availability)
        assertTrue(corrector.hasToken)
        assertEquals("https://proxy.example.com", corrector.baseUrl)

        val result = corrector.correct("  오늘 점싱 머먹지.  ")
        assertEquals("오늘 점심 뭐 먹지.", result)

        val request = transport.request!!
        assertEquals("POST", request.method)
        assertEquals("https://proxy.example.com/v1/correct", request.url)
        assertEquals("application/json", request.headers["Content-Type"])
        assertEquals("Bearer sub_user-1.signature", request.headers["Authorization"])
        assertEquals(10_000, request.connectTimeoutMs)
        assertEquals(15000, request.readTimeoutMs)

        val json = JSONObject(request.body!!)
        assertEquals("오늘 점싱 머먹지.", json.getString("text"))
        assertFalse(json.getBoolean("manual"))
    }

    @Test
    fun testManualFlagIsSentWhenRequested() = runBlocking {
        val transport = CaptureTransport(responseBody = responseBody("ㅋㅋㅋ"))
        val corrector = ManagedProxySentenceCorrector(
            token = "test-token",
            transport = transport
        )

        assertEquals("ㅋㅋㅋ", corrector.correct("ㅋㅋㅋ", manual = true))

        val json = JSONObject(transport.request!!.body!!)
        assertEquals("ㅋㅋㅋ", json.getString("text"))
        assertTrue(json.getBoolean("manual"))
    }

    @Test
    fun testSkippedResponseReturnsCorrectedText() = runBlocking {
        val transport = CaptureTransport(responseBody = responseBody("ㅋㅋㅋ", skipped = true))
        val corrector = ManagedProxySentenceCorrector(
            token = "test-token",
            transport = transport
        )
        assertEquals("ㅋㅋㅋ", corrector.correct("ㅋㅋㅋ"))
    }

    @Test
    fun testMissingTokenReportsUnavailableAndThrows() = runBlocking {
        val transport = CaptureTransport(responseBody = responseBody("교정됨"))
        for (token in listOf(null, "", "   ", "\$(BUG_TOKEN)")) {
            val corrector = ManagedProxySentenceCorrector(
                token = token,
                transport = transport
            )
            assertEquals(
                CorrectorAvailability.Unavailable(
                    ManagedProxySentenceCorrector.MISSING_TOKEN_MESSAGE
                ),
                corrector.availability
            )
            assertFalse(corrector.hasToken)
            try {
                corrector.correct("오늘 날씨가 좋아요.")
                fail("Expected unavailable error")
            } catch (error: CorrectionException) {
                assertEquals(ManagedProxySentenceCorrector.MISSING_TOKEN_MESSAGE, error.message)
            }
        }
        assertEquals(0, transport.callCount)
    }

    @Test
    fun testHTTP401ReturnsAuthExpiredMessage() = runBlocking {
        val transport = CaptureTransport(
            status = 401,
            responseBody = "{\"error\":\"구독 인증이 만료되었거나 토큰이 올바르지 않습니다.\"}"
        )
        val corrector = ManagedProxySentenceCorrector(token = "expired-token", transport = transport)
        try {
            corrector.correct("오늘 날씨가 좋아요.")
            fail("Expected auth error")
        } catch (error: CorrectionException) {
            assertEquals(ManagedProxySentenceCorrector.AUTH_EXPIRED_MESSAGE, error.message)
        }
    }

    @Test
    fun testHTTP429ReturnsQuotaMessage() = runBlocking {
        val transport = CaptureTransport(
            status = 429,
            responseBody = "{\"error\":\"quota exceeded\"}"
        )
        val corrector = ManagedProxySentenceCorrector(token = "test-token", transport = transport)
        try {
            corrector.correct("오늘 날씨가 좋아요.")
            fail("Expected quota error")
        } catch (error: CorrectionException) {
            assertEquals(ManagedProxySentenceCorrector.QUOTA_EXCEEDED_MESSAGE, error.message)
        }
    }

    @Test
    fun testHTTPErrorDecodesServerErrorMessage() = runBlocking {
        val transport = CaptureTransport(
            status = 400,
            responseBody = "{\"error\":\"텍스트가 너무 깁니다.\"}"
        )
        val corrector = ManagedProxySentenceCorrector(token = "test-token", transport = transport)
        try {
            corrector.correct("오늘 날씨가 좋아요.")
            fail("Expected error")
        } catch (error: CorrectionException) {
            val message = error.message ?: ""
            assertEquals("간편구독 요청 오류(400): 키·모델 확인", message)
            assertFalse(message.contains("텍스트가 너무 깁니다."))
            assertEquals(400, error.statusCode)
        }
    }

    @Test
    fun testNetworkErrorReturnsFriendlyKoreanMessage() = runBlocking {
        val transport = object : HttpTransport {
            override suspend fun execute(request: HttpRequest): HttpResponse {
                throw RuntimeException("connection reset")
            }
        }
        val corrector = ManagedProxySentenceCorrector(token = "test-token", transport = transport)
        try {
            corrector.correct("오늘 날씨가 좋아요.")
            fail("Expected network error")
        } catch (error: CorrectionException) {
            assertEquals("네트워크 오류 (RuntimeException)", error.message)
        }
    }

    @Test
    fun testInvalidResponseReturnsFriendlyMessage() = runBlocking {
        val transport = CaptureTransport(responseBody = "not json")
        val corrector = ManagedProxySentenceCorrector(token = "test-token", transport = transport)
        try {
            corrector.correct("오늘 날씨가 좋아요.")
            fail("Expected response error")
        } catch (error: CorrectionException) {
            assertEquals("간편 구독 응답을 해석할 수 없습니다.", error.message)
        }
    }

    @Test
    fun testBaseUrlNormalizationAndDefaults() {
        assertEquals(
            "https://ko-autocorrect-proxy.scottnaddle.workers.dev",
            ManagedProxySentenceCorrector.normalizedBaseUrl(null)
        )
        assertEquals(
            "https://proxy.example.com",
            ManagedProxySentenceCorrector.normalizedBaseUrl("  https://proxy.example.com///  ")
        )
        assertEquals(
            "https://ko-autocorrect-proxy.scottnaddle.workers.dev",
            ManagedProxySentenceCorrector.normalizedBaseUrl("\$(PROXY_BASE_URL)")
        )
        assertEquals(
            "https://ko-autocorrect-proxy.scottnaddle.workers.dev",
            ManagedProxySentenceCorrector.normalizedBaseUrl("")
        )
    }

    @Test
    fun testFactorySelectsManagedProxy() {
        assertEquals(
            CorrectionProvider.MANAGED_PROXY,
            CorrectionProvider.fromStored("managed_proxy")
        )
        assertEquals(
            CorrectionProvider.MANAGED_PROXY,
            CorrectionProvider.fromStored("managedproxy")
        )
        val proxy = SentenceCorrectorFactory.create(
            provider = CorrectionProvider.MANAGED_PROXY,
            geminiModel = null,
            openAIModel = null,
            claudeModel = null,
            apiKey = "test-token",
            proxyBaseUrl = "https://custom-proxy.example.com"
        )
        assertTrue(proxy is ManagedProxySentenceCorrector)
        val managed = proxy as ManagedProxySentenceCorrector
        assertEquals("https://custom-proxy.example.com", managed.baseUrl)
        assertEquals(CorrectorAvailability.Available, managed.availability)
    }

    @Test
    fun testFactoryMissingTokenIsUnavailable() {
        val proxy = SentenceCorrectorFactory.create(
            provider = CorrectionProvider.MANAGED_PROXY,
            geminiModel = null,
            openAIModel = null,
            claudeModel = null,
            apiKey = null
        )
        assertEquals(
            CorrectorAvailability.Unavailable(
                ManagedProxySentenceCorrector.MISSING_TOKEN_MESSAGE
            ),
            proxy.availability
        )
        assertEquals(
            "https://ko-autocorrect-proxy.scottnaddle.workers.dev",
            (proxy as ManagedProxySentenceCorrector).baseUrl
        )
    }
}
