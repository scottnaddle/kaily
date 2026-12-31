package com.scott.koautocorrectkeyboard

import com.scott.koautocorrectkeyboard.core.CorrectionException
import com.scott.koautocorrectkeyboard.core.CorrectorAvailability
import com.scott.koautocorrectkeyboard.core.HttpRequest
import com.scott.koautocorrectkeyboard.core.HttpResponse
import com.scott.koautocorrectkeyboard.core.HttpTransport
import com.scott.koautocorrectkeyboard.core.OpenAISentenceCorrector
import kotlinx.coroutines.runBlocking
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class OpenAISentenceCorrectorTest {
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

    private fun responseBody(text: String): String {
        return JSONObject().put(
            "choices",
            JSONArray().put(
                JSONObject().put(
                    "message",
                    JSONObject()
                        .put("role", "assistant")
                        .put("content", text)
                )
            )
        ).toString()
    }

    @Test
    fun testValidFixSendsExpectedRequestAndReturnsCorrectedText() = runBlocking {
        val transport = CaptureTransport(
            responseBody = responseBody("오늘 점심 뭐 먹지 너무 배고프다")
        )
        val corrector = OpenAISentenceCorrector(
            apiKey = "test-openai-key",
            model = "gpt-test-model",
            transport = transport,
            timeoutMs = 5000
        )

        assertEquals(CorrectorAvailability.Available, corrector.availability)
        assertTrue(corrector.hasAPIKey)
        assertEquals("gpt-test-model", corrector.model)

        val original = "오늘 점싱 머먹지 너무 배고프다"
        val result = corrector.correct(original)
        assertEquals("오늘 점심 뭐 먹지 너무 배고프다", result)

        val request = transport.request!!
        assertEquals("POST", request.method)
        assertEquals(10_000, request.connectTimeoutMs)
        assertEquals(5000, request.readTimeoutMs)
        assertEquals("https://api.openai.com/v1/chat/completions", request.url)
        assertEquals("application/json", request.headers["Content-Type"])
        assertEquals("Bearer test-openai-key", request.headers["Authorization"])

        val json = JSONObject(request.body!!)
        assertEquals("gpt-test-model", json.getString("model"))
        assertEquals(0.0, json.getDouble("temperature"), 0.0001)
        assertFalse(json.has("reasoning_effort"))

        val messages = json.getJSONArray("messages")
        assertEquals(2, messages.length())
        assertEquals("system", messages.getJSONObject(0).getString("role"))
        val systemText = messages.getJSONObject(0).getString("content")
        assertTrue(systemText.contains("한국어 맞춤법, 띄어쓰기, 문맥 교정기"))
        assertTrue(systemText.contains("문맥"))
        assertTrue(systemText.contains("내력"))
        assertTrue(systemText.contains("매력"))
        assertTrue(systemText.contains("그런 것 같아"))
        assertTrue(systemText.contains("모든 문장"))
        assertEquals("user", messages.getJSONObject(1).getString("role"))
        val prompt = messages.getJSONObject(1).getString("content")
        assertTrue(prompt.startsWith("다음 한국어 텍스트를 문맥에 맞게 교정해 주세요:"))
        assertTrue(prompt.contains(original))
    }

    @Test
    fun testMultiSentenceCorrectionResponseIsReturned() = runBlocking {
        val original = "그런것 같어. 나이 들었는데도 내력이 있어."
        val corrected = "그런 것 같아. 나이 들었는데도 매력이 있어."
        val corrector = OpenAISentenceCorrector(
            apiKey = "test-api-key",
            transport = CaptureTransport(responseBody = responseBody(corrected))
        )
        assertEquals(corrected, corrector.correct(original))
    }

    @Test
    fun testMissingAPIKeyReportsUnavailableAndThrows() = runBlocking {
        val transport = CaptureTransport(responseBody = "{}")
        for (key in listOf(null, "", "   ", "\$(OPENAI_API_KEY)")) {
            val corrector = OpenAISentenceCorrector(
                apiKey = key,
                transport = transport
            )
            assertEquals(
                CorrectorAvailability.Unavailable("OpenAI API 키가 설정되지 않았습니다."),
                corrector.availability
            )
            assertFalse(corrector.hasAPIKey)
            try {
                corrector.correct("오늘 날씨가 좋아요.")
                fail("Expected unavailable error")
            } catch (error: CorrectionException) {
                assertEquals("OpenAI API 키가 설정되지 않았습니다.", error.message)
            }
        }
        assertEquals(0, transport.callCount)
    }

    @Test
    fun testModelReasoningAndTemperatureRules() = runBlocking {
        val cases = listOf(
            Triple("gpt-6-luna", "none", true),
            Triple("gpt-6.1-terra", "none", true),
            Triple("gpt-6-astra-1", "low", false),
            Triple("gpt-6.1-sol", "low", false),
            Triple("gpt-4o-mini", null, true)
        )
        for ((model, expectedReasoning, expectTemperature) in cases) {
            val transport = CaptureTransport(responseBody = responseBody("오늘 날씨가 좋아요."))
            val corrector = OpenAISentenceCorrector(
                apiKey = "test-key",
                model = model,
                transport = transport
            )
            corrector.correct("오늘날씨가 좋아요.")
            val json = JSONObject(transport.request!!.body!!)
            if (expectedReasoning == null) {
                assertFalse(model, json.has("reasoning_effort"))
            } else {
                assertEquals(model, expectedReasoning, json.getString("reasoning_effort"))
            }
            if (expectTemperature) {
                assertEquals(model, 0.0, json.getDouble("temperature"), 0.0001)
            } else {
                assertFalse(model, json.has("temperature"))
            }
        }
    }

    @Test
    fun testAutoMigratesGPT41Nano() = runBlocking {
        assertEquals("gpt-6-luna", OpenAISentenceCorrector.normalizedModel("gpt-4.1-nano"))
        assertEquals("gpt-6-luna", OpenAISentenceCorrector.normalizedModel("GPT-4.1-NANO"))
        val transport = CaptureTransport(responseBody = responseBody("오늘 날씨가 좋아요."))
        val corrector = OpenAISentenceCorrector(
            apiKey = "test-key",
            model = "gpt-4.1-nano",
            transport = transport
        )
        assertEquals("gpt-6-luna", corrector.model)
        corrector.correct("오늘날씨가 좋아요.")
        val json = JSONObject(transport.request!!.body!!)
        assertEquals("gpt-6-luna", json.getString("model"))
        assertEquals("none", json.getString("reasoning_effort"))
    }

    @Test
    fun testHTTPErrorStatusIncludesLargestErrorMessageWithoutLeakingKey() = runBlocking {
        val secretKey = "secret-openai-key-12345"
        for (status in listOf(401, 429, 500)) {
            val transport = CaptureTransport(
                status = status,
                responseBody = "{\"error\":{\"message\":\"failure\"}}"
            )
            val corrector = OpenAISentenceCorrector(apiKey = secretKey, transport = transport)
            try {
                corrector.correct("오늘 날씨가 좋아요.")
                fail("Expected generation failed")
            } catch (error: CorrectionException) {
                val message = error.message ?: ""
                assertTrue(message.contains("HTTP $status"))
                assertFalse(message.contains("failure"))
                assertFalse(message.contains(secretKey))
            }
        }
    }

    @Test
    fun testLengthDriftOverThirtyPercentReturnsOriginal() = runBlocking {
        val original = "짧은 문장입니다."
        val corrector = OpenAISentenceCorrector(
            apiKey = "test-key",
            transport = CaptureTransport(responseBody = responseBody("가".repeat(80)))
        )
        assertEquals(original, corrector.correct(original))
    }

    @Test
    fun testNewlineInjectionReturnsOriginal() = runBlocking {
        val original = "오늘 날씨가 좋아요."
        val corrector = OpenAISentenceCorrector(
            apiKey = "test-key",
            transport = CaptureTransport(responseBody = responseBody("오늘 날씨가\n좋아요."))
        )
        assertEquals(original, corrector.correct(original))
    }

    @Test
    fun testCleansMarkdownFenceAndSurroundingQuotes() = runBlocking {
        val original = "오늘 날씨가 좋아요."
        val fence = "```"
        val cases = listOf(
            "$fence\n오늘 날씨가 좋아요.\n$fence",
            "${fence}text\n오늘 날씨가 좋아요.\n$fence",
            "\"오늘 날씨가 좋아요.\"",
            "'오늘 날씨가 좋아요.'",
            "\u201C오늘 날씨가 좋아요.\u201D",
            "\u2018오늘 날씨가 좋아요.\u2019",
            "「오늘 날씨가 좋아요.」"
        )
        for (responseText in cases) {
            val corrector = OpenAISentenceCorrector(
                apiKey = "test-key",
                transport = CaptureTransport(responseBody = responseBody(responseText))
            )
            assertEquals(responseText, original, corrector.correct(original))
        }
    }

    @Test
    fun testEmptyResponseReturnsOriginal() = runBlocking {
        val original = "오늘 날씨가 좋아요."
        val corrector = OpenAISentenceCorrector(
            apiKey = "test-key",
            transport = CaptureTransport(responseBody = "{\"choices\":[]}")
        )
        assertEquals(original, corrector.correct(original))
    }

    @Test
    fun testNormalizationAndDefaultModel() {
        assertEquals("gpt-6-luna", OpenAISentenceCorrector.defaultModel)
        assertNull(OpenAISentenceCorrector.normalizedAPIKey("\$(OPENAI_API_KEY)"))
        assertEquals("gpt-6-luna", OpenAISentenceCorrector.normalizedModel(null))
        assertEquals("gpt-6-luna", OpenAISentenceCorrector.normalizedModel("\$(OPENAI_MODEL)"))
        assertEquals("gpt-4o-mini", OpenAISentenceCorrector.normalizedModel(" gpt-4o-mini "))
        assertEquals("gpt-6-luna", OpenAISentenceCorrector.normalizedModel(""))
        val corrector = OpenAISentenceCorrector(apiKey = "k", model = "")
        assertEquals("gpt-6-luna", corrector.model)
    }

    @Test
    fun testIsValidAndCleanHelpers() {
        assertEquals("오늘 날씨가 좋아요.", OpenAISentenceCorrector.clean("\"오늘 날씨가 좋아요.\"", "오늘날씨"))
        assertFalse(OpenAISentenceCorrector.isValid("짧은 문장입니다.", "가".repeat(80)))
        assertTrue(OpenAISentenceCorrector.isValid("오늘 날씨가 좋아요.", "오늘 날씨가 좋아요."))
        assertFalse(OpenAISentenceCorrector.isValid("오늘 날씨가 좋아요.", "오늘 날씨가\n좋아요."))
    }
}
