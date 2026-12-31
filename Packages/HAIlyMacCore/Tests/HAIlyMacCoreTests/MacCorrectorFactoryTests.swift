import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import HangulKeyboardCore
import HAIlyMacCore

final class MacCorrectorFactoryTests: XCTestCase {
    private func keyStore() -> InMemoryAPIKeyStore {
        InMemoryAPIKeyStore(keys: [
            .gemini: "gemini-test-key",
            .openai: "openai-test-key",
            .claude: "claude-test-key"
        ])
    }

    private func responseData(for provider: CorrectionProvider, text: String) throws -> Data {
        switch provider {
        case .gemini:
            return try makeGeminiResponseData(text: text)
        case .openai:
            return try makeOpenAIResponseData(text: text)
        case .claude:
            return try makeClaudeResponseData(text: text)
        case .managedProxy, .appleIntelligence:
            return try makeGeminiResponseData(text: text)
        }
    }

    func testDefaultTimeoutIsFifteenSeconds() {
        XCTAssertEqual(MacCorrectorFactory.defaultTimeout, 15)
    }

    func testBuildsEachSupportedProviderWithFifteenSecondTimeout() async throws {
        for provider in [CorrectionProvider.gemini, .openai, .claude] {
            let capture = RequestCaptureBox()
            let data = try responseData(for: provider, text: "오늘 날씨가 좋아요.")
            let bundle = MacCorrectorFactory.make(
                provider: provider,
                keyStore: keyStore(),
                bundle: .main,
                transport: makeStubTransport(
                    status: 200,
                    data: data,
                    capture: capture
                )
            )

            let result = try await bundle.corrector.correct("오늘날씨가좋아요.")
            XCTAssertEqual(result, "오늘 날씨가 좋아요.", "\(provider)")

            let request = try XCTUnwrap(capture.request)
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.timeoutInterval, 15, accuracy: 0.001, "\(provider)")
            XCTAssertEqual(bundle.diagnostics.lastHTTPStatus, 200)
        }
    }

    func testSettingsModelOverridesReachRequests() async throws {
        let capture = RequestCaptureBox()
        let data = try makeOpenAIResponseData(text: "오늘 날씨가 좋아요.")
        let settings = MacSettings(
            provider: .openai,
            openAIModel: "gpt-custom-model"
        )
        let bundle = MacCorrectorFactory.make(
            settings: settings,
            keyStore: keyStore(),
            bundle: .main,
            transport: makeStubTransport(status: 200, data: data, capture: capture)
        )

        _ = try await bundle.corrector.correct("오늘날씨가좋아요.")
        let request = try XCTUnwrap(capture.request)
        let body = try XCTUnwrap(request.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["model"] as? String, "gpt-custom-model")
    }

    func testGeminiModelOverrideAppearsInURL() async throws {
        let capture = RequestCaptureBox()
        let data = try makeGeminiResponseData(text: "오늘 날씨가 좋아요.")
        let settings = MacSettings(
            provider: .gemini,
            geminiModel: "gemini-custom-model"
        )
        let bundle = MacCorrectorFactory.make(
            settings: settings,
            keyStore: keyStore(),
            bundle: .main,
            transport: makeStubTransport(status: 200, data: data, capture: capture)
        )

        _ = try await bundle.corrector.correct("오늘날씨가좋아요.")
        let request = try XCTUnwrap(capture.request)
        XCTAssertEqual(
            request.url?.path,
            "/v1beta/models/gemini-custom-model:generateContent"
        )
    }

    func testTransformerSupportsTranslateModeForAllProviders() async throws {
        let request = TextTransformRequest(
            text: "안녕하세요.",
            mode: .translate,
            language: .english
        )
        for provider in [CorrectionProvider.gemini, .openai, .claude] {
            let data = try responseData(for: provider, text: "Hello.")
            let bundle = MacCorrectorFactory.make(
                provider: provider,
                keyStore: keyStore(),
                bundle: .main,
                transport: makeStubTransport(status: 200, data: data)
            )

            let translated = try await bundle.transformer.transform(request)
            XCTAssertEqual(translated, "Hello.", "\(provider)")
        }
    }

    func testUnsupportedProvidersFallBackToGemini() async throws {
        for provider in [CorrectionProvider.managedProxy, .appleIntelligence] {
            let capture = RequestCaptureBox()
            let data = try makeGeminiResponseData(text: "오늘 날씨가 좋아요.")
            let bundle = MacCorrectorFactory.make(
                provider: provider,
                keyStore: keyStore(),
                bundle: .main,
                transport: makeStubTransport(status: 200, data: data, capture: capture)
            )

            _ = try await bundle.corrector.correct("오늘날씨가좋아요.")
            let request = try XCTUnwrap(capture.request)
            XCTAssertEqual(request.url?.host, "generativelanguage.googleapis.com")
        }
    }

    func testFactoryRecordsTransportDiagnosticsForErrorMapping() async {
        let bundle = MacCorrectorFactory.make(
            provider: .gemini,
            keyStore: keyStore(),
            bundle: .main,
            transport: makeFailingTransport(URLError(.timedOut))
        )

        do {
            _ = try await bundle.corrector.correct("안녕하세요.")
            XCTFail("Expected error")
        } catch {
            XCTAssertEqual(bundle.diagnostics.lastURLErrorCode, .timedOut)
            XCTAssertEqual(
                CorrectionErrorMapper.map(error, diagnostics: bundle.diagnostics),
                .timeout
            )
        }
    }

    func testFactoryMissingKeyReportsUnavailable() async {
        let bundle = MacCorrectorFactory.make(
            provider: .openai,
            keyStore: InMemoryAPIKeyStore(),
            bundle: .main,
            transport: makeStubTransport()
        )

        XCTAssertEqual(
            bundle.corrector.availability,
            .unavailable("OpenAI API 키가 설정되지 않았습니다.")
        )
        do {
            _ = try await bundle.corrector.correct("안녕하세요.")
            XCTFail("Expected unavailable error")
        } catch {
            XCTAssertEqual(
                CorrectionErrorMapper.map(error, diagnostics: bundle.diagnostics),
                .missingKey
            )
        }
    }

    func testExplicitAPIKeySkipsKeyStoreReads() async throws {
        let spy = SpyAPIKeyStore()
        let data = try makeGeminiResponseData(text: "오늘 날씨가 좋아요.")
        let bundle = MacCorrectorFactory.make(
            provider: .gemini,
            keyStore: spy,
            bundle: .main,
            transport: makeStubTransport(status: 200, data: data),
            apiKey: "gemini-test-key"
        )

        let result = try await bundle.corrector.correct("오늘날씨가좋아요.")
        XCTAssertEqual(result, "오늘 날씨가 좋아요.")
        XCTAssertEqual(spy.readCount, 0)
    }
}

private final class SpyAPIKeyStore: APIKeyStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var reads = 0

    var readCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return reads
    }

    func readKey(for provider: CorrectionProvider) -> String? {
        lock.lock()
        reads += 1
        lock.unlock()
        return nil
    }

    func saveKey(_ key: String, for provider: CorrectionProvider) throws {}

    func deleteKey(for provider: CorrectionProvider) throws {}
}
