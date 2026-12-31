import Combine
import Foundation
import HangulKeyboardCore

enum AIEditorPhase: Equatable {
    case idle
    case loading
    case result(String)
    case message(String)
}

@MainActor
final class AIEditorModel: ObservableObject {
    @Published var tab: AIEditorTab = .correct {
        didSet {
            guard tab != oldValue else { return }
            configurationDidChange()
        }
    }

    @Published var style: StylePreset = .business {
        didSet {
            guard style != oldValue else { return }
            configurationDidChange()
        }
    }

    @Published var language: TranslationLanguage = .english {
        didSet {
            guard language != oldValue else { return }
            configurationDidChange()
        }
    }

    @Published var emojify: Bool = false {
        didSet {
            guard emojify != oldValue else { return }
            configurationDidChange()
        }
    }

    @Published var remember: Bool = true {
        didSet {
            guard remember != oldValue else { return }
            rememberDidChange()
        }
    }

    @Published private(set) var phase: AIEditorPhase = .idle
    @Published private(set) var originalText: String = ""

    private(set) var target: AIEditorTarget?

    private let preferencesStore: AIEditorPreferencesStore
    private var hints: CorrectionHints?
    private var transformer: (any TextTransforming)?
    private var task: Task<Void, Never>?
    private var generation = 0
    private var isSessionOpen = false
    private var suppressConfigurationEffects = false
    private var cache: [String: String] = [:]

    private var cacheKey: String {
        "\(tab.rawValue)|\(style.rawValue)|\(language.rawValue)|\(emojify)"
    }

    init(preferencesStore: AIEditorPreferencesStore = AIEditorPreferencesStore()) {
        self.preferencesStore = preferencesStore
        self.suppressConfigurationEffects = true
        let config = preferencesStore.initialConfig()
        self.tab = config.lastTab
        self.style = config.lastStyle
        self.language = config.lastLanguage
        self.emojify = config.lastEmojify
        self.remember = config.rememberLastAIEditorConfig
        self.suppressConfigurationEffects = false
    }

    func open(
        target: AIEditorTarget,
        hints: CorrectionHints?,
        transformer: any TextTransforming
    ) {
        loadInitialConfiguration()
        self.target = target
        self.hints = hints
        self.transformer = transformer
        self.originalText = target.body
        self.isSessionOpen = true
        cache.removeAll()
        refetch()
    }

    func openBlocked(message: String) {
        loadInitialConfiguration()
        cancelTask()
        cache.removeAll()
        target = nil
        hints = nil
        transformer = nil
        originalText = ""
        isSessionOpen = true
        phase = .message(message)
    }

    func close() {
        isSessionOpen = false
        cancelTask()
        cache.removeAll()
        target = nil
        hints = nil
        transformer = nil
        originalText = ""
        phase = .idle
    }

    func retry() {
        refetch(bypassCache: true)
    }

    func showMessage(_ message: String) {
        cancelTask()
        phase = .message(message)
    }

    private func loadInitialConfiguration() {
        let config = preferencesStore.initialConfig()
        suppressConfigurationEffects = true
        tab = config.lastTab
        style = config.lastStyle
        language = config.lastLanguage
        emojify = config.lastEmojify
        remember = config.rememberLastAIEditorConfig
        suppressConfigurationEffects = false
    }

    private func configurationDidChange() {
        guard !suppressConfigurationEffects else { return }
        if remember {
            preferencesStore.record(
                tab: tab,
                style: style,
                language: language,
                emojify: emojify
            )
        }
        refetch()
    }

    private func rememberDidChange() {
        guard !suppressConfigurationEffects else { return }
        preferencesStore.setRememberLastAIEditorConfig(remember)
        if remember {
            preferencesStore.record(
                tab: tab,
                style: style,
                language: language,
                emojify: emojify
            )
        }
    }

    private func cancelTask() {
        task?.cancel()
        task = nil
        generation &+= 1
    }

    private func refetch(bypassCache: Bool = false) {
        guard isSessionOpen, let target, let transformer else { return }
        task?.cancel()
        generation &+= 1
        let token = generation
        let key = cacheKey

        if !bypassCache, let cached = cache[key] {
            phase = .result(cached)
            return
        }
        phase = .loading

        let request = TextTransformRequest(
            text: target.body,
            mode: tab,
            style: style,
            language: language,
            emojify: emojify,
            hints: hints
        )

        task = Task { [weak self, transformer, request, key] in
            do {
                try await Task.sleep(for: .milliseconds(250))
                try Task.checkCancellation()
                let transformed = try await transformer.transform(request)
                guard let self, !Task.isCancelled, token == self.generation else { return }
                self.cache[key] = transformed
                self.phase = .result(transformed)
            } catch is CancellationError {
                return
            } catch let error as CorrectionError {
                guard let self, !Task.isCancelled, token == self.generation else { return }
                self.phase = .message(self.message(for: error))
            } catch {
                guard let self, !Task.isCancelled, token == self.generation else { return }
                self.phase = .message("변환하지 못했어요. 다시 시도해 주세요.")
            }
        }
    }

    private func message(for error: CorrectionError) -> String {
        let fallback = "변환하지 못했어요. 다시 시도해 주세요."
        switch error {
        case .unavailable(let reason):
            return reason.isEmpty ? fallback : reason
        case .generationFailed, .invalidResponse:
            let description = error.errorDescription?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return description.isEmpty ? fallback : description
        case .emptyInput:
            return fallback
        }
    }
}
