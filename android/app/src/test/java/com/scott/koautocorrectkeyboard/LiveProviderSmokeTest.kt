package com.scott.koautocorrectkeyboard

import com.scott.koautocorrectkeyboard.core.AIEditorTab
import com.scott.koautocorrectkeyboard.core.CorrectionException
import com.scott.koautocorrectkeyboard.core.CorrectionProvider
import com.scott.koautocorrectkeyboard.core.HttpRequest
import com.scott.koautocorrectkeyboard.core.HttpResponse
import com.scott.koautocorrectkeyboard.core.HttpTransport
import com.scott.koautocorrectkeyboard.core.HttpURLConnectionTransport
import com.scott.koautocorrectkeyboard.core.SentenceCorrectorFactory
import com.scott.koautocorrectkeyboard.core.TextTransformRequest
import com.scott.koautocorrectkeyboard.core.TransportFailure
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.fail
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.util.concurrent.CopyOnWriteArrayList

class LiveProviderSmokeTest {
    private data class RequestRecord(
        val statusCode: Int?,
        val elapsedMs: Long,
        val failureClass: String?
    )

    private class RecordingTransport(private val delegate: HttpTransport) : HttpTransport {
        private val records = CopyOnWriteArrayList<RequestRecord>()

        fun recordCount(): Int = records.size

        fun singleSince(startIndex: Int, operation: String): RequestRecord {
            val count = records.size - startIndex
            assertEquals("$operation should send exactly one request", 1, count)
            return records[startIndex]
        }

        override suspend fun execute(request: HttpRequest): HttpResponse {
            val started = System.nanoTime()
            return try {
                val response = delegate.execute(request)
                records.add(
                    RequestRecord(
                        statusCode = response.statusCode,
                        elapsedMs = elapsedMillis(started),
                        failureClass = null
                    )
                )
                response
            } catch (error: Exception) {
                records.add(
                    RequestRecord(
                        statusCode = null,
                        elapsedMs = elapsedMillis(started),
                        failureClass = error.javaClass.simpleName
                    )
                )
                throw error
            }
        }

        private fun elapsedMillis(started: Long): Long =
            (System.nanoTime() - started) / 1_000_000L
    }

    private fun runLiveSmoke(
        provider: CorrectionProvider,
        envName: String,
        baseUrl: String? = null
    ) {
        assumeTrue("HAILY_LIVE is not enabled", System.getenv("HAILY_LIVE") == "1")
        val key = System.getenv(envName)
        assumeTrue("$envName is not set", !key.isNullOrBlank())

        val transport = RecordingTransport(HttpURLConnectionTransport())
        val corrector = SentenceCorrectorFactory.create(
            provider = provider,
            geminiModel = null,
            openAIModel = null,
            claudeModel = null,
            apiKey = key,
            transport = transport,
            proxyBaseUrl = baseUrl,
            proxyToken = if (provider == CorrectionProvider.MANAGED_PROXY) key else null
        )
        val transformer = SentenceCorrectorFactory.createTransformer(
            provider = provider,
            geminiModel = null,
            openAIModel = null,
            claudeModel = null,
            apiKey = key,
            transport = transport,
            proxyBaseUrl = baseUrl,
            proxyToken = if (provider == CorrectionProvider.MANAGED_PROXY) key else null
        )

        val sampleSentence = "오늘 회의는 세시에 시작할수 있을까요."
        runBlocking {
            runOperation(provider, "correction", transport) {
                corrector.correct(sampleSentence)
            }
            runOperation(provider, "translation", transport) {
                transformer.transform(
                    TextTransformRequest(
                        text = sampleSentence,
                        mode = AIEditorTab.TRANSLATE
                    )
                )
            }
        }
    }

    private suspend fun runOperation(
        provider: CorrectionProvider,
        operation: String,
        transport: RecordingTransport,
        block: suspend () -> String
    ) {
        val startIndex = transport.recordCount()
        try {
            block()
            val record = transport.singleSince(startIndex, operation)
            println(
                "HAILY_LIVE provider=${provider.displayName} operation=$operation " +
                    "outcome=success httpStatus=${record.statusCode ?: "none"} " +
                    "elapsedMs=${record.elapsedMs}"
            )
        } catch (error: CorrectionException) {
            val record = transport.singleSince(startIndex, operation)
            val status = error.statusCode
            val cause = firstTransportFailure(error)
            if (cause != null) {
                println(
                    "HAILY_LIVE provider=${provider.displayName} operation=$operation " +
                        "outcome=${cause.javaClass.simpleName} " +
                        "httpStatus=${record.statusCode ?: "none"} elapsedMs=${record.elapsedMs}"
                )
                fail("$operation hit TransportFailure: ${cause.javaClass.simpleName}")
            }
            if (status != null) {
                println(
                    "HAILY_LIVE provider=${provider.displayName} operation=$operation " +
                        "outcome=HTTP $status httpStatus=${record.statusCode ?: "none"} " +
                        "elapsedMs=${record.elapsedMs}"
                )
            } else {
                val name = (error.cause ?: error).javaClass.simpleName
                println(
                    "HAILY_LIVE provider=${provider.displayName} operation=$operation " +
                        "outcome=$name httpStatus=${record.statusCode ?: "none"} " +
                        "elapsedMs=${record.elapsedMs}"
                )
            }
            assertNotNull("$operation expected a mapped HTTP error or success", status)
        } catch (error: TransportFailure) {
            val record = transport.singleSince(startIndex, operation)
            println(
                "HAILY_LIVE provider=${provider.displayName} operation=$operation " +
                    "outcome=${error.javaClass.simpleName} " +
                    "httpStatus=${record.statusCode ?: "none"} elapsedMs=${record.elapsedMs}"
            )
            fail("$operation hit TransportFailure: ${error.javaClass.simpleName}")
        } catch (error: Exception) {
            val record = transport.singleSince(startIndex, operation)
            println(
                "HAILY_LIVE provider=${provider.displayName} operation=$operation " +
                    "outcome=${error.javaClass.simpleName} " +
                    "httpStatus=${record.statusCode ?: "none"} elapsedMs=${record.elapsedMs}"
            )
            throw error
        }
    }

    private fun firstTransportFailure(error: Throwable): TransportFailure? {
        var current: Throwable? = error
        while (current != null) {
            if (current is TransportFailure) return current
            current = current.cause
        }
        return null
    }

    @Test
    fun geminiLiveSmoke() = runLiveSmoke(CorrectionProvider.GEMINI, "GEMINI_API_KEY")

    @Test
    fun openAILiveSmoke() = runLiveSmoke(CorrectionProvider.OPENAI, "OPENAI_API_KEY")

    @Test
    fun claudeLiveSmoke() = runLiveSmoke(CorrectionProvider.CLAUDE, "ANTHROPIC_API_KEY")

    @Test
    fun managedProxyLiveSmoke() = runLiveSmoke(
        CorrectionProvider.MANAGED_PROXY,
        "HAILY_PROXY_TOKEN"
    )
}
