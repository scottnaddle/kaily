import Foundation

public enum TonePreference: String, CaseIterable, Codable, Sendable {
    case auto
    case casual
    case polite

    public var displayName: String {
        switch self {
        case .auto:
            return "자동 유지"
        case .casual:
            return "반말 유지"
        case .polite:
            return "존댓말 유지"
        }
    }
}

public struct CorrectionHints: Equatable, Sendable {
    public let recentSentences: [String]
    public let protectedWords: [String]
    public let tone: TonePreference

    public static let none = CorrectionHints(
        recentSentences: [],
        protectedWords: [],
        tone: .auto
    )

    public var isEmpty: Bool {
        recentSentences.isEmpty && protectedWords.isEmpty && tone == .auto
    }

    public init(
        recentSentences: [String] = [],
        protectedWords: [String] = [],
        tone: TonePreference = .auto
    ) {
        self.recentSentences = CorrectionPromptBuilder.normalizeSentences(recentSentences)
        self.protectedWords = CorrectionPromptBuilder.normalizeProtectedWords(protectedWords)
        self.tone = tone
    }
}
