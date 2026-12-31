#if HAILY_SUBSCRIPTIONS
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import HangulKeyboardCore
import XCTest

private final class SubscriptionCaptureBox: @unchecked Sendable {
    private let lock = NSLock()
    private var captured: [URLRequest] = []

    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return captured
    }

    func append(_ request: URLRequest) {
        lock.lock()
        captured.append(request)
        lock.unlock()
    }
}

final class SubscriptionTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var store: SharedSettingsStore!
    private var keyStore: InMemoryAPIKeyStore!

    override func setUp() {
        super.setUp()
        suiteName = "HangulKeyboardCoreTests.Subscription.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
        store = SharedSettingsStore(defaults: defaults)
        keyStore = InMemoryAPIKeyStore()
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        store = nil
        keyStore = nil
        super.tearDown()
    }

    func testPlanPricingAndProductIDs() {
        XCTAssertEqual(ManagedSubscriptionPlan.trialDays, 7)
        XCTAssertEqual(ManagedSubscriptionPlan.trialDailyLimit, 50)
        XCTAssertEqual(ManagedSubscriptionPlan.proDailyLimit, 150)
        XCTAssertEqual(ManagedSubscriptionPlan.proMonthlyLimit, 3000)
        XCTAssertEqual(ManagedSubscriptionPlan.monthly.productID, "com.moodlelab.koautocorrectkeyboard.pro.monthly")
        XCTAssertEqual(ManagedSubscriptionPlan.yearly.productID, "com.moodlelab.koautocorrectkeyboard.pro.yearly")
        XCTAssertEqual(ManagedSubscriptionPlan.monthly.usdPriceText, "$1.99")
        XCTAssertEqual(ManagedSubscriptionPlan.monthly.krwPriceText, "₩2,900")
        XCTAssertEqual(ManagedSubscriptionPlan.yearly.usdPriceText, "$14.99")
        XCTAssertEqual(ManagedSubscriptionPlan.yearly.krwPriceText, "₩22,000")
        XCTAssertEqual(
            ManagedSubscriptionPlan.pricingSummary,
            "월 $1.99 (₩2,900) · 연 $14.99 (₩22,000) · 7일 무료체험 · 일 150회 / 월 3,000회"
        )
        XCTAssertEqual(ManagedSubscriptionPlan.plan(forProductID: "com.moodlelab.koautocorrectkeyboard.pro.monthly"), .monthly)
        XCTAssertEqual(store.load().managedProxyBaseURL, SharedSettings.defaultProxyBaseURL)
    }

    func testUsageSnapshotSummaryAndDaysRemaining() {
        let expires = Date().addingTimeInterval(6.2 * 86_400)
        let trial = ManagedUsageSnapshot(
            plan: "trial",
            expiresAt: expires,
            dailyUsed: 12,
            dailyLimit: 50,
            monthlyUsed: 12,
            monthlyLimit: 350
        )
        XCTAssertEqual(trial.status, .trial)
        XCTAssertEqual(trial.daysRemaining, 7)
        XCTAssertTrue(trial.summaryText.contains("무료체험"))
        XCTAssertEqual(trial.compactKeyboardStatus, "간편구독 · 체험 D-7 · 12/50")

        let pro = ManagedUsageSnapshot(
            plan: "pro",
            expiresAt: Date().addingTimeInterval(10 * 86_400),
            dailyUsed: 12,
            dailyLimit: 150,
            monthlyUsed: 40,
            monthlyLimit: 3000
        )
        XCTAssertEqual(pro.status, .pro)
        XCTAssertEqual(pro.compactKeyboardStatus, "간편구독 · Pro · 12/150")
        XCTAssertEqual(ManagedSubscriptionStatus.none.badgeText, "미구독")
        XCTAssertEqual(ManagedSubscriptionStatus.expired.badgeText, "만료됨")
    }

    func testDeviceIDIsStableAndSnapshotPersists() {
        let first = store.managedDeviceID()
        let second = store.managedDeviceID()
        XCTAssertEqual(first, second)
        XCTAssertNotNil(UUID(uuidString: first))

        let snapshot = ManagedUsageSnapshot(
            plan: "trial",
            expiresAt: Date().addingTimeInterval(86_400),
            dailyUsed: 3,
            dailyLimit: 50,
            monthlyUsed: 3,
            monthlyLimit: 350
        )
        store.saveManagedUsageSnapshot(snapshot)
        XCTAssertEqual(store.loadManagedUsageSnapshot()?.dailyUsed, 3)
        store.clearManagedUsageSnapshot()
        XCTAssertNil(store.loadManagedUsageSnapshot())
    }

    func testStartFreeTrialStoresJWTAndUsage() async throws {
        let capture = SubscriptionCaptureBox()
        let client = ManagedSubscriptionClient(
            settingsStore: store,
            keyStore: keyStore,
            transport: makeTransport(capture: capture) { request in
                if request.url?.path.hasSuffix("/v1/auth/trial") == true {
                    return (
                        200,
                        [
                            "token": "trial.jwt.token",
                            "plan": "trial",
                            "expiresAt": "2027-01-03T00:00:00Z",
                            "limits": ["daily": 50, "monthly": 350]
                        ]
                    )
                }
                return (
                    200,
                    [
                        "plan": "trial",
                        "expiresAt": "2027-01-03T00:00:00Z",
                        "dailyUsed": 0,
                        "dailyLimit": 50,
                        "monthlyUsed": 0,
                        "monthlyLimit": 350,
                        "daily": ["used": 0, "limit": 50],
                        "monthly": ["used": 0, "limit": 350]
                    ]
                )
            }
        )

        let snapshot = try await client.startFreeTrial()
        XCTAssertEqual(keyStore.readKey(for: .managedProxy), "trial.jwt.token")
        XCTAssertEqual(snapshot.plan, "trial")
        XCTAssertEqual(snapshot.dailyLimit, 50)
        XCTAssertEqual(store.loadManagedUsageSnapshot()?.monthlyLimit, 350)

        let trialRequest = try XCTUnwrap(capture.requests.first)
        XCTAssertEqual(trialRequest.httpMethod, "POST")
        XCTAssertTrue(trialRequest.url?.absoluteString.hasSuffix("/v1/auth/trial") == true)
        let body = try XCTUnwrap(trialRequest.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["deviceId"] as? String, store.managedDeviceID())
    }

    func testAppleActivationAndUsageRefreshUseManagedProxySlot() async throws {
        try keyStore.saveKey("existing.jwt", for: .managedProxy)
        let client = ManagedSubscriptionClient(
            settingsStore: store,
            keyStore: keyStore,
            transport: makeTransport { request in
                if request.url?.path.hasSuffix("/v1/auth/apple") == true {
                    return (
                        200,
                        [
                            "token": "pro.jwt.token",
                            "plan": "pro",
                            "expiresAt": "2027-01-01T00:00:00Z",
                            "limits": ["daily": 150, "monthly": 3000]
                        ]
                    )
                }
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer pro.jwt.token")
                return (
                    200,
                    [
                        "plan": "pro",
                        "expiresAt": "2027-01-01T00:00:00Z",
                        "daily": ["used": 12, "limit": 150],
                        "monthly": ["used": 40, "limit": 3000]
                    ]
                )
            }
        )

        let snapshot = try await client.activateAppleSubscription(signedTransactionInfo: "aaa.bbb.ccc")
        XCTAssertEqual(keyStore.readKey(for: .managedProxy), "pro.jwt.token")
        XCTAssertEqual(snapshot.plan, "pro")
        XCTAssertEqual(snapshot.dailyUsed, 12)
        XCTAssertEqual(snapshot.monthlyLimit, 3000)
    }

    func testNotFoundTrialEndpointSurfacesKoreanMessage() async {
        let client = ManagedSubscriptionClient(
            settingsStore: store,
            keyStore: keyStore,
            transport: makeTransport { _ in
                (404, ["error": "Not found"])
            }
        )
        do {
            _ = try await client.startFreeTrial()
            XCTFail("expected error")
        } catch let error as ManagedSubscriptionClientError {
            XCTAssertEqual(
                error.errorDescription,
                "간편구독 서버가 아직 체험/구독 인증을 지원하지 않습니다. 잠시 후 다시 시도해 주세요."
            )
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }

    func testTrialHTTPErrorSurfacesKoreanMessage() async {
        let client = ManagedSubscriptionClient(
            settingsStore: store,
            keyStore: keyStore,
            transport: makeTransport { _ in
                (409, ["error": "이 기기의 7일 무료체험이 이미 종료되었습니다. 간편구독을 시작해 주세요."])
            }
        )
        do {
            _ = try await client.startFreeTrial()
            XCTFail("expected error")
        } catch let error as ManagedSubscriptionClientError {
            XCTAssertEqual(
                error.errorDescription,
                "이 기기의 7일 무료체험이 이미 종료되었습니다. 간편구독을 시작해 주세요."
            )
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }

    private func makeTransport(
        capture: SubscriptionCaptureBox? = nil,
        handler: @escaping @Sendable (URLRequest) -> (Int, [String: Any])
    ) -> ManagedSubscriptionTransport {
        { request in
            capture?.append(request)
            let (status, object) = handler(request)
            let data = try JSONSerialization.data(withJSONObject: object)
            let url = request.url ?? URL(string: "https://example.invalid")!
            let response = HTTPURLResponse(
                url: url,
                statusCode: status,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (data, response)
        }
    }
}

#endif
