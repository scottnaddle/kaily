import Foundation

public enum AutoTranslateSkipReason: Equatable, Sendable {
    case disabled
    case fullAccessUnavailable
    case secureField
    case tooShort
    case alreadyTargetLanguage
    case unavailable
}

public enum AutoTranslateGuardrails {
    public static func skipReason(
        mode: AutoAssistMode,
        isFullAccessEnabled: Bool,
        inputTraits: InputTraits,
        sentence: String,
        targetLanguage: TranslationLanguage
    ) -> AutoTranslateSkipReason? {
        guard mode == .translate else { return .disabled }
        guard isFullAccessEnabled else { return .fullAccessUnavailable }
        if inputTraits.isSecureTextEntry || SensitiveInputDetector.isSensitive(inputTraits) {
            return .secureField
        }

        let trimmed = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count < 2 || !containsMeaningfulCharacter(trimmed) {
            return .tooShort
        }
        if TargetLanguageGuard.isAlreadyInTargetLanguage(trimmed, target: targetLanguage) {
            return .alreadyTargetLanguage
        }
        return nil
    }

    private static func containsMeaningfulCharacter(_ body: String) -> Bool {
        body.unicodeScalars.contains { scalar in
            CharacterSet.letters.contains(scalar)
                || CharacterSet.decimalDigits.contains(scalar)
        }
    }
}
