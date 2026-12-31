import Foundation

public struct ConsentGatedCorrector: SentenceCorrector, TextTransforming {
    public let base: any SentenceCorrector
    let consent: any AIConsentChecking

    public init(base: any SentenceCorrector, consent: any AIConsentChecking) {
        self.base = base
        self.consent = consent
    }

    public var availability: CorrectorAvailability {
        guard consent.isNetworkAIAllowed else {
            return .unavailable(AIConsentCopy.blockedShort)
        }
        return base.availability
    }

    public func correct(_ sentence: String) async throws -> String {
        try await correct(sentence, manual: false, hints: .none)
    }

    public func correct(_ sentence: String, manual: Bool) async throws -> String {
        try await correct(sentence, manual: manual, hints: .none)
    }

    public func correct(
        _ sentence: String,
        manual: Bool,
        hints: CorrectionHints
    ) async throws -> String {
        guard consent.isNetworkAIAllowed else {
            throw CorrectionError.unavailable(AIConsentCopy.blockedShort)
        }
        return try await base.correct(sentence, manual: manual, hints: hints)
    }

    public func transform(_ request: TextTransformRequest) async throws -> String {
        guard consent.isNetworkAIAllowed else {
            throw CorrectionError.unavailable(AIConsentCopy.blockedShort)
        }
        if let transformer = base as? any TextTransforming {
            return try await transformer.transform(request)
        }
        let unavailable = UnavailableSentenceCorrector(availability: base.availability)
        return try await unavailable.transform(request)
    }
}
