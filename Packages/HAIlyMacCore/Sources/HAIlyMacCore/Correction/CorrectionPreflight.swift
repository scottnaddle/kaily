import Foundation
import HangulKeyboardCore

public enum PreflightSkipReason: Equatable, Sendable {
    case trivial
    case tooShort
    case notKorean
    case url
    case email
    case code
    case recentOutput
}

public enum PreflightDecision: Equatable, Sendable {
    case skip(PreflightSkipReason)
    case send
}

public enum CorrectionPreflight {
    public static func decide(
        text: String,
        mode: ExtractionMode,
        recentOutputs: [String] = []
    ) -> PreflightDecision {
        guard mode == .auto else {
            return .send
        }
        if CorrectionSkipFilter.shouldSkip(text) {
            return .skip(.trivial)
        }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .skip(.trivial)
        }

        let effective = trimmed.filter { character in
            !character.isWhitespace && !character.isPunctuation && !character.isSymbol
        }
        guard effective.count >= 4 else {
            return .skip(.tooShort)
        }

        if looksLikeURL(trimmed) {
            return .skip(.url)
        }
        if looksLikeEmail(trimmed) {
            return .skip(.email)
        }
        if looksLikeCode(trimmed) {
            return .skip(.code)
        }

        let hasHangul = trimmed.contains { character in
            character.unicodeScalars.contains { scalar in
                scalar.value >= 0xAC00 && scalar.value <= 0xD7A3
            }
        }
        guard hasHangul else {
            return .skip(.notKorean)
        }

        if recentOutputs.contains(trimmed)
            || recentOutputs.contains(text) {
            return .skip(.recentOutput)
        }
        return .send
    }

    private static func looksLikeURL(_ text: String) -> Bool {
        text.contains("://") || text.lowercased().hasPrefix("www.")
    }

    private static func looksLikeEmail(_ text: String) -> Bool {
        guard !text.contains(where: { $0.isWhitespace }) else { return false }
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty else { return false }
        let domain = parts[1]
        guard domain.contains("."),
              let dotIndex = domain.lastIndex(of: "."),
              dotIndex > domain.startIndex,
              dotIndex < domain.index(before: domain.endIndex) else {
            return false
        }
        return true
    }

    private static func looksLikeCode(_ text: String) -> Bool {
        if text.contains("`") {
            return true
        }
        let total = max(1, text.count)
        let codeCharacters = text.filter { $0 == "{" || $0 == "}" || $0 == ";" }
        if !codeCharacters.isEmpty,
           Double(codeCharacters.count) / Double(total) >= 0.05 {
            return true
        }
        return false
    }
}
