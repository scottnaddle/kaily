package com.scott.koautocorrectkeyboard.core

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.BufferedReader
import java.io.IOException
import java.io.InputStreamReader
import java.net.ConnectException
import java.net.HttpURLConnection
import java.net.NoRouteToHostException
import java.net.SocketException
import java.net.SocketTimeoutException
import java.net.URL
import java.net.UnknownHostException
import javax.net.ssl.SSLException

enum class CorrectionProvider(val displayName: String, val shortName: String) {
    GEMINI("Gemini", "Gemini"),
    OPENAI("OpenAI (GPT)", "GPT"),
    CLAUDE("Claude (Haiku 5.5)", "Claude"),
    MANAGED_PROXY("간편 구독", "간편구독");

    companion object {
        fun fromStored(raw: String?): CorrectionProvider {
            return when (raw?.lowercase()) {
                "openai" -> OPENAI
                "claude" -> CLAUDE
                "managed_proxy", "managedproxy", "proxy" -> MANAGED_PROXY
                "gemini" -> GEMINI
                else -> GEMINI
            }
        }
    }
}

sealed class CorrectorAvailability {
    object Available : CorrectorAvailability()
    data class Unavailable(val reason: String) : CorrectorAvailability()

    val isAvailable: Boolean
        get() = this is Available
}

open class CorrectionException(
    message: String,
    cause: Throwable? = null,
    val statusCode: Int? = null
) : Exception(message, cause)

class CorrectionUnavailableException(message: String) : CorrectionException(message)

interface SentenceCorrector {
    val availability: CorrectorAvailability
    suspend fun correct(sentence: String): String

    suspend fun correct(sentence: String, manual: Boolean): String = correct(sentence)
}

sealed class TransportFailure(cause: Throwable?) : IOException(cause?.javaClass?.simpleName, cause) {
    class Timeout(cause: Throwable) : TransportFailure(cause)
    class NoInternet(cause: Throwable) : TransportFailure(cause)
    class Blocked(cause: Throwable) : TransportFailure(cause)
    class Tls(cause: Throwable) : TransportFailure(cause)
    class Other(val className: String, cause: Throwable? = null) : TransportFailure(cause)

    companion object {
        fun from(error: Throwable): TransportFailure {
            if (error is TransportFailure) return error
            return when (error) {
                is SocketTimeoutException -> Timeout(error)
                is SSLException -> Tls(error)
                is UnknownHostException,
                is ConnectException,
                is NoRouteToHostException -> NoInternet(error)
                is SecurityException -> Blocked(error)
                is SocketException -> {
                    val message = error.message.orEmpty()
                    if (message.contains("EPERM") || message.contains("EACCES")) {
                        Blocked(error)
                    } else {
                        Other(error.javaClass.simpleName, error)
                    }
                }
                else -> Other(error.javaClass.simpleName, error)
            }
        }
    }
}

data class HttpRequest(
    val url: String,
    val method: String = "POST",
    val headers: Map<String, String> = emptyMap(),
    val body: String? = null,
    val connectTimeoutMs: Int = DEFAULT_CONNECT_TIMEOUT_MS,
    val readTimeoutMs: Int = DEFAULT_READ_TIMEOUT_MS
) {
    companion object {
        const val DEFAULT_CONNECT_TIMEOUT_MS = 10_000
        const val DEFAULT_READ_TIMEOUT_MS = 12_000
    }
}

data class HttpResponse(
    val statusCode: Int,
    val body: String
)

interface HttpTransport {
    suspend fun execute(request: HttpRequest): HttpResponse
}

class HttpURLConnectionTransport : HttpTransport {
    override suspend fun execute(request: HttpRequest): HttpResponse = withContext(Dispatchers.IO) {
        try {
            val connection = URL(request.url).openConnection() as HttpURLConnection
            try {
                connection.requestMethod = request.method
                connection.connectTimeout = request.connectTimeoutMs
                connection.readTimeout = request.readTimeoutMs
                connection.instanceFollowRedirects = false
                request.headers.forEach { (name, value) ->
                    connection.setRequestProperty(name, value)
                }
                if (request.body != null) {
                    connection.doOutput = true
                    connection.outputStream.use { output ->
                        output.write(request.body.toByteArray(Charsets.UTF_8))
                    }
                }
                val status = connection.responseCode
                val stream = if (status in 200..299) {
                    connection.inputStream
                } else {
                    connection.errorStream ?: runCatching { connection.inputStream }.getOrNull()
                }
                val body = stream?.use { input ->
                    BufferedReader(InputStreamReader(input, Charsets.UTF_8)).readText()
                } ?: ""
                HttpResponse(statusCode = status, body = body)
            } finally {
                connection.disconnect()
            }
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (failure: TransportFailure) {
            throw failure
        } catch (error: Exception) {
            throw TransportFailure.from(error)
        }
    }
}

data class CorrectionSettings(
    val autoAssistMode: AutoAssistMode = AutoAssistMode.CORRECT,
    val autoTranslateLanguage: TranslationLanguage = TranslationLanguage.ENGLISH,
    val triggerOnPunctuation: Boolean = true,
    val triggerOnReturn: Boolean = true,
    val debounceMilliseconds: Int = 250
) {
    val autoCorrectEnabled: Boolean
        get() = autoAssistMode == AutoAssistMode.CORRECT
}

interface CorrectionSettingsProvider {
    fun loadCorrectionSettings(): CorrectionSettings
}

class DefaultCorrectionSettingsProvider : CorrectionSettingsProvider {
    override fun loadCorrectionSettings(): CorrectionSettings = CorrectionSettings()
}

fun normalizedAPIKeyValue(raw: String?): String? {
    if (raw == null) return null
    val trimmed = raw.trim()
    if (trimmed.isEmpty()) return null
    if (trimmed.startsWith("\"")) return null
    if (trimmed.startsWith("$")) return null
    return trimmed
}

fun maskedKey(key: String): String {
    val trimmed = key.trim()
    if (trimmed.isEmpty()) return ""
    val suffix = if (trimmed.length <= 4) trimmed else trimmed.substring(trimmed.length - 4)
    return "••••" + suffix
}

internal val KOREAN_CORRECTION_INSTRUCTIONS = """
당신은 한국어 맞춤법, 띄어쓰기, 문맥 교정기입니다.
다음 규칙을 반드시 지키세요.
1. 한국어 맞춤법, 띄어쓰기, 표준 표기(예: 그런것 같어 → 그런 것 같아)를 교정합니다.
2. 앞뒤 문맥을 보고 문맥상 어색한 오타(두벌식 키보드 인접 키 오타나 발음 유사 오타로 다른 단어가 된 경우, 예: 나이 들었는데도 내력이 있어 → 나이 들었는데도 매력이 있어)를 자연스러운 단어로 고칩니다.
3. 문장이 여러 개 있으면 모든 문장을 맥락에 맞게 함께 교정합니다.
4. 원래 의도, 반말/존댓말, 문장부호, 이모지는 그대로 유지합니다.
5. 교정된 텍스트만 출력합니다. 따옴표, 설명, 머리말, 불필요한 줄바꿈을 붙이지 않습니다.
""".trimIndent()

internal fun userCorrectionPrompt(trimmedSentence: String): String =
    "다음 한국어 텍스트를 문맥에 맞게 교정해 주세요:\n$trimmedSentence"

internal fun cleanCorrectedText(raw: String, original: String): String {
    var text = raw.trim()
    text = stripCodeFences(text)
    text = text.trim()
    text = stripSurroundingQuotes(text, original)
    return text.trim()
}

private fun stripCodeFences(from: String): String {
    var result = from
    val fence = "```"
    if (!result.startsWith(fence) || !result.endsWith(fence) || result.length < 6) {
        return result
    }
    result = result.substring(3, result.length - 3)

    val newlineIndex = result.indexOf('\n')
    if (newlineIndex >= 0) {
        val firstLine = result.substring(0, newlineIndex).trim()
        if (firstLine.isNotEmpty() && firstLine.all { ch ->
                ch.code < 128 && (ch.isLetter() || ch.isDigit() ||
                    ch == '_' || ch == '-' || ch == '+' || ch == '#' || ch == '.')
            }
        ) {
            result = result.substring(newlineIndex + 1)
        }
    }
    return result.trim()
}

private fun stripSurroundingQuotes(text: String, original: String): String {
    val quotePairs = listOf(
        "\"" to "\"",
        "'" to "'",
        "\u201C" to "\u201D",
        "\u2018" to "\u2019",
        "\u300C" to "\u300D"
    )
    for ((open, close) in quotePairs) {
        if (isWrapped(text, open, close)) {
            if (!isWrapped(original, open, close)) {
                return text.substring(1, text.length - 1)
            }
        }
    }
    return text
}

private fun isWrapped(text: String, open: String, close: String): Boolean =
    text.length >= 2 && text.startsWith(open) && text.endsWith(close)

internal fun isValidCorrectedText(original: String, corrected: String): Boolean {
    if (corrected.isEmpty()) return false
    val drift = kotlin.math.abs(corrected.length - original.length).toDouble()
    val denominator = maxOf(original.length, 1).toDouble()
    if (drift / denominator > 0.30) return false
    if (!GraphemeUtils.containsNewline(original) && GraphemeUtils.containsNewline(corrected)) {
        return false
    }
    return true
}

object SentenceCorrectorFactory {
    private const val CORRECTION_TIMEOUT_MS = 12_000
    private const val TRANSFORM_TIMEOUT_MS = 20_000

    fun create(
        provider: CorrectionProvider,
        geminiModel: String?,
        openAIModel: String?,
        claudeModel: String? = null,
        apiKey: String?,
        transport: HttpTransport = HttpURLConnectionTransport(),
        timeoutMs: Int? = null,
        proxyBaseUrl: String? = null,
        proxyToken: String? = null
    ): SentenceCorrector {
        val effectiveTimeout = timeoutMs ?: if (provider == CorrectionProvider.MANAGED_PROXY) {
            ManagedProxySentenceCorrector.DEFAULT_TIMEOUT_MS
        } else {
            CORRECTION_TIMEOUT_MS
        }
        return when (provider) {
            CorrectionProvider.GEMINI -> GeminiSentenceCorrector(
                apiKey = apiKey,
                model = geminiModel,
                transport = transport,
                timeoutMs = effectiveTimeout
            )
            CorrectionProvider.OPENAI -> OpenAISentenceCorrector(
                apiKey = apiKey,
                model = openAIModel,
                transport = transport,
                timeoutMs = effectiveTimeout
            )
            CorrectionProvider.CLAUDE -> ClaudeSentenceCorrector(
                apiKey = apiKey,
                model = claudeModel,
                transport = transport,
                timeoutMs = effectiveTimeout
            )
            CorrectionProvider.MANAGED_PROXY -> ManagedProxySentenceCorrector(
                token = proxyToken ?: apiKey,
                baseUrl = proxyBaseUrl,
                transport = transport,
                timeoutMs = effectiveTimeout
            )
        }
    }

    fun createTransformer(
        provider: CorrectionProvider,
        geminiModel: String?,
        openAIModel: String?,
        claudeModel: String? = null,
        apiKey: String?,
        transport: HttpTransport = HttpURLConnectionTransport(),
        timeoutMs: Int? = null,
        proxyBaseUrl: String? = null,
        proxyToken: String? = null
    ): TextTransforming {
        val effectiveTimeout = timeoutMs ?: if (provider == CorrectionProvider.MANAGED_PROXY) {
            ManagedProxySentenceCorrector.DEFAULT_TIMEOUT_MS
        } else {
            TRANSFORM_TIMEOUT_MS
        }
        val corrector = create(
            provider = provider,
            geminiModel = geminiModel,
            openAIModel = openAIModel,
            claudeModel = claudeModel,
            apiKey = apiKey,
            transport = transport,
            timeoutMs = effectiveTimeout,
            proxyBaseUrl = proxyBaseUrl,
            proxyToken = proxyToken
        )
        val availability = corrector.availability
        if (availability is CorrectorAvailability.Unavailable) {
            return UnavailableTransformer(
                availability.reason.ifEmpty { "교정 기능을 사용할 수 없습니다." }
            )
        }
        return corrector as? TextTransforming
            ?: UnavailableTransformer("교정 기능을 사용할 수 없습니다.")
    }
}
