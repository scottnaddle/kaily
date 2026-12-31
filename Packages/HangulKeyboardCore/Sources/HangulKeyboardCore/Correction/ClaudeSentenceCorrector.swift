import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public typealias ClaudeTransport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

public final class ClaudeSentenceCorrector: SentenceCorrector, TextTransforming, Sendable {
    public static let defaultModel = "claude-haiku-5-5"
    public static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    private static let missingKeyMessage = "Claude API 키가 설정되지 않았습니다."

    static let instructions = CorrectionPromptBuilder.baseInstructions

    private static let defaultTransport: ClaudeTransport = { request in
        try await URLSession.shared.data(for: request)
    }

    private let apiKey: String?
    public let model: String
    private let transport: ClaudeTransport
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
    ///     Info.plist ANTHROPIC_API_KEY.
    ///   - model: Explicit model. When nil, the bundled Info.plist ANTHROPIC_MODEL is used,
    ///     falling back to defaultModel.
    public init(
        apiKey: String? = nil,
        model: String? = nil,
        bundle: Bundle = .main,
        transport: ClaudeTransport? = nil,
        timeout: TimeInterval = 5,
        keyStore: (any APIKeyStoring)? = nil
    ) {
        if let apiKey {
            self.apiKey = Self.normalizedAPIKey(apiKey)
        } else {
            self.apiKey = APIKeyResolver.resolveKey(
                for: .claude,
                keyStore: keyStore ?? KeychainAPIKeyStore(),
                bundle: bundle
            )?.key
        }
        if let model {
            self.model = Self.normalizedModel(model)
        } else {
            let bundledModel = bundle.object(forInfoDictionaryKey: "ANTHROPIC_MODEL") as? String
            self.model = Self.normalizedModel(bundledModel)
        }
        self.transport = transport ?? Self.defaultTransport
        self.timeout = timeout
    }

    public static func configuredAPIKey(in bundle: Bundle = .main) -> String? {
        APIKeyResolver.bundledKey(for: .claude, bundle: bundle)
    }

    public static func isConfigured(
        in bundle: Bundle = .main,
        keyStore: any APIKeyStoring = KeychainAPIKeyStore()
    ) -> Bool {
        APIKeyResolver.resolveKey(for: .claude, keyStore: keyStore, bundle: bundle) != nil
    }

    public static func normalizedAPIKey(_ raw: String?) -> String? {
        normalizedAPIKeyValue(raw)
    }

    public static func normalizedModel(_ raw: String?) -> String {
        guard let raw else { return defaultModel }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix("\""),
              !trimmed.hasPrefix("$") else {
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

        let system: MessagesRequest.SystemContent
        if hints.isEmpty {
            system = .text(Self.instructions)
        } else {
            system = .blocks([
                MessagesRequest.SystemTextBlock(
                    type: "text",
                    text: CorrectionPromptBuilder.baseInstructions,
                    cacheControl: .init(type: "ephemeral")
                ),
                MessagesRequest.SystemTextBlock(
                    type: "text",
                    text: CorrectionPromptBuilder.contextInstructions(hints: hints),
                    cacheControl: .init(type: "ephemeral")
                )
            ])
        }

        let rawText = try await send(
            apiKey: apiKey,
            system: system,
            userPrompt: CorrectionPromptBuilder.userPrompt(trimmedSentence, hints: hints),
            maxTokens: 1024
        )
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
        let rawText = try await send(
            apiKey: apiKey,
            system: .text(TextTransformPromptBuilder.systemPrompt(for: request)),
            userPrompt: TextTransformPromptBuilder.userPrompt(for: request),
            maxTokens: TextTransformPromptBuilder.maxOutputTokens(for: request)
        )
        let cleaned = TextTransformPromptBuilder.cleanOutput(rawText, original: capped)
        guard TextTransformPromptBuilder.isAcceptableOutput(cleaned) else {
            throw CorrectionError.invalidResponse("변환 결과를 받지 못했어요")
        }
        return cleaned
    }

    private func send(
        apiKey: String,
        system: MessagesRequest.SystemContent,
        userPrompt: String,
        maxTokens: Int
    ) async throws -> String {
        let requestBody = MessagesRequest(
            model: model,
            maxTokens: maxTokens,
            system: system,
            messages: [
                .init(role: "user", content: userPrompt)
            ],
            thinking: .init(type: "disabled")
        )

        let encodedBody: Data
        do {
            encodedBody = try JSONEncoder().encode(requestBody)
        } catch {
            throw CorrectionError.generationFailed("Claude 요청을 생성할 수 없습니다.")
        }

        var request = URLRequest(url: Self.endpoint, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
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
            throw CorrectionError.generationFailed("Claude HTTP 응답을 확인할 수 없습니다.")
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let apiMessage = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error?.message
            let detail = apiMessage.map { ": \($0)" } ?? ""
            throw CorrectionError.generationFailed(
                "Claude 교정 요청에 실패했습니다. (HTTP \(httpResponse.statusCode)\(detail))"
            )
        }

        let decoded: MessagesResponse
        do {
            decoded = try JSONDecoder().decode(MessagesResponse.self, from: data)
        } catch {
            throw CorrectionError.generationFailed("Claude 응답을 해석할 수 없습니다.")
        }

        return (decoded.content ?? [])
            .filter { $0.type == "text" }
            .compactMap { $0.text }
            .joined()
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

private struct MessagesRequest: Encodable {
    struct Message: Encodable {
        let role: String
        let content: String
    }

    struct Thinking: Encodable {
        let type: String
    }

    struct CacheControl: Encodable {
        let type: String
    }

    struct SystemTextBlock: Encodable {
        let type: String
        let text: String
        let cacheControl: CacheControl

        enum CodingKeys: String, CodingKey {
            case type
            case text
            case cacheControl = "cache_control"
        }
    }

    enum SystemContent: Encodable {
        case text(String)
        case blocks([SystemTextBlock])

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .text(let value):
                try container.encode(value)
            case .blocks(let blocks):
                try container.encode(blocks)
            }
        }
    }

    let model: String
    let maxTokens: Int
    let system: SystemContent
    let messages: [Message]
    let thinking: Thinking

    enum CodingKeys: String, CodingKey {
        case model
        case maxTokens = "max_tokens"
        case system
        case messages
        case thinking
    }
}

private struct APIErrorResponse: Decodable {
    struct APIError: Decodable {
        let message: String?
    }

    let error: APIError?
}

private struct MessagesResponse: Decodable {
    struct ContentBlock: Decodable {
        let type: String?
        let text: String?
    }

    let content: [ContentBlock]?
}
