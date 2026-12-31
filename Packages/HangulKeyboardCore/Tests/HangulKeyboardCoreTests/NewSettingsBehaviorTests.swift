import Foundation
@testable import HangulKeyboardCore
import XCTest

private struct FixedConsent: AIConsentChecking {
    let isNetworkAIAllowed: Bool
}

final class AIConsentStoreTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "HangulKeyboardCoreTests.Consent.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testUndecidedByDefault() {
        let store = AIConsentStore(defaults: defaults)
        XCTAssertEqual(store.status(), .undecided)
        XCTAssertTrue(store.needsPrompt)
        XCTAssertFalse(store.isNetworkAIAllowed)
    }

    func testGrantAndDeclineRoundTrip() {
        let store = AIConsentStore(defaults: defaults)
        let grantedAt = Date(timeIntervalSince1970: 1_800_000_000)
        store.grant(now: grantedAt)
        XCTAssertEqual(store.status(), .granted(grantedAt))
        XCTAssertFalse(store.needsPrompt)
        XCTAssertTrue(store.isNetworkAIAllowed)

        let declinedAt = Date(timeIntervalSince1970: 1_800_000_100)
        store.decline(now: declinedAt)
        XCTAssertEqual(store.status(), .declined(declinedAt))
        XCTAssertFalse(store.isNetworkAIAllowed)

        store.reset()
        XCTAssertEqual(store.status(), .undecided)
    }

    func testOlderVersionIsUndecided() {
        let store = AIConsentStore(defaults: defaults)
        store.grant()
        defaults.set(AIConsentStore.currentVersion - 1, forKey: AIConsentStore.versionKey)
        XCTAssertEqual(store.status(), .undecided)
        XCTAssertFalse(store.isNetworkAIAllowed)
        XCTAssertTrue(store.needsPrompt)
    }
}

final class ConsentGatedCorrectorTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "HangulKeyboardCoreTests.ConsentGate.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testBlockedCallsNeverReachBaseAndWithdrawalIsLive() async {
        let consent = AIConsentStore(defaults: defaults)
        let spy = MockSentenceCorrector(map: ["됬어.": "됐어."])
        let gated = ConsentGatedCorrector(base: spy, consent: consent)

        XCTAssertEqual(gated.availability, .unavailable(AIConsentCopy.blockedShort))
        do {
            _ = try await gated.correct("됬어.")
            XCTFail("Expected blocked")
        } catch let error as CorrectionError {
            XCTAssertEqual(error, .unavailable(AIConsentCopy.blockedShort))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        do {
            _ = try await gated.transform(TextTransformRequest(text: "안녕하세요.", mode: .correct))
            XCTFail("Expected blocked")
        } catch let error as CorrectionError {
            XCTAssertEqual(error, .unavailable(AIConsentCopy.blockedShort))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        XCTAssertEqual(spy.callCount, 0)

        consent.grant()
        XCTAssertEqual(gated.availability, .available)
        let corrected = try? await gated.correct("됬어.")
        XCTAssertEqual(corrected, "됐어.")
        XCTAssertEqual(spy.callCount, 1)

        consent.decline()
        XCTAssertEqual(gated.availability, .unavailable(AIConsentCopy.blockedShort))
        do {
            _ = try await gated.correct("됬어.")
            XCTFail("Expected blocked after withdrawal")
        } catch let error as CorrectionError {
            XCTAssertEqual(error, .unavailable(AIConsentCopy.blockedShort))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        XCTAssertEqual(spy.callCount, 1)
    }

    func testFactoryWrapsCloudProvidersButNotApple() {
        let keyStore = InMemoryAPIKeyStore(keys: [
            .gemini: "gemini-test-key-1234",
            .openai: "openai-test-key-1234",
            .claude: "claude-test-key-1234"
        ])
        let denied = FixedConsent(isNetworkAIAllowed: false)
        let bundle = Bundle(for: ConsentGatedCorrectorTests.self)

        for provider in [CorrectionProvider.gemini, .openai, .claude] {
            let corrector = SentenceCorrectorFactory.make(
                provider: provider,
                keyStore: keyStore,
                bundle: bundle,
                consent: denied
            )
            XCTAssertTrue(corrector is ConsentGatedCorrector)
            XCTAssertEqual(corrector.availability, .unavailable(AIConsentCopy.blockedShort))
        }

        let apple = SentenceCorrectorFactory.make(
            provider: .appleIntelligence,
            keyStore: keyStore,
            bundle: bundle,
            consent: denied
        )
        XCTAssertFalse(apple is ConsentGatedCorrector)
    }

    func testConsentTakesPrecedenceOverMissingKey() {
        let consent = AIConsentStore(defaults: defaults)
        let keyStore = CountingAPIKeyStore()
        let corrector = SentenceCorrectorFactory.make(
            provider: .gemini,
            keyStore: keyStore,
            bundle: Bundle(for: ConsentGatedCorrectorTests.self),
            consent: consent
        )
        XCTAssertEqual(corrector.availability, .unavailable(AIConsentCopy.blockedShort))

        consent.grant()
        let missing = SentenceCorrectorFactory.make(
            provider: .gemini,
            keyStore: keyStore,
            bundle: Bundle(for: ConsentGatedCorrectorTests.self),
            consent: consent
        )
        XCTAssertEqual(
            missing.availability,
            .unavailable("Gemini API 키가 설정되지 않았습니다.")
        )
    }
}

final class LegacyProviderMigrationTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "HangulKeyboardCoreTests.Migration.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testManagedProxyBecomesAppleWhenAvailableAndCleansLegacyState() {
        defaults.set("managedProxy", forKey: SharedSettingsStore.selectedProviderKey)
        defaults.set(Data("snapshot".utf8), forKey: SharedSettingsStore.managedUsageSnapshotKey)
        defaults.set("device-id", forKey: SharedSettingsStore.managedDeviceIDKey)
        let store = SharedSettingsStore(defaults: defaults)
        let keyStore = InMemoryAPIKeyStore(keys: [.managedProxy: "sub_user.token"])

        let migrated = LegacyProviderMigration.runIfNeeded(
            settingsStore: store,
            keyStore: keyStore,
            appleAvailability: .available
        )
        XCTAssertEqual(migrated, .appleIntelligence)
        XCTAssertEqual(store.load().selectedProvider, .appleIntelligence)
        XCTAssertNil(keyStore.readKey(for: .managedProxy))
        XCTAssertNil(defaults.data(forKey: SharedSettingsStore.managedUsageSnapshotKey))
        XCTAssertNil(defaults.string(forKey: SharedSettingsStore.managedDeviceIDKey))
        XCTAssertTrue(defaults.bool(forKey: LegacyProviderMigration.doneKey))
    }

    func testManagedProxyBecomesGeminiWhenAppleUnavailableAndSecondRunDoesNothing() {
        defaults.set("managedProxy", forKey: SharedSettingsStore.selectedProviderKey)
        let store = SharedSettingsStore(defaults: defaults)
        let keyStore = InMemoryAPIKeyStore()

        let migrated = LegacyProviderMigration.runIfNeeded(
            settingsStore: store,
            keyStore: keyStore,
            appleAvailability: .unsupportedOS
        )
        XCTAssertEqual(migrated, .gemini)
        XCTAssertEqual(store.load().selectedProvider, .gemini)

        defaults.set("openai", forKey: SharedSettingsStore.selectedProviderKey)
        let second = LegacyProviderMigration.runIfNeeded(
            settingsStore: store,
            keyStore: keyStore,
            appleAvailability: .available
        )
        XCTAssertNil(second)
        XCTAssertEqual(store.load().selectedProvider, .openai)
    }

    func testMigrationKeepsReviewDemoCode() {
        defaults.set("managedProxy", forKey: SharedSettingsStore.selectedProviderKey)
        let store = SharedSettingsStore(defaults: defaults)
        let keyStore = InMemoryAPIKeyStore(keys: [.managedProxy: "HAILY-REVIEW-TEST"])

        LegacyProviderMigration.runIfNeeded(
            settingsStore: store,
            keyStore: keyStore,
            appleAvailability: .unsupportedOS
        )
        XCTAssertEqual(keyStore.readKey(for: .managedProxy), "HAILY-REVIEW-TEST")
    }

    func testLoadCoercesManagedProxyAndSetSelectedProviderCoerces() {
        defaults.set("managedProxy", forKey: SharedSettingsStore.selectedProviderKey)
        let store = SharedSettingsStore(defaults: defaults)
        XCTAssertEqual(store.load().selectedProvider, .gemini)

        store.setSelectedProvider(.managedProxy)
        XCTAssertEqual(store.load().selectedProvider, .gemini)

        store.setSelectedProvider(.openai)
        XCTAssertEqual(store.load().selectedProvider, .openai)
    }

    func testReviewDemoCodeDetection() {
        XCTAssertTrue(ReviewDemoCode.matches("  HAILY-REVIEW-ABC123 \n"))
        XCTAssertFalse(ReviewDemoCode.matches("haily-review-abc"))
        XCTAssertFalse(ReviewDemoCode.matches("HAILY-REVIEW"))
        XCTAssertFalse(ReviewDemoCode.matches(nil))
        XCTAssertEqual(ReviewDemoCode.statusText, "심사용 데모 코드 사용 중")
    }
}

final class AIReadinessTests: XCTestCase {
    func testDecisionMatrixAndHints() {
        XCTAssertEqual(
            AIReadiness.evaluate(
                provider: .gemini,
                consent: .granted(Date()),
                hasKey: true,
                appleAvailability: .unsupportedOS
            ),
            .ready
        )
        XCTAssertEqual(
            AIReadiness.evaluate(
                provider: .gemini,
                consent: .undecided,
                hasKey: false,
                appleAvailability: .unsupportedOS
            ),
            .consentRequired
        )
        XCTAssertEqual(
            AIReadiness.evaluate(
                provider: .openai,
                consent: .declined(Date()),
                hasKey: true,
                appleAvailability: .unsupportedOS
            ),
            .consentRequired
        )
        XCTAssertEqual(
            AIReadiness.evaluate(
                provider: .claude,
                consent: .granted(Date()),
                hasKey: false,
                appleAvailability: .unsupportedOS
            ),
            .missingKey(.claude)
        )
        XCTAssertEqual(
            AIReadiness.evaluate(
                provider: .appleIntelligence,
                consent: .undecided,
                hasKey: false,
                appleAvailability: .available
            ),
            .ready
        )
        XCTAssertEqual(
            AIReadiness.evaluate(
                provider: .appleIntelligence,
                consent: .undecided,
                hasKey: false,
                appleAvailability: .unsupportedOS
            ),
            .onDeviceUnavailable(.unsupportedOS)
        )
        XCTAssertEqual(
            AIReadiness.evaluate(
                provider: .appleIntelligence,
                consent: .undecided,
                hasKey: false,
                appleAvailability: .available,
                demoActive: true
            ),
            .consentRequired
        )
        XCTAssertEqual(
            AIReadiness.evaluate(
                provider: .appleIntelligence,
                consent: .granted(Date()),
                hasKey: false,
                appleAvailability: .available,
                demoActive: true
            ),
            .ready
        )

        XCTAssertNil(AIReadiness.ready.keyboardHint)
        XCTAssertEqual(AIReadiness.consentRequired.keyboardHint, AIConsentCopy.blockedShort)
        XCTAssertEqual(
            AIReadiness.missingKey(.gemini).keyboardHint,
            "Gemini API 키 없음 · 앱에서 등록"
        )
        XCTAssertEqual(
            AIReadiness.onDeviceUnavailable(.unsupportedOS).keyboardHint,
            KeyboardSettingsPresentation.appleStatusLine(availability: .unsupportedOS)
        )
    }

    func testConsentCopyMentionsDemoServerAndProviders() {
        let bullets = AIConsentCopy.bullets(selected: .gemini).joined(separator: "\n")
        XCTAssertTrue(bullets.contains("Google Gemini"))
        XCTAssertTrue(bullets.contains("심사용 데모 코드"))
        XCTAssertTrue(bullets.contains("HAILY 서버"))
        XCTAssertTrue(bullets.contains("OpenAI"))
        XCTAssertTrue(bullets.contains("Anthropic Claude"))
    }
}
