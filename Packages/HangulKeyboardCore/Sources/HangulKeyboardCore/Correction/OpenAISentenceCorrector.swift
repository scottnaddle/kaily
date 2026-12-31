import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public typealias OpenAITransport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

public final class OpenAISentenceCorrector: SentenceCorrector, TextTransforming, Sendable {
    public static let defaultModel = "gpt-6-luna"
    public static let endpoint = URL(string: "https://api.openai.com/v1/chat/completions")!
    private static let missingKeyMessage = "OpenAI API 키가 설정되지 않았습니다."

    static let instructions = CorrectionPromptBuilder.baseInstructions

    private static let defaultTransport: OpenAITransport = { request in
        try await URLSession.shared.data(for: request)
    }

    private let apiKey: String?
    public let model: String
    private let transport: OpenAITransport
    private let timeout: TimeInterval

    public var hasAPIKey: Bool {
        apiKey != nil
    }

    public var availability: CorrectorAvailability {
        if apiKey != nil {
            return .available
        }
        return .unavailable(Self.missingKeyMessage)
    }

    /// - Parameters:
    ///   - apiKey: Explicit key. When non-nil it is used as-is (after normalization).
    ///     When nil, the user's saved key (keyStore) is checked first, then the bundled
    ///     Info.plist OPENAI_API_KEY.
    ///   - model: Explicit model. When nil, the bundled Info.plist OPENAI_MODEL is used,
    ///     falling back to defaultModel.
    public init(
        apiKey: String? = nil,
        model: String? = nil,
        bundle: Bundle = .main,
        transport: OpenAITransport? = nil,
        timeout: TimeInterval = 5,
        keyStore: (any APIKeyStoring)? = nil
    ) {
        if let apiKey {
            self.apiKey = Self.normalizedAPIKey(apiKey)
        } else {
            self.apiKey = APIKeyResolver.resolveKey(
                for: .openai,
                keyStore: keyStore ?? KeychainAPIKeyStore(),
                bundle: bundle
            )?.key
        }
        if let model {
            self.model = Self.normalizedModel(model)
        } else {
            let bundledModel = bundle.object(forInfoDictionaryKey: "OPENAI_MODEL") as? String
            self.model = Self.normalizedModel(bundledModel)
        }
        self.transport = transport ?? Self.defaultTransport
        self.timeout = timeout
    }

    public static func configuredAPIKey(in bundle: Bundle = .main) -> String? {
        APIKeyResolver.bundledKey(for: .openai, bundle: bundle)
    }

    public static func isConfigured(
        in bundle: Bundle = .main,
        keyStore: any APIKeyStoring = KeychainAPIKeyStore()
    ) -> Bool {
        APIKeyResolver.resolveKey(for: .openai, keyStore: keyStore, bundle: bundle) != nil
    }

    public static func normalizedAPIKey(_ raw: String?) -> String? {
        normalizedAPIKeyValue(raw)
    }

    public static func normalizedModel(_ raw: String?) -> String {
        guard let raw else { return defaultModel }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix("\""),
              !trimmed.hasPrefix("$"),
              trimmed.lowercased() != "gpt-4.1-nano" else {
            return defaultModel
        }
        return trimmed
    }

    public func correct(_ sentence: String) async throws -> String {
        try await correct(sentence, manual: false, hints: .none)
    }

    public func correct(
        _ sentence: String,
        manual: Bool,
        hints: CorrectionHints
    ) async throws -> String {
        guard let apiKey else {
            throw CorrectionError.unavailable(Self.missingKeyMessage)
        }

        let trimmedSentence = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSentence.isEmpty else {
            return sentence
        }

        let lowerModel = model.lowercased()
        let reasoningEffort: String?
        let temperature: Double?
        if lowerModel.hasPrefix("gpt-6-astra") || lowerModel.hasPrefix("gpt-6.1-sol") {
            reasoningEffort = "low"
            temperature = nil
        } else if lowerModel.hasPrefix("gpt-6") {
            reasoningEffort = "none"
            temperature = 0
        } else {
            reasoningEffort = nil
            temperature = 0
        }

        let requestBody = ChatCompletionRequest(
            model: model,
            temperature: temperature,
            reasoningEffort: reasoningEffort,
            messages: [
                .init(role: "system", content: CorrectionPromptBuilder.systemPrompt(hints)),
                .init(role: "user", content: CorrectionPromptBuilder.userPrompt(trimmedSentence, hints: hints))
            ]
        )

        let encodedBody: Data
        do {
            encodedBody = try JSONEncoder().encode(requestBody)
        } catch {
            throw CorrectionError.generationFailed("OpenAI 요청을 생성할 수 없습니다.")
        }

        let rawText = try await send(encodedBody: encodedBody, apiKey: apiKey)
        let cleaned = Self.clean(rawText, original: trimmedSentence, hints: hints)

        guard Self.isValid(original: trimmedSentence, corrected: cleaned) else {
            return sentence
        }
        return cleaned
    }

    public func transform(_ request: TextTransformRequest) async throws -> String {
        guard let apiKey else {
            throw CorrectionError.unavailable(Self.missingKeyMessage)
        }
        let capped = TextTransformPromptBuilder.cappedInput(request.text)
        guard !capped.isEmpty else {
            throw CorrectionError.emptyInput
        }

        let lowerModel = model.lowercased()
        let reasoningEffort: String?
        let temperature: Double?
        if lowerModel.hasPrefix("gpt-6-astra") || lowerModel.hasPrefix("gpt-6.1-sol") {
            reasoningEffort = "low"
            temperature = nil
        } else if lowerModel.hasPrefix("gpt-6") {
            reasoningEffort = "none"
            temperature = 0
        } else {
            reasoningEffort = nil
            temperature = 0
        }

        let requestBody = TransformChatCompletionRequest(
            model: model,
            temperature: temperature,
            reasoningEffort: reasoningEffort,
            messages: [
                .init(role: "system", content: TextTransformPromptBuilder.systemPrompt(for: request)),
                .init(role: "user", content: TextTransformPromptBuilder.userPrompt(for: request))
            ]
        )

        let encodedBody: Data
        do {
            encodedBody = try JSONEncoder().encode(requestBody)
        } catch {
            throw CorrectionError.generationFailed("OpenAI 요청을 생성할 수 없습니다.")
        }

        let rawText = try await send(encodedBody: encodedBody, apiKey: apiKey)
        let cleaned = TextTransformPromptBuilder.cleanOutput(rawText, original: capped)
        guard TextTransformPromptBuilder.isAcceptableOutput(cleaned) else {
            throw CorrectionError.invalidResponse("변환 결과를 받지 못했어요")
        }
        return cleaned
    }

    private func send(encodedBody: Data, apiKey: String) async throws -> String {
        var request = URLRequest(url: Self.endpoint, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = encodedBody

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport(request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw CorrectionError.generationFailed("네트워크 오류로 교정에 실패했습니다.")
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw CorrectionError.generationFailed("OpenAI HTTP 응답을 확인할 수 없습니다.")
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let apiMessage = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error?.message
            let detail = apiMessage.map { ": \($0)" } ?? ""
            throw CorrectionError.generationFailed(
                "OpenAI 교정 요청에 실패했습니다. (HTTP \(httpResponse.statusCode)\(detail))"
            )
        }

        let decoded: ChatCompletionResponse
        do {
            decoded = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
        } catch {
            throw CorrectionError.generationFailed("OpenAI 응답을 해석할 수 없습니다.")
        }

        return decoded.choices?.first?.message?.content ?? ""
    }

    static func clean(_ raw: String, original: String, hints: CorrectionHints = .none) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        text = stripCodeFences(from: text)
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !hints.recentSentences.isEmpty {
            text = CorrectionPromptBuilder.stripEchoedContext(from: text)
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        text = stripSurroundingQuotes(from: text, original: original)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripCodeFences(from text: String) -> String {
        var result = text
        let fence = "```"
        guard result.hasPrefix(fence), result.hasSuffix(fence), result.count >= 6 else {
            return result
        }
        result.removeFirst(3)
        result.removeLast(3)

        if let newlineIndex = result.firstIndex(of: "\n") {
            let firstLine = result[result.startIndex..<newlineIndex]
                .trimmingCharacters(in: .whitespaces)
            if !firstLine.isEmpty,
               firstLine.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" || $0 == "+" || $0 == "#" || $0 == ".") }) {
                result.removeSubrange(result.startIndex...newlineIndex)
            }
        }

        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripSurroundingQuotes(from text: String, original: String) -> String {
        let quotePairs: [(String, String)] = [
            ("\"", "\""),
            ("'", "'"),
            ("\u{201C}", "\u{201D}"),
            ("\u{2018}", "\u{2019}"),
            ("「", "」")
        ]

        for (open, close) in quotePairs where isWrapped(text, open: open, close: close) {
            if !isWrapped(original, open: open, close: close) {
                return String(text.dropFirst().dropLast())
            }
        }
        return text
    }

    private static func isWrapped(_ text: String, open: String, close: String) -> Bool {
        text.hasPrefix(open) && text.hasSuffix(close) && text.count >= 2
    }

    static func isValid(original: String, corrected: String) -> Bool {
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
}

private struct ChatCompletionRequest: Encodable {
    struct Message: Encodable {
        let role: String
        let content: String
    }

    enum CodingKeys: String, CodingKey {
        case model
        case temperature
        case reasoningEffort = "reasoning_effort"
        case messages
    }

    let model: String
    let temperature: Double?
    let reasoningEffort: String?
    let messages: [Message]
}

private struct TransformChatCompletionRequest: Encodable {
    struct Message: Encodable {
        let role: String
        let content: String
    }

    enum CodingKeys: String, CodingKey {
        case model
        case temperature
        case reasoningEffort = "reasoning_effort"
        case messages
    }

    let model: String
    let temperature: Double?
    let reasoningEffort: String?
    let messages: [Message]
}

private struct APIErrorResponse: Decodable {
    struct APIError: Decodable {
        let message: String?
    }

    let error: APIError?
}

private struct ChatCompletionResponse: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable {
            let content: String?
        }

        let message: Message?
    }

    let choices: [Choice]?
}
