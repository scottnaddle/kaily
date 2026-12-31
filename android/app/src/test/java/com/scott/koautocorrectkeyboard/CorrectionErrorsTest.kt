package com.scott.koautocorrectkeyboard

import com.scott.koautocorrectkeyboard.core.AIEditorTab
import com.scott.koautocorrectkeyboard.core.ClaudeSentenceCorrector
import com.scott.koautocorrectkeyboard.core.CorrectionErrors
import com.scott.koautocorrectkeyboard.core.CorrectionException
import com.scott.koautocorrectkeyboard.core.CorrectionProvider
import com.scott.koautocorrectkeyboard.core.GeminiSentenceCorrector
import com.scott.koautocorrectkeyboard.core.HttpTransport
import com.scott.koautocorrectkeyboard.core.ManagedProxySentenceCorrector
import com.scott.koautocorrectkeyboard.core.OpenAISentenceCorrector
import com.scott.koautocorrectkeyboard.core.SentenceCorrectorFactory
import com.scott.koautocorrectkeyboard.core.TextTransformRequest
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.fail
import org.junit.Test
import java.io.IOException
import java.net.ConnectException
import java.net.NoRouteToHostException
import java.net.SocketException
import java.net.SocketTimeoutException
import java.net.UnknownHostException
import javax.net.ssl.SSLHandshakeException

class CorrectionErrorsTest {
    private enum class Operation { CORRECT, TRANSFORM }

    private suspend fun runOperation(
        provider: CorrectionProvider,
        transport: HttpTransport,
        operation: Operation
    ) {
        val request = TextTransformRequest(
            text = "오늘날씨가좋아요.",
            mode = AIEditorTab.TRANSLATE
        )
        when (provider) {
            CorrectionProvider.GEMINI -> {
                val corrector = GeminiSentenceCorrector(
                    apiKey = "test-key",
                    transport = transport
                )
                if (operation == Operation.CORRECT) {
                    corrector.correct(request.text)
                } else {
                    corrector.transform(request)
                }
            }
            CorrectionProvider.OPENAI -> {
                val corrector = OpenAISentenceCorrector(
                    apiKey = "test-key",
                    transport = transport
                )
                if (operation == Operation.CORRECT) {
                    corrector.correct(request.text)
                } else {
                    corrector.transform(request)
                }
            }
            CorrectionProvider.CLAUDE -> {
                val corrector = ClaudeSentenceCorrector(
                    apiKey = "test-key",
                    transport = transport
                )
                if (operation == Operation.CORRECT) {
                    corrector.correct(request.text)
                } else {
                    corrector.transform(request)
                }
            }
            CorrectionProvider.MANAGED_PROXY -> {
                val corrector = ManagedProxySentenceCorrector(
                    token = "test-token",
                    baseUrl = "https://proxy.example.com",
                    transport = transport
                )
                if (operation == Operation.CORRECT) {
                    corrector.correct(request.text)
                } else {
                    corrector.transform(request)
                }
            }
        }
    }

    private suspend fun expectMessage(
        provider: CorrectionProvider,
        operation: Operation,
        transport: HttpTransport,
        expected: String
    ) {
        try {
            runOperation(provider, transport, operation)
            fail("Expected correction error for $provider/$operation")
        } catch (error: CorrectionException) {
            assertEquals(expected, error.message)
            assertFalse(error.message.orEmpty().contains("test-key"))
            assertFalse(error.message.orEmpty().contains("test-token"))
            assertFalse(error.message.orEmpty().contains("proxy.example.com"))
        }
    }

    @Test
    fun testTransportFailuresMapForAllCorrectorsAndOperations() = runBlocking {
        val cases: List<Pair<Exception, String>> = listOf(
            SocketTimeoutException("slow") to CorrectionErrors.TIMEOUT_MESSAGE,
            UnknownHostException("example.invalid") to CorrectionErrors.NO_INTERNET_MESSAGE,
            ConnectException("refused") to CorrectionErrors.NO_INTERNET_MESSAGE,
            NoRouteToHostException("no route") to CorrectionErrors.NO_INTERNET_MESSAGE,
            SecurityException("permission") to CorrectionErrors.BLOCKED_MESSAGE,
            SocketException("EPERM") to CorrectionErrors.BLOCKED_MESSAGE,
            SocketException("EACCES") to CorrectionErrors.BLOCKED_MESSAGE,
            SSLHandshakeException("handshake") to CorrectionErrors.TLS_MESSAGE,
            IOException("boom") to "네트워크 오류 (IOException)",
            RuntimeException("boom") to "네트워크 오류 (RuntimeException)"
        )
        for (provider in CorrectionProvider.entries) {
            for (operation in Operation.entries) {
                for ((failure, expected) in cases) {
                    val transport = FakeHttpTransport()
                    transport.error = failure
                    expectMessage(provider, operation, transport, expected)
                }
            }
        }
    }

    @Test
    fun testHttpStatusesMapForAllCorrectorsAndOperations() = runBlocking {
        val statuses = listOf(400, 401, 402, 403, 404, 429, 500)
        for (provider in CorrectionProvider.entries) {
            val engine = when (provider) {
                CorrectionProvider.GEMINI -> "Gemini"
                CorrectionProvider.OPENAI -> "OpenAI"
                CorrectionProvider.CLAUDE -> "Claude"
                CorrectionProvider.MANAGED_PROXY -> "간편구독"
            }
            for (operation in Operation.entries) {
                for (status in statuses) {
                    val transport = FakeHttpTransport()
                    val body = if (provider == CorrectionProvider.MANAGED_PROXY) {
                        "{\"error\":\"secret-response-body\"}"
                    } else {
                        "{\"error\":{\"message\":\"secret-response-body\"}}"
                    }
                    transport.enqueue(status, body)
                    val expected = when {
                        provider == CorrectionProvider.MANAGED_PROXY && status == 401 ->
                            ManagedProxySentenceCorrector.AUTH_EXPIRED_MESSAGE
                        provider == CorrectionProvider.MANAGED_PROXY && status == 404 ->
                            ManagedProxySentenceCorrector.SERVER_NOT_READY_MESSAGE
                        provider == CorrectionProvider.MANAGED_PROXY && status == 429 ->
                            ManagedProxySentenceCorrector.QUOTA_EXCEEDED_MESSAGE
                        else -> CorrectionErrors.httpMessage(engine, status)
                    }
                    expectMessage(provider, operation, transport, expected)
                    assertFalse(expected.contains("secret-response-body"))
                }
            }
        }
    }

    @Test
    fun testGeminiInvalidKey400IsDistinguishedFromGeneric400() = runBlocking {
        val invalidKeyTransport = FakeHttpTransport()
        invalidKeyTransport.enqueue(
            400,
            "{\"error\":{\"message\":\"API key not valid. Please pass a valid API key.\"}}"
        )
        val invalidKey = GeminiSentenceCorrector(
            apiKey = "test-key",
            transport = invalidKeyTransport
        )
        try {
            invalidKey.correct("오늘날씨가좋아요.")
            fail("Expected Gemini 400")
        } catch (error: CorrectionException) {
            assertEquals(
                "Gemini API 키가 올바르지 않거나 만료됐어요. (HTTP 400)",
                error.message
            )
            assertEquals(400, error.statusCode)
        }

        val invalidModelTransport = FakeHttpTransport()
        invalidModelTransport.enqueue(
            400,
            "{\"error\":{\"message\":\"models/unknown-model is not found\"}}"
        )
        val invalidModel = GeminiSentenceCorrector(
            apiKey = "test-key",
            transport = invalidModelTransport
        )
        try {
            invalidModel.correct("오늘날씨가좋아요.")
            fail("Expected Gemini 400")
        } catch (error: CorrectionException) {
            assertEquals("Gemini 요청 오류(400): 키·모델 확인", error.message)
            assertEquals(400, error.statusCode)
        }
    }

    @Test
    fun testFactoryTimeoutsAndExplicitOverrides() {
        val transport = FakeHttpTransport()
        val gemini = SentenceCorrectorFactory.create(
            provider = CorrectionProvider.GEMINI,
            geminiModel = null,
            openAIModel = null,
            claudeModel = null,
            apiKey = "test-key",
            transport = transport
        ) as GeminiSentenceCorrector
        assertEquals(12_000, gemini.timeoutMs)

        val openAITransformer = SentenceCorrectorFactory.createTransformer(
            provider = CorrectionProvider.OPENAI,
            geminiModel = null,
            openAIModel = null,
            claudeModel = null,
            apiKey = "test-key",
            transport = transport
        ) as OpenAISentenceCorrector
        assertEquals(20_000, openAITransformer.timeoutMs)

        val claudeTransformer = SentenceCorrectorFactory.createTransformer(
            provider = CorrectionProvider.CLAUDE,
            geminiModel = null,
            openAIModel = null,
            claudeModel = null,
            apiKey = "test-key",
            transport = transport
        ) as ClaudeSentenceCorrector
        assertEquals(20_000, claudeTransformer.timeoutMs)

        val managedCorrector = SentenceCorrectorFactory.create(
            provider = CorrectionProvider.MANAGED_PROXY,
            geminiModel = null,
            openAIModel = null,
            claudeModel = null,
            apiKey = "test-token",
            transport = transport
        ) as ManagedProxySentenceCorrector
        assertEquals(15_000, managedCorrector.timeoutMs)

        val managedTransformer = SentenceCorrectorFactory.createTransformer(
            provider = CorrectionProvider.MANAGED_PROXY,
            geminiModel = null,
            openAIModel = null,
            claudeModel = null,
            apiKey = "test-token",
            transport = transport
        ) as ManagedProxySentenceCorrector
        assertEquals(15_000, managedTransformer.timeoutMs)

        val shortTimeout = SentenceCorrectorFactory.create(
            provider = CorrectionProvider.MANAGED_PROXY,
            geminiModel = null,
            openAIModel = null,
            claudeModel = null,
            apiKey = "test-token",
            transport = transport,
            timeoutMs = 5000
        ) as ManagedProxySentenceCorrector
        assertEquals(5000, shortTimeout.timeoutMs)

        val shortTransformer = SentenceCorrectorFactory.createTransformer(
            provider = CorrectionProvider.GEMINI,
            geminiModel = null,
            openAIModel = null,
            claudeModel = null,
            apiKey = "test-key",
            transport = transport,
            timeoutMs = 2500
        ) as GeminiSentenceCorrector
        assertEquals(2500, shortTransformer.timeoutMs)
    }
}
