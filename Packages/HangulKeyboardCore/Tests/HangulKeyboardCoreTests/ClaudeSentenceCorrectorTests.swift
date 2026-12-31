import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import HangulKeyboardCore
import XCTest

private final class ClaudeCaptureBox: @unchecked Sendable {
    private let lock = NSLock()
    private var captured: URLRequest?

    var request: URLRequest? {
        lock.lock()
        defer { lock.unlock() }
        return captured
    }

    func set(_ request: URLRequest) {
        lock.lock()
        captured = request
        lock.unlock()
    }
}

private func makeClaudeResponseData(text: String) throws -> Data {
    let object: [String: Any] = [
        "content": [
            [
                "type": "text",
                "text": text
            ]
        ]
    ]
    return try JSONSerialization.data(withJSONObject: object)
}

private func makeClaudeTransport(
    status: Int = 200,
    responseData: Data,
    capture: ClaudeCaptureBox? = nil
) -> ClaudeTransport {
    return { request in
        capture?.set(request)
        let url = request.url ?? URL(string: "https://example.invalid")!
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        return (responseData, response)
    }
}

/// URLSession moves httpBody into httpBodyStream; read whichever is present.
private func claudeBodyData(of request: URLRequest) -> Data? {
    if let body = request.httpBody { return body }
    guard let stream = request.httpBodyStream else { return nil }
    stream.open()
    defer { stream.close() }
    var data = Data()
    let bufferSize = 4096
    let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
    defer { buffer.deallocate() }
    while stream.hasBytesAvailable {
        let read = stream.read(buffer, maxLength: bufferSize)
        if read <= 0 { break }
        data.append(buffer, count: read)
    }
    return data
}

final class ClaudeSentenceCorrectorTests: XCTestCase {
    private let missingKeyMessage = "Claude API 키가 설정되지 않았습니다."

    func testValidFixSendsExpectedRequestAndReturnsCorrectedText() async throws {
        let capture = ClaudeCaptureBox()
        let responseData = try makeClaudeResponseData(text: "오늘 점심 뭐 먹지 너무 배고프다")
        let corrector = ClaudeSentenceCorrector(
            apiKey: "test-anthropic-key",
            model: "claude-haiku-5-5",
            transport: makeClaudeTransport(responseData: responseData, capture: capture),
            timeout: 5
        )

        XCTAssertEqual(corrector.availability, .available)
        XCTAssertTrue(corrector.hasAPIKey)
        XCTAssertEqual(corrector.model, "claude-haiku-5-5")

        let original = "오늘 점싱 머먹지 너무 배고프다"
        let result = try await corrector.correct(original)
        XCTAssertEqual(result, "오늘 점심 뭐 먹지 너무 배고프다")

        let request = try XCTUnwrap(capture.request)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.timeoutInterval, 5, accuracy: 0.001)
        XCTAssertEqual(request.url?.absoluteString, "https://api.anthropic.com/v1/messages")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "test-anthropic-key")
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-version"), "2023-06-01")

        let body = try XCTUnwrap(claudeBodyData(of: request))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["model"] as? String, "claude-haiku-5-5")
        XCTAssertEqual(json["max_tokens"] as? Int, 1024)
        XCTAssertFalse(json.keys.contains("temperature"))

        let thinking = try XCTUnwrap(json["thinking"] as? [String: Any])
        XCTAssertEqual(thinking["type"] as? String, "disabled")

        let systemText = try XCTUnwrap(json["system"] as? String)
        XCTAssertTrue(systemText.contains("한국어 맞춤법, 띄어쓰기, 문맥 교정기"))
        XCTAssertTrue(systemText.contains("문맥"))
        XCTAssertTrue(systemText.contains("내력"))
        XCTAssertTrue(systemText.contains("매력"))
        XCTAssertTrue(systemText.contains("그런 것 같아"))
        XCTAssertTrue(systemText.contains("모든 문장"))

        let messages = try XCTUnwrap(json["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(messages[0]["role"] as? String, "user")
        let prompt = try XCTUnwrap(messages[0]["content"] as? String)
        XCTAssertTrue(prompt.hasPrefix("다음 한국어 텍스트를 문맥에 맞게 교정해 주세요:"))
        XCTAssertTrue(prompt.contains(original))
    }

    func testConcatenatesOnlyTextContentBlocks() async throws {
        let original = "그런것 같어."
        let corrected = "그런 것 같아."
        let object: [String: Any] = [
            "content": [
                ["type": "thinking", "thinking": "ignored"],
                ["type": "text", "text": "그런 것 "],
                ["type": "tool_use", "text": "ignored"],
                ["type": "text", "text": "같아."]
            ]
        ]
        let responseData = try JSONSerialization.data(withJSONObject: object)
        let corrector = ClaudeSentenceCorrector(
            apiKey: "test-key",
            transport: makeClaudeTransport(responseData: responseData)
        )
        let result = try await corrector.correct(original)
        XCTAssertEqual(result, corrected)
    }

    func testMissingAPIKeyReportsUnavailableAndThrows() async {
        let transport: ClaudeTransport = { _ in
            throw CorrectionError.generationFailed("transport should not be called")
        }
        for key in [nil, "", "   ", "$(ANTHROPIC_API_KEY)"] as [String?] {
            let corrector = ClaudeSentenceCorrector(
                apiKey: key,
                transport: transport,
                keyStore: InMemoryAPIKeyStore()
            )
            XCTAssertEqual(corrector.availability, .unavailable(missingKeyMessage))
            XCTAssertFalse(corrector.hasAPIKey)
            do {
                _ = try await corrector.correct("오늘 날씨가 좋아요.")
                XCTFail("Expected unavailable error")
            } catch let error as CorrectionError {
                XCTAssertEqual(error, .unavailable(missingKeyMessage))
            } catch {
                XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testUsesUserKeyFromKeyStoreWhenNoExplicitKey() async throws {
        let capture = ClaudeCaptureBox()
        let store = InMemoryAPIKeyStore(keys: [.claude: "user-anthropic-key-1234"])
        let responseData = try makeClaudeResponseData(text: "오늘 날씨가 좋아요.")
        let corrector = ClaudeSentenceCorrector(
            transport: makeClaudeTransport(responseData: responseData, capture: capture),
            keyStore: store
        )
        XCTAssertTrue(corrector.hasAPIKey)
        _ = try await corrector.correct("오늘날씨가좋아요.")
        let request = try XCTUnwrap(capture.request)
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "user-anthropic-key-1234")
    }

    func testHTTPErrorStatusDecodesAnthropicErrorMessageWithoutLeakingKey() async {
        let secretKey = "secret-anthropic-key-12345"
        for status in [400, 401, 429, 500] {
            let transport: ClaudeTransport = { request in
                let url = request.url ?? URL(string: "https://example.invalid")!
                let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
                return (Data("{\"error\":{\"message\":\"temperature is deprecated\"}}".utf8), response)
            }
            let corrector = ClaudeSentenceCorrector(apiKey: secretKey, transport: transport)
            do {
                _ = try await corrector.correct("오늘 날씨가 좋아요.")
                XCTFail("Expected generationFailed")
            } catch let error as CorrectionError {
                if case .generationFailed(let message) = error {
                    XCTAssertTrue(message.contains("\(status)"))
                    XCTAssertTrue(message.contains("temperature is deprecated"))
                    XCTAssertFalse(message.contains(secretKey))
                } else {
                    XCTFail("Expected generationFailed, got \(error)")
                }
            } catch {
                XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testLengthDriftOverThirtyPercentReturnsOriginal() async throws {
        let original = "짧은 문장입니다."
        let responseData = try makeClaudeResponseData(text: String(repeating: "가", count: 80))
        let corrector = ClaudeSentenceCorrector(
            apiKey: "test-key",
            transport: makeClaudeTransport(responseData: responseData)
        )
        let result = try await corrector.correct(original)
        XCTAssertEqual(result, original)
    }

    func testNewlineInjectionReturnsOriginal() async throws {
        let original = "오늘 날씨가 좋아요."
        let responseData = try makeClaudeResponseData(text: "오늘 날씨가\n좋아요.")
        let corrector = ClaudeSentenceCorrector(
            apiKey: "test-key",
            transport: makeClaudeTransport(responseData: responseData)
        )
        let result = try await corrector.correct(original)
        XCTAssertEqual(result, original)
    }

    func testCleansMarkdownFenceAndSurroundingQuotes() async throws {
        let original = "오늘 날씨가 좋아요."
        let fence = "```"
        let cases = [
            "\(fence)\n오늘 날씨가 좋아요.\n\(fence)",
            "\(fence)text\n오늘 날씨가 좋아요.\n\(fence)",
            "\"오늘 날씨가 좋아요.\"",
            "'오늘 날씨가 좋아요.'",
            "\u{201C}오늘 날씨가 좋아요.\u{201D}",
            "「오늘 날씨가 좋아요.」"
        ]
        for responseText in cases {
            let responseData = try makeClaudeResponseData(text: responseText)
            let corrector = ClaudeSentenceCorrector(
                apiKey: "test-key",
                transport: makeClaudeTransport(responseData: responseData)
            )
            let result = try await corrector.correct(original)
            XCTAssertEqual(result, original, responseText)
        }
    }

    func testEmptyResponseReturnsOriginal() async throws {
        let original = "오늘 날씨가 좋아요."
        let corrector = ClaudeSentenceCorrector(
            apiKey: "test-key",
            transport: makeClaudeTransport(responseData: Data("{\"content\":[]}".utf8))
        )
        let result = try await corrector.correct(original)
        XCTAssertEqual(result, original)
    }

    func testNormalizationAndDefaultModel() {
        XCTAssertEqual(ClaudeSentenceCorrector.defaultModel, "claude-haiku-5-5")
        XCTAssertNil(ClaudeSentenceCorrector.normalizedAPIKey("$(ANTHROPIC_API_KEY)"))
        XCTAssertEqual(ClaudeSentenceCorrector.normalizedModel(nil), "claude-haiku-5-5")
        XCTAssertEqual(ClaudeSentenceCorrector.normalizedModel("$(ANTHROPIC_MODEL)"), "claude-haiku-5-5")
        XCTAssertEqual(ClaudeSentenceCorrector.normalizedModel(" claude-sonnet-5-5 "), "claude-sonnet-5-5")
        let corrector = ClaudeSentenceCorrector(apiKey: "k", model: "")
        XCTAssertEqual(corrector.model, "claude-haiku-5-5")
    }

    func testIsValidAndCleanHelpers() {
        XCTAssertEqual(
            ClaudeSentenceCorrector.clean("\"오늘 날씨가 좋아요.\"", original: "오늘날씨"),
            "오늘 날씨가 좋아요."
        )
        XCTAssertFalse(ClaudeSentenceCorrector.isValid(original: "짧은 문장입니다.", corrected: String(repeating: "가", count: 80)))
        XCTAssertTrue(ClaudeSentenceCorrector.isValid(original: "오늘 날씨가 좋아요.", corrected: "오늘 날씨가 좋아요."))
        XCTAssertFalse(ClaudeSentenceCorrector.isValid(original: "오늘 날씨가 좋아요.", corrected: "오늘 날씨가\n좋아요."))
    }
}
