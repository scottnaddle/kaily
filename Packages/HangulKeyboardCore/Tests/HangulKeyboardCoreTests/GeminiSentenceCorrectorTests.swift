import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
import HangulKeyboardCore

private final class CaptureBox: @unchecked Sendable {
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

private func makeResponseData(text: String) throws -> Data {
    let object: [String: Any] = [
        "candidates": [
            [
                "content": [
                    "parts": [
                        ["text": text]
                    ]
                ]
            ]
        ]
    ]
    return try JSONSerialization.data(withJSONObject: object)
}

private func makeTransport(
    status: Int = 200,
    responseData: Data,
    capture: CaptureBox? = nil
) -> GeminiTransport {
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

final class GeminiSentenceCorrectorTests: XCTestCase {
    private let missingKeyMessage = "Gemini API 키가 설정되지 않았습니다."

    func testValidFixSendsExpectedRequestAndReturnsCorrectedText() async throws {
        let capture = CaptureBox()
        let responseData = try makeResponseData(text: "오늘 날씨가 좋아요.")
        let corrector = GeminiSentenceCorrector(
            apiKey: "test-api-key",
            model: "gemini-test-model",
            transport: makeTransport(responseData: responseData, capture: capture),
            timeout: 5
        )

        XCTAssertEqual(corrector.availability, .available)
        XCTAssertTrue(corrector.hasAPIKey)
        XCTAssertEqual(corrector.model, "gemini-test-model")

        let original = "오늘날씨가좋아요."
        let result = try await corrector.correct(original)
        XCTAssertEqual(result, "오늘 날씨가 좋아요.")

        let request = try XCTUnwrap(capture.request)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.timeoutInterval, 5, accuracy: 0.001)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")

        let url = try XCTUnwrap(request.url)
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.host, "generativelanguage.googleapis.com")
        XCTAssertEqual(components.path, "/v1beta/models/gemini-test-model:generateContent")
        let queryItems = components.queryItems ?? []
        XCTAssertEqual(queryItems.first(where: { $0.name == "key" })?.value, "test-api-key")

        let bodyData = try XCTUnwrap(request.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
        let generationConfig = try XCTUnwrap(json["generationConfig"] as? [String: Any])
        let temperature = try XCTUnwrap(generationConfig["temperature"] as? NSNumber)
        XCTAssertEqual(temperature.doubleValue, 0, accuracy: 0.0001)
        let thinkingConfig = try XCTUnwrap(generationConfig["thinkingConfig"] as? [String: Any])
        XCTAssertEqual(thinkingConfig["thinkingLevel"] as? String, "minimal")
        XCTAssertNil(thinkingConfig["thinkingBudget"])

        let systemInstruction = try XCTUnwrap(json["systemInstruction"] as? [String: Any])
        let systemParts = try XCTUnwrap(systemInstruction["parts"] as? [[String: Any]])
        let systemText = try XCTUnwrap(systemParts.first?["text"] as? String)
        XCTAssertTrue(systemText.contains("한국어 맞춤법, 띄어쓰기, 문맥 교정기"))
        XCTAssertTrue(systemText.contains("문맥"))
        XCTAssertTrue(systemText.contains("내력"))
        XCTAssertTrue(systemText.contains("매력"))
        XCTAssertTrue(systemText.contains("그런 것 같아"))
        XCTAssertTrue(systemText.contains("모든 문장"))

        let contents = try XCTUnwrap(json["contents"] as? [[String: Any]])
        XCTAssertEqual(contents.first?["role"] as? String, "user")
        let contentParts = try XCTUnwrap(contents.first?["parts"] as? [[String: Any]])
        let prompt = try XCTUnwrap(contentParts.first?["text"] as? String)
        XCTAssertTrue(prompt.hasPrefix("다음 한국어 텍스트를 문맥에 맞게 교정해 주세요:"))
        XCTAssertTrue(prompt.contains(original))
    }

    func testMultiSentenceCorrectionResponseIsReturned() async throws {
        let original = "그런것 같어. 나이 들었는데도 내력이 있어."
        let corrected = "그런 것 같아. 나이 들었는데도 매력이 있어."
        let responseData = try makeResponseData(text: corrected)
        let corrector = GeminiSentenceCorrector(
            apiKey: "test-api-key",
            transport: makeTransport(responseData: responseData)
        )

        let result = try await corrector.correct(original)
        XCTAssertEqual(result, corrected)
    }

    func testMissingAPIKeyReportsUnavailableAndThrows() async {
        let invalidKeys: [String?] = [
            nil,
            "",
            "   \n",
            "\"\"",
            "\"$(GEMINI_API_KEY)\"",
            "$(GEMINI_API_KEY)",
            "   "
        ]
        let transport: GeminiTransport = { _ in
            throw CorrectionError.generationFailed("transport should not be called")
        }

        for key in invalidKeys {
            let corrector = GeminiSentenceCorrector(apiKey: key, transport: transport)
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

    func testHTTPErrorStatusThrowsGenerationFailedWithoutLeakingKey() async {
        let secretKey = "secret-gemini-key-12345"

        for status in [500, 429] {
            let transport: GeminiTransport = { request in
                let url = request.url ?? URL(string: "https://example.invalid")!
                let response = HTTPURLResponse(
                    url: url,
                    statusCode: status,
                    httpVersion: nil,
                    headerFields: nil
                )!
                return (Data("{\"error\":{\"message\":\"failure\"}}".utf8), response)
            }
            let corrector = GeminiSentenceCorrector(apiKey: secretKey, transport: transport)

            do {
                _ = try await corrector.correct("오늘 날씨가 좋아요.")
                XCTFail("Expected generationFailed")
            } catch let error as CorrectionError {
                if case .generationFailed(let message) = error {
                    XCTAssertTrue(message.contains("\(status)"))
                    XCTAssertFalse(message.contains(secretKey))
                    XCTAssertFalse(message.contains("generativelanguage.googleapis.com"))
                    XCTAssertFalse(message.contains("key="))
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
        let responseData = try makeResponseData(text: String(repeating: "가", count: 80))
        let corrector = GeminiSentenceCorrector(
            apiKey: "test-api-key",
            transport: makeTransport(responseData: responseData)
        )

        let result = try await corrector.correct(original)
        XCTAssertEqual(result, original)
    }

    func testNewlineInjectionReturnsOriginal() async throws {
        let original = "오늘 날씨가 좋아요."
        let responseData = try makeResponseData(text: "오늘 날씨가\n좋아요.")
        let corrector = GeminiSentenceCorrector(
            apiKey: "test-api-key",
            transport: makeTransport(responseData: responseData)
        )

        let result = try await corrector.correct(original)
        XCTAssertEqual(result, original)
    }

    func testCleansMarkdownFenceAndSurroundingQuotes() async throws {
        let original = "오늘 날씨가 좋아요."
        let cases = [
            "```\n오늘 날씨가 좋아요.\n```",
            "```text\n오늘 날씨가 좋아요.\n```",
            "\"오늘 날씨가 좋아요.\"",
            "'오늘 날씨가 좋아요.'",
            "\u{201C}오늘 날씨가 좋아요.\u{201D}",
            "\u{2018}오늘 날씨가 좋아요.\u{2019}",
            "「오늘 날씨가 좋아요.」"
        ]

        for responseText in cases {
            let responseData = try makeResponseData(text: responseText)
            let corrector = GeminiSentenceCorrector(
                apiKey: "test-api-key",
                transport: makeTransport(responseData: responseData)
            )
            let result = try await corrector.correct(original)
            XCTAssertEqual(result, original, responseText)
        }
    }

    func testKeepsQuotesWhenOriginalUsesSameQuotes() async throws {
        let original = "\"오늘 날씨가 좋아요.\""
        let responseData = try makeResponseData(text: "\"오늘 날씨가 좋아요.\"")
        let corrector = GeminiSentenceCorrector(
            apiKey: "test-api-key",
            transport: makeTransport(responseData: responseData)
        )

        let result = try await corrector.correct(original)
        XCTAssertEqual(result, original)
    }

    func testEmptyResponseReturnsOriginal() async throws {
        let original = "오늘 날씨가 좋아요."
        let responseData = Data("{\"candidates\":[]}".utf8)
        let corrector = GeminiSentenceCorrector(
            apiKey: "test-api-key",
            transport: makeTransport(responseData: responseData)
        )

        let result = try await corrector.correct(original)
        XCTAssertEqual(result, original)
    }

    func testNormalizationHelpers() {
        XCTAssertNil(GeminiSentenceCorrector.normalizedAPIKey(nil))
        XCTAssertNil(GeminiSentenceCorrector.normalizedAPIKey(""))
        XCTAssertNil(GeminiSentenceCorrector.normalizedAPIKey("  \n"))
        XCTAssertNil(GeminiSentenceCorrector.normalizedAPIKey("\"\""))
        XCTAssertNil(GeminiSentenceCorrector.normalizedAPIKey("\"$(GEMINI_API_KEY)\""))
        XCTAssertNil(GeminiSentenceCorrector.normalizedAPIKey("$(GEMINI_API_KEY)"))
        XCTAssertEqual(
            GeminiSentenceCorrector.normalizedAPIKey("  test-key-123 \n"),
            "test-key-123"
        )

        XCTAssertEqual(GeminiSentenceCorrector.normalizedModel(nil), "gemini-3.5-flash-lite")
        XCTAssertEqual(GeminiSentenceCorrector.normalizedModel("  "), "gemini-3.5-flash-lite")
        XCTAssertEqual(
            GeminiSentenceCorrector.normalizedModel("$(GEMINI_MODEL)"),
            "gemini-3.5-flash-lite"
        )
        XCTAssertEqual(
            GeminiSentenceCorrector.normalizedModel(" gemini-custom "),
            "gemini-custom"
        )

        let corrector = GeminiSentenceCorrector(apiKey: "test-key", model: "")
        XCTAssertEqual(corrector.model, "gemini-3.5-flash-lite")
        XCTAssertEqual(corrector.availability, .available)
    }
}
