import Foundation

public enum CorrectionSkipFilter {
    private static let trailingPunctuation: Set<Character> = [".", "?", "!", "~", "。"]

    private static let jamoSet: Set<Character> = [
        "ㅋ", "ㅎ", "ㅠ", "ㅜ", "ㅇ", "ㄱ", "ㅅ", "ㄷ", "ㅈ", "ㅂ", "ㄴ", "ㅁ"
    ]

    private static let trivialAcknowledgements: Set<String> = [
        "응", "네", "예", "넵", "넹", "어", "웅", "음", "헉", "앗",
        "헐", "와", "굿", "오키", "감사", "고마워", "알겠어", "좋아", "안녕", "수고"
    ]

    public static func shouldSkip(_ text: String) -> Bool {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = trimmed.last, trailingPunctuation.contains(last) {
            trimmed.removeLast()
        }
        trimmed = trimmed.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.isEmpty {
            return true
        }

        let effectiveCharacters = trimmed.filter { character in
            if character.isWhitespace { return false }
            if character.isPunctuation || character.isSymbol { return false }
            return true
        }

        if !effectiveCharacters.isEmpty,
           effectiveCharacters.allSatisfy({ jamoSet.contains($0) }) {
            return true
        }

        let hasHangulSyllable = trimmed.contains { character in
            character.unicodeScalars.contains { scalar in
                scalar.value >= 0xAC00 && scalar.value <= 0xD7A3
            }
        }
        let hasASCIILetter = trimmed.contains { character in
            character.unicodeScalars.contains { scalar in
                (scalar.value >= 0x41 && scalar.value <= 0x5A)
                    || (scalar.value >= 0x61 && scalar.value <= 0x7A)
            }
        }
        if !hasHangulSyllable && !hasASCIILetter {
            return true
        }

        if trivialAcknowledgements.contains(trimmed) {
            return true
        }

        return false
    }
}
