import Foundation

public struct SharedSettings: Equatable, Sendable {
    public var autoCorrectEnabled: Bool
    public var autoAssistMode: AutoAssistMode
    public var autoTranslateLanguage: TranslationLanguage
    public var triggerOnPunctuation: Bool
    public var triggerOnReturn: Bool
    public var debounceMilliseconds: Int
    public var selectedProvider: CorrectionProvider
    public var geminiModel: String
    public var openAIModel: String
    public var claudeModel: String
    public var proxyBaseURL: String

    public static let defaultProxyBaseURL = "https://ko-autocorrect-proxy.scottnaddle.workers.dev"
    public static let defaultGeminiModel = GeminiSentenceCorrector.defaultModel
    public static let defaultOpenAIModel = OpenAISentenceCorrector.defaultModel
    public static let defaultClaudeModel = ClaudeSentenceCorrector.defaultModel

    public static let geminiModelPresets = ["gemini-3.5-flash-lite", "gemini-2.5-flash"]
    public static let openAIModelPresets = ["gpt-6-luna", "gpt-6.1-terra", "gpt-4o-mini"]
    public static let claudeModelPresets = ["claude-haiku-5-5", "claude-sonnet-5-5"]

    public init(
        autoCorrectEnabled: Bool = true,
        autoAssistMode: AutoAssistMode? = nil,
        autoTranslateLanguage: TranslationLanguage = .english,
        triggerOnPunctuation: Bool = true,
        triggerOnReturn: Bool = true,
        debounceMilliseconds: Int = 250,
        selectedProvider: CorrectionProvider = .gemini,
        geminiModel: String = SharedSettings.defaultGeminiModel,
        openAIModel: String = SharedSettings.defaultOpenAIModel,
        claudeModel: String = SharedSettings.defaultClaudeModel,
        proxyBaseURL: String = SharedSettings.defaultProxyBaseURL
    ) {
        let resolvedMode = autoAssistMode ?? (autoCorrectEnabled ? .correct : .off)
        self.autoAssistMode = resolvedMode
        self.autoCorrectEnabled = resolvedMode == .correct
        self.autoTranslateLanguage = autoTranslateLanguage
        self.triggerOnPunctuation = triggerOnPunctuation
        self.triggerOnReturn = triggerOnReturn
        self.debounceMilliseconds = Self.clampDebounce(debounceMilliseconds)
        self.selectedProvider = selectedProvider
        self.geminiModel = Self.normalizedModel(geminiModel, fallback: Self.defaultGeminiModel)
        self.openAIModel = Self.normalizedModel(openAIModel, fallback: Self.defaultOpenAIModel)
        self.claudeModel = Self.normalizedModel(claudeModel, fallback: Self.defaultClaudeModel)
        self.proxyBaseURL = Self.normalizedProxyBaseURL(proxyBaseURL)
    }

    public static func normalizedProxyBaseURL(_ raw: String?) -> String {
        guard let raw else { return defaultProxyBaseURL }
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("$"), !trimmed.hasPrefix("\"") else {
            return defaultProxyBaseURL
        }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        guard !trimmed.isEmpty else { return defaultProxyBaseURL }
        return trimmed
    }

    public static func normalizedModel(_ raw: String?, fallback: String) -> String {
        guard let raw else { return fallback }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("$"), !trimmed.hasPrefix("\"") else {
            return fallback
        }
        return trimmed
    }

    public static func clampDebounce(_ milliseconds: Int) -> Int {
        min(max(milliseconds, 0), 2000)
    }

    /// Alias used by the managed subscription client.
    #if HAILY_SUBSCRIPTIONS
    public var managedProxyBaseURL: String {
        proxyBaseURL
    }
    #endif
}

public final class SharedSettingsStore: @unchecked Sendable {
    public static let autoCorrectEnabledKey = "autoCorrectEnabled"
    public static let autoAssistModeKey = "autoAssistMode"
    public static let autoTranslateLanguageKey = "autoTranslateLanguage"
    public static let triggerOnPunctuationKey = "triggerOnPunctuation"
    public static let triggerOnReturnKey = "triggerOnReturn"
    public static let debounceMillisecondsKey = "debounceMilliseconds"
    public static let selectedProviderKey = "selectedProvider"
    public static let geminiModelKey = "geminiModel"
    public static let openAIModelKey = "openAIModel"
    public static let claudeModelKey = "claudeModel"
    public static let proxyBaseURLKey = "proxyBaseURL"
    public static let managedUsageSnapshotKey = "managedUsageSnapshot"
    public static let managedDeviceIDKey = "managedDeviceID"

    private static var defaultValues: [String: Any] {
        [
            autoCorrectEnabledKey: true,
            autoTranslateLanguageKey: TranslationLanguage.english.rawValue,
            triggerOnPunctuationKey: true,
            triggerOnReturnKey: true,
            debounceMillisecondsKey: 250,
            selectedProviderKey: CorrectionProvider.gemini.rawValue,
            geminiModelKey: SharedSettings.defaultGeminiModel,
            openAIModelKey: SharedSettings.defaultOpenAIModel,
            claudeModelKey: SharedSettings.defaultClaudeModel,
            proxyBaseURLKey: SharedSettings.defaultProxyBaseURL
        ]
    }

    private let defaults: UserDefaults
    private let lock = NSLock()

    public init() {
        let defaults = UserDefaults(suiteName: AppGroup.identifier) ?? .standard
        self.defaults = defaults
        defaults.register(defaults: Self.defaultValues)
    }

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        defaults.register(defaults: Self.defaultValues)
    }

    public convenience init(userDefaults: UserDefaults) {
        self.init(defaults: userDefaults)
    }

    public init(suiteName: String) {
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        self.defaults = defaults
        defaults.register(defaults: Self.defaultValues)
    }

    public var settings: SharedSettings {
        load()
    }

    var storageDefaults: UserDefaults {
        defaults
    }

    public func load() -> SharedSettings {
        lock.lock()
        defer { lock.unlock() }
        return loadUnlocked()
    }

    private static func provider(from raw: String?) -> CorrectionProvider {
        guard let raw, let provider = CorrectionProvider(rawValue: raw) else {
            return .gemini
        }
        return selectableProvider(provider)
    }

    private static func selectableProvider(_ provider: CorrectionProvider) -> CorrectionProvider {
        #if HAILY_SUBSCRIPTIONS
        return provider
        #else
        return CorrectionProvider.selectableProviders.contains(provider) ? provider : .gemini
        #endif
    }

    private static func language(from raw: String?) -> TranslationLanguage {
        guard let raw, let language = TranslationLanguage(rawValue: raw) else {
            return .english
        }
        return language
    }

    private static func mode(
        storedMode: String?,
        autoCorrectEnabled: Bool
    ) -> AutoAssistMode {
        if let storedMode, let mode = AutoAssistMode(rawValue: storedMode) {
            return mode
        }
        return autoCorrectEnabled ? .correct : .off
    }

    private func loadUnlocked() -> SharedSettings {
        let debounce = defaults.integer(forKey: Self.debounceMillisecondsKey)
        let autoCorrectEnabled = defaults.bool(forKey: Self.autoCorrectEnabledKey)
        return SharedSettings(
            autoCorrectEnabled: autoCorrectEnabled,
            autoAssistMode: Self.mode(
                storedMode: defaults.string(forKey: Self.autoAssistModeKey),
                autoCorrectEnabled: autoCorrectEnabled
            ),
            autoTranslateLanguage: Self.language(
                from: defaults.string(forKey: Self.autoTranslateLanguageKey)
            ),
            triggerOnPunctuation: defaults.bool(forKey: Self.triggerOnPunctuationKey),
            triggerOnReturn: defaults.bool(forKey: Self.triggerOnReturnKey),
            debounceMilliseconds: SharedSettings.clampDebounce(debounce),
            selectedProvider: Self.provider(from: defaults.string(forKey: Self.selectedProviderKey)),
            geminiModel: SharedSettings.normalizedModel(
                defaults.string(forKey: Self.geminiModelKey),
                fallback: SharedSettings.defaultGeminiModel
            ),
            openAIModel: SharedSettings.normalizedModel(
                defaults.string(forKey: Self.openAIModelKey),
                fallback: SharedSettings.defaultOpenAIModel
            ),
            claudeModel: SharedSettings.normalizedModel(
                defaults.string(forKey: Self.claudeModelKey),
                fallback: SharedSettings.defaultClaudeModel
            ),
            proxyBaseURL: SharedSettings.normalizedProxyBaseURL(
                defaults.string(forKey: Self.proxyBaseURLKey)
            )
        )
    }

    private func writeProviderSettings(_ settings: SharedSettings) {
        let provider = Self.selectableProvider(settings.selectedProvider)
        defaults.set(provider.rawValue, forKey: Self.selectedProviderKey)
        defaults.set(
            SharedSettings.normalizedModel(settings.geminiModel, fallback: SharedSettings.defaultGeminiModel),
            forKey: Self.geminiModelKey
        )
        defaults.set(
            SharedSettings.normalizedModel(settings.openAIModel, fallback: SharedSettings.defaultOpenAIModel),
            forKey: Self.openAIModelKey
        )
        defaults.set(
            SharedSettings.normalizedModel(settings.claudeModel, fallback: SharedSettings.defaultClaudeModel),
            forKey: Self.claudeModelKey
        )
        defaults.set(
            SharedSettings.normalizedProxyBaseURL(settings.proxyBaseURL),
            forKey: Self.proxyBaseURLKey
        )
    }

    private func writeAssistSettings(_ settings: SharedSettings) {
        defaults.set(settings.autoAssistMode.rawValue, forKey: Self.autoAssistModeKey)
        defaults.set(settings.autoAssistMode == .correct, forKey: Self.autoCorrectEnabledKey)
        defaults.set(settings.autoTranslateLanguage.rawValue, forKey: Self.autoTranslateLanguageKey)
    }

    public func save(_ settings: SharedSettings) {
        lock.lock()
        defer { lock.unlock() }

        writeAssistSettings(settings)
        defaults.set(settings.triggerOnPunctuation, forKey: Self.triggerOnPunctuationKey)
        defaults.set(settings.triggerOnReturn, forKey: Self.triggerOnReturnKey)
        defaults.set(
            SharedSettings.clampDebounce(settings.debounceMilliseconds),
            forKey: Self.debounceMillisecondsKey
        )
        writeProviderSettings(settings)
    }

    public func update(_ transform: (inout SharedSettings) -> Void) {
        lock.lock()
        defer { lock.unlock() }

        var settings = loadUnlocked()
        let previousMode = settings.autoAssistMode
        let previousAutoCorrect = settings.autoCorrectEnabled
        transform(&settings)
        if settings.autoAssistMode != previousMode {
            settings.autoCorrectEnabled = settings.autoAssistMode == .correct
        } else if settings.autoCorrectEnabled != previousAutoCorrect {
            settings.autoAssistMode = settings.autoCorrectEnabled ? .correct : .off
        }
        settings = SharedSettings(
            autoCorrectEnabled: settings.autoCorrectEnabled,
            autoAssistMode: settings.autoAssistMode,
            autoTranslateLanguage: settings.autoTranslateLanguage,
            triggerOnPunctuation: settings.triggerOnPunctuation,
            triggerOnReturn: settings.triggerOnReturn,
            debounceMilliseconds: settings.debounceMilliseconds,
            selectedProvider: settings.selectedProvider,
            geminiModel: settings.geminiModel,
            openAIModel: settings.openAIModel,
            claudeModel: settings.claudeModel,
            proxyBaseURL: settings.proxyBaseURL
        )
        writeAssistSettings(settings)
        defaults.set(settings.triggerOnPunctuation, forKey: Self.triggerOnPunctuationKey)
        defaults.set(settings.triggerOnReturn, forKey: Self.triggerOnReturnKey)
        defaults.set(
            SharedSettings.clampDebounce(settings.debounceMilliseconds),
            forKey: Self.debounceMillisecondsKey
        )
        writeProviderSettings(settings)
    }

    public func setAutoCorrectEnabled(_ enabled: Bool) {
        setAutoAssistMode(enabled ? .correct : .off)
    }

    public func setAutoAssistMode(_ mode: AutoAssistMode) {
        update { settings in
            settings.autoAssistMode = mode
            settings.autoCorrectEnabled = mode == .correct
        }
    }

    @discardableResult
    public func cycleAutoAssistMode() -> AutoAssistMode {
        var next = AutoAssistMode.correct
        update { settings in
            next = settings.autoAssistMode.next
            settings.autoAssistMode = next
            settings.autoCorrectEnabled = next == .correct
        }
        return next
    }

    public func setAutoTranslateLanguage(_ language: TranslationLanguage) {
        update { $0.autoTranslateLanguage = language }
    }

    public func setTriggerOnPunctuation(_ enabled: Bool) {
        update { $0.triggerOnPunctuation = enabled }
    }

    public func setTriggerOnReturn(_ enabled: Bool) {
        update { $0.triggerOnReturn = enabled }
    }

    public func setDebounceMilliseconds(_ milliseconds: Int) {
        update { $0.debounceMilliseconds = milliseconds }
    }

    public func setSelectedProvider(_ provider: CorrectionProvider) {
        update { $0.selectedProvider = Self.selectableProvider(provider) }
    }

    public func setGeminiModel(_ model: String) {
        update { $0.geminiModel = model }
    }

    public func setOpenAIModel(_ model: String) {
        update { $0.openAIModel = model }
    }

    public func setClaudeModel(_ model: String) {
        update { $0.claudeModel = model }
    }

    public func setProxyBaseURL(_ url: String) {
        update { $0.proxyBaseURL = url }
    }

    #if HAILY_SUBSCRIPTIONS
    public func managedDeviceID() -> String {
        lock.lock()
        defer { lock.unlock() }
        if let existing = defaults.string(forKey: Self.managedDeviceIDKey),
           UUID(uuidString: existing) != nil {
            return existing
        }
        let generated = UUID().uuidString
        defaults.set(generated, forKey: Self.managedDeviceIDKey)
        return generated
    }

    public func loadManagedUsageSnapshot() -> ManagedUsageSnapshot? {
        lock.lock()
        defer { lock.unlock() }
        guard let data = defaults.data(forKey: Self.managedUsageSnapshotKey) else {
            return nil
        }
        return try? JSONDecoder().decode(ManagedUsageSnapshot.self, from: data)
    }

    public func saveManagedUsageSnapshot(_ snapshot: ManagedUsageSnapshot) {
        lock.lock()
        defer { lock.unlock() }
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: Self.managedUsageSnapshotKey)
        }
    }

    public func clearManagedUsageSnapshot() {
        lock.lock()
        defer { lock.unlock() }
        defaults.removeObject(forKey: Self.managedUsageSnapshotKey)
    }
    #endif
}
