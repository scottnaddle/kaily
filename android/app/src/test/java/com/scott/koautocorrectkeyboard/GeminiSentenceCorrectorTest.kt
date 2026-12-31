package com.scott.koautocorrectkeyboard

import com.scott.koautocorrectkeyboard.core.AIEditorTab
import com.scott.koautocorrectkeyboard.core.CorrectionException
import com.scott.koautocorrectkeyboard.core.CorrectorAvailability
import com.scott.koautocorrectkeyboard.core.GeminiSentenceCorrector
import com.scott.koautocorrectkeyboard.core.HttpRequest
import com.scott.koautocorrectkeyboard.core.HttpResponse
import com.scott.koautocorrectkeyboard.core.HttpTransport
import com.scott.koautocorrectkeyboard.core.SentenceCorrectorFactory
import com.scott.koautocorrectkeyboard.core.TextTransformRequest
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.net.URI

class GeminiSentenceCorrectorTest {
    private class CaptureTransport(
        private val status: Int = 200,
        private val responseBody: String,
        private val error: Exception? = null
    ) : HttpTransport {
        var request: HttpRequest? = null
        var callCount: Int = 0
            private set

        override suspend fun execute(request: HttpRequest): HttpResponse {
            callCount++
            this.request = request
            error?.let { throw it }
            return HttpResponse(status, responseBody)
        }
    }

    private fun responseBody(text: String): String {
        val objectJson = JSONObject().put(
            "candidates",
            org.json.JSONArray().put(
                JSONObject().put(
                    "content",
                    JSONObject().put(
                        "parts",
                        org.json.JSONArray().put(JSONObject().put("text", text))
                    )
                )
            )
        )
        return objectJson.toString()
    }

    @Test
    fun testValidFixSendsExpectedRequestAndReturnsCorrectedText() = runBlocking {
        val transport = CaptureTransport(responseBody = responseBody("오늘 날씨가 좋아요."))
        val corrector = GeminiSentenceCorrector(
            apiKey = "test-api-key",
            model = "gemini-test-model",
            transport = transport,
            timeoutMs = 5000
        )

        assertEquals(CorrectorAvailability.Available, corrector.availability)
        assertTrue(corrector.hasAPIKey)
        assertEquals("gemini-test-model", corrector.model)

        val original = "오늘날씨가좋아요."
        val result = corrector.correct(original)
        assertEquals("오늘 날씨가 좋아요.", result)

        val request = transport.request!!
        assertEquals("POST", request.method)
        assertEquals(10_000, request.connectTimeoutMs)
        assertEquals(5000, request.readTimeoutMs)
        assertEquals("application/json", request.headers["Content-Type"])
        assertEquals("test-api-key", request.headers["x-goog-api-key"])
        val uri = URI(request.url)
        assertEquals("generativelanguage.googleapis.com", uri.host)
        assertEquals("/v1beta/models/gemini-test-model:generateContent", uri.path)
        assertNull(uri.rawQuery)
        assertFalse(request.url.contains("test-api-key"))

        val json = JSONObject(request.body!!)
        val generationConfig = json.getJSONObject("generationConfig")
        assertEquals(0.0, generationConfig.getDouble("temperature"), 0.0001)
        val thinkingConfig = generationConfig.getJSONObject("thinkingConfig")
        assertEquals("minimal", thinkingConfig.getString("thinkingLevel"))
        assertFalse(thinkingConfig.has("thinkingBudget"))

        val systemInstruction = json.getJSONObject("systemInstruction")
        val systemParts = systemInstruction.getJSONArray("parts")
        val systemText = systemParts.getJSONObject(0).getString("text")
        assertTrue(systemText.contains("한국어 맞춤법, 띄어쓰기, 문맥 교정기"))
        assertTrue(systemText.contains("문맥"))
        assertTrue(systemText.contains("내력"))
        assertTrue(systemText.contains("매력"))
        assertTrue(systemText.contains("그런 것 같아"))
        assertTrue(systemText.contains("모든 문장"))

        val contents = json.getJSONArray("contents")
        assertEquals("user", contents.getJSONObject(0).getString("role"))
        val prompt = contents.getJSONObject(0).getJSONArray("parts")
            .getJSONObject(0).getString("text")
        assertTrue(prompt.startsWith("다음 한국어 텍스트를 문맥에 맞게 교정해 주세요:"))
        assertTrue(prompt.contains(original))
    }

    @Test
    fun testMultiSentenceCorrectionResponseIsReturned() = runBlocking {
        val original = "그런것 같어. 나이 들었는데도 내력이 있어."
        val corrected = "그런 것 같아. 나이 들었는데도 매력이 있어."
        val corrector = GeminiSentenceCorrector(
            apiKey = "test-api-key",
            transport = CaptureTransport(responseBody = responseBody(corrected))
        )
        assertEquals(corrected, corrector.correct(original))
    }

    @Test
    fun testMissingAPIKeyReportsUnavailableAndThrows() = runBlocking {
        val invalidKeys: List<String?> = listOf(
            null,
            "",
            "   \n",
            "\"\"",
            "\"\$(GEMINI_API_KEY)\"",
            "\$(GEMINI_API_KEY)",
            "   "
        )
        val transport = CaptureTransport(responseBody = "{}")

        for (key in invalidKeys) {
            val corrector = GeminiSentenceCorrector(apiKey = key, transport = transport)
            assertEquals(
                CorrectorAvailability.Unavailable("Gemini API 키가 설정되지 않았습니다."),
                corrector.availability
            )
            assertFalse(corrector.hasAPIKey)
            try {
                corrector.correct("오늘 날씨가 좋아요.")
                fail("Expected unavailable error for key=$key")
            } catch (error: CorrectionException) {
                assertEquals("Gemini API 키가 설정되지 않았습니다.", error.message)
            }
        }
        assertEquals(0, transport.callCount)
    }

    @Test
    fun testHTTPErrorStatusThrowsGenerationFailedWithoutLeakingKey() = runBlocking {
        val secretKey = "secret-gemini-key-12345"
        for (status in listOf(500, 429)) {
            val transport = CaptureTransport(
                status = status,
                responseBody = "{\"error\":{\"message\":\"failure\"}}"
            )
            val corrector = GeminiSentenceCorrector(apiKey = secretKey, transport = transport)
            try {
                corrector.correct("오늘 날씨가 좋아요.")
                fail("Expected generation failed")
            } catch (error: CorrectionException) {
                val message = error.message ?: ""
                assertTrue(message.contains(status.toString()))
                assertFalse(message.contains(secretKey))
                assertFalse(message.contains("generativelanguage.googleapis.com"))
                assertFalse(message.contains("key="))
            }
        }
    }

    @Test
    fun testTransportFailureReportsNetworkError() = runBlocking {
        val transport = CaptureTransport(
            responseBody = "",
            error = java.io.IOException("boom")
        )
        val corrector = GeminiSentenceCorrector(apiKey = "test-key", transport = transport)
        try {
            corrector.correct("오늘 날씨가 좋아요.")
            fail("Expected network error")
        } catch (error: CorrectionException) {
            assertEquals("네트워크 오류 (IOException)", error.message)
        }
    }

    @Test
    fun testLengthDriftOverThirtyPercentReturnsOriginal() = runBlocking {
        val original = "짧은 문장입니다."
        val response = responseBody("가".repeat(80))
        val corrector = GeminiSentenceCorrector(
            apiKey = "test-api-key",
            transport = CaptureTransport(responseBody = response)
        )
        assertEquals(original, corrector.correct(original))
    }

    @Test
    fun testNewlineInjectionReturnsOriginal() = runBlocking {
        val original = "오늘 날씨가 좋아요."
        val response = responseBody("오늘 날씨가\n좋아요.")
        val corrector = GeminiSentenceCorrector(
            apiKey = "test-api-key",
            transport = CaptureTransport(responseBody = response)
        )
        assertEquals(original, corrector.correct(original))
    }

    @Test
    fun testCleansMarkdownFenceAndSurroundingQuotes() = runBlocking {
        val original = "오늘 날씨가 좋아요."
        val cases = listOf(
            "```\n오늘 날씨가 좋아요.\n```",
            "```text\n오늘 날씨가 좋아요.\n```",
            "\"오늘 날씨가 좋아요.\"",
            "'오늘 날씨가 좋아요.'",
            "\u201C오늘 날씨가 좋아요.\u201D",
            "\u2018오늘 날씨가 좋아요.\u2019",
            "「오늘 날씨가 좋아요.」"
        )
        for (responseText in cases) {
            val corrector = GeminiSentenceCorrector(
                apiKey = "test-api-key",
                transport = CaptureTransport(responseBody = responseBody(responseText))
            )
            assertEquals(responseText, original, corrector.correct(original))
        }
    }

    @Test
    fun testKeepsQuotesWhenOriginalUsesSameQuotes() = runBlocking {
        val original = "\"오늘 날씨가 좋아요.\""
        val corrector = GeminiSentenceCorrector(
            apiKey = "test-api-key",
            transport = CaptureTransport(responseBody = responseBody("\"오늘 날씨가 좋아요.\""))
        )
        assertEquals(original, corrector.correct(original))
    }

    @Test
    fun testEmptyResponseReturnsOriginal() = runBlocking {
        val original = "오늘 날씨가 좋아요."
        val corrector = GeminiSentenceCorrector(
            apiKey = "test-api-key",
            transport = CaptureTransport(responseBody = "{\"candidates\":[]}")
        )
        assertEquals(original, corrector.correct(original))
    }

    @Test
    fun testInvalidResponseJSONThrows() = runBlocking {
        val corrector = GeminiSentenceCorrector(
            apiKey = "test-api-key",
            transport = CaptureTransport(responseBody = "not json")
        )
        try {
            corrector.correct("오늘 날씨가 좋아요.")
            fail("Expected invalid response error")
        } catch (error: CorrectionException) {
            assertEquals("Gemini 응답을 해석할 수 없습니다.", error.message)
        }
    }

    @Test
    fun testNormalizationHelpers() {
        assertNull(GeminiSentenceCorrector.normalizedAPIKey(null))
        assertNull(GeminiSentenceCorrector.normalizedAPIKey(""))
        assertNull(GeminiSentenceCorrector.normalizedAPIKey("  \n"))
        assertNull(GeminiSentenceCorrector.normalizedAPIKey("\"\""))
        assertNull(GeminiSentenceCorrector.normalizedAPIKey("\"\$(GEMINI_API_KEY)\""))
        assertNull(GeminiSentenceCorrector.normalizedAPIKey("\$(GEMINI_API_KEY)"))
        assertEquals(
            "test-key-123",
            GeminiSentenceCorrector.normalizedAPIKey("  test-key-123 \n")
        )

        assertEquals("gemini-3.5-flash-lite", GeminiSentenceCorrector.normalizedModel(null))
        assertEquals("gemini-3.5-flash-lite", GeminiSentenceCorrector.normalizedModel("  "))
        assertEquals(
            "gemini-3.5-flash-lite",
            GeminiSentenceCorrector.normalizedModel("\$(GEMINI_MODEL)")
        )
        assertEquals(
            "gemini-custom",
            GeminiSentenceCorrector.normalizedModel(" gemini-custom ")
        )

        val corrector = GeminiSentenceCorrector(apiKey = "test-key", model = "")
        assertEquals("gemini-3.5-flash-lite", corrector.model)
        assertEquals(CorrectorAvailability.Available, corrector.availability)
    }

    @Test
    fun testFactoryGeminiCorrectionAndTranslationUseDefaultModelAndTimeouts() = runBlocking {
        val correctionTransport = CaptureTransport(responseBody = responseBody("오늘 회의는 세 시에 시작할 수 있을까요."))
        val corrector = SentenceCorrectorFactory.create(
            provider = com.scott.koautocorrectkeyboard.core.CorrectionProvider.GEMINI,
            geminiModel = null,
            openAIModel = null,
            claudeModel = null,
            apiKey = "factory-key",
            transport = correctionTransport
        ) as GeminiSentenceCorrector
        assertEquals(GeminiSentenceCorrector.defaultModel, corrector.model)
        assertEquals(12_000, corrector.timeoutMs)
        corrector.correct("오늘 회의는 세시에 시작할수 있을까요.")

        val correctionRequest = correctionTransport.request!!
        val correctionUri = URI(correctionRequest.url)
        assertEquals("generativelanguage.googleapis.com", correctionUri.host)
        assertEquals(
            "/v1beta/models/${GeminiSentenceCorrector.defaultModel}:generateContent",
            correctionUri.path
        )
        assertNull(correctionUri.rawQuery)
        assertEquals("factory-key", correctionRequest.headers["x-goog-api-key"])
        assertFalse(correctionRequest.url.contains("factory-key"))
        assertEquals(10_000, correctionRequest.connectTimeoutMs)
        assertEquals(12_000, correctionRequest.readTimeoutMs)

        val translationTransport = CaptureTransport(responseBody = responseBody("The meeting starts at three."))
        val transformer = SentenceCorrectorFactory.createTransformer(
            provider = com.scott.koautocorrectkeyboard.core.CorrectionProvider.GEMINI,
            geminiModel = null,
            openAIModel = null,
            claudeModel = null,
            apiKey = "factory-key",
            transport = translationTransport
        ) as GeminiSentenceCorrector
        assertEquals(GeminiSentenceCorrector.defaultModel, transformer.model)
        assertEquals(20_000, transformer.timeoutMs)
        transformer.transform(
            TextTransformRequest(
                text = "오늘 회의는 세시에 시작할수 있을까요.",
                mode = AIEditorTab.TRANSLATE
            )
        )

        val translationRequest = translationTransport.request!!
        val translationUri = URI(translationRequest.url)
        assertEquals(
            "/v1beta/models/${GeminiSentenceCorrector.defaultModel}:generateContent",
            translationUri.path
        )
        assertNull(translationUri.rawQuery)
        assertEquals(10_000, translationRequest.connectTimeoutMs)
        assertEquals(20_000, translationRequest.readTimeoutMs)
    }

    @Test
    fun testNonAsciiOrUnsafeKeyGivesClearKoreanMessage() = runBlocking {
        val keys = listOf("한글키", "key\nheader", "key with space", "키-123")
        for (key in keys) {
            val transport = CaptureTransport(responseBody = responseBody("오늘 날씨가 좋아요."))
            val corrector = GeminiSentenceCorrector(apiKey = key, transport = transport)
            assertEquals(
                CorrectorAvailability.Unavailable(GeminiSentenceCorrector.INVALID_KEY_MESSAGE),
                corrector.availability
            )
            assertFalse(corrector.hasAPIKey)
            try {
                corrector.correct("오늘 날씨가 좋아요.")
                fail("Expected invalid key error")
            } catch (error: CorrectionException) {
                assertEquals(GeminiSentenceCorrector.INVALID_KEY_MESSAGE, error.message)
            }
        }
    }
}
