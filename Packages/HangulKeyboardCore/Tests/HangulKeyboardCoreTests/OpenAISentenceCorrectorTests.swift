import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
import HangulKeyboardCore

private final class OpenAICaptureBox: @unchecked Sendable {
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

private func makeOpenAIResponseData(text: String) throws -> Data {
    let object: [String: Any] = [
        "choices": [
            [
                "message": [
                    "role": "assistant",
                    "content": text
                ]
            ]
        ]
    ]
    return try JSONSerialization.data(withJSONObject: object)
}

private func makeOpenAITransport(
    status: Int = 200,
    responseData: Data,
    capture: OpenAICaptureBox? = nil
) -> OpenAITransport {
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
private func bodyData(of request: URLRequest) -> Data? {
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

final class OpenAISentenceCorrectorTests: XCTestCase {
    private let missingKeyMessage = "OpenAI API 키가 설정되지 않았습니다."

    func testValidFixSendsExpectedRequestAndReturnsCorrectedText() async throws {
        let capture = OpenAICaptureBox()
        let responseData = try makeOpenAIResponseData(text: "오늘 점심 뭐 먹지 너무 배고프다")
        let corrector = OpenAISentenceCorrector(
            apiKey: "test-openai-key",
            model: "gpt-test-model",
            transport: makeOpenAITransport(responseData: responseData, capture: capture),
            timeout: 5
        )

        XCTAssertEqual(corrector.availability, .available)
        XCTAssertTrue(corrector.hasAPIKey)
        XCTAssertEqual(corrector.model, "gpt-test-model")

        let original = "오늘 점싱 머먹지 너무 배고프다"
        let result = try await corrector.correct(original)
        XCTAssertEqual(result, "오늘 점심 뭐 먹지 너무 배고프다")

        let request = try XCTUnwrap(capture.request)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.timeoutInterval, 5, accuracy: 0.001)
        XCTAssertEqual(request.url?.absoluteString, "https://api.openai.com/v1/chat/completions")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-openai-key")

        let body = try XCTUnwrap(bodyData(of: request))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["model"] as? String, "gpt-test-model")
        let temperature = try XCTUnwrap(json["temperature"] as? NSNumber)
        XCTAssertEqual(temperature.doubleValue, 0, accuracy: 0.0001)

        let messages = try XCTUnwrap(json["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.count, 2)
        XCTAssertEqual(messages[0]["role"] as? String, "system")
        let systemText = try XCTUnwrap(messages[0]["content"] as? String)
        XCTAssertTrue(systemText.contains("한국어 맞춤법, 띄어쓰기, 문맥 교정기"))
        XCTAssertTrue(systemText.contains("문맥"))
        XCTAssertTrue(systemText.contains("내력"))
        XCTAssertTrue(systemText.contains("매력"))
        XCTAssertTrue(systemText.contains("그런 것 같아"))
        XCTAssertTrue(systemText.contains("모든 문장"))
        XCTAssertEqual(messages[1]["role"] as? String, "user")
        let prompt = try XCTUnwrap(messages[1]["content"] as? String)
        XCTAssertTrue(prompt.hasPrefix("다음 한국어 텍스트를 문맥에 맞게 교정해 주세요:"))
        XCTAssertTrue(prompt.contains(original))
    }

    func testMultiSentenceCorrectionResponseIsReturned() async throws {
        let original = "그런것 같어. 나이 들었는데도 내력이 있어."
        let corrected = "그런 것 같아. 나이 들었는데도 매력이 있어."
        let responseData = try makeOpenAIResponseData(text: corrected)
        let corrector = OpenAISentenceCorrector(
            apiKey: "test-api-key",
            transport: makeOpenAITransport(responseData: responseData)
        )

        let result = try await corrector.correct(original)
        XCTAssertEqual(result, corrected)
    }

    func testMissingAPIKeyReportsUnavailableAndThrows() async {
        let transport: OpenAITransport = { _ in
            throw CorrectionError.generationFailed("transport should not be called")
        }
        for key in [nil, "", "   ", "$(OPENAI_API_KEY)"] as [String?] {
            let corrector = OpenAISentenceCorrector(
                apiKey: key,
                transport: transport,
                keyStore: InMemoryAPIKeyStore()
            )
            // Explicit empty/placeholder keys must not fall back to other sources.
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
        let capture = OpenAICaptureBox()
        let store = InMemoryAPIKeyStore(keys: [.openai: "user-openai-key-1234"])
        let responseData = try makeOpenAIResponseData(text: "오늘 날씨가 좋아요.")
        let corrector = OpenAISentenceCorrector(
            transport: makeOpenAITransport(responseData: responseData, capture: capture),
            keyStore: store
        )
        XCTAssertTrue(corrector.hasAPIKey)
        _ = try await corrector.correct("오늘날씨가 좋아요.")
        let request = try XCTUnwrap(capture.request)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer user-openai-key-1234")
    }

    func testExplicitKeyWinsOverKeyStore() async throws {
        let capture = OpenAICaptureBox()
        let store = InMemoryAPIKeyStore(keys: [.openai: "user-openai-key-1234"])
        let responseData = try makeOpenAIResponseData(text: "오늘 날씨가 좋아요.")
        let corrector = OpenAISentenceCorrector(
            apiKey: "explicit-key",
            transport: makeOpenAITransport(responseData: responseData, capture: capture),
            keyStore: store
        )
        _ = try await corrector.correct("오늘날씨가 좋아요.")
        let request = try XCTUnwrap(capture.request)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer explicit-key")
    }

    func testHTTPErrorStatusThrowsGenerationFailedWithoutLeakingKey() async {
        let secretKey = "secret-openai-key-12345"
        for status in [401, 429, 500] {
            let transport: OpenAITransport = { request in
                let url = request.url ?? URL(string: "https://example.invalid")!
                let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
                return (Data("{\"error\":{\"message\":\"failure\"}}".utf8), response)
            }
            let corrector = OpenAISentenceCorrector(apiKey: secretKey, transport: transport)
            do {
                _ = try await corrector.correct("오늘 날씨가 좋아요.")
                XCTFail("Expected generationFailed")
            } catch let error as CorrectionError {
                if case .generationFailed(let message) = error {
                    XCTAssertTrue(message.contains("\(status)"))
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
        let responseData = try makeOpenAIResponseData(text: String(repeating: "가", count: 80))
        let corrector = OpenAISentenceCorrector(
            apiKey: "test-key",
            transport: makeOpenAITransport(responseData: responseData)
        )
        let result = try await corrector.correct(original)
        XCTAssertEqual(result, original)
    }

    func testNewlineInjectionReturnsOriginal() async throws {
        let original = "오늘 날씨가 좋아요."
        let responseData = try makeOpenAIResponseData(text: "오늘 날씨가\n좋아요.")
        let corrector = OpenAISentenceCorrector(
            apiKey: "test-key",
            transport: makeOpenAITransport(responseData: responseData)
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
            let responseData = try makeOpenAIResponseData(text: responseText)
            let corrector = OpenAISentenceCorrector(
                apiKey: "test-key",
                transport: makeOpenAITransport(responseData: responseData)
            )
            let result = try await corrector.correct(original)
            XCTAssertEqual(result, original, responseText)
        }
    }

    func testEmptyResponseReturnsOriginal() async throws {
        let original = "오늘 날씨가 좋아요."
        let corrector = OpenAISentenceCorrector(
            apiKey: "test-key",
            transport: makeOpenAITransport(responseData: Data("{\"choices\":[]}".utf8))
        )
        let result = try await corrector.correct(original)
        XCTAssertEqual(result, original)
    }

    func testNormalizationAndDefaultModel() {
        XCTAssertEqual(OpenAISentenceCorrector.defaultModel, "gpt-6-luna")
        XCTAssertNil(OpenAISentenceCorrector.normalizedAPIKey("$(OPENAI_API_KEY)"))
        XCTAssertEqual(OpenAISentenceCorrector.normalizedModel(nil), "gpt-6-luna")
        XCTAssertEqual(OpenAISentenceCorrector.normalizedModel("$(OPENAI_MODEL)"), "gpt-6-luna")
        XCTAssertEqual(OpenAISentenceCorrector.normalizedModel(" gpt-4o-mini "), "gpt-4o-mini")
        let corrector = OpenAISentenceCorrector(apiKey: "k", model: "")
        XCTAssertEqual(corrector.model, "gpt-6-luna")
    }
}
