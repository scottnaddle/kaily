import Foundation

public enum CorrectorAvailability: Equatable, Sendable {
    case available
    case deviceNotEligible
    case appleIntelligenceNotEnabled
    case modelNotReady
    case unsupportedOS
    case unavailable(String)
}

public enum CorrectionError: Error, LocalizedError, Equatable, Sendable {
    case unavailable(String)
    case emptyInput
    case invalidResponse(String)
    case generationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unavailable(let reason):
            return reason
        case .emptyInput:
            return "교정할 문장이 비어 있습니다."
        case .invalidResponse(let reason):
            return reason
        case .generationFailed(let reason):
            return reason
        }
    }
}

public protocol SentenceCorrector: Sendable {
    var availability: CorrectorAvailability { get }
    func correct(_ sentence: String) async throws -> String
    func correct(
        _ sentence: String,
        manual: Bool,
        hints: CorrectionHints
    ) async throws -> String
}

public extension SentenceCorrector {
    func correct(_ sentence: String, manual: Bool) async throws -> String {
        try await correct(sentence)
    }

    func correct(
        _ sentence: String,
        manual: Bool,
        hints: CorrectionHints
    ) async throws -> String {
        try await correct(sentence, manual: manual)
    }
}

public enum CorrectionProvider: String, CaseIterable, Codable, Sendable {
    case gemini
    case openai
    case claude
    case managedProxy
    case appleIntelligence

    public var displayName: String {
        switch self {
        case .gemini:
            return "Gemini"
        case .openai:
            return "OpenAI (GPT)"
        case .claude:
            return "Claude (Haiku 5.5)"
        case .managedProxy:
            return "간편 구독"
        case .appleIntelligence:
            return "Apple Intelligence"
        }
    }

    public var shortName: String {
        switch self {
        case .gemini:
            return "Gemini"
        case .openai:
            return "GPT"
        case .claude:
            return "Claude"
        case .managedProxy:
            return "간편구독"
        case .appleIntelligence:
            return "Apple"
        }
    }

    public static let selectableProviders: [CorrectionProvider] = [
        .gemini, .openai, .claude, .appleIntelligence
    ]

    public var sendsTextOffDevice: Bool {
        switch self {
        case .gemini, .openai, .claude, .managedProxy:
            return true
        case .appleIntelligence:
            return false
        }
    }

    public var vendorDisplayName: String {
        switch self {
        case .gemini:
            return "Google Gemini"
        case .openai:
            return "OpenAI"
        case .claude:
            return "Anthropic Claude"
        case .managedProxy:
            return "KAILY 서버"
        case .appleIntelligence:
            return "Apple Intelligence(온디바이스)"
        }
    }

    public var apiKeyConsoleName: String? {
        switch self {
        case .gemini:
            return "Google AI Studio"
        case .openai:
            return "OpenAI Platform"
        case .claude:
            return "Anthropic Console"
        case .managedProxy, .appleIntelligence:
            return nil
        }
    }

    public var apiKeyConsoleURL: URL? {
        switch self {
        case .gemini:
            return URL(string: "https://aistudio.google.com/apikey")
        case .openai:
            return URL(string: "https://platform.openai.com/api-keys")
        case .claude:
            return URL(string: "https://console.anthropic.com/settings/keys")
        case .managedProxy, .appleIntelligence:
            return nil
        }
    }
}

public enum SentenceCorrectorFactory {
    /// Builds the corrector for the provider selected in settings, using the user's saved
    /// API key first and the bundled Info.plist key as a fallback.
    public static func makeDefault(
        settingsStore: SharedSettingsStore = SharedSettingsStore(),
        keyStore: any APIKeyStoring = KeychainAPIKeyStore(),
        bundle: Bundle = .main,
        consent: (any AIConsentChecking)? = nil
    ) -> any SentenceCorrector {
        let settings = settingsStore.load()
        return make(
            provider: settings.selectedProvider,
            geminiModel: settings.geminiModel,
            openAIModel: settings.openAIModel,
            claudeModel: settings.claudeModel,
            keyStore: keyStore,
            bundle: bundle,
            proxyBaseURL: settings.proxyBaseURL,
            settingsStore: settingsStore,
            consent: consent
        )
    }

    /// Builds a corrector for an explicit provider (used by connection tests and previews).
    public static func make(
        provider: CorrectionProvider,
        geminiModel: String? = nil,
        openAIModel: String? = nil,
        claudeModel: String? = nil,
        keyStore: any APIKeyStoring = KeychainAPIKeyStore(),
        bundle: Bundle = .main,
        proxyBaseURL: String? = nil,
        settingsStore: SharedSettingsStore? = nil,
        consent: (any AIConsentChecking)? = nil
    ) -> any SentenceCorrector {
        let consentCheck: any AIConsentChecking
        if let consent {
            consentCheck = consent
        } else {
            consentCheck = AIConsentStore(
                defaults: settingsStore?.storageDefaults
                    ?? (UserDefaults(suiteName: AppGroup.identifier) ?? .standard)
            )
        }

        if ReviewDemoCode.isActive(keyStore: keyStore) {
            #if HAILY_SUBSCRIPTIONS
            let baseURL = proxyBaseURL
            #else
            let baseURL = ManagedProxySentenceCorrector.defaultBaseURL
            #endif
            let proxy = ManagedProxySentenceCorrector(
                baseURL: baseURL,
                keyStore: keyStore,
                settingsStore: settingsStore
            )
            return ConsentGatedCorrector(base: proxy, consent: consentCheck)
        }

        switch provider {
        case .gemini:
            let corrector = GeminiSentenceCorrector(
                model: geminiModel,
                bundle: bundle,
                keyStore: keyStore
            )
            return gateIfNeeded(corrector, provider: provider, consent: consentCheck)
        case .openai:
            let corrector = OpenAISentenceCorrector(
                model: openAIModel,
                bundle: bundle,
                keyStore: keyStore
            )
            return gateIfNeeded(corrector, provider: provider, consent: consentCheck)
        case .claude:
            let corrector = ClaudeSentenceCorrector(
                model: claudeModel,
                bundle: bundle,
                keyStore: keyStore
            )
            return gateIfNeeded(corrector, provider: provider, consent: consentCheck)
        case .managedProxy:
            #if HAILY_SUBSCRIPTIONS
            let corrector = ManagedProxySentenceCorrector(
                baseURL: proxyBaseURL,
                keyStore: keyStore,
                settingsStore: settingsStore
            )
            return gateIfNeeded(corrector, provider: provider, consent: consentCheck)
            #else
            return UnavailableSentenceCorrector(
                availability: .unavailable("이 버전에서는 지원하지 않는 엔진입니다.")
            )
            #endif
        case .appleIntelligence:
            #if canImport(FoundationModels)
            if #available(iOS 26.0, macOS 26.0, *) {
                return FoundationModelsSentenceCorrector()
            }
            #endif
            return UnavailableSentenceCorrector(availability: .unsupportedOS)
        }
    }

    /// Availability of the on-device Apple Intelligence corrector, independent of any
    /// active review demo routing.
    public static func appleIntelligenceAvailability() -> CorrectorAvailability {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            return FoundationModelsSentenceCorrector().availability
        }
        #endif
        return .unsupportedOS
    }

    private static func gateIfNeeded(
        _ corrector: any SentenceCorrector,
        provider: CorrectionProvider,
        consent: any AIConsentChecking
    ) -> any SentenceCorrector {
        guard provider.sendsTextOffDevice else { return corrector }
        return ConsentGatedCorrector(base: corrector, consent: consent)
    }

    /// Builds a text transformer for the provider selected in settings.
    public static func makeDefaultTransformer(
        settingsStore: SharedSettingsStore = SharedSettingsStore(),
        keyStore: any APIKeyStoring = KeychainAPIKeyStore(),
        bundle: Bundle = .main,
        consent: (any AIConsentChecking)? = nil
    ) -> any TextTransforming {
        let settings = settingsStore.load()
        return makeTransformer(
            provider: settings.selectedProvider,
            geminiModel: settings.geminiModel,
            openAIModel: settings.openAIModel,
            claudeModel: settings.claudeModel,
            keyStore: keyStore,
            bundle: bundle,
            proxyBaseURL: settings.proxyBaseURL,
            settingsStore: settingsStore,
            consent: consent
        )
    }

    /// Builds a text transformer for an explicit provider, wrapping any corrector
    /// that does not conform in an unavailable transformer.
    public static func makeTransformer(
        provider: CorrectionProvider,
        geminiModel: String? = nil,
        openAIModel: String? = nil,
        claudeModel: String? = nil,
        keyStore: any APIKeyStoring = KeychainAPIKeyStore(),
        bundle: Bundle = .main,
        proxyBaseURL: String? = nil,
        settingsStore: SharedSettingsStore? = nil,
        consent: (any AIConsentChecking)? = nil
    ) -> any TextTransforming {
        let corrector = make(
            provider: provider,
            geminiModel: geminiModel,
            openAIModel: openAIModel,
            claudeModel: claudeModel,
            keyStore: keyStore,
            bundle: bundle,
            proxyBaseURL: proxyBaseURL,
            settingsStore: settingsStore,
            consent: consent
        )
        if let transformer = corrector as? any TextTransforming {
            return transformer
        }
        return UnavailableSentenceCorrector(availability: corrector.availability)
    }

    /// Removes a consent wrapper for tests that inspect the underlying corrector type.
    public static func unwrapped(_ corrector: any SentenceCorrector) -> any SentenceCorrector {
        if let gated = corrector as? ConsentGatedCorrector {
            return gated.base
        }
        return corrector
    }

    public static func unwrapped(_ transformer: any TextTransforming) -> any TextTransforming {
        if let gated = transformer as? ConsentGatedCorrector {
            if let base = gated.base as? any TextTransforming {
                return base
            }
            return UnavailableSentenceCorrector(availability: gated.base.availability)
        }
        return transformer
    }

    /// The provider currently selected in settings.
    public static func activeProvider(
        settingsStore: SharedSettingsStore = SharedSettingsStore()
    ) -> CorrectionProvider {
        settingsStore.load().selectedProvider
    }

    public static var activeProvider: CorrectionProvider {
        activeProvider(settingsStore: SharedSettingsStore())
    }

    public static var activeProviderName: String {
        activeProvider.displayName
    }
}
