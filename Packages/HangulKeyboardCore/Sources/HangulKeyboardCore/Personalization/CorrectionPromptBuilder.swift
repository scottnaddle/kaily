import Foundation

public enum CorrectionPromptBuilder {
    public static let maxRecentSentences = 3
    public static let maxContextCharacters = 240
    public static let maxProtectedWords = 40
    public static let maxProtectedWordCharacters = 30
    public static let maxProfileCharacters = 360

    public static let baseInstructions = """
    당신은 한국어 맞춤법, 띄어쓰기, 문맥 교정기입니다.
    다음 규칙을 반드시 지키세요.
    1. 한국어 맞춤법, 띄어쓰기, 표준 표기(예: 그런것 같어 → 그런 것 같아)를 교정합니다.
    2. 앞뒤 문맥을 보고 문맥상 어색한 오타(두벌식 키보드 인접 키 오타나 발음 유사 오타로 다른 단어가 된 경우, 예: 나이 들었는데도 내력이 있어 → 나이 들었는데도 매력이 있어)를 자연스러운 단어로 고칩니다.
    3. 문장이 여러 개 있으면 모든 문장을 맥락에 맞게 함께 교정합니다.
    4. 원래 의도, 반말/존댓말, 문장부호, 이모지는 그대로 유지합니다.
    5. 교정된 텍스트만 출력합니다. 따옴표, 설명, 머리말, 불필요한 줄바꿈을 붙이지 않습니다.
    """

    public static let contextRules = """
    6. [이전 대화]는 참고용 읽기 전용 맥락입니다. 이전 문장을 출력하거나 고치지 말고, [교정 대상]만 교정해 출력합니다.
    7. 이전 대화의 말투와 주제를 참고해 모호한 단어의 오타를 판단합니다.
    8. [보호 단어]에 있는 표현은 사용자가 일부러 쓰는 말이므로 바꾸지 않습니다.
    9. 말투 설정에 따라 반말/존댓말을 바꾸지 않습니다.
    """

    private static let promptPrefix = "다음 한국어 텍스트를 문맥에 맞게 교정해 주세요:"

    public static func sanitizeContextText(_ raw: String) -> String {
        var result = ""
        for scalar in raw.unicodeScalars {
            if scalar == "\n" || scalar == "\r" || scalar.value == 0x2028 || scalar.value == 0x2029 {
                result.append(" ")
            } else if scalar.value == 0x5B || scalar.value == 0x5D {
                continue
            } else if scalar.properties.generalCategory == .control {
                continue
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func normalizeSentences(_ sentences: [String]) -> [String] {
        var normalized: [String] = []
        for raw in sentences {
            let sanitized = sanitizeContextText(raw)
            if !sanitized.isEmpty {
                normalized.append(sanitized)
            }
        }

        if normalized.count > maxRecentSentences {
            normalized = Array(normalized.suffix(maxRecentSentences))
        }

        while normalized.count > 1 {
            let total = normalized.reduce(0) { $0 + $1.count }
            if total <= maxContextCharacters {
                break
            }
            normalized.removeFirst()
        }

        if let last = normalized.last, last.count > maxContextCharacters {
            normalized[normalized.count - 1] = String(last.suffix(maxContextCharacters))
        }
        return normalized
    }

    public static func normalizeProtectedWords(_ words: [String]) -> [String] {
        var normalized: [String] = []
        for raw in words {
            let sanitized = sanitizeContextText(raw)
            guard !sanitized.isEmpty else { continue }
            let capped = sanitized.count > maxProtectedWordCharacters
                ? String(sanitized.prefix(maxProtectedWordCharacters))
                : sanitized
            if !capped.isEmpty {
                normalized.append(capped)
            }
            if normalized.count >= maxProtectedWords {
                break
            }
        }

        while !normalized.isEmpty {
            let total = normalized.reduce(0) { $0 + $1.count }
            if total <= maxProfileCharacters {
                break
            }
            normalized.removeLast()
        }
        return normalized
    }

    public static func toneLine(_ tone: TonePreference) -> String {
        switch tone {
        case .auto:
            return "말투 설정: 자동. 교정 대상과 이전 대화의 말투를 그대로 유지합니다."
        case .casual:
            return "말투 설정: 반말 유지. 존댓말로 바꾸지 않습니다."
        case .polite:
            return "말투 설정: 존댓말 유지. 반말로 바꾸지 않습니다."
        }
    }

    public static func profileBlock(protectedWords: [String]) -> String {
        guard !protectedWords.isEmpty else { return "" }
        return "[보호 단어]\n" + protectedWords.joined(separator: "\n")
    }

    public static func contextInstructions(hints: CorrectionHints) -> String {
        var parts = [contextRules, toneLine(hints.tone)]
        if !hints.protectedWords.isEmpty {
            parts.append("[보호 단어]\n" + hints.protectedWords.joined(separator: "\n"))
        }
        return parts.joined(separator: "\n")
    }

    public static func systemPrompt(_ hints: CorrectionHints) -> String {
        if hints.isEmpty {
            return baseInstructions
        }
        return baseInstructions + "\n" + contextInstructions(hints: hints)
    }

    public static func userPrompt(_ sentence: String, hints: CorrectionHints) -> String {
        let base = "\(promptPrefix)\n\(sentence)"
        if hints.recentSentences.isEmpty {
            return base
        }
        return "[이전 대화]\n"
            + hints.recentSentences.joined(separator: "\n")
            + "\n\n[교정 대상]\n"
            + base
    }

    public static func stripEchoedContext(from output: String) -> String {
        let marker = "[교정 대상]"
        guard let range = output.range(of: marker) else {
            return output
        }
        var text = String(output[range.upperBound...])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = promptPrefix
        if text.hasPrefix(prefix) {
            text.removeFirst(prefix.count)
            if text.hasPrefix("\n") {
                text.removeFirst()
            }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }
}
