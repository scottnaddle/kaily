import Foundation

public enum AIEditorTab: String, CaseIterable, Codable, Sendable {
    case correct
    case style
    case translate

    public var displayName: String {
        switch self {
        case .correct:
            return "수정"
        case .style:
            return "스타일"
        case .translate:
            return "번역"
        }
    }

    public var iconName: String {
        switch self {
        case .correct:
            return "wand.and.stars"
        case .style:
            return "sparkles"
        case .translate:
            return "globe"
        }
    }
}

public enum StylePreset: String, CaseIterable, Codable, Sendable {
    case business
    case friendly
    case concise
    case polite
    case witty

    public var displayName: String {
        switch self {
        case .business:
            return "비즈니스"
        case .friendly:
            return "친근하게"
        case .concise:
            return "간결하게"
        case .polite:
            return "정중하게"
        case .witty:
            return "유머"
        }
    }

    public var promptDescription: String {
        switch self {
        case .business:
            return "격식 있고 전문적인 업무 문체"
        case .friendly:
            return "부드럽고 친근한 말투"
        case .concise:
            return "핵심만 짧고 명확하게"
        case .polite:
            return "예의 바르고 공손한 표현"
        case .witty:
            return "가볍고 재치 있는 표현"
        }
    }

    public var emoji: String {
        switch self {
        case .business:
            return "💼"
        case .friendly:
            return "😊"
        case .concise:
            return "🎯"
        case .polite:
            return "🙇"
        case .witty:
            return "😄"
        }
    }
}

public enum TranslationLanguage: String, CaseIterable, Codable, Sendable {
    case english
    case japanese
    case chinese
    case korean
    case spanish

    public var displayName: String {
        switch self {
        case .english:
            return "영어"
        case .japanese:
            return "일본어"
        case .chinese:
            return "중국어"
        case .korean:
            return "한국어"
        case .spanish:
            return "스페인어"
        }
    }

    public var promptName: String {
        switch self {
        case .english:
            return "English"
        case .japanese:
            return "Japanese"
        case .chinese:
            return "Simplified Chinese"
        case .korean:
            return "Korean"
        case .spanish:
            return "Spanish"
        }
    }

    public var emoji: String {
        switch self {
        case .english:
            return "🇺🇸"
        case .japanese:
            return "🇯🇵"
        case .chinese:
            return "🇨🇳"
        case .korean:
            return "🇰🇷"
        case .spanish:
            return "🇪🇸"
        }
    }

    public var flag: String {
        emoji
    }

    public var shortCode: String {
        switch self {
        case .english:
            return "EN"
        case .japanese:
            return "JA"
        case .chinese:
            return "ZH"
        case .korean:
            return "KO"
        case .spanish:
            return "ES"
        }
    }
}

public struct TextTransformRequest: Equatable, Sendable {
    public var text: String
    public var mode: AIEditorTab
    public var style: StylePreset
    public var language: TranslationLanguage
    public var emojify: Bool
    public var hints: CorrectionHints?

    public init(
        text: String,
        mode: AIEditorTab,
        style: StylePreset = .business,
        language: TranslationLanguage = .english,
        emojify: Bool = false,
        hints: CorrectionHints? = nil
    ) {
        self.text = text
        self.mode = mode
        self.style = style
        self.language = language
        self.emojify = emojify
        self.hints = hints
    }

    public init(
        text: String,
        tab: AIEditorTab,
        style: StylePreset = .business,
        language: TranslationLanguage = .english,
        emojify: Bool = false,
        hints: CorrectionHints? = nil
    ) {
        self.init(
            text: text,
            mode: tab,
            style: style,
            language: language,
            emojify: emojify,
            hints: hints
        )
    }
}

public protocol TextTransforming: Sendable {
    func transform(_ request: TextTransformRequest) async throws -> String
}
