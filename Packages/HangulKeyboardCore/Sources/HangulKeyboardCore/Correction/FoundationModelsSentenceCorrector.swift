#if canImport(FoundationModels)
import Foundation
import FoundationModels

@available(iOS 26.0, macOS 26.0, *)
public final class FoundationModelsSentenceCorrector: SentenceCorrector, TextTransforming {
    public init() {}

    public var availability: CorrectorAvailability {
        switch SystemLanguageModel.default.availability {
        case .available:
            return .available
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible:
                return .deviceNotEligible
            case .appleIntelligenceNotEnabled:
                return .appleIntelligenceNotEnabled
            case .modelNotReady:
                return .modelNotReady
            @unknown default:
                return .unavailable(String(describing: reason))
            }
        @unknown default:
            return .unavailable("알 수 없는 교정 모델 상태입니다.")
        }
    }

    public func correct(_ sentence: String) async throws -> String {
        try await correct(sentence, manual: false, hints: .none)
    }

    public func correct(
        _ sentence: String,
        manual: Bool,
        hints: CorrectionHints
    ) async throws -> String {
        let currentAvailability = availability
        guard currentAvailability == .available else {
            let reason: String
            if case .unavailable(let message) = currentAvailability {
                reason = message
            } else {
                reason = Self.message(for: currentAvailability)
            }
            throw CorrectionError.unavailable(reason)
        }

        let trimmedSentence = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSentence.isEmpty else {
            return sentence
        }

        let instructions = CorrectionPromptBuilder.systemPrompt(hints)
        let session = LanguageModelSession(instructions: instructions)
        let options = GenerationOptions(temperature: 0)
        let prompt = CorrectionPromptBuilder.userPrompt(trimmedSentence, hints: hints)
        let response = try await session.respond(to: prompt, options: options)
        var output = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
        if !hints.recentSentences.isEmpty {
            output = CorrectionPromptBuilder.stripEchoedContext(from: output)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        guard Self.isValid(original: trimmedSentence, corrected: output) else {
            return sentence
        }
        return output
    }

    public func transform(_ request: TextTransformRequest) async throws -> String {
        let currentAvailability = availability
        guard currentAvailability == .available else {
            let reason: String
            if case .unavailable(let message) = currentAvailability {
                reason = message
            } else {
                reason = Self.message(for: currentAvailability)
            }
            throw CorrectionError.unavailable(reason)
        }

        let capped = TextTransformPromptBuilder.cappedInput(request.text)
        guard !capped.isEmpty else {
            throw CorrectionError.emptyInput
        }

        let instructions = TextTransformPromptBuilder.systemPrompt(for: request)
        let session = LanguageModelSession(instructions: instructions)
        let options = GenerationOptions(temperature: 0)
        let prompt = TextTransformPromptBuilder.userPrompt(for: request)
        let response = try await session.respond(to: prompt, options: options)
        let cleaned = TextTransformPromptBuilder.cleanOutput(
            response.content,
            original: capped
        )
        guard TextTransformPromptBuilder.isAcceptableOutput(cleaned) else {
            throw CorrectionError.invalidResponse("변환 결과를 받지 못했어요")
        }
        return cleaned
    }

    private static func isValid(original: String, corrected: String) -> Bool {
        guard !corrected.isEmpty else { return false }

        let originalLength = original.count
        let correctedLength = corrected.count
        let drift = abs(correctedLength - originalLength)
        let denominator = max(originalLength, 1)
        guard Double(drift) / Double(denominator) <= 0.30 else { return false }

        if !original.contains(where: { $0.isNewline }),
           corrected.contains(where: { $0.isNewline }) {
            return false
        }

        return true
    }

    private static func message(for availability: CorrectorAvailability) -> String {
        switch availability {
        case .available:
            return ""
        case .deviceNotEligible:
            return "이 기기는 교정 기능을 지원하지 않습니다."
        case .appleIntelligenceNotEnabled:
            return "Apple Intelligence가 활성화되어 있지 않습니다."
        case .modelNotReady:
            return "언어 모델을 준비 중입니다."
        case .unsupportedOS:
            return "지원되지 않는 OS 버전입니다."
        case .unavailable(let reason):
            return reason
        }
    }
}
#endif
