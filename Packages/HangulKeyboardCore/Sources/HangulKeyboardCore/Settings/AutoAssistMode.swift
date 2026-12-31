import Foundation

/// Mutually exclusive sentence-end assist mode.
/// Default remains auto-correct so existing installs keep current behavior.
public enum AutoAssistMode: String, CaseIterable, Codable, Sendable {
    case correct
    case translate
    case off

    public var next: AutoAssistMode {
        switch self {
        case .correct:
            return .translate
        case .translate:
            return .off
        case .off:
            return .correct
        }
    }

    public var isAutoCorrectEnabled: Bool {
        self == .correct
    }

    public var isAutoTranslateEnabled: Bool {
        self == .translate
    }

    public func toolbarLabel(language: TranslationLanguage) -> String {
        switch self {
        case .correct:
            return "자동 교정"
        case .translate:
            return "\(language.emoji) 번역"
        case .off:
            return "끔"
        }
    }

    /// Compact TopBar badge label: `교정`, target-language flag, or `끔`.
    public func compactToolbarLabel(language: TranslationLanguage) -> String {
        switch self {
        case .correct:
            return "교정"
        case .translate:
            return language.emoji
        case .off:
            return "끔"
        }
    }

    public var accessibilityLabel: String {
        switch self {
        case .correct:
            return "자동 교정"
        case .translate:
            return "자동 번역"
        case .off:
            return "수동 끔"
        }
    }
}
