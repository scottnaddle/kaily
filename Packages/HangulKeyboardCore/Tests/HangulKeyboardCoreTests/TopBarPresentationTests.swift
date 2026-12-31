import HangulKeyboardCore
import XCTest

final class TopBarPresentationTests: XCTestCase {
    func testCompactToolbarLabelsStayShort() {
        XCTAssertEqual(AutoAssistMode.correct.compactToolbarLabel(language: .english), "교정")
        XCTAssertEqual(AutoAssistMode.translate.compactToolbarLabel(language: .english), "🇺🇸")
        XCTAssertEqual(AutoAssistMode.translate.compactToolbarLabel(language: .japanese), "🇯🇵")
        XCTAssertEqual(AutoAssistMode.off.compactToolbarLabel(language: .english), "끔")
        XCTAssertEqual(AutoAssistMode.translate.toolbarLabel(language: .english), "🇺🇸 번역")
    }

    func testIdleHintsMatchAssistMode() {
        XCTAssertEqual(
            TopBarPresentation.idleHint(mode: .correct, isFullAccessEnabled: true),
            "문장 끝에서 자동 교정"
        )
        XCTAssertEqual(
            TopBarPresentation.idleHint(mode: .translate, isFullAccessEnabled: true),
            "문장 끝에서 자동 번역"
        )
        XCTAssertEqual(
            TopBarPresentation.idleHint(mode: .off, isFullAccessEnabled: true),
            "수동 교정은 AI 버튼으로 실행"
        )
        XCTAssertEqual(
            TopBarPresentation.idleHint(mode: .translate, isFullAccessEnabled: false),
            "전체 접근을 허용하면 설정이 동기화됩니다"
        )
        XCTAssertEqual(
            TopBarPresentation.idleHint(
                mode: .correct,
                isFullAccessEnabled: true,
                readiness: .consentRequired
            ),
            AIConsentCopy.blockedShort
        )
        XCTAssertEqual(
            TopBarPresentation.idleHint(
                mode: .correct,
                isFullAccessEnabled: true,
                readiness: .missingKey(.gemini)
            ),
            "Gemini API 키 없음 · 앱에서 등록"
        )
        XCTAssertEqual(
            TopBarPresentation.idleHint(
                mode: .correct,
                isFullAccessEnabled: false,
                readiness: .consentRequired
            ),
            "전체 접근을 허용하면 설정이 동기화됩니다"
        )
    }

    func testMiddleSlotPrefersUndoThenTranslatingThenStatus() {
        XCTAssertEqual(
            TopBarPresentation.middleSlot(
                canUndo: true,
                isTranslating: true,
                translatedStatus: nil,
                statusPreview: "교정할 내용이 없습니다"
            ),
            .undo
        )
        XCTAssertEqual(
            TopBarPresentation.middleSlot(
                canUndo: true,
                isTranslating: false,
                translatedStatus: "🇺🇸 번역됨",
                statusPreview: ""
            ),
            .translatedUndo("🇺🇸 번역됨")
        )
        XCTAssertEqual(
            TopBarPresentation.middleSlot(
                canUndo: false,
                isTranslating: true,
                translatedStatus: nil,
                statusPreview: "마지막 문장을 번역하고 있습니다"
            ),
            .translating("번역 중…")
        )
        XCTAssertEqual(
            TopBarPresentation.middleSlot(
                canUndo: false,
                isTranslating: false,
                translatedStatus: nil,
                statusPreview: "교정할 내용이 없습니다"
            ),
            .status("교정할 내용이 없습니다")
        )
        XCTAssertEqual(
            TopBarPresentation.middleSlot(
                canUndo: false,
                isTranslating: false,
                translatedStatus: nil,
                statusPreview: "   "
            ),
            .empty
        )
    }

    func testTranslatedAndTranslatingStatusCopy() {
        XCTAssertEqual(TopBarPresentation.translatingStatus, "번역 중…")
        XCTAssertEqual(
            TopBarPresentation.translatedStatus(language: .english),
            "🇺🇸 번역됨"
        )
        XCTAssertEqual(
            TopBarPresentation.translatedStatus(language: .japanese),
            "🇯🇵 번역됨"
        )
        XCTAssertEqual(TopBarPresentation.translateIdleHint, "문장 끝에서 자동 번역")
    }

    func testAIShortTapClosesEditorCorrectsTranslatesOrOpensEditor() {
        XCTAssertEqual(
            TopBarPresentation.aiShortTap(
                isAIEditorPresented: true,
                isUnavailable: false,
                isCorrecting: false
            ),
            .closeEditor
        )
        XCTAssertEqual(
            TopBarPresentation.aiShortTap(
                isAIEditorPresented: false,
                isUnavailable: false,
                isCorrecting: false
            ),
            .correct
        )
        XCTAssertEqual(
            TopBarPresentation.aiShortTap(
                isAIEditorPresented: false,
                isUnavailable: false,
                isCorrecting: false,
                autoAssistMode: .translate
            ),
            .translate
        )
        XCTAssertEqual(
            TopBarPresentation.aiShortTap(
                isAIEditorPresented: false,
                isUnavailable: false,
                isCorrecting: true
            ),
            .none
        )
        XCTAssertEqual(
            TopBarPresentation.aiShortTap(
                isAIEditorPresented: false,
                isUnavailable: false,
                isCorrecting: false,
                autoAssistMode: .translate,
                isTranslating: true
            ),
            .none
        )
        XCTAssertEqual(
            TopBarPresentation.aiShortTap(
                isAIEditorPresented: false,
                isUnavailable: true,
                isCorrecting: false
            ),
            .openEditor
        )
    }
}
