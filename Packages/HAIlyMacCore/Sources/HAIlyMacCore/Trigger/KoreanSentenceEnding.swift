import Foundation

public enum SentenceEndingKind: Equatable, Sendable {
    case formal
    case polite
    case declarative
    case casualPast
    case question
    case lexicon
}

public enum SentenceEndingRejection: Equatable, Sendable {
    case notHangul
    case tooShort
    case nounBlocklist
    case connective
    case noEnding
}

public enum SentenceEndingVerdict: Equatable, Sendable {
    case ending(SentenceEndingKind)
    case none(SentenceEndingRejection)
}

public enum KoreanSentenceEnding {
    private static let trailingCharacters: Set<Character> = [
        "~", "!", "?", ".", "ㅋ", "ㅎ", "ㅠ", "ㅜ", "^"
    ]

    private static let nounBlocklist: Set<String> = [
        "필요", "중요", "주요", "수요", "개요", "강요", "동요", "소요", "요요", "민요",
        "바다", "캐나다", "혼다", "판다", "사이다", "아이다", "그리고", "그래서",
        "그러나", "하지만", "그런데", "또는", "그러니까", "왜냐하면"
    ]

    private static let politePreceding: Set<Character> = [
        "어", "아", "여", "해", "와", "워", "봐", "줘", "서", "에", "예", "세", "네",
        "까", "래", "대", "군", "데", "든", "지", "나", "가", "게", "걸", "고", "라",
        "니", "려"
    ]

    private static let declarativePreceding: Set<String> = [
        "겠", "는", "한", "된", "있", "없", "같", "싶", "좋", "싫", "많", "이", "렸", "웠"
    ]

    private static let casualEndings: Set<Character> = ["어", "지", "네", "냐", "니", "나"]

    private static let lexicon: Set<String> = [
        "그래", "맞아", "알았어", "몰라", "고마워", "미안해", "사랑해", "괜찮아",
        "좋아", "싫어", "됐어", "아니야", "그렇지"
    ]

    private static let connectiveSuffixes: [String] = [
        "는데", "지만", "해서", "하면", "다가", "다는", "다고", "라고", "면서",
        "려고", "도록", "거나", "든지", "아서", "어서", "와서", "워서", "여서"
    ]

    public static func evaluate(_ textBeforeCaret: String) -> SentenceEndingVerdict {
        guard var word = lastWord(in: textBeforeCaret) else {
            return .none(.notHangul)
        }
        while let last = word.last, trailingCharacters.contains(last) {
            word.removeLast()
        }
        guard !word.isEmpty else {
            return .none(.notHangul)
        }
        guard word.allSatisfy({ Self.isHangulSyllable($0) }) else {
            return .none(.notHangul)
        }
        guard word.count >= 2 else {
            return .none(.tooShort)
        }
        if nounBlocklist.contains(word) {
            return .none(.nounBlocklist)
        }
        if isConnective(word) {
            return .none(.connective)
        }

        if let kind = classify(word) {
            return .ending(kind)
        }
        return .none(.noEnding)
    }

    private static func lastWord(in text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.split(whereSeparator: { $0.isWhitespace }).last else {
            return nil
        }
        return String(last)
    }

    private static func classify(_ word: String) -> SentenceEndingKind? {
        let characters = Array(word)
        guard let last = characters.last else { return nil }
        let previous = characters.count >= 2 ? characters[characters.count - 2] : nil

        if isFormalEnding(word) {
            return .formal
        }
        if last == "죠" {
            return .polite
        }
        if last == "요", let previous, politePreceding.contains(previous) {
            return .polite
        }
        if last == "까", let previous, finalConsonant(of: previous) == .rieul {
            return .question
        }
        if last == "다", let previous, isDeclarative(word: word, previous: previous) {
            return .declarative
        }
        if casualEndings.contains(last),
           let previous,
           finalConsonant(of: previous) == .ssangSiot || previous == "겠" {
            return .casualPast
        }
        if lexicon.contains(word) {
            return .lexicon
        }
        return nil
    }

    private static func isFormalEnding(_ word: String) -> Bool {
        if word.hasSuffix("습니다") || word.hasSuffix("습니까") {
            return true
        }
        if word.hasSuffix("니다") || word.hasSuffix("니까") {
            let characters = Array(word)
            guard characters.count >= 3 else { return false }
            let stemLast = characters[characters.count - 3]
            return finalConsonant(of: stemLast) == .bieup
        }
        return false
    }

    private static func isDeclarative(word: String, previous: Character) -> Bool {
        if finalConsonant(of: previous) == .ssangSiot {
            return true
        }
        if declarativePreceding.contains(String(previous)) {
            return true
        }
        if finalConsonant(of: previous) == .nieun,
           word.count >= 2,
           !nounBlocklist.contains(word) {
            return true
        }
        return false
    }

    private static func isConnective(_ word: String) -> Bool {
        for suffix in connectiveSuffixes where word.hasSuffix(suffix) {
            return true
        }
        if word.hasSuffix("니까") {
            if word.hasSuffix("습니다") || word.hasSuffix("습니까") {
                return false
            }
            let characters = Array(word)
            if characters.count >= 3 {
                let stemLast = characters[characters.count - 3]
                return finalConsonant(of: stemLast) != .bieup
            }
            return true
        }
        return false
    }

    private enum FinalConsonant {
        case none
        case nieun
        case rieul
        case bieup
        case ssangSiot
        case other
    }

    private static func finalConsonant(of character: Character) -> FinalConsonant {
        guard character.unicodeScalars.count == 1,
              let scalar = character.unicodeScalars.first,
              isHangulSyllable(character) else {
            return .other
        }
        let index = Int(scalar.value - 0xAC00)
        switch index % 28 {
        case 0:
            return .none
        case 4:
            return .nieun
        case 8:
            return .rieul
        case 17:
            return .bieup
        case 20:
            return .ssangSiot
        default:
            return .other
        }
    }

    private static func isHangulSyllable(_ character: Character) -> Bool {
        guard character.unicodeScalars.count == 1,
              let scalar = character.unicodeScalars.first else {
            return false
        }
        return scalar.value >= 0xAC00 && scalar.value <= 0xD7A3
    }
}
