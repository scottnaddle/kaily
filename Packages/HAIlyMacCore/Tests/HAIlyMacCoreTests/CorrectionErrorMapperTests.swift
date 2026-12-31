import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import HangulKeyboardCore
import HAIlyMacCore

final class CorrectionErrorMapperTests: XCTestCase {
    func testUserFacingMessages() {
        XCTAssertEqual(
            UserFacingError.timeout.message,
            "응답이 늦어 교정을 건너뛰었어요 (15초 초과)"
        )
        XCTAssertEqual(
            UserFacingError.offline.message,
            "인터넷 연결을 확인해 주세요"
        )
        XCTAssertEqual(
            UserFacingError.network.message,
            "네트워크 오류로 교정하지 못했어요"
        )
        XCTAssertEqual(
            UserFacingError.missingKey.message,
            "API 키가 없어요 · 메뉴에서 설정"
        )
        XCTAssertEqual(
            UserFacingError.invalidKey.message,
            "API 키가 올바르지 않아요"
        )
        XCTAssertEqual(
            UserFacingError.rateLimited.message,
            "요청 한도/할당량을 초과했어요 · 잠시 후 다시"
        )
        XCTAssertEqual(
            UserFacingError.server.message,
            "AI 서버 오류예요 · 잠시 후 다시"
        )
        XCTAssertEqual(UserFacingError.unknown("직접 오류").message, "직접 오류")
        XCTAssertEqual(UserFacingError.unknown("   ").message, "교정에 실패했어요")
    }

    func testTimeoutFromDiagnostics() {
        let diagnostics = TransportDiagnostics()
        diagnostics.lastURLErrorCode = .timedOut
        let error = CorrectionError.generationFailed("네트워크 오류로 교정에 실패했습니다.")
        XCTAssertEqual(
            CorrectionErrorMapper.map(error, diagnostics: diagnostics),
            .timeout
        )
    }

    func testOfflineURLErrorCodes() {
        for code in [
            URLError.Code.notConnectedToInternet,
            .networkConnectionLost,
            .dataNotAllowed
        ] {
            let diagnostics = TransportDiagnostics()
            diagnostics.lastURLErrorCode = code
            let error = CorrectionError.generationFailed("네트워크 오류로 교정에 실패했습니다.")
            XCTAssertEqual(
                CorrectionErrorMapper.map(error, diagnostics: diagnostics),
                .offline,
                "code \(code)"
            )
        }
    }

    func testOtherURLErrorIsNetwork() {
        for code in [URLError.Code.cannotFindHost, .cannotConnectToHost, .dnsLookupFailed] {
            let diagnostics = TransportDiagnostics()
            diagnostics.lastURLErrorCode = code
            let error = CorrectionError.generationFailed("네트워크 오류로 교정에 실패했습니다.")
            XCTAssertEqual(
                CorrectionErrorMapper.map(error, diagnostics: diagnostics),
                .network,
                "code \(code)"
            )
        }
    }

    func testDirectURLErrorMappingWithoutDiagnostics() {
        XCTAssertEqual(
            CorrectionErrorMapper.map(URLError(.timedOut)),
            .timeout
        )
        XCTAssertEqual(
            CorrectionErrorMapper.map(URLError(.notConnectedToInternet)),
            .offline
        )
        XCTAssertEqual(
            CorrectionErrorMapper.map(URLError(.cannotFindHost)),
            .network
        )
    }

    func testCancellationMapsToNil() {
        XCTAssertNil(CorrectionErrorMapper.map(CancellationError()))
        XCTAssertNil(CorrectionErrorMapper.map(URLError(.cancelled)))

        let diagnostics = TransportDiagnostics(lastURLErrorCode: .cancelled)
        XCTAssertNil(
            CorrectionErrorMapper.map(
                CorrectionError.generationFailed("cancelled"),
                diagnostics: diagnostics
            )
        )
    }

    func testHTTPStatusMappings() {
        let cases: [(Int, UserFacingError)] = [
            (401, .invalidKey),
            (403, .invalidKey),
            (429, .rateLimited),
            (500, .server),
            (503, .server),
            (529, .server)
        ]
        for (status, expected) in cases {
            let diagnostics = TransportDiagnostics(lastHTTPStatus: status)
            let error = CorrectionError.generationFailed(
                "요청에 실패했습니다. (HTTP \(status))"
            )
            XCTAssertEqual(
                CorrectionErrorMapper.map(error, diagnostics: diagnostics),
                expected,
                "status \(status)"
            )
        }
    }

    func testGemini400WithAPIKeyInvalidMapsToInvalidKey() {
        let diagnostics = TransportDiagnostics(lastHTTPStatus: 400)
        diagnostics.lastResponseBody = """
        {"error":{"status":"INVALID_ARGUMENT","details":[{"reason":"API_KEY_INVALID"}]}}
        """
        let error = CorrectionError.generationFailed(
            "Gemini 교정 요청에 실패했습니다. (HTTP 400)"
        )
        XCTAssertEqual(
            CorrectionErrorMapper.map(error, diagnostics: diagnostics),
            .invalidKey
        )
    }

    func testErrorMessageHTTPParseFallback() {
        XCTAssertEqual(
            CorrectionErrorMapper.map(
                CorrectionError.generationFailed("실패 (HTTP 429)")
            ),
            .rateLimited
        )
        XCTAssertEqual(
            CorrectionErrorMapper.map(
                CorrectionError.generationFailed("실패 (HTTP 503)")
            ),
            .server
        )
        XCTAssertEqual(
            CorrectionErrorMapper.map(
                CorrectionError.generationFailed("실패 (HTTP 403)")
            ),
            .invalidKey
        )
        XCTAssertEqual(
            CorrectionErrorMapper.map(
                CorrectionError.generationFailed("Gemini (HTTP 400) API_KEY_INVALID")
            ),
            .invalidKey
        )
        XCTAssertEqual(
            CorrectionErrorMapper.map(
                CorrectionError.generationFailed("실패 (HTTP 418)")
            ),
            .unknown("실패 (HTTP 418)")
        )
    }

    func testMissingKeyMapping() {
        XCTAssertEqual(
            CorrectionErrorMapper.map(
                CorrectionError.unavailable("Gemini API 키가 설정되지 않았습니다.")
            ),
            .missingKey
        )
        XCTAssertEqual(
            CorrectionErrorMapper.map(
                CorrectionError.unavailable("Claude API 키가 설정되지 않았습니다.")
            ),
            .missingKey
        )
    }

    func testMissingKeyFromActualCorrector() async {
        let corrector = GeminiSentenceCorrector(
            model: "gemini-test",
            bundle: .main,
            transport: makeFailingTransport(URLError(.timedOut)),
            timeout: 15,
            keyStore: InMemoryAPIKeyStore()
        )
        XCTAssertEqual(
            corrector.availability,
            .unavailable("Gemini API 키가 설정되지 않았습니다.")
        )
        do {
            _ = try await corrector.correct("안녕하세요.")
            XCTFail("Expected unavailable error")
        } catch {
            XCTAssertEqual(CorrectionErrorMapper.map(error), .missingKey)
        }
    }

    func testDiagnosticsTakePrecedenceOverErrorStatus() {
        let diagnostics = TransportDiagnostics(
            lastURLErrorCode: .timedOut,
            lastHTTPStatus: 500
        )
        let error = CorrectionError.generationFailed("실패 (HTTP 500)")
        XCTAssertEqual(
            CorrectionErrorMapper.map(error, diagnostics: diagnostics),
            .timeout
        )
    }

    func testObservingTransportCapturesURLErrorBeforeCoreWrapsIt() async {
        let diagnostics = TransportDiagnostics()
        let observing = ObservingTransport(
            diagnostics: diagnostics,
            base: makeFailingTransport(URLError(.timedOut))
        )
        let corrector = GeminiSentenceCorrector(
            apiKey: "test-key",
            model: "gemini-test",
            transport: observing.transport,
            timeout: 15
        )

        do {
            _ = try await corrector.correct("안녕하세요.")
            XCTFail("Expected generation failure")
        } catch {
            XCTAssertEqual(diagnostics.lastURLErrorCode, .timedOut)
            XCTAssertNil(diagnostics.lastHTTPStatus)
            XCTAssertEqual(
                CorrectionErrorMapper.map(error, diagnostics: diagnostics),
                .timeout
            )
        }
    }

    func testObservingTransportCapturesHTTPStatusAndBody() async {
        let diagnostics = TransportDiagnostics()
        let body = Data("{\"error\":{\"message\":\"API_KEY_INVALID\"}}".utf8)
        let observing = ObservingTransport(
            diagnostics: diagnostics,
            base: makeStubTransport(status: 400, data: body)
        )
        let corrector = GeminiSentenceCorrector(
            apiKey: "test-key",
            model: "gemini-test",
            transport: observing.transport,
            timeout: 15
        )

        do {
            _ = try await corrector.correct("안녕하세요.")
            XCTFail("Expected generation failure")
        } catch {
            XCTAssertEqual(diagnostics.lastHTTPStatus, 400)
            XCTAssertTrue(
                diagnostics.lastResponseBody?.contains("API_KEY_INVALID") == true
            )
            XCTAssertEqual(
                CorrectionErrorMapper.map(error, diagnostics: diagnostics),
                .invalidKey
            )
        }
    }

    func testObservingTransportResetsPreviousDiagnosticsOnNewRequest() async throws {
        let diagnostics = TransportDiagnostics()
        diagnostics.lastURLErrorCode = .timedOut
        diagnostics.lastHTTPStatus = 500
        diagnostics.lastResponseBody = "old body"

        let responseData = try makeGeminiResponseData(text: "오늘 날씨가 좋아요.")
        let observing = ObservingTransport(
            diagnostics: diagnostics,
            base: makeStubTransport(status: 200, data: responseData)
        )
        let request = URLRequest(url: URL(string: "https://example.com")!)
        _ = try await observing.transport(request)

        XCTAssertNil(diagnostics.lastURLErrorCode)
        XCTAssertEqual(diagnostics.lastHTTPStatus, 200)
        XCTAssertNil(diagnostics.lastResponseBody)
    }

    func testDiagnosingTransportCapturesOfflineError() async {
        let diagnostics = TransportDiagnostics()
        let transport = diagnosingTransport(
            diagnostics,
            base: makeFailingTransport(URLError(.notConnectedToInternet))
        )
        do {
            _ = try await transport(URLRequest(url: URL(string: "https://example.com")!))
            XCTFail("Expected error")
        } catch {
            XCTAssertEqual(diagnostics.lastURLErrorCode, .notConnectedToInternet)
            XCTAssertEqual(
                CorrectionErrorMapper.map(error, diagnostics: diagnostics),
                .offline
            )
        }
    }

    func testObservingTransportCallAsFunctionDelegates() async throws {
        let diagnostics = TransportDiagnostics()
        let data = Data("ok".utf8)
        let observing = ObservingTransport(
            diagnostics: diagnostics,
            base: makeStubTransport(status: 200, data: data)
        )
        let (received, response) = try await observing(
            URLRequest(url: URL(string: "https://example.com")!)
        )
        XCTAssertEqual(received, data)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertEqual(diagnostics.lastHTTPStatus, 200)
    }
}
