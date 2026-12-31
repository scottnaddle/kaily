import Foundation

/// Pure presentation helpers for the in-keyboard AI settings panel.
public enum KeyboardSettingsPresentation {
    public static let unsetStatus = "미설정"

    public static func credentialTitle(for provider: CorrectionProvider) -> String {
        switch provider {
        case .gemini:
            return "Gemini 키"
        case .openai:
            return "GPT 키"
        case .claude:
            return "Claude 키"
        case .managedProxy:
            return "간편구독 토큰"
        case .appleIntelligence:
            return "Apple Intelligence"
        }
    }

    public static func isCredentialConfigured(_ status: String) -> Bool {
        let trimmed = status.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed != unsetStatus
    }

    /// Extracts a masked preview such as `••••1234` from a key-status string.
    public static func maskedPreview(from status: String) -> String? {
        guard let range = status.range(of: "••••") else { return nil }
        let remainder = status[range.lowerBound...]
        let preview = remainder.prefix { character in
            character != ")" && character != " "
        }
        let text = String(preview)
        return text.isEmpty ? nil : text
    }

    /// Compact status shown on the selected-engine card.
    public static func credentialStatusLabel(from status: String) -> String {
        guard isCredentialConfigured(status) else { return unsetStatus }
        if let preview = maskedPreview(from: status) {
            return preview
        }
        return status
    }

    public static func showsReadyIndicator(
        provider: CorrectionProvider,
        keyStatus: String,
        appleAvailability: CorrectorAvailability
    ) -> Bool {
        if provider == .appleIntelligence {
            return appleAvailability == .available
        }
        return isCredentialConfigured(keyStatus)
    }

    public static func showsDeleteButton(
        provider: CorrectionProvider,
        status: String
    ) -> Bool {
        provider.apiKeyAccount != nil && isCredentialConfigured(status)
    }

    public static func appleStatusLine(availability: CorrectorAvailability) -> String {
        switch availability {
        case .available:
            return "Apple Intelligence · 온디바이스 (키 불필요)"
        case .deviceNotEligible:
            return "Apple Intelligence · 이 기기에서 사용할 수 없음"
        case .appleIntelligenceNotEnabled:
            return "Apple Intelligence · 설정에서 켜 주세요"
        case .modelNotReady:
            return "Apple Intelligence · 모델 준비 중"
        case .unsupportedOS:
            return "Apple Intelligence · iOS 26 이상 필요"
        case .unavailable(let reason):
            let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return "Apple Intelligence · 사용할 수 없음"
            }
            return "Apple Intelligence · \(trimmed)"
        }
    }

    public static func showsLanguageChips(for mode: AutoAssistMode) -> Bool {
        mode == .translate
    }

    public static func translateSegmentTitle(language: TranslationLanguage) -> String {
        "\(language.flag) 번역"
    }

    public static func languageChipTitle(language: TranslationLanguage) -> String {
        "\(language.flag) \(language.displayName)"
    }

    #if HAILY_SUBSCRIPTIONS
    public static let managedSubscriptionUnsetLine = "간편구독 · 미설정 (앱에서 7일 무료체험)"

    public static func managedSubscriptionStatusLine(
        hasToken: Bool,
        snapshot: ManagedUsageSnapshot?
    ) -> String {
        guard hasToken else {
            return managedSubscriptionUnsetLine
        }
        if let snapshot {
            return snapshot.compactKeyboardStatus
        }
        return "간편구독 · 설정됨"
    }
    #endif
}
