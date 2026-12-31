import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public typealias GeminiTransport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

public final class GeminiSentenceCorrector: SentenceCorrector, TextTransforming, Sendable {
    public static let defaultModel = "gemini-3.5-flash-lite"
    private static let missingKeyMessage = "Gemini API 키가 설정되지 않았습니다."

    private static let instructions = CorrectionPromptBuilder.baseInstructions

    private static let defaultTransport: GeminiTransport = { request in
        try await URLSession.shared.data(for: request)
    }

    private let apiKey: String?
    public let model: String
    private let transport: GeminiTransport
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
    ///   - apiKey: Explicit key. When non-nil it is used as-is (after normalization) and no
    ///     other source is consulted. When nil, the user's saved key (`keyStore`) is checked
    ///     first, then the bundled Info.plist `GEMINI_API_KEY`.
    ///   - keyStore: Store holding user-provided keys. Defaults to `KeychainAPIKeyStore()`.
    public init(
        apiKey: String? = nil,
        model: String? = nil,
        bundle: Bundle = .main,
        transport: GeminiTransport? = nil,
        timeout: TimeInterval = 5,
        keyStore: (any APIKeyStoring)? = nil
    ) {
        if let apiKey {
            self.apiKey = Self.normalizedAPIKey(apiKey)
        } else {
            self.apiKey = APIKeyResolver.resolveKey(
                for: .gemini,
                keyStore: keyStore ?? KeychainAPIKeyStore(),
                bundle: bundle
            )?.key
        }
        if let model {
            self.model = Self.normalizedModel(model)
        } else {
            let bundledModel = bundle.object(forInfoDictionaryKey: "GEMINI_MODEL") as? String
            self.model = Self.normalizedModel(bundledModel)
        }
        self.transport = transport ?? Self.defaultTransport
        self.timeout = timeout
    }

    public static func configuredAPIKey(in bundle: Bundle = .main) -> String? {
        normalizedAPIKey(bundle.object(forInfoDictionaryKey: "GEMINI_API_KEY") as? String)
    }

    public static func isConfigured(in bundle: Bundle = .main) -> Bool {
        configuredAPIKey(in: bundle) != nil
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

        let rawText = try await send(
            apiKey: apiKey,
            systemPrompt: CorrectionPromptBuilder.systemPrompt(hints),
            userPrompt: CorrectionPromptBuilder.userPrompt(trimmedSentence, hints: hints),
            maxOutputTokens: nil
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
            systemPrompt: TextTransformPromptBuilder.systemPrompt(for: request),
            userPrompt: TextTransformPromptBuilder.userPrompt(for: request),
            maxOutputTokens: TextTransformPromptBuilder.maxOutputTokens(for: request)
        )
        let cleaned = TextTransformPromptBuilder.cleanOutput(rawText, original: capped)
        guard TextTransformPromptBuilder.isAcceptableOutput(cleaned) else {
            throw CorrectionError.invalidResponse("변환 결과를 받지 못했어요")
        }
        return cleaned
    }

    private func send(
        apiKey: String,
        systemPrompt: String,
        userPrompt: String,
        maxOutputTokens: Int?
    ) async throws -> String {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "generativelanguage.googleapis.com"
        components.path = "/v1beta/models/\(model):generateContent"
        components.queryItems = [URLQueryItem(name: "key", value: apiKey)]

        guard let url = components.url else {
            throw CorrectionError.generationFailed("Gemini 요청 URL을 생성할 수 없습니다.")
        }

        let requestBody = GenerateContentRequest(
            systemInstruction: GenerateContentRequest.SystemInstruction(
                parts: [.init(text: systemPrompt)]
            ),
            contents: [
                GenerateContentRequest.Content(
                    role: "user",
                    parts: [.init(text: userPrompt)]
                )
            ],
            generationConfig: GenerateContentRequest.GenerationConfig(
                temperature: 0,
                thinkingConfig: .init(thinkingLevel: "minimal"),
                maxOutputTokens: maxOutputTokens
            )
        )

        let encodedBody: Data
        do {
            encodedBody = try JSONEncoder().encode(requestBody)
        } catch {
            throw CorrectionError.generationFailed("Gemini 요청을 생성할 수 없습니다.")
        }

        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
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
            throw CorrectionError.generationFailed("Gemini HTTP 응답을 확인할 수 없습니다.")
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw CorrectionError.generationFailed(
                "Gemini 교정 요청에 실패했습니다. (HTTP \(httpResponse.statusCode))"
            )
        }

        let decoded: ResponseBody
        do {
            decoded = try JSONDecoder().decode(ResponseBody.self, from: data)
        } catch {
            throw CorrectionError.generationFailed("Gemini 응답을 해석할 수 없습니다.")
        }

        return decoded.candidates?.first?.content?.parts?.compactMap({ $0.text }).joined() ?? ""
    }

    private static func clean(_ raw: String, original: String, hints: CorrectionHints = .none) -> String {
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
        guard result.hasPrefix("```"), result.hasSuffix("```"), result.count >= 6 else {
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
}

private struct GenerateContentRequest: Encodable {
    struct SystemInstruction: Encodable {
        struct Part: Encodable {
            let text: String
        }

        let parts: [Part]
    }

    struct Content: Encodable {
        struct Part: Encodable {
            let text: String
        }

        let role: String
        let parts: [Part]
    }

    struct GenerationConfig: Encodable {
        struct ThinkingConfig: Encodable {
            let thinkingLevel: String
        }

        let temperature: Double
        let thinkingConfig: ThinkingConfig
        let maxOutputTokens: Int?

        enum CodingKeys: String, CodingKey {
            case temperature
            case thinkingConfig
            case maxOutputTokens
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(temperature, forKey: .temperature)
            try container.encode(thinkingConfig, forKey: .thinkingConfig)
            try container.encodeIfPresent(maxOutputTokens, forKey: .maxOutputTokens)
        }
    }

    let systemInstruction: SystemInstruction
    let contents: [Content]
    let generationConfig: GenerationConfig
}

private struct ResponseBody: Decodable {
    struct Candidate: Decodable {
        struct Content: Decodable {
            struct Part: Decodable {
                let text: String?
            }

            let parts: [Part]?
        }

        let content: Content?
    }

    let candidates: [Candidate]?
}
