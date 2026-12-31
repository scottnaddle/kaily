import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public typealias ManagedProxyTransport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

public struct ManagedProxyUsage: Equatable, Codable, Sendable {
    public let dailyUsed: Int?
    public let dailyLimit: Int?
    public let monthlyUsed: Int?
    public let monthlyLimit: Int?
    public let dailyResetAt: String?
    public let monthlyResetAt: String?

    public init(
        dailyUsed: Int? = nil,
        dailyLimit: Int? = nil,
        monthlyUsed: Int? = nil,
        monthlyLimit: Int? = nil,
        dailyResetAt: String? = nil,
        monthlyResetAt: String? = nil
    ) {
        self.dailyUsed = dailyUsed
        self.dailyLimit = dailyLimit
        self.monthlyUsed = monthlyUsed
        self.monthlyLimit = monthlyLimit
        self.dailyResetAt = dailyResetAt
        self.monthlyResetAt = monthlyResetAt
    }
}

public final class ManagedProxySentenceCorrector: SentenceCorrector, TextTransforming, Sendable {
    public static let defaultBaseURL = SharedSettings.defaultProxyBaseURL
    public static let missingTokenMessage = "인증 토큰이 설정되지 않았습니다."
    public static let authExpiredMessage = "인증 토큰이 올바르지 않습니다."
    public static let quotaExceededMessage = "오늘 사용 한도를 모두 사용했습니다."
    public static let networkErrorMessage = "네트워크 오류로 교정에 실패했습니다."
    public static let responseErrorMessage = "서버 응답을 해석할 수 없습니다."

    private static let defaultTransport: ManagedProxyTransport = { request in
        try await URLSession.shared.data(for: request)
    }

    private let token: String?
    public let baseURL: String
    private let transport: ManagedProxyTransport
    private let timeout: TimeInterval
    private let settingsStore: SharedSettingsStore?

    public var hasToken: Bool {
        token != nil
    }

    public var availability: CorrectorAvailability {
        if token != nil {
            return .available
        }
        return .unavailable(Self.missingTokenMessage)
    }

    public init(
        token: String? = nil,
        baseURL: String? = nil,
        transport: ManagedProxyTransport? = nil,
        timeout: TimeInterval = 15,
        keyStore: (any APIKeyStoring)? = nil,
        settingsStore: SharedSettingsStore? = nil
    ) {
        if let token {
            self.token = normalizedAPIKeyValue(token)
        } else {
            self.token = normalizedAPIKeyValue(
                (keyStore ?? KeychainAPIKeyStore()).readKey(for: .managedProxy)
            )
        }
        self.baseURL = Self.normalizedBaseURL(baseURL)
        self.transport = transport ?? Self.defaultTransport
        self.timeout = timeout
        self.settingsStore = settingsStore
    }

    public static func normalizedBaseURL(_ raw: String?) -> String {
        guard let raw else { return defaultBaseURL }
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("$"), !trimmed.hasPrefix("\"") else {
            return defaultBaseURL
        }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        return trimmed.isEmpty ? defaultBaseURL : trimmed
    }

    public func correct(_ sentence: String) async throws -> String {
        try await correct(sentence, manual: false, hints: .none)
    }

    public func correct(_ sentence: String, manual: Bool) async throws -> String {
        try await correct(sentence, manual: manual, hints: .none)
    }

    public func correct(
        _ sentence: String,
        manual: Bool,
        hints: CorrectionHints
    ) async throws -> String {
        guard let token else {
            throw CorrectionError.unavailable(Self.missingTokenMessage)
        }

        let trimmedSentence = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSentence.isEmpty else {
            return sentence
        }

        guard let url = URL(string: "\(baseURL)/v1/correct") else {
            throw CorrectionError.generationFailed("요청 URL을 생성할 수 없습니다.")
        }

        let requestBody = RequestBody(
            text: trimmedSentence,
            manual: manual,
            context: hints.recentSentences.isEmpty ? nil : hints.recentSentences,
            protectedWords: hints.protectedWords.isEmpty ? nil : hints.protectedWords,
            tone: hints.tone == .auto ? nil : hints.tone.rawValue
        )
        let encodedBody: Data
        do {
            encodedBody = try JSONEncoder().encode(requestBody)
        } catch {
            throw CorrectionError.generationFailed("요청을 생성할 수 없습니다.")
        }

        let data = try await send(url: url, encodedBody: encodedBody, token: token)

        let decoded: ResponseBody
        do {
            decoded = try JSONDecoder().decode(ResponseBody.self, from: data)
        } catch {
            throw CorrectionError.generationFailed(Self.responseErrorMessage)
        }

        if let usage = decoded.usage {
            persistUsage(usage)
        }
        if decoded.corrected.isEmpty {
            return sentence
        }
        return decoded.corrected
    }

    public func transform(_ request: TextTransformRequest) async throws -> String {
        guard let token else {
            throw CorrectionError.unavailable(Self.missingTokenMessage)
        }
        let capped = TextTransformPromptBuilder.cappedInput(request.text)
        guard !capped.isEmpty else {
            throw CorrectionError.emptyInput
        }
        guard let url = URL(string: "\(baseURL)/v1/transform") else {
            throw CorrectionError.generationFailed("요청 URL을 생성할 수 없습니다.")
        }

        let hints = request.hints
        let requestBody = TransformRequestBody(
            text: capped,
            mode: request.mode.rawValue,
            style: request.mode == .style ? request.style.rawValue : nil,
            language: request.mode == .translate ? request.language.rawValue : nil,
            emojify: request.emojify,
            protectedWords: (hints?.protectedWords.isEmpty == false) ? hints?.protectedWords : nil,
            tone: (hints?.tone != .auto) ? hints?.tone.rawValue : nil
        )
        let encodedBody: Data
        do {
            encodedBody = try JSONEncoder().encode(requestBody)
        } catch {
            throw CorrectionError.generationFailed("요청을 생성할 수 없습니다.")
        }

        let data = try await send(url: url, encodedBody: encodedBody, token: token)

        let decoded: TransformResponseBody
        do {
            decoded = try JSONDecoder().decode(TransformResponseBody.self, from: data)
        } catch {
            throw CorrectionError.generationFailed(Self.responseErrorMessage)
        }

        if let usage = decoded.usage {
            persistUsage(usage)
        }
        let cleaned = TextTransformPromptBuilder.cleanOutput(decoded.result, original: capped)
        guard TextTransformPromptBuilder.isAcceptableOutput(cleaned) else {
            throw CorrectionError.invalidResponse("변환 결과를 받지 못했어요")
        }
        return cleaned
    }

    private func persistUsage(_ usage: ManagedProxyUsage) {
        #if HAILY_SUBSCRIPTIONS
        guard let settingsStore else { return }
        let existing = settingsStore.loadManagedUsageSnapshot()
        let snapshot = ManagedUsageSnapshot(
            plan: existing?.plan ?? "none",
            expiresAt: existing?.expiresAt,
            dailyUsed: usage.dailyUsed ?? existing?.dailyUsed ?? 0,
            dailyLimit: usage.dailyLimit ?? existing?.dailyLimit ?? 0,
            monthlyUsed: usage.monthlyUsed ?? existing?.monthlyUsed ?? 0,
            monthlyLimit: usage.monthlyLimit ?? existing?.monthlyLimit ?? 0
        )
        settingsStore.saveManagedUsageSnapshot(snapshot)
        #endif
    }

    private func send(url: URL, encodedBody: Data, token: String) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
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
            throw CorrectionError.generationFailed(Self.networkErrorMessage)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw CorrectionError.generationFailed("HTTP 응답을 확인할 수 없습니다.")
        }

        let serverMessage = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error
        if httpResponse.statusCode == 401 {
            if let serverMessage, !serverMessage.isEmpty {
                throw CorrectionError.generationFailed(serverMessage)
            }
            throw CorrectionError.generationFailed(Self.authExpiredMessage)
        }
        if httpResponse.statusCode == 429 {
            if let serverMessage, !serverMessage.isEmpty {
                throw CorrectionError.generationFailed(serverMessage)
            }
            throw CorrectionError.generationFailed(Self.quotaExceededMessage)
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let message: String
            if let serverMessage, !serverMessage.isEmpty {
                message = serverMessage
            } else {
                message = "교정 요청에 실패했습니다. (HTTP \(httpResponse.statusCode))"
            }
            throw CorrectionError.generationFailed(message)
        }
        return data
    }
}

private struct RequestBody: Encodable {
    let text: String
    let manual: Bool
    let context: [String]?
    let protectedWords: [String]?
    let tone: String?

    enum CodingKeys: String, CodingKey {
        case text
        case manual
        case context
        case protectedWords
        case tone
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(text, forKey: .text)
        try container.encode(manual, forKey: .manual)
        try container.encodeIfPresent(context, forKey: .context)
        try container.encodeIfPresent(protectedWords, forKey: .protectedWords)
        try container.encodeIfPresent(tone, forKey: .tone)
    }
}

private struct TransformRequestBody: Encodable {
    let text: String
    let mode: String
    let style: String?
    let language: String?
    let emojify: Bool
    let protectedWords: [String]?
    let tone: String?

    enum CodingKeys: String, CodingKey {
        case text
        case mode
        case style
        case language
        case emojify
        case protectedWords
        case tone
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(text, forKey: .text)
        try container.encode(mode, forKey: .mode)
        try container.encodeIfPresent(style, forKey: .style)
        try container.encodeIfPresent(language, forKey: .language)
        try container.encode(emojify, forKey: .emojify)
        try container.encodeIfPresent(protectedWords, forKey: .protectedWords)
        try container.encodeIfPresent(tone, forKey: .tone)
    }
}

private struct TransformResponseBody: Decodable {
    let result: String
    let usage: ManagedProxyUsage?
}

private struct APIErrorResponse: Decodable {
    let error: String?
}

private struct ResponseBody: Decodable {
    let corrected: String
    let skipped: Bool?
    let usage: ManagedProxyUsage?
}
