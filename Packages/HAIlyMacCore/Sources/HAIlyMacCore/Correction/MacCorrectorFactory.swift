import Foundation
import HangulKeyboardCore

public struct MacCorrectorBundle: Sendable {
    public let corrector: any SentenceCorrector
    public let transformer: any TextTransforming
    public let diagnostics: TransportDiagnostics

    public init(
        corrector: any SentenceCorrector,
        transformer: any TextTransforming,
        diagnostics: TransportDiagnostics
    ) {
        self.corrector = corrector
        self.transformer = transformer
        self.diagnostics = diagnostics
    }
}

public enum MacCorrectorFactory {
    public static let defaultTimeout: TimeInterval = 15

    public static func make(
        settings: MacSettings,
        keyStore: any APIKeyStoring = MacAPIKeys.makeStore(),
        bundle: Bundle = .main,
        transport: MacTransport? = nil,
        timeout: TimeInterval = MacCorrectorFactory.defaultTimeout
    ) -> MacCorrectorBundle {
        make(
            settings: settings,
            keyStore: keyStore,
            bundle: bundle,
            transport: transport,
            timeout: timeout,
            apiKey: nil
        )
    }

    public static func make(
        settings: MacSettings,
        keyStore: any APIKeyStoring = MacAPIKeys.makeStore(),
        bundle: Bundle = .main,
        transport: MacTransport? = nil,
        timeout: TimeInterval = MacCorrectorFactory.defaultTimeout,
        apiKey: String?
    ) -> MacCorrectorBundle {
        make(
            provider: settings.provider,
            geminiModel: settings.geminiModel,
            openAIModel: settings.openAIModel,
            claudeModel: settings.claudeModel,
            keyStore: keyStore,
            bundle: bundle,
            transport: transport,
            timeout: timeout,
            apiKey: apiKey
        )
    }

    public static func make(
        provider: CorrectionProvider,
        geminiModel: String? = nil,
        openAIModel: String? = nil,
        claudeModel: String? = nil,
        keyStore: any APIKeyStoring = MacAPIKeys.makeStore(),
        bundle: Bundle = .main,
        transport: MacTransport? = nil,
        timeout: TimeInterval = MacCorrectorFactory.defaultTimeout
    ) -> MacCorrectorBundle {
        make(
            provider: provider,
            geminiModel: geminiModel,
            openAIModel: openAIModel,
            claudeModel: claudeModel,
            keyStore: keyStore,
            bundle: bundle,
            transport: transport,
            timeout: timeout,
            apiKey: nil
        )
    }

    public static func make(
        provider: CorrectionProvider,
        geminiModel: String? = nil,
        openAIModel: String? = nil,
        claudeModel: String? = nil,
        keyStore: any APIKeyStoring = MacAPIKeys.makeStore(),
        bundle: Bundle = .main,
        transport: MacTransport? = nil,
        timeout: TimeInterval = MacCorrectorFactory.defaultTimeout,
        apiKey: String?
    ) -> MacCorrectorBundle {
        let diagnostics = TransportDiagnostics()
        let observingTransport = ObservingTransport(
            diagnostics: diagnostics,
            base: transport ?? ObservingTransport.defaultBase
        )
        let resolvedTransport = observingTransport.transport
        let resolvedProvider = MacSettings.normalizedProvider(provider)

        switch resolvedProvider {
        case .openai:
            let corrector = OpenAISentenceCorrector(
                apiKey: apiKey,
                model: openAIModel,
                bundle: bundle,
                transport: resolvedTransport,
                timeout: timeout,
                keyStore: keyStore
            )
            return MacCorrectorBundle(
                corrector: corrector,
                transformer: corrector,
                diagnostics: diagnostics
            )

        case .claude:
            let corrector = ClaudeSentenceCorrector(
                apiKey: apiKey,
                model: claudeModel,
                bundle: bundle,
                transport: resolvedTransport,
                timeout: timeout,
                keyStore: keyStore
            )
            return MacCorrectorBundle(
                corrector: corrector,
                transformer: corrector,
                diagnostics: diagnostics
            )

        case .gemini, .managedProxy, .appleIntelligence:
            let corrector = GeminiSentenceCorrector(
                apiKey: apiKey,
                model: geminiModel,
                bundle: bundle,
                transport: resolvedTransport,
                timeout: timeout,
                keyStore: keyStore
            )
            return MacCorrectorBundle(
                corrector: corrector,
                transformer: corrector,
                diagnostics: diagnostics
            )
        }
    }
}
