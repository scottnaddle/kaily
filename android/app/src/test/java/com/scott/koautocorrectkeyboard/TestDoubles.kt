package com.scott.koautocorrectkeyboard

import com.scott.koautocorrectkeyboard.core.AutoAssistMode
import com.scott.koautocorrectkeyboard.core.CorrectionSettings
import com.scott.koautocorrectkeyboard.core.CorrectionSettingsProvider
import com.scott.koautocorrectkeyboard.core.CorrectorAvailability
import com.scott.koautocorrectkeyboard.core.HttpRequest
import com.scott.koautocorrectkeyboard.core.HttpResponse
import com.scott.koautocorrectkeyboard.core.HttpTransport
import com.scott.koautocorrectkeyboard.core.InputTraits
import com.scott.koautocorrectkeyboard.core.ManagedSubscriptionStorage
import com.scott.koautocorrectkeyboard.core.ManagedUsageSnapshot
import com.scott.koautocorrectkeyboard.core.SentenceCorrector
import com.scott.koautocorrectkeyboard.core.Sleeper
import com.scott.koautocorrectkeyboard.core.TextDocumentProxy
import com.scott.koautocorrectkeyboard.core.TextTransformRequest
import com.scott.koautocorrectkeyboard.core.TextTransforming
import com.scott.koautocorrectkeyboard.core.TranslationLanguage
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import java.util.UUID
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock

class MockTextDocumentProxy(
    var text: String? = "",
    override var inputTraits: InputTraits = InputTraits()
) : TextDocumentProxy {
    val insertedTexts = mutableListOf<String>()
    var deleteCount: Int = 0
        private set
    var replaceTrailingCallCount: Int = 0
        private set
    val operations = mutableListOf<String>()

    override fun getTextBeforeCursor(maxChars: Int): String? {
        val current = text ?: return null
        return if (current.length <= maxChars) current else current.takeLast(maxChars)
    }

    override fun deleteSurroundingText(beforeLength: Int) {
        deleteCount += beforeLength
        val current = text ?: return
        val remove = beforeLength.coerceAtMost(current.length)
        text = current.dropLast(remove)
        operations.add("delete:$beforeLength")
    }

    override fun insertText(text: String) {
        insertedTexts.add(text)
        operations.add("insert:$text")
        this.text = (this.text ?: "") + text
    }

    override fun replaceTrailing(deleteCount: Int, text: String) {
        replaceTrailingCallCount++
        if (deleteCount > 0) {
            deleteSurroundingText(deleteCount)
        }
        insertText(text)
    }
}

class FakeTextDocumentProxy(
    var text: String? = "",
    override var inputTraits: InputTraits = InputTraits()
) : TextDocumentProxy {
    val insertedTexts = mutableListOf<String>()
    var deleteCount: Int = 0
        private set
    var replaceTrailingCallCount: Int = 0
        private set

    override fun getTextBeforeCursor(maxChars: Int): String? {
        val current = text ?: return null
        return if (current.length <= maxChars) current else current.takeLast(maxChars)
    }

    override fun deleteSurroundingText(beforeLength: Int) {
        deleteCount += beforeLength
        val current = text ?: return
        val remove = beforeLength.coerceAtMost(current.length)
        text = current.dropLast(remove)
    }

    override fun insertText(text: String) {
        insertedTexts.add(text)
        this.text = (this.text ?: "") + text
    }

    override fun replaceTrailing(deleteCount: Int, text: String) {
        replaceTrailingCallCount++
        if (deleteCount > 0) deleteSurroundingText(deleteCount)
        insertText(text)
    }
}

class FakeTransformer(
    private var map: Map<String, String> = emptyMap(),
    @Volatile var delayMilliseconds: Int = 0,
    @Volatile var error: Throwable? = null
) : TextTransforming {
    private val lock = ReentrantLock()
    private var _callCount = 0
    private val _receivedRequests = mutableListOf<TextTransformRequest>()

    val callCount: Int
        get() = lock.withLock { _callCount }

    val receivedRequests: List<TextTransformRequest>
        get() = lock.withLock { _receivedRequests.toList() }

    val receivedTexts: List<String>
        get() = receivedRequests.map { it.text }

    override suspend fun transform(request: TextTransformRequest): String {
        val snapshot = lock.withLock {
            _callCount++
            _receivedRequests.add(request)
            Triple(delayMilliseconds, error, map[request.text])
        }
        if (snapshot.first > 0) {
            delay(snapshot.first.toLong())
        }
        currentCoroutineContext().ensureActive()
        snapshot.second?.let { throw it }
        return snapshot.third ?: "EN:${request.text}"
    }
}

class FakeHttpTransport(
    initialResponses: List<HttpResponse> = emptyList()
) : HttpTransport {
    private val lock = ReentrantLock()
    private val responses = ArrayDeque<HttpResponse>().apply { addAll(initialResponses) }
    private val _requests = mutableListOf<HttpRequest>()

    var error: Throwable? = null

    val requests: List<HttpRequest>
        get() = lock.withLock { _requests.toList() }

    val lastRequest: HttpRequest?
        get() = lock.withLock { _requests.lastOrNull() }

    fun enqueue(response: HttpResponse) {
        lock.withLock { responses.addLast(response) }
    }

    fun enqueue(status: Int, body: String) {
        enqueue(HttpResponse(status, body))
    }

    override suspend fun execute(request: HttpRequest): HttpResponse {
        val response = lock.withLock {
            _requests.add(request)
            error?.let { throw it }
            if (responses.isNotEmpty()) {
                responses.removeFirst()
            } else {
                HttpResponse(200, "")
            }
        }
        return response
    }
}

class FakeManagedSubscriptionStorage(
    override var proxyBaseUrl: String = "https://proxy.example.com"
) : ManagedSubscriptionStorage {
    var token: String? = null
    private var deviceId: String? = null
    var snapshot: ManagedUsageSnapshot? = null

    override fun getProxyToken(): String? = token

    override fun saveProxyToken(rawToken: String) {
        token = rawToken
    }

    override fun managedDeviceId(): String {
        val existing = deviceId
        if (existing != null) return existing
        return UUID.randomUUID().toString().also { deviceId = it }
    }

    override fun loadManagedUsageSnapshot(): ManagedUsageSnapshot? = snapshot

    override fun saveManagedUsageSnapshot(snapshot: ManagedUsageSnapshot) {
        this.snapshot = snapshot
    }

    override fun clearManagedUsageSnapshot() {
        snapshot = null
    }
}

class MockSentenceCorrector(
    @Volatile override var availability: CorrectorAvailability = CorrectorAvailability.Available,
    var mapping: Map<String, String> = emptyMap(),
    @Volatile var delayMilliseconds: Int = 0,
    @Volatile var error: Throwable? = null
) : SentenceCorrector {
    private val lock = ReentrantLock()
    private var _callCount = 0
    private val _receivedSentences = mutableListOf<String>()

    val callCount: Int
        get() = lock.withLock { _callCount }

    val receivedSentences: List<String>
        get() = lock.withLock { _receivedSentences.toList() }

    override suspend fun correct(sentence: String): String {
        val snapshot = lock.withLock {
            _callCount++
            _receivedSentences.add(sentence)
            Triple(delayMilliseconds, error, mapping[sentence])
        }
        if (snapshot.first > 0) {
            delay(snapshot.first.toLong())
        }
        currentCoroutineContext().ensureActive()
        snapshot.second?.let { throw it }
        return snapshot.third ?: sentence
    }
}

class ControlledSleeper : Sleeper {
    private val lock = ReentrantLock()
    private var nextId = 0
    private val waiters = linkedMapOf<Int, CompletableDeferred<Unit>>()
    private val requestedSleeps = mutableListOf<Int>()

    val sleepCallCount: Int
        get() = lock.withLock { requestedSleeps.size }

    val requestedMilliseconds: List<Int>
        get() = lock.withLock { requestedSleeps.toList() }

    val pendingCount: Int
        get() = lock.withLock { waiters.size }

    override suspend fun sleep(milliseconds: Int) {
        currentCoroutineContext().ensureActive()
        val id = lock.withLock {
            requestedSleeps.add(milliseconds)
            val newId = nextId
            nextId++
            newId
        }
        val deferred = CompletableDeferred<Unit>()
        lock.withLock { waiters[id] = deferred }
        try {
            deferred.await()
        } catch (cancellation: CancellationException) {
            throw cancellation
        } finally {
            lock.withLock { waiters.remove(id) }
        }
    }

    fun resumeAll() {
        val toResume = lock.withLock {
            val all = waiters.values.toList()
            waiters.clear()
            all
        }
        toResume.forEach { it.complete(Unit) }
    }

    suspend fun waitForSleepCount(count: Int, timeoutMilliseconds: Int = 2000) {
        var waited = 0
        while (sleepCallCount < count && waited < timeoutMilliseconds) {
            delay(1)
            waited++
        }
    }

    suspend fun waitForPendingCount(count: Int, timeoutMilliseconds: Int = 2000) {
        var waited = 0
        while (pendingCount != count && waited < timeoutMilliseconds) {
            delay(1)
            waited++
        }
    }
}

class FakeSettingsProvider(
    var settings: CorrectionSettings = CorrectionSettings(debounceMilliseconds = 0)
) : CorrectionSettingsProvider {
    override fun loadCorrectionSettings(): CorrectionSettings = settings
}

fun makeSettings(
    autoAssistMode: AutoAssistMode = AutoAssistMode.CORRECT,
    autoTranslateLanguage: TranslationLanguage = TranslationLanguage.ENGLISH,
    triggerOnPunctuation: Boolean = true,
    triggerOnReturn: Boolean = true,
    debounceMilliseconds: Int = 0
): CorrectionSettings = CorrectionSettings(
    autoAssistMode = autoAssistMode,
    autoTranslateLanguage = autoTranslateLanguage,
    triggerOnPunctuation = triggerOnPunctuation,
    triggerOnReturn = triggerOnReturn,
    debounceMilliseconds = debounceMilliseconds
)

suspend fun waitUntil(
    timeoutMilliseconds: Int = 2000,
    condition: () -> Boolean
) {
    var waited = 0
    while (!condition() && waited < timeoutMilliseconds) {
        delay(1)
        waited++
    }
}
