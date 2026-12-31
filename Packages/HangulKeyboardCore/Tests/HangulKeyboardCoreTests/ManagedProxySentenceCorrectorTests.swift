import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import HangulKeyboardCore
import XCTest

private final class ManagedProxyCaptureBox: @unchecked Sendable {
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

private func makeManagedProxyTransport(
    status: Int = 200,
    responseData: Data,
    capture: ManagedProxyCaptureBox? = nil
) -> ManagedProxyTransport {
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

private func managedProxyResponseData(
    corrected: String,
    skipped: Bool = false
) throws -> Data {
    let object: [String: Any] = [
        "corrected": corrected,
        "skipped": skipped,
        "usage": [
            "dailyUsed": 1,
            "dailyLimit": 250,
            "monthlyUsed": 1,
            "monthlyLimit": 5000,
            "dailyResetAt": "2026-12-27T00:00:00+09:00",
            "monthlyResetAt": "2027-01-01T00:00:00+09:00"
        ]
    ]
    return try JSONSerialization.data(withJSONObject: object)
}

/// URLSession moves httpBody into httpBodyStream; read whichever is present.
private func managedProxyBodyData(of request: URLRequest) -> Data? {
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

final class ManagedProxySentenceCorrectorTests: XCTestCase {
    func testValidRequestSendsBearerTokenAndCorrectPayload() async throws {
        let capture = ManagedProxyCaptureBox()
        let responseData = try managedProxyResponseData(corrected: "오늘 점심 뭐 먹지.")
        let corrector = ManagedProxySentenceCorrector(
            token: "sub_user-1.signature",
            baseURL: "https://proxy.example.com/",
            transport: makeManagedProxyTransport(responseData: responseData, capture: capture),
            timeout: 15
        )

        XCTAssertEqual(corrector.availability, .available)
        XCTAssertTrue(corrector.hasToken)
        XCTAssertEqual(corrector.baseURL, "https://proxy.example.com")

        let original = "  오늘 점싱 머먹지.  "
        let result = try await corrector.correct(original)
        XCTAssertEqual(result, "오늘 점심 뭐 먹지.")

        let request = try XCTUnwrap(capture.request)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://proxy.example.com/v1/correct")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(
            request.value(forHTTPHeaderField: "Authorization"),
            "Bearer sub_user-1.signature"
        )

        let body = try XCTUnwrap(managedProxyBodyData(of: request))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["text"] as? String, "오늘 점싱 머먹지.")
        XCTAssertEqual(json["manual"] as? Bool, false)
    }

    func testManualFlagIsSentWhenRequested() async throws {
        let capture = ManagedProxyCaptureBox()
        let responseData = try managedProxyResponseData(corrected: "ㅋㅋㅋ", skipped: false)
        let corrector = ManagedProxySentenceCorrector(
            token: "test-token",
            baseURL: "https://proxy.example.com",
            transport: makeManagedProxyTransport(responseData: responseData, capture: capture)
        )

        let result = try await corrector.correct("ㅋㅋㅋ", manual: true)
        XCTAssertEqual(result, "ㅋㅋㅋ")

        let request = try XCTUnwrap(capture.request)
        let body = try XCTUnwrap(managedProxyBodyData(of: request))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["manual"] as? Bool, true)
        XCTAssertEqual(json["text"] as? String, "ㅋㅋㅋ")
    }

    func testSkippedResponseReturnsCorrectedText() async throws {
        let responseData = try managedProxyResponseData(corrected: "ㅋㅋㅋ", skipped: true)
        let corrector = ManagedProxySentenceCorrector(
            token: "test-token",
            transport: makeManagedProxyTransport(responseData: responseData)
        )
        let result = try await corrector.correct("ㅋㅋㅋ")
        XCTAssertEqual(result, "ㅋㅋㅋ")
    }

    func testMissingTokenReportsUnavailableAndThrows() async throws {
        let capture = ManagedProxyCaptureBox()
        let responseData = try managedProxyResponseData(corrected: "교정됨")
        let store = InMemoryAPIKeyStore()
        let tokens: [String?] = [nil, "", "   "]
        for token in tokens {
            let corrector = ManagedProxySentenceCorrector(
                token: token,
                transport: makeManagedProxyTransport(responseData: responseData, capture: capture),
                keyStore: store
            )
            XCTAssertEqual(corrector.availability, .unavailable(ManagedProxySentenceCorrector.missingTokenMessage))
            XCTAssertFalse(corrector.hasToken)
            do {
                _ = try await corrector.correct("오늘 날씨가 좋아요.")
                XCTFail("Expected unavailable error")
            } catch let error as CorrectionError {
                if case .unavailable(let message) = error {
                    XCTAssertEqual(message, ManagedProxySentenceCorrector.missingTokenMessage)
                } else {
                    XCTFail("Unexpected error: \(error)")
                }
            }
        }
        XCTAssertNil(capture.request)
    }

    func testHTTP401ReturnsAuthExpiredMessage() async throws {
        let corrector = ManagedProxySentenceCorrector(
            token: "expired-token",
            transport: makeManagedProxyTransport(
                status: 401,
                responseData: Data("{}".utf8)
            )
        )
        do {
            _ = try await corrector.correct("오늘 날씨가 좋아요.")
            XCTFail("Expected auth error")
        } catch let error as CorrectionError {
            XCTAssertEqual(
                error.errorDescription,
                ManagedProxySentenceCorrector.authExpiredMessage
            )
        }
    }

    func testHTTP429ReturnsQuotaMessage() async throws {
        let corrector = ManagedProxySentenceCorrector(
            token: "test-token",
            transport: makeManagedProxyTransport(
                status: 429,
                responseData: Data("{}".utf8)
            )
        )
        do {
            _ = try await corrector.correct("오늘 날씨가 좋아요.")
            XCTFail("Expected quota error")
        } catch let error as CorrectionError {
            XCTAssertEqual(error.errorDescription, ManagedProxySentenceCorrector.quotaExceededMessage)
        }
    }

    func testHTTPErrorDecodesServerErrorField() async throws {
        let corrector = ManagedProxySentenceCorrector(
            token: "test-token",
            transport: makeManagedProxyTransport(
                status: 400,
                responseData: Data("{\"error\":\"텍스트가 너무 깁니다.\"}".utf8)
            )
        )
        do {
            _ = try await corrector.correct("오늘 날씨가 좋아요.")
            XCTFail("Expected error")
        } catch let error as CorrectionError {
            XCTAssertEqual(error.errorDescription, "텍스트가 너무 깁니다.")
        }
    }

    func testNetworkErrorReturnsFriendlyKoreanMessage() async throws {
        let transport: ManagedProxyTransport = { _ in
            throw URLError(.notConnectedToInternet)
        }
        let corrector = ManagedProxySentenceCorrector(
            token: "test-token",
            transport: transport
        )
        do {
            _ = try await corrector.correct("오늘 날씨가 좋아요.")
            XCTFail("Expected network error")
        } catch let error as CorrectionError {
            XCTAssertEqual(error.errorDescription, "네트워크 오류로 교정에 실패했습니다.")
        }
    }

    func testInvalidResponseReturnsFriendlyMessage() async throws {
        let corrector = ManagedProxySentenceCorrector(
            token: "test-token",
            transport: makeManagedProxyTransport(
                responseData: Data("not json".utf8)
            )
        )
        do {
            _ = try await corrector.correct("오늘 날씨가 좋아요.")
            XCTFail("Expected response error")
        } catch let error as CorrectionError {
            XCTAssertEqual(error.errorDescription, ManagedProxySentenceCorrector.responseErrorMessage)
        }
    }

    func testBaseURLNormalizationAndDefaults() {
        XCTAssertEqual(
            ManagedProxySentenceCorrector.normalizedBaseURL(nil),
            "https://ko-autocorrect-proxy.scottnaddle.workers.dev"
        )
        XCTAssertEqual(
            ManagedProxySentenceCorrector.normalizedBaseURL("  https://proxy.example.com///  "),
            "https://proxy.example.com"
        )
        XCTAssertEqual(
            ManagedProxySentenceCorrector.normalizedBaseURL("$(PROXY_BASE_URL)"),
            "https://ko-autocorrect-proxy.scottnaddle.workers.dev"
        )
        XCTAssertEqual(
            ManagedProxySentenceCorrector.normalizedBaseURL(""),
            "https://ko-autocorrect-proxy.scottnaddle.workers.dev"
        )
    }

    #if HAILY_SUBSCRIPTIONS
    func testCorrectPersistsUpdatedUsageSnapshot() async throws {
        let store = makeTestSettingsStore()
        let expiresAt = Date().addingTimeInterval(10 * 86_400)
        store.saveManagedUsageSnapshot(
            ManagedUsageSnapshot(
                plan: "pro",
                expiresAt: expiresAt,
                dailyUsed: 10,
                dailyLimit: 150,
                monthlyUsed: 40,
                monthlyLimit: 3000
            )
        )
        let responseData = try JSONSerialization.data(withJSONObject: [
            "corrected": "오늘 점심 뭐 먹지.",
            "skipped": false,
            "usage": [
                "dailyUsed": 11,
                "dailyLimit": 150,
                "monthlyUsed": 41,
                "monthlyLimit": 3000
            ]
        ])
        let corrector = ManagedProxySentenceCorrector(
            token: "test-token",
            transport: makeManagedProxyTransport(responseData: responseData),
            settingsStore: store
        )

        let result = try await corrector.correct("오늘 점싱 머먹지.")
        XCTAssertEqual(result, "오늘 점심 뭐 먹지.")

        let snapshot = try XCTUnwrap(store.loadManagedUsageSnapshot())
        XCTAssertEqual(snapshot.plan, "pro")
        XCTAssertEqual(snapshot.expiresAt, expiresAt)
        XCTAssertEqual(snapshot.dailyUsed, 11)
        XCTAssertEqual(snapshot.dailyLimit, 150)
        XCTAssertEqual(snapshot.monthlyUsed, 41)
        XCTAssertEqual(snapshot.monthlyLimit, 3000)
        XCTAssertEqual(snapshot.compactKeyboardStatus, "간편구독 · Pro · 11/150")
    }

    #endif

    func testFactoryRoutesReviewDemoCodeThroughManagedProxy() throws {
        let store = makeTestSettingsStore(consentGranted: true)
        store.save(
            SharedSettings(
                selectedProvider: .openai,
                proxyBaseURL: "https://custom-proxy.example.com"
            )
        )
        let keyStore = InMemoryAPIKeyStore()
        try keyStore.saveKey("HAILY-REVIEW-TEST", for: .managedProxy)

        XCTAssertTrue(ReviewDemoCode.matches("  HAILY-REVIEW-TEST  "))
        XCTAssertFalse(ReviewDemoCode.matches("haily-review-test"))
        XCTAssertTrue(ReviewDemoCode.isActive(keyStore: keyStore))

        let corrector = SentenceCorrectorFactory.makeDefault(
            settingsStore: store,
            keyStore: keyStore
        )
        let proxyCorrector = try XCTUnwrap(
            SentenceCorrectorFactory.unwrapped(corrector) as? ManagedProxySentenceCorrector
        )
        XCTAssertEqual(
            proxyCorrector.baseURL,
            "https://ko-autocorrect-proxy.scottnaddle.workers.dev"
        )
        XCTAssertEqual(corrector.availability, .available)
        XCTAssertNil(keyStore.readKey(for: .openai))
    }

    func testFactoryDoesNotExposeManagedProxyWithoutDemoCode() {
        let store = makeTestSettingsStore(consentGranted: true)
        let keyStore = InMemoryAPIKeyStore()
        try? keyStore.saveKey("legacy-token", for: .managedProxy)

        let corrector = SentenceCorrectorFactory.make(
            provider: .managedProxy,
            keyStore: keyStore,
            settingsStore: store
        )
        XCTAssertEqual(
            corrector.availability,
            .unavailable("이 버전에서는 지원하지 않는 엔진입니다.")
        )
        XCTAssertFalse(corrector is ManagedProxySentenceCorrector)
    }
}
