import Combine
import Foundation

public enum CoordinatorStatus: Equatable, Sendable {
    case idle
    case waiting
    case correcting
    case corrected(original: String, corrected: String)
    case unchanged
    case unavailable(String)
    case failed(String)
}

@MainActor
public final class CorrectionCoordinator: ObservableObject {
    @Published public private(set) var status: CoordinatorStatus = .idle
    @Published public private(set) var undoEntry: UndoEntry?

    private let proxy: any TextDocumentProxying
    private var corrector: (any SentenceCorrector)?
    private var correctorNeedsReload: Bool
    private let settingsStore: SharedSettingsStore
    private let keyStore: any APIKeyStoring
    private let bundle: Bundle
    private let sleeper: any Sleeper
    private let extractor: SentenceExtractor
    private let personalizationStore: PersonalizationStore
    private let contextBuffer: RecentContextBuffer

    private var settings: SharedSettings
    private var inFlight: Task<Void, Never>?
    private var generation: Int = 0

    public init(
        proxy: any TextDocumentProxying,
        corrector: (any SentenceCorrector)? = nil,
        settingsStore: SharedSettingsStore = SharedSettingsStore(),
        sleeper: any Sleeper = TaskSleeper(),
        extractor: SentenceExtractor = SentenceExtractor(),
        keyStore: any APIKeyStoring = KeychainAPIKeyStore(),
        bundle: Bundle = .main,
        personalizationStore: PersonalizationStore? = nil,
        contextBuffer: RecentContextBuffer? = nil
    ) {
        self.proxy = proxy
        self.corrector = corrector
        self.correctorNeedsReload = corrector == nil
        self.settingsStore = settingsStore
        self.keyStore = keyStore
        self.bundle = bundle
        self.sleeper = sleeper
        self.extractor = extractor
        let resolvedPersonalizationStore = personalizationStore
            ?? PersonalizationStore(defaults: settingsStore.storageDefaults)
        self.personalizationStore = resolvedPersonalizationStore
        self.contextBuffer = contextBuffer
            ?? RecentContextBuffer(defaults: resolvedPersonalizationStore.storageDefaults)
        self.settings = settingsStore.load()
    }

    public var canUndo: Bool {
        undoEntry != nil
    }

    public func handleKeystroke(_ text: String) {
        if shouldPreservePendingSentenceEndCorrection(after: text) {
            return
        }

        cancelInFlight()
        if undoEntry != nil {
            undoEntry = nil
        }

        guard settings.autoAssistMode == .correct else {
            setStatusIdleIfNeeded()
            return
        }

        let triggersPunctuation = settings.triggerOnPunctuation
            && text.contains(where: Self.isPunctuationTrigger)
        let triggersReturn = settings.triggerOnReturn
            && text.contains(where: { $0.isNewline })

        if triggersPunctuation || triggersReturn {
            schedule(delayMilliseconds: settings.debounceMilliseconds, maxLength: nil, isManual: false)
        } else {
            setStatusIdleIfNeeded()
        }
    }

    private func setStatusIdleIfNeeded() {
        if status != .idle {
            status = .idle
        }
    }

    public func requestManualCorrection() {
        settings = settingsStore.load()
        undoEntry = nil
        schedule(delayMilliseconds: 0, maxLength: 500, isManual: true)
    }

    public func cancel() {
        cancelInFlight()
        status = .idle
    }

    public func reportUnavailable(_ message: String) {
        cancelInFlight()
        status = .unavailable(message)
    }

    public func undo() {
        guard let entry = undoEntry else { return }
        cancelInFlight()

        guard let context = proxy.documentContextBeforeInput,
              context.hasSuffix(entry.corrected + entry.trailingWhitespace) else {
            undoEntry = nil
            status = .idle
            return
        }

        let deleteCount = entry.corrected.count + entry.trailingWhitespace.count
        proxy.replaceTrailing(
            deleteCount: deleteCount,
            with: entry.original + entry.trailingWhitespace
        )
        undoEntry = nil
        status = .idle

        guard entry.learnsPersonalization else { return }
        let profile = personalizationStore.load()
        if !SensitiveInputDetector.isSensitive(proxy.inputTraits), profile.enabled {
            personalizationStore.learnFromUndo(
                original: entry.original,
                corrected: entry.corrected
            )
            contextBuffer.replaceRecordedSentence(
                entry.corrected,
                with: entry.original,
                scope: proxy.documentScope
            )
        }
    }

    public func clearRecentContext() {
        contextBuffer.clear()
    }

    /// Removes recent-context entries older than the TTL from App Group storage.
    public func pruneExpiredContext() {
        contextBuffer.pruneExpired()
    }

    public func refreshSettings() {
        settings = settingsStore.load()
    }

    /// The provider currently selected in settings.
    public func activeProvider(settingsStore: SharedSettingsStore) -> CorrectionProvider {
        settingsStore.load().selectedProvider
    }

    public var activeProvider: CorrectionProvider {
        settingsStore.load().selectedProvider
    }

    /// Availability of the corrector currently in use.
    public var correctorAvailability: CorrectorAvailability {
        resolveCorrector().availability
    }

    /// Marks the corrector for rebuild from the latest selected provider, models, and saved
    /// API keys, so provider switches and key changes apply without restarting the keyboard.
    /// The rebuild itself is deferred until the corrector is next used.
    public func reloadCorrector() {
        cancelInFlight()
        settings = settingsStore.load()
        correctorNeedsReload = true
        if case .correcting = status {
            status = .idle
        } else if case .waiting = status {
            status = .idle
        }
    }

    private func resolveCorrector() -> any SentenceCorrector {
        if !correctorNeedsReload, let corrector {
            return corrector
        }
        let built = SentenceCorrectorFactory.makeDefault(
            settingsStore: settingsStore,
            keyStore: keyStore,
            bundle: bundle
        )
        corrector = built
        correctorNeedsReload = false
        return built
    }

    public func notifyExternalContextChange() {
        cancelInFlight()
        undoEntry = nil
        status = .idle
    }

    public func discardUndo() {
        undoEntry = nil
        if case .corrected = status {
            status = .idle
        }
    }

    /// Records an undo step for a replacement applied outside auto-correction,
    /// such as an in-place auto-translate. Personalization is never learned.
    public func adoptUndo(_ entry: UndoEntry) {
        cancelInFlight()
        undoEntry = UndoEntry(
            original: entry.original,
            corrected: entry.corrected,
            trailingWhitespace: entry.trailingWhitespace,
            learnsPersonalization: false
        )
        status = .corrected(original: entry.original, corrected: entry.corrected)
    }

    public var isSensitiveInput: Bool {
        SensitiveInputDetector.isSensitive(proxy.inputTraits)
    }

    public func aiEditorTarget() -> AIEditorTarget? {
        guard !isSensitiveInput else { return nil }
        return AIEditorTargetExtractor.extract(from: proxy.documentContextBeforeInput)
    }

    public func makeAIEditorTransformer() -> any TextTransforming {
        let settings = settingsStore.load()
        return SentenceCorrectorFactory.makeTransformer(
            provider: settings.selectedProvider,
            geminiModel: settings.geminiModel,
            openAIModel: settings.openAIModel,
            claudeModel: settings.claudeModel,
            keyStore: keyStore,
            bundle: bundle,
            proxyBaseURL: settings.proxyBaseURL,
            settingsStore: settingsStore
        )
    }

    public func aiEditorHints() -> CorrectionHints? {
        guard !isSensitiveInput else { return nil }
        let profile = personalizationStore.load()
        guard profile.enabled else { return nil }
        return CorrectionHints(
            recentSentences: [],
            protectedWords: profile.words.map(\.text),
            tone: profile.tone
        )
    }

    @discardableResult
    public func applyAIEditorResult(
        target: AIEditorTarget,
        transformed: String
    ) -> Bool {
        cancelInFlight()

        guard let currentContext = proxy.documentContextBeforeInput,
              currentContext.hasSuffix(target.body + target.trailingWhitespace) else {
            return false
        }

        guard transformed != target.body else {
            return true
        }

        let deleteCount = target.body.count + target.trailingWhitespace.count
        proxy.replaceTrailing(
            deleteCount: deleteCount,
            with: transformed + target.trailingWhitespace
        )

        undoEntry = UndoEntry(
            original: target.body,
            corrected: transformed,
            trailingWhitespace: target.trailingWhitespace,
            learnsPersonalization: false
        )
        status = .corrected(original: target.body, corrected: transformed)
        return true
    }

    private func cancelInFlight() {
        inFlight?.cancel()
        inFlight = nil
        generation &+= 1
    }

    private func schedule(delayMilliseconds: Int, maxLength: Int?, isManual: Bool) {
        cancelInFlight()
        generation &+= 1
        let token = generation
        if status != .waiting {
            status = .waiting
        }

        inFlight = Task { [weak self] in
            guard let self else { return }
            do {
                if delayMilliseconds > 0 {
                    try await self.sleeper.sleep(milliseconds: delayMilliseconds)
                }
                try Task.checkCancellation()
                await self.performCorrection(token: token, maxLength: maxLength, isManual: isManual)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, token == self.generation else { return }
                self.status = .failed(error.localizedDescription)
            }
        }
    }

    private func performCorrection(token: Int, maxLength: Int?, isManual: Bool) async {
        guard token == generation, !Task.isCancelled else { return }

        let activeCorrector = resolveCorrector()
        let availability = activeCorrector.availability
        guard availability == .available else {
            status = .unavailable(Self.unavailableMessage(for: availability))
            return
        }

        guard let sentence = extractor.extract(
            from: proxy.documentContextBeforeInput,
            maxLength: maxLength
        ) else {
            status = .unchanged
            return
        }

        if !isManual && CorrectionSkipFilter.shouldSkip(sentence.body) {
            status = .unchanged
            return
        }

        let profile = personalizationStore.load()
        let isSensitive = SensitiveInputDetector.isSensitive(proxy.inputTraits)
        let personalizationActive = !isSensitive && profile.enabled
        // Capture the document scope before awaiting the network so a field/app switch
        // during the request cannot record this sentence under another document.
        let documentScope = personalizationActive ? proxy.documentScope : nil
        let hints: CorrectionHints
        if personalizationActive {
            let documentPrevious = PreviousSentenceExtractor.precedingSentences(
                in: proxy.documentContextBeforeInput ?? "",
                currentBody: sentence.body,
                currentTrailing: sentence.trailingWhitespace
            )
            let previous: [String]
            if !documentPrevious.isEmpty {
                previous = documentPrevious
            } else {
                previous = contextBuffer.recentSentences(
                    scope: proxy.documentScope,
                    excluding: sentence.body
                )
            }
            hints = CorrectionHints(
                recentSentences: previous,
                protectedWords: profile.words.map(\.text),
                tone: profile.tone
            )
        } else {
            hints = .none
        }

        status = .correcting

        do {
            let correctedBody = try await activeCorrector.correct(
                sentence.body,
                manual: isManual,
                hints: hints
            )
            try Task.checkCancellation()
            guard token == generation else { return }

            guard correctedBody != sentence.body else {
                if personalizationActive,
                   proxy.documentScope == documentScope,
                   !SensitiveInputDetector.isSensitive(proxy.inputTraits) {
                    contextBuffer.record(sentence.body, scope: documentScope)
                }
                status = .unchanged
                return
            }

            guard let currentContext = proxy.documentContextBeforeInput else {
                status = .failed("문서 내용을 읽을 수 없습니다.")
                return
            }

            guard let trailingWhitespace = Self.trailingWhitespaceIfBodyStillPresent(
                in: currentContext,
                body: sentence.body,
                originalTrailing: sentence.trailingWhitespace
            ) else {
                status = .failed("문맥이 변경되어 교정을 적용하지 않았습니다.")
                return
            }

            let deleteCount = sentence.body.count + trailingWhitespace.count
            proxy.replaceTrailing(
                deleteCount: deleteCount,
                with: correctedBody + trailingWhitespace
            )

            if personalizationActive,
               proxy.documentScope == documentScope,
               !SensitiveInputDetector.isSensitive(proxy.inputTraits) {
                contextBuffer.record(correctedBody, scope: documentScope)
            }

            undoEntry = UndoEntry(
                original: sentence.body,
                corrected: correctedBody,
                trailingWhitespace: trailingWhitespace
            )
            status = .corrected(original: sentence.body, corrected: correctedBody)
        } catch is CancellationError {
            return
        } catch let error as CorrectionError {
            guard token == generation, !Task.isCancelled else { return }
            switch error {
            case .unavailable(let reason):
                status = .unavailable(reason)
            default:
                status = .failed(error.errorDescription ?? "교정에 실패했습니다.")
            }
        } catch {
            guard token == generation, !Task.isCancelled else { return }
            status = .failed(error.localizedDescription)
        }
    }

    private static func isPunctuationTrigger(_ character: Character) -> Bool {
        character == "." || character == "?" || character == "!" || character == "。"
    }

    /// A single trailing space after `. ? ! 。` is normal sentence-end typing and
    /// must not cancel the debounce or in-flight sentence correction.
    private func shouldPreservePendingSentenceEndCorrection(after text: String) -> Bool {
        guard inFlight != nil else { return false }
        guard settings.autoAssistMode == .correct else { return false }
        guard !text.isEmpty, text.allSatisfy({ $0 == " " }) else { return false }
        guard let context = proxy.documentContextBeforeInput else { return false }
        return Self.contextEndsWithSentenceTerminatorThenSpaces(context)
    }

    private static func contextEndsWithSentenceTerminatorThenSpaces(_ context: String) -> Bool {
        var characters = Array(context)
        var sawSpace = false
        while let last = characters.last, last == " " {
            sawSpace = true
            characters.removeLast()
        }
        guard sawSpace, let last = characters.last else { return false }
        return isPunctuationTrigger(last)
    }

    /// Allows extra spaces typed after extraction, while still rejecting letter edits.
    private static func trailingWhitespaceIfBodyStillPresent(
        in context: String,
        body: String,
        originalTrailing: String
    ) -> String? {
        let characters = Array(context)
        var trailingStart = characters.count
        while trailingStart > 0, characters[trailingStart - 1].isWhitespace {
            trailingStart -= 1
        }
        let withoutTrailing = String(characters[..<trailingStart])
        guard withoutTrailing.hasSuffix(body) else { return nil }

        let currentTrailing = String(characters[trailingStart...])
        if originalTrailing.isEmpty {
            return currentTrailing
        }
        if currentTrailing.hasPrefix(originalTrailing) || originalTrailing.hasPrefix(currentTrailing) {
            return currentTrailing
        }
        if context.hasSuffix(body + originalTrailing) {
            return originalTrailing
        }
        return nil
    }

    private static func unavailableMessage(for availability: CorrectorAvailability) -> String {
        switch availability {
        case .available:
            return ""
        case .deviceNotEligible:
            return "이 기기는 교정 기능을 지원하지 않습니다."
        case .appleIntelligenceNotEnabled:
            return "Apple Intelligence가 활성화되어 있지 않습니다."
        case .modelNotReady:
            return "언어 모델을 준비 중입니다."
        case .unsupportedOS:
            return "지원되지 않는 OS 버전입니다."
        case .unavailable(let reason):
            return reason.isEmpty ? "교정 기능을 사용할 수 없습니다." : reason
        }
    }
}
