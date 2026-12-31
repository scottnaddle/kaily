import HangulKeyboardCore
import XCTest

final class KeyboardSettingsPresentationTests: XCTestCase {
    func testCredentialTitles() {
        XCTAssertEqual(KeyboardSettingsPresentation.credentialTitle(for: .gemini), "Gemini 키")
        XCTAssertEqual(KeyboardSettingsPresentation.credentialTitle(for: .openai), "GPT 키")
        XCTAssertEqual(KeyboardSettingsPresentation.credentialTitle(for: .claude), "Claude 키")
        XCTAssertEqual(KeyboardSettingsPresentation.credentialTitle(for: .managedProxy), "간편구독 토큰")
        XCTAssertEqual(
            KeyboardSettingsPresentation.credentialTitle(for: .appleIntelligence),
            "Apple Intelligence"
        )
    }

    func testMaskedPreviewAndConfiguredStatus() {
        XCTAssertFalse(KeyboardSettingsPresentation.isCredentialConfigured("미설정"))
        XCTAssertFalse(KeyboardSettingsPresentation.isCredentialConfigured("  "))
        XCTAssertTrue(KeyboardSettingsPresentation.isCredentialConfigured("저장됨 (••••1234)"))
        XCTAssertTrue(KeyboardSettingsPresentation.isCredentialConfigured("기본 키"))

        XCTAssertEqual(
            KeyboardSettingsPresentation.maskedPreview(from: "저장됨 (••••1234)"),
            "••••1234"
        )
        XCTAssertNil(KeyboardSettingsPresentation.maskedPreview(from: "기본 키"))
        XCTAssertEqual(
            KeyboardSettingsPresentation.credentialStatusLabel(from: "저장됨 (••••abcd)"),
            "••••abcd"
        )
        XCTAssertEqual(
            KeyboardSettingsPresentation.credentialStatusLabel(from: "기본 키"),
            "기본 키"
        )
        XCTAssertEqual(
            KeyboardSettingsPresentation.credentialStatusLabel(from: "미설정"),
            "미설정"
        )
    }

    func testReadyIndicatorAndDeleteVisibility() {
        XCTAssertTrue(
            KeyboardSettingsPresentation.showsReadyIndicator(
                provider: .gemini,
                keyStatus: "저장됨 (••••1234)",
                appleAvailability: .unsupportedOS
            )
        )
        XCTAssertFalse(
            KeyboardSettingsPresentation.showsReadyIndicator(
                provider: .openai,
                keyStatus: "미설정",
                appleAvailability: .available
            )
        )
        XCTAssertTrue(
            KeyboardSettingsPresentation.showsReadyIndicator(
                provider: .appleIntelligence,
                keyStatus: "미설정",
                appleAvailability: .available
            )
        )
        XCTAssertFalse(
            KeyboardSettingsPresentation.showsReadyIndicator(
                provider: .appleIntelligence,
                keyStatus: "미설정",
                appleAvailability: .deviceNotEligible
            )
        )

        XCTAssertTrue(
            KeyboardSettingsPresentation.showsDeleteButton(
                provider: .claude,
                status: "저장됨 (••••9999)"
            )
        )
        XCTAssertFalse(
            KeyboardSettingsPresentation.showsDeleteButton(
                provider: .claude,
                status: "미설정"
            )
        )
        XCTAssertFalse(
            KeyboardSettingsPresentation.showsDeleteButton(
                provider: .appleIntelligence,
                status: "사용 가능"
            )
        )
    }

    func testAppleStatusLines() {
        XCTAssertEqual(
            KeyboardSettingsPresentation.appleStatusLine(availability: .available),
            "Apple Intelligence · 온디바이스 (키 불필요)"
        )
        XCTAssertEqual(
            KeyboardSettingsPresentation.appleStatusLine(availability: .deviceNotEligible),
            "Apple Intelligence · 이 기기에서 사용할 수 없음"
        )
        XCTAssertEqual(
            KeyboardSettingsPresentation.appleStatusLine(availability: .appleIntelligenceNotEnabled),
            "Apple Intelligence · 설정에서 켜 주세요"
        )
        XCTAssertEqual(
            KeyboardSettingsPresentation.appleStatusLine(availability: .modelNotReady),
            "Apple Intelligence · 모델 준비 중"
        )
        XCTAssertEqual(
            KeyboardSettingsPresentation.appleStatusLine(availability: .unsupportedOS),
            "Apple Intelligence · iOS 26 이상 필요"
        )
        XCTAssertEqual(
            KeyboardSettingsPresentation.appleStatusLine(availability: .unavailable("")),
            "Apple Intelligence · 사용할 수 없음"
        )
        XCTAssertEqual(
            KeyboardSettingsPresentation.appleStatusLine(availability: .unavailable("네트워크 오류")),
            "Apple Intelligence · 네트워크 오류"
        )
    }

    func testAutoModeAndLanguageChipCopy() {
        XCTAssertFalse(KeyboardSettingsPresentation.showsLanguageChips(for: .correct))
        XCTAssertTrue(KeyboardSettingsPresentation.showsLanguageChips(for: .translate))
        XCTAssertFalse(KeyboardSettingsPresentation.showsLanguageChips(for: .off))
        XCTAssertEqual(
            KeyboardSettingsPresentation.translateSegmentTitle(language: .japanese),
            "🇯🇵 번역"
        )
        XCTAssertEqual(
            KeyboardSettingsPresentation.languageChipTitle(language: .english),
            "🇺🇸 영어"
        )
        XCTAssertEqual(TranslationLanguage.korean.flag, "🇰🇷")
        XCTAssertEqual(AutoAssistMode.allCases, [.correct, .translate, .off])
    }

    #if HAILY_SUBSCRIPTIONS
    func testManagedSubscriptionCompactStatusLines() {
        XCTAssertEqual(
            KeyboardSettingsPresentation.managedSubscriptionStatusLine(hasToken: false, snapshot: nil),
            "간편구독 · 미설정 (앱에서 7일 무료체험)"
        )
        let trial = ManagedUsageSnapshot(
            plan: "trial",
            expiresAt: Date().addingTimeInterval(6.1 * 86_400),
            dailyUsed: 12,
            dailyLimit: 50,
            monthlyUsed: 12,
            monthlyLimit: 350
        )
        XCTAssertEqual(
            KeyboardSettingsPresentation.managedSubscriptionStatusLine(hasToken: true, snapshot: trial),
            "간편구독 · 체험 D-7 · 12/50"
        )
        let pro = ManagedUsageSnapshot(
            plan: "pro",
            dailyUsed: 12,
            dailyLimit: 150,
            monthlyUsed: 20,
            monthlyLimit: 3000
        )
        XCTAssertEqual(
            KeyboardSettingsPresentation.managedSubscriptionStatusLine(hasToken: true, snapshot: pro),
            "간편구독 · Pro · 12/150"
        )
        let exhausted = ManagedUsageSnapshot(
            plan: "pro",
            dailyUsed: 150,
            dailyLimit: 150,
            monthlyUsed: 3000,
            monthlyLimit: 3000
        )
        XCTAssertEqual(
            KeyboardSettingsPresentation.managedSubscriptionStatusLine(
                hasToken: true,
                snapshot: exhausted
            ),
            "간편구독 · Pro · 150/150"
        )
        let expired = ManagedUsageSnapshot(
            plan: "trial",
            expiresAt: Date().addingTimeInterval(-60),
            dailyUsed: 12,
            dailyLimit: 50,
            monthlyUsed: 12,
            monthlyLimit: 350
        )
        XCTAssertEqual(
            KeyboardSettingsPresentation.managedSubscriptionStatusLine(hasToken: true, snapshot: expired),
            "간편구독 · 만료됨"
        )
    }
    #endif
}
