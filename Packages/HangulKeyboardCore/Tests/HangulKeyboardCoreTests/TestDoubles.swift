import Foundation
import HangulKeyboardCore

final class MockTextDocumentProxy: TextDocumentProxying {
    enum Operation: Equatable {
        case deleteBackward
        case insertText(String)
    }

    var documentContextBeforeInput: String?
    var inputTraits: InputTraits
    var documentScope: String?
    private(set) var insertedTexts: [String] = []
    private(set) var deleteBackwardCount: Int = 0
    private(set) var replaceTrailingCallCount: Int = 0
    private(set) var operations: [Operation] = []

    init(
        text: String? = "",
        inputTraits: InputTraits = InputTraits(),
        documentScope: String? = nil
    ) {
        self.documentContextBeforeInput = text
        self.inputTraits = inputTraits
        self.documentScope = documentScope
    }

    func insertText(_ text: String) {
        insertedTexts.append(text)
        operations.append(.insertText(text))
        documentContextBeforeInput = (documentContextBeforeInput ?? "") + text
    }

    func deleteBackward() {
        deleteBackwardCount += 1
        operations.append(.deleteBackward)
        if let text = documentContextBeforeInput, !text.isEmpty {
            documentContextBeforeInput = String(text.dropLast())
        }
    }

    func replaceTrailing(deleteCount: Int, with text: String) {
        replaceTrailingCallCount += 1
        if deleteCount > 0 {
            for _ in 0..<deleteCount {
                deleteBackward()
            }
        }
        insertText(text)
    }
}

final class CountingAPIKeyStore: APIKeyStoring, @unchecked Sendable {
    private let lock = NSLock()
    private let inner: InMemoryAPIKeyStore
    private var _readCount: Int = 0
    private var _readProviders: [CorrectionProvider] = []

    init(keys: [CorrectionProvider: String] = [:]) {
        self.inner = InMemoryAPIKeyStore(keys: keys)
    }

    var readCount: Int {
        lock.withLock { _readCount }
    }

    var readProviders: [CorrectionProvider] {
        lock.withLock { _readProviders }
    }

    func readKey(for provider: CorrectionProvider) -> String? {
        lock.withLock {
            _readCount += 1
            _readProviders.append(provider)
        }
        return inner.readKey(for: provider)
    }

    func saveKey(_ key: String, for provider: CorrectionProvider) throws {
        try inner.saveKey(key, for: provider)
    }

    func deleteKey(for provider: CorrectionProvider) throws {
        try inner.deleteKey(for: provider)
    }
}

final class MockSentenceCorrector: SentenceCorrector, @unchecked Sendable {
    private let lock = NSLock()
    private var _availability: CorrectorAvailability
    private var _map: [String: String]
    private var _delayMilliseconds: Int
    private var _error: Error?
    private var _callCount: Int = 0
    private var _receivedSentences: [String] = []
    private var _receivedHints: [CorrectionHints] = []
    private var _receivedManualFlags: [Bool] = []

    init(
        availability: CorrectorAvailability = .available,
        map: [String: String] = [:],
        delayMilliseconds: Int = 0,
        error: Error? = nil
    ) {
        self._availability = availability
        self._map = map
        self._delayMilliseconds = delayMilliseconds
        self._error = error
    }

    var availability: CorrectorAvailability {
        lock.lock()
        defer { lock.unlock() }
        return _availability
    }

    var mapping: [String: String] {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _map
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            _map = newValue
        }
    }

    var delayMilliseconds: Int {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _delayMilliseconds
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            _delayMilliseconds = newValue
        }
    }

    var error: Error? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _error
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            _error = newValue
        }
    }

    var callCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _callCount
    }

    var receivedSentences: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _receivedSentences
    }

    var receivedHints: [CorrectionHints] {
        lock.lock()
        defer { lock.unlock() }
        return _receivedHints
    }

    var receivedManualFlags: [Bool] {
        lock.lock()
        defer { lock.unlock() }
        return _receivedManualFlags
    }

    func setAvailability(_ availability: CorrectorAvailability) {
        lock.lock()
        defer { lock.unlock() }
        _availability = availability
    }

    func correct(_ sentence: String, manual: Bool) async throws -> String {
        lock.withLock {
            _receivedManualFlags.append(manual)
        }
        return try await correct(sentence)
    }

    func correct(
        _ sentence: String,
        manual: Bool,
        hints: CorrectionHints
    ) async throws -> String {
        lock.withLock {
            _receivedManualFlags.append(manual)
            _receivedHints.append(hints)
        }
        return try await correct(sentence)
    }

    func correct(_ sentence: String) async throws -> String {
        let snapshot = lock.withLock { () -> (delay: Int, error: Error?, mapped: String?) in
            _callCount += 1
            _receivedSentences.append(sentence)
            let delay = _delayMilliseconds
            let error = _error
            let mapped = _map[sentence]
            return (delay, error, mapped)
        }
        let delay = snapshot.delay
        let error = snapshot.error
        let mapped = snapshot.mapped

        if delay > 0 {
            try await Task.sleep(for: .milliseconds(delay))
        }
        try Task.checkCancellation()

        if let error {
            throw error
        }
        return mapped ?? sentence
    }
}

final class ControlledSleeper: Sleeper, @unchecked Sendable {
    private struct Waiter {
        let id: Int
        let continuation: CheckedContinuation<Void, Error>
    }

    private let lock = NSLock()
    private var nextID: Int = 0
    private var waiters: [Waiter] = []
    private var cancelledIDs: Set<Int> = []
    private var requestedSleeps: [Int] = []

    var sleepCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return requestedSleeps.count
    }

    var requestedMilliseconds: [Int] {
        lock.lock()
        defer { lock.unlock() }
        return requestedSleeps
    }

    var pendingCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return waiters.count
    }

    func sleep(milliseconds: Int) async throws {
        try Task.checkCancellation()

        let id = lock.withLock { () -> Int in
            requestedSleeps.append(milliseconds)
            let id = nextID
            nextID += 1
            return id
        }

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let cancelled = lock.withLock { () -> Bool in
                    if cancelledIDs.remove(id) != nil {
                        return true
                    } else {
                        waiters.append(Waiter(id: id, continuation: continuation))
                        return false
                    }
                }
                if cancelled {
                    continuation.resume(throwing: CancellationError())
                }
            }
        } onCancel: {
            self.cancel(id: id)
        }
    }

    private func cancel(id: Int) {
        lock.lock()
        if let index = waiters.firstIndex(where: { $0.id == id }) {
            let waiter = waiters.remove(at: index)
            lock.unlock()
            waiter.continuation.resume(throwing: CancellationError())
        } else {
            cancelledIDs.insert(id)
            lock.unlock()
        }
    }

    func resumeNext() {
        lock.lock()
        guard !waiters.isEmpty else {
            lock.unlock()
            return
        }
        let waiter = waiters.removeFirst()
        lock.unlock()
        waiter.continuation.resume()
    }

    func resumeAll() {
        lock.lock()
        let waiters = self.waiters
        self.waiters.removeAll()
        lock.unlock()
        for waiter in waiters {
            waiter.continuation.resume()
        }
    }

    func waitForSleepCount(_ count: Int, timeoutMilliseconds: Int = 2000) async {
        var waited = 0
        while sleepCallCount < count && waited < timeoutMilliseconds {
            try? await Task.sleep(for: .milliseconds(1))
            waited += 1
        }
    }

    func waitForPendingCount(_ count: Int, timeoutMilliseconds: Int = 2000) async {
        var waited = 0
        while pendingCount != count && waited < timeoutMilliseconds {
            try? await Task.sleep(for: .milliseconds(1))
            waited += 1
        }
    }
}

final class MockTextTransformer: TextTransforming, @unchecked Sendable {
    private let lock = NSLock()
    private var _map: [String: String]
    private var _delayMilliseconds: Int
    private var _error: Error?
    private var _callCount: Int = 0
    private var _receivedRequests: [TextTransformRequest] = []

    init(
        map: [String: String] = [:],
        delayMilliseconds: Int = 0,
        error: Error? = nil
    ) {
        self._map = map
        self._delayMilliseconds = delayMilliseconds
        self._error = error
    }

    var delayMilliseconds: Int {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _delayMilliseconds
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            _delayMilliseconds = newValue
        }
    }

    var callCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _callCount
    }

    var receivedRequests: [TextTransformRequest] {
        lock.lock()
        defer { lock.unlock() }
        return _receivedRequests
    }

    var receivedTexts: [String] {
        receivedRequests.map(\.text)
    }

    func transform(_ request: TextTransformRequest) async throws -> String {
        let snapshot = lock.withLock { () -> (delay: Int, error: Error?, mapped: String?) in
            _callCount += 1
            _receivedRequests.append(request)
            return (_delayMilliseconds, _error, _map[request.text])
        }

        if snapshot.delay > 0 {
            try await Task.sleep(for: .milliseconds(snapshot.delay))
        }
        try Task.checkCancellation()
        if let error = snapshot.error {
            throw error
        }
        return snapshot.mapped ?? "EN:\(request.text)"
    }
}

func makeTestSettingsStore(
    autoCorrectEnabled: Bool = true,
    autoAssistMode: AutoAssistMode? = nil,
    autoTranslateLanguage: TranslationLanguage = .english,
    triggerOnPunctuation: Bool = true,
    triggerOnReturn: Bool = true,
    debounceMilliseconds: Int = 0,
    consentGranted: Bool = false
) -> SharedSettingsStore {
    let suiteName = "HangulKeyboardCoreTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName) ?? .standard
    defaults.removePersistentDomain(forName: suiteName)
    if consentGranted {
        AIConsentStore(defaults: defaults).grant()
    }
    let store = SharedSettingsStore(defaults: defaults)
    store.save(
        SharedSettings(
            autoCorrectEnabled: autoCorrectEnabled,
            autoAssistMode: autoAssistMode,
            autoTranslateLanguage: autoTranslateLanguage,
            triggerOnPunctuation: triggerOnPunctuation,
            triggerOnReturn: triggerOnReturn,
            debounceMilliseconds: debounceMilliseconds
        )
    )
    return store
}

@MainActor
func waitUntil(
    timeoutMilliseconds: Int = 2000,
    condition: () -> Bool
) async {
    var waited = 0
    while !condition() && waited < timeoutMilliseconds {
        try? await Task.sleep(for: .milliseconds(1))
        waited += 1
    }
}
