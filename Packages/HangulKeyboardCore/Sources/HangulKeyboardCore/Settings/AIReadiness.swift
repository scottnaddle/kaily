import Foundation

public enum AIReadiness: Equatable, Sendable {
    case ready
    case consentRequired
    case missingKey(CorrectionProvider)
    case onDeviceUnavailable(CorrectorAvailability)

    public static func evaluate(
        provider: CorrectionProvider,
        consent: AIConsentStatus,
        hasKey: Bool,
        appleAvailability: CorrectorAvailability,
        demoActive: Bool = false
    ) -> AIReadiness {
        let consentGranted: Bool
        if case .granted = consent {
            consentGranted = true
        } else {
            consentGranted = false
        }
        if demoActive {
            return consentGranted ? .ready : .consentRequired
        }
        if provider == .appleIntelligence {
            return appleAvailability == .available
                ? .ready
                : .onDeviceUnavailable(appleAvailability)
        }
        guard consentGranted else { return .consentRequired }
        guard hasKey else { return .missingKey(provider) }
        return .ready
    }

    public var keyboardHint: String? {
        switch self {
        case .ready:
            return nil
        case .consentRequired:
            return AIConsentCopy.blockedShort
        case .missingKey(let provider):
            return "\(provider.shortName) API 키 없음 · 앱에서 등록"
        case .onDeviceUnavailable(let availability):
            return KeyboardSettingsPresentation.appleStatusLine(availability: availability)
        }
    }
}
