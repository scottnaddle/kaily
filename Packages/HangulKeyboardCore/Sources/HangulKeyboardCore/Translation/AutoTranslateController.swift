import Combine
import Foundation

public enum AutoTranslateStatus: Equatable, Sendable {
    case idle
    case translating
    case translated(language: TranslationLanguage)
    case skipped
    case unavailable(String)
    case failed(String)
}

@MainActor
public final class AutoTranslateController: ObservableObject {
    @Published public private(set) var status: AutoTranslateStatus = .idle
    @Published public private(set) var undoEntry: UndoEntry?

    private let proxy: any TextDocumentProxying
    private var transformer: (any TextTransforming)?
    private var transformerNeedsReload: Bool
    private let settingsStore: SharedSettingsStore
    private let keyStore: any APIKeyStoring
    private let bundle: Bundle
    private let sleeper: any Sleeper
    private let extractor: SentenceExtractor

    private var settings: SharedSettings
    private var inFlight: Task<Void, Never>?
    private var generation: Int = 0
    private var lastAppliedTranslatedBody: String?
    public var isFullAccessEnabled: Bool

    public init(
        proxy: any TextDocumentProxying,
        transformer: (any TextTransforming)? = nil,
        settingsStore: SharedSettingsStore = SharedSettingsStore(),
        sleeper: any Sleeper = TaskSleeper(),
        extractor: SentenceExtractor = SentenceExtractor(),
        keyStore: any APIKeyStoring = KeychainAPIKeyStore(),
        bundle: Bundle = .main,
        isFullAccessEnabled: Bool = true
    ) {
        self.proxy = proxy
        self.transformer = transformer
        self.transformerNeedsReload = transformer == nil
        self.settingsStore = settingsStore
        self.keyStore = keyStore
        self.bundle = bundle
        self.sleeper = sleeper
        self.extractor = extractor
        self.settings = settingsStore.load()
        self.isFullAccessEnabled = isFullAccessEnabled
    }

    public var isTranslating: Bool {
        status == .translating
    }

    public var canUndo: Bool {
        undoEntry != nil
    }

    public func handleKeystroke(_ text: String) {
        settings = settingsStore.load()
        guard settings.autoAssistMode == .translate else {
            cancelInFlight()
            clearUndo()
            lastAppliedTranslatedBody = nil
            setIdleIfNeeded()
            return
        }

        if shouldPreservePendingSentenceEndTranslation(after: text) {
            return
        }

        cancelInFlight()
        clearUndo()
        if case .translated = status {
            status = .idle
        }

        let triggersPunctuation = settings.triggerOnPunctuation
            && text.contains(where: Self.isPunctuationTrigger)
        let triggersReturn = settings.triggerOnReturn
            && text.contains(where: \.isNewline)

        if triggersPunctuation || triggersReturn {
            schedule(delayMilliseconds: settings.debounceMilliseconds, isManual: false)
        } else {
            setIdleIfNeeded()
        }
    }

    public func requestManualTranslation() {
        settings = settingsStore.load()
        clearUndo()
        lastAppliedTranslatedBody = nil
        schedule(delayMilliseconds: 0, isManual: true)
    }

    public func notifyExternalContextChange() {
        cancelInFlight()
        clearUndo()
        lastAppliedTranslatedBody = nil
        status = .idle
    }

    public func cancel() {
        cancelInFlight()
        clearUndo()
        lastAppliedTranslatedBody = nil
        status = .idle
    }

    public func acknowledgeUndo() {
        clearUndo()
        lastAppliedTranslatedBody = nil
        if case .translated = status {
            status = .idle
        }
    }

    public func refreshSettings() {
        settings = settingsStore.load()
        if settings.autoAssistMode != .translate {
            cancel()
        }
    }

    public func reloadTransformer() {
        transformerNeedsReload = transformer == nil || transformerNeedsReload
        if transformerNeedsReload {
            transformer = nil
        }
        settings = settingsStore.load()
    }

    private func schedule(delayMilliseconds: Int, isManual: Bool) {
        cancelInFlight()
        generation &+= 1
        let token = generation
        status = .translating

        inFlight = Task { [weak self] in
            guard let self else { return }
            do {
                if delayMilliseconds > 0 {
                    try await self.sleeper.sleep(milliseconds: delayMilliseconds)
                }
                try Task.checkCancellation()
                await self.performTranslation(token: token, isManual: isManual)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, token == self.generation else { return }
                self.status = .failed(error.localizedDescription)
            }
        }
    }

    private func performTranslation(token: Int, isManual: Bool) async {
        guard token == generation, !Task.isCancelled else { return }

        settings = settingsStore.load()
        guard settings.autoAssistMode == .translate else {
            status = .idle
            return
        }

        let extracted: ExtractedSentence
        if isManual {
            guard let sentence = extractor.extract(
                from: proxy.documentContextBeforeInput,
                maxLength: 500
            ) else {
                status = .skipped
                return
            }
            extracted = sentence
        } else {
            guard let last = extractor.extractLastCompletedSentence(
                from: proxy.documentContextBeforeInput
            ) else {
                status = .skipped
                return
            }
            extracted = last.extractedSentence
        }

        if !isManual, extracted.body == lastAppliedTranslatedBody {
            status = .skipped
            return
        }

        if let reason = AutoTranslateGuardrails.skipReason(
            mode: settings.autoAssistMode,
            isFullAccessEnabled: isFullAccessEnabled,
            inputTraits: proxy.inputTraits,
            sentence: extracted.body,
            targetLanguage: settings.autoTranslateLanguage
        ) {
            switch reason {
            case .fullAccessUnavailable, .secureField, .disabled:
                status = .idle
            case .tooShort, .alreadyTargetLanguage:
                status = .skipped
            case .unavailable:
                status = .unavailable("번역 기능을 사용할 수 없습니다.")
            }
            return
        }

        let activeTransformer = resolveTransformer()
        status = .translating

        do {
            let request = TextTransformRequest(
                text: extracted.body,
                mode: .translate,
                language: settings.autoTranslateLanguage
            )
            let translated = try await activeTransformer.transform(request)
            try Task.checkCancellation()
            guard token == generation else { return }

            let cleaned = translated.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty, cleaned != extracted.body else {
                status = .skipped
                return
            }

            guard applyInPlace(
                original: extracted,
                translated: cleaned,
                isManual: isManual
            ) else {
                return
            }
        } catch is CancellationError {
            return
        } catch let error as CorrectionError {
            guard token == generation, !Task.isCancelled else { return }
            switch error {
            case .unavailable(let reason):
                status = .unavailable(reason)
            default:
                status = .failed(error.errorDescription ?? "번역에 실패했습니다.")
            }
        } catch {
            guard token == generation, !Task.isCancelled else { return }
            status = .failed(error.localizedDescription)
        }
    }

    /// Replaces the extracted sentence in place when the original body is still
    /// present, using the same trailing-whitespace staleness check as auto-correct.
    @discardableResult
    private func applyInPlace(
        original: ExtractedSentence,
        translated: String,
        isManual: Bool
    ) -> Bool {
        guard let currentContext = proxy.documentContextBeforeInput else {
            status = .failed("문서 내용을 읽을 수 없습니다.")
            return false
        }

        let trailingWhitespace: String
        if isManual {
            guard let trailing = Self.trailingWhitespaceIfBodyStillPresent(
                in: currentContext,
                body: original.body,
                originalTrailing: original.trailingWhitespace
            ) else {
                status = .failed("문맥이 변경되어 번역을 적용하지 않았습니다.")
                return false
            }
            trailingWhitespace = trailing
        } else {
            guard let last = extractor.extractLastCompletedSentence(from: currentContext),
                  last.body == original.body,
                  last.suffixAfterBody.allSatisfy(\.isWhitespace) else {
                status = .failed("문맥이 변경되어 번역을 적용하지 않았습니다.")
                return false
            }
            trailingWhitespace = last.suffixAfterBody
        }

        proxy.replaceTrailing(
            deleteCount: original.body.count + trailingWhitespace.count,
            with: translated + trailingWhitespace
        )

        undoEntry = UndoEntry(
            original: original.body,
            corrected: translated,
            trailingWhitespace: trailingWhitespace,
            learnsPersonalization: false
        )
        lastAppliedTranslatedBody = translated
        status = .translated(language: settings.autoTranslateLanguage)
        return true
    }

    private func resolveTransformer() -> any TextTransforming {
        if !transformerNeedsReload, let transformer {
            return transformer
        }
        let settings = settingsStore.load()
        let built = SentenceCorrectorFactory.makeTransformer(
            provider: settings.selectedProvider,
            geminiModel: settings.geminiModel,
            openAIModel: settings.openAIModel,
            claudeModel: settings.claudeModel,
            keyStore: keyStore,
            bundle: bundle,
            proxyBaseURL: settings.proxyBaseURL,
            settingsStore: settingsStore
        )
        transformer = built
        transformerNeedsReload = false
        return built
    }

    private func cancelInFlight() {
        inFlight?.cancel()
        inFlight = nil
        generation &+= 1
    }

    private func clearUndo() {
        if undoEntry != nil {
            undoEntry = nil
        }
    }

    private func setIdleIfNeeded() {
        if status != .idle {
            status = .idle
        }
    }

    /// A single trailing space after `. ? ! 。` is normal sentence-end typing and
    /// must not cancel the debounce or in-flight sentence translation.
    private func shouldPreservePendingSentenceEndTranslation(after text: String) -> Bool {
        guard inFlight != nil else { return false }
        guard settings.autoAssistMode == .translate else { return false }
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

    private static func isPunctuationTrigger(_ character: Character) -> Bool {
        character == "." || character == "?" || character == "!" || character == "。"
    }
}
