import HangulKeyboardCore
import XCTest

final class LastSentenceExtractorTests: XCTestCase {
    private let extractor = SentenceExtractor()

    func testExtractsOnlyLastSentenceFromParagraph() {
        let extracted = extractor.extractLastCompletedSentence(
            from: "첫 번째 문장입니다. 두 번째 문장입니다."
        )
        XCTAssertEqual(extracted?.body, "두 번째 문장입니다.")
        XCTAssertEqual(extracted?.prefix, "첫 번째 문장입니다. ")
        XCTAssertEqual(extracted?.suffixAfterBody, "")
    }

    func testPunctuationVariants() {
        XCTAssertEqual(
            extractor.extractLastCompletedSentence(from: "어디 가요?")?.body,
            "어디 가요?"
        )
        XCTAssertEqual(
            extractor.extractLastCompletedSentence(from: "빨리!")?.body,
            "빨리!"
        )
        XCTAssertEqual(
            extractor.extractLastCompletedSentence(from: "안녕하세요。")?.body,
            "안녕하세요。"
        )
        XCTAssertEqual(
            extractor.extractLastCompletedSentence(from: "정말요?!")?.body,
            "정말요?!"
        )
        XCTAssertEqual(
            extractor.extractLastCompletedSentence(from: "그래서...")?.body,
            "그래서..."
        )
    }

    func testMixedTranslatedPrefixAndNewKoreanSentence() {
        let extracted = extractor.extractLastCompletedSentence(
            from: "Hello world. 오늘 날씨가 좋네요."
        )
        XCTAssertEqual(extracted?.body, "오늘 날씨가 좋네요.")
        XCTAssertEqual(extracted?.prefix, "Hello world. ")
    }

    func testTrailingTypingKeepsLastCompletedSentence() {
        let extracted = extractor.extractLastCompletedSentence(
            from: "안녕하세요. 다음 문장"
        )
        XCTAssertEqual(extracted?.body, "안녕하세요.")
        XCTAssertEqual(extracted?.suffixAfterBody, " 다음 문장")
    }

    func testNewlineBoundaryExtractsCurrentParagraphSentence() {
        let extracted = extractor.extractLastCompletedSentence(
            from: "첫 문장.\n둘째 문장입니다.\n"
        )
        XCTAssertEqual(extracted?.body, "둘째 문장입니다.")
        XCTAssertEqual(extracted?.immediateTrailingWhitespace, "")
        XCTAssertEqual(extracted?.suffixAfterBody, "\n")
    }

    func testTrailingSpacesPreservedSeparatelyFromBody() {
        let extracted = extractor.extractLastCompletedSentence(from: "안녕하세요.  ")
        XCTAssertEqual(extracted?.body, "안녕하세요.")
        XCTAssertEqual(extracted?.immediateTrailingWhitespace, "  ")
        XCTAssertEqual(extracted?.suffixAfterBody, "  ")
    }

    func testPunctuationOnlyAndTooShortAreRejected() {
        XCTAssertNil(extractor.extractLastCompletedSentence(from: "..."))
        XCTAssertNil(extractor.extractLastCompletedSentence(from: "안녕"))
        XCTAssertNil(extractor.extractLastCompletedSentence(from: nil))
        XCTAssertNil(SentenceExtractor(minimumLength: 5).extractLastCompletedSentence(from: "짧다."))
    }
}

final class AutoTranslateGuardrailTests: XCTestCase {
    func testSecureFieldIsSkipped() {
        XCTAssertEqual(
            AutoTranslateGuardrails.skipReason(
                mode: .translate,
                isFullAccessEnabled: true,
                inputTraits: InputTraits(isSecureTextEntry: true),
                sentence: "안녕하세요.",
                targetLanguage: .english
            ),
            .secureField
        )
    }

    func testFullAccessUnavailableIsSkipped() {
        XCTAssertEqual(
            AutoTranslateGuardrails.skipReason(
                mode: .translate,
                isFullAccessEnabled: false,
                inputTraits: InputTraits(),
                sentence: "안녕하세요.",
                targetLanguage: .english
            ),
            .fullAccessUnavailable
        )
    }

    func testShortAndPunctuationOnlyAreSkipped() {
        XCTAssertEqual(
            AutoTranslateGuardrails.skipReason(
                mode: .translate,
                isFullAccessEnabled: true,
                inputTraits: InputTraits(),
                sentence: ".",
                targetLanguage: .english
            ),
            .tooShort
        )
        XCTAssertEqual(
            AutoTranslateGuardrails.skipReason(
                mode: .translate,
                isFullAccessEnabled: true,
                inputTraits: InputTraits(),
                sentence: "가",
                targetLanguage: .english
            ),
            .tooShort
        )
    }

    func testAlreadyInTargetLanguageIsSkipped() {
        XCTAssertTrue(
            TargetLanguageGuard.isAlreadyInTargetLanguage("Hello there.", target: .english)
        )
        XCTAssertFalse(
            TargetLanguageGuard.isAlreadyInTargetLanguage("안녕하세요.", target: .english)
        )
        XCTAssertTrue(
            TargetLanguageGuard.isAlreadyInTargetLanguage("안녕하세요.", target: .korean)
        )
        XCTAssertEqual(
            AutoTranslateGuardrails.skipReason(
                mode: .translate,
                isFullAccessEnabled: true,
                inputTraits: InputTraits(),
                sentence: "Already English.",
                targetLanguage: .english
            ),
            .alreadyTargetLanguage
        )
    }
}

@MainActor
final class AutoTranslateControllerTests: XCTestCase {
    private func makeController(
        proxy: MockTextDocumentProxy,
        transformer: MockTextTransformer,
        settingsStore: SharedSettingsStore,
        sleeper: any Sleeper = ImmediateSleeper(),
        isFullAccessEnabled: Bool = true
    ) -> AutoTranslateController {
        AutoTranslateController(
            proxy: proxy,
            transformer: transformer,
            settingsStore: settingsStore,
            sleeper: sleeper,
            isFullAccessEnabled: isFullAccessEnabled
        )
    }

    func testDoesNotTranslateWhenModeIsCorrect() async {
        let proxy = MockTextDocumentProxy(text: "안녕하세요.")
        let transformer = MockTextTransformer(map: ["안녕하세요.": "Hello."])
        let controller = makeController(
            proxy: proxy,
            transformer: transformer,
            settingsStore: makeTestSettingsStore(autoAssistMode: .correct)
        )

        controller.handleKeystroke(".")
        try? await Task.sleep(for: .milliseconds(20))

        XCTAssertEqual(transformer.callCount, 0)
        XCTAssertNil(controller.undoEntry)
        XCTAssertEqual(proxy.documentContextBeforeInput, "안녕하세요.")
    }

    func testTranslateModeReplacesSentenceInPlace() async {
        let proxy = MockTextDocumentProxy(text: "안녕하세요.")
        let transformer = MockTextTransformer(map: ["안녕하세요.": "Hello."])
        let controller = makeController(
            proxy: proxy,
            transformer: transformer,
            settingsStore: makeTestSettingsStore(autoAssistMode: .translate)
        )

        controller.handleKeystroke(".")
        await waitUntil { controller.status == .translated(language: .english) }

        XCTAssertEqual(proxy.documentContextBeforeInput, "Hello.")
        XCTAssertEqual(controller.undoEntry?.original, "안녕하세요.")
        XCTAssertEqual(controller.undoEntry?.corrected, "Hello.")
        XCTAssertEqual(controller.undoEntry?.learnsPersonalization, false)
        XCTAssertEqual(transformer.receivedTexts, ["안녕하세요."])
        XCTAssertEqual(transformer.receivedRequests.first?.language, .english)
        XCTAssertEqual(transformer.receivedRequests.first?.mode, .translate)
    }

    func testLetterAfterPeriodCancelsInFlightTranslation() async {
        let proxy = MockTextDocumentProxy(text: "안녕하세요.")
        let transformer = MockTextTransformer(
            map: ["안녕하세요.": "Hello."],
            delayMilliseconds: 80
        )
        let controller = makeController(
            proxy: proxy,
            transformer: transformer,
            settingsStore: makeTestSettingsStore(autoAssistMode: .translate)
        )

        controller.handleKeystroke(".")
        await waitUntil { transformer.callCount == 1 }
        proxy.documentContextBeforeInput = "안녕하세요. 다음"
        controller.handleKeystroke("다")
        try? await Task.sleep(for: .milliseconds(120))

        XCTAssertEqual(transformer.callCount, 1)
        XCTAssertEqual(controller.status, .idle)
        XCTAssertNil(controller.undoEntry)
        XCTAssertEqual(proxy.documentContextBeforeInput, "안녕하세요. 다음")
    }

    func testStaleContextDoesNotApplyTranslation() async {
        let proxy = MockTextDocumentProxy(text: "안녕하세요.")
        let transformer = MockTextTransformer(
            map: ["안녕하세요.": "Hello."],
            delayMilliseconds: 80
        )
        let controller = makeController(
            proxy: proxy,
            transformer: transformer,
            settingsStore: makeTestSettingsStore(autoAssistMode: .translate)
        )

        controller.handleKeystroke(".")
        await waitUntil { transformer.callCount == 1 }
        proxy.documentContextBeforeInput = "다른 문장입니다."
        await waitUntil {
            if case .failed = controller.status { return true }
            return false
        }

        XCTAssertEqual(proxy.documentContextBeforeInput, "다른 문장입니다.")
        XCTAssertNil(controller.undoEntry)
        XCTAssertEqual(proxy.replaceTrailingCallCount, 0)
    }

    func testInPlaceTranslationPreservesTrailingSpaceAndUndoRestoresOriginal() async {
        let proxy = MockTextDocumentProxy(text: "Hello. 안녕하세요.")
        let transformer = MockTextTransformer(
            map: ["안녕하세요.": "Hello there."],
            delayMilliseconds: 60
        )
        let controller = makeController(
            proxy: proxy,
            transformer: transformer,
            settingsStore: makeTestSettingsStore(autoAssistMode: .translate)
        )
        let coordinator = CorrectionCoordinator(
            proxy: proxy,
            corrector: MockSentenceCorrector(),
            settingsStore: makeTestSettingsStore(autoAssistMode: .translate),
            sleeper: ImmediateSleeper()
        )

        controller.handleKeystroke(".")
        await waitUntil { transformer.callCount == 1 }
        proxy.documentContextBeforeInput = "Hello. 안녕하세요. "
        controller.handleKeystroke(" ")
        await waitUntil { controller.status == .translated(language: .english) }

        XCTAssertEqual(controller.undoEntry?.original, "안녕하세요.")
        XCTAssertEqual(controller.undoEntry?.corrected, "Hello there.")
        XCTAssertEqual(controller.undoEntry?.trailingWhitespace, " ")
        XCTAssertEqual(controller.undoEntry?.learnsPersonalization, false)
        XCTAssertEqual(proxy.documentContextBeforeInput, "Hello. Hello there. ")

        if let entry = controller.undoEntry {
            coordinator.adoptUndo(entry)
        }
        XCTAssertTrue(coordinator.canUndo)
        coordinator.undo()
        controller.acknowledgeUndo()
        XCTAssertEqual(proxy.documentContextBeforeInput, "Hello. 안녕하세요. ")
        XCTAssertFalse(coordinator.canUndo)
        XCTAssertNil(controller.undoEntry)
    }

    func testDoesNotRetranslateAlreadyTranslatedPunctuatedSentence() async {
        let proxy = MockTextDocumentProxy(text: "안녕하세요.")
        let transformer = MockTextTransformer(map: [
            "안녕하세요.": "こんにちは。",
            "こんにちは。": "こんにちは、 again."
        ])
        let controller = makeController(
            proxy: proxy,
            transformer: transformer,
            settingsStore: makeTestSettingsStore(
                autoAssistMode: .translate,
                autoTranslateLanguage: .japanese
            )
        )

        controller.handleKeystroke(".")
        await waitUntil { controller.status == .translated(language: .japanese) }
        XCTAssertEqual(proxy.documentContextBeforeInput, "こんにちは。")
        XCTAssertEqual(transformer.callCount, 1)

        controller.handleKeystroke(".")
        try? await Task.sleep(for: .milliseconds(30))

        XCTAssertEqual(transformer.callCount, 1)
        XCTAssertEqual(proxy.documentContextBeforeInput, "こんにちは。")
        XCTAssertEqual(controller.status, .skipped)
    }

    func testManualShortTapTranslatesCurrentSentence() async {
        let proxy = MockTextDocumentProxy(text: "안녕하세요")
        let transformer = MockTextTransformer(map: ["안녕하세요": "Hello"])
        let controller = makeController(
            proxy: proxy,
            transformer: transformer,
            settingsStore: makeTestSettingsStore(autoAssistMode: .translate)
        )

        controller.requestManualTranslation()
        await waitUntil { controller.status == .translated(language: .english) }

        XCTAssertEqual(proxy.documentContextBeforeInput, "Hello")
        XCTAssertEqual(controller.undoEntry?.original, "안녕하세요")
        XCTAssertEqual(transformer.callCount, 1)
    }

    func testSecureFieldDoesNotCallTransformer() async {
        let proxy = MockTextDocumentProxy(
            text: "안녕하세요.",
            inputTraits: InputTraits(isSecureTextEntry: true)
        )
        let transformer = MockTextTransformer(map: ["안녕하세요.": "Hello."])
        let controller = makeController(
            proxy: proxy,
            transformer: transformer,
            settingsStore: makeTestSettingsStore(autoAssistMode: .translate)
        )

        controller.handleKeystroke(".")
        try? await Task.sleep(for: .milliseconds(30))

        XCTAssertEqual(transformer.callCount, 0)
        XCTAssertNil(controller.undoEntry)
        XCTAssertEqual(controller.status, .idle)
    }

    func testFullAccessUnavailableDoesNotSpamFailures() async {
        let proxy = MockTextDocumentProxy(text: "안녕하세요.")
        let transformer = MockTextTransformer(map: ["안녕하세요.": "Hello."])
        let controller = makeController(
            proxy: proxy,
            transformer: transformer,
            settingsStore: makeTestSettingsStore(autoAssistMode: .translate),
            isFullAccessEnabled: false
        )

        controller.handleKeystroke(".")
        try? await Task.sleep(for: .milliseconds(20))
        controller.handleKeystroke(".")
        try? await Task.sleep(for: .milliseconds(20))

        XCTAssertEqual(transformer.callCount, 0)
        XCTAssertEqual(controller.status, .idle)
        XCTAssertNil(controller.undoEntry)
    }

    func testAlreadyEnglishSentenceIsSkipped() async {
        let proxy = MockTextDocumentProxy(text: "Hello there.")
        let transformer = MockTextTransformer(map: ["Hello there.": "Hello there."])
        let controller = makeController(
            proxy: proxy,
            transformer: transformer,
            settingsStore: makeTestSettingsStore(autoAssistMode: .translate)
        )

        controller.handleKeystroke(".")
        await waitUntil { controller.status == .skipped }

        XCTAssertEqual(transformer.callCount, 0)
        XCTAssertNil(controller.undoEntry)
        XCTAssertEqual(proxy.documentContextBeforeInput, "Hello there.")
    }

    func testExternalContextChangeCancelsTranslation() async {
        let proxy = MockTextDocumentProxy(text: "안녕하세요.")
        let transformer = MockTextTransformer(
            map: ["안녕하세요.": "Hello."],
            delayMilliseconds: 80
        )
        let controller = makeController(
            proxy: proxy,
            transformer: transformer,
            settingsStore: makeTestSettingsStore(autoAssistMode: .translate)
        )

        controller.handleKeystroke(".")
        await waitUntil { transformer.callCount == 1 }
        controller.notifyExternalContextChange()
        try? await Task.sleep(for: .milliseconds(120))

        XCTAssertNil(controller.undoEntry)
        XCTAssertEqual(controller.status, .idle)
        XCTAssertEqual(proxy.documentContextBeforeInput, "안녕하세요.")
    }

    func testNewerSentenceCancelsPreviousTranslation() async {
        let proxy = MockTextDocumentProxy(text: "안녕하세요.")
        let transformer = MockTextTransformer(
            map: [
                "안녕하세요.": "Hello.",
                "반가워요.": "Nice to meet you."
            ],
            delayMilliseconds: 80
        )
        let controller = makeController(
            proxy: proxy,
            transformer: transformer,
            settingsStore: makeTestSettingsStore(autoAssistMode: .translate)
        )

        controller.handleKeystroke(".")
        await waitUntil { transformer.callCount == 1 }
        proxy.documentContextBeforeInput = "안녕하세요. 반가워요."
        controller.handleKeystroke(".")
        await waitUntil { proxy.documentContextBeforeInput == "안녕하세요. Nice to meet you." }

        XCTAssertEqual(controller.undoEntry?.original, "반가워요.")
        XCTAssertEqual(controller.undoEntry?.corrected, "Nice to meet you.")
        XCTAssertEqual(transformer.receivedTexts.last, "반가워요.")
        XCTAssertEqual(proxy.documentContextBeforeInput, "안녕하세요. Nice to meet you.")
    }
}

@MainActor
final class FastSpaceAfterPeriodTests: XCTestCase {
    func testTrailingSpaceDoesNotCancelPendingSentenceCorrection() async {
        let sleeper = ControlledSleeper()
        let proxy = MockTextDocumentProxy(text: "됬어.")
        let corrector = MockSentenceCorrector(map: ["됬어.": "됐어."])
        let store = makeTestSettingsStore(debounceMilliseconds: 250)
        let coordinator = CorrectionCoordinator(
            proxy: proxy,
            corrector: corrector,
            settingsStore: store,
            sleeper: sleeper
        )

        coordinator.handleKeystroke(".")
        await sleeper.waitForSleepCount(1)
        XCTAssertEqual(coordinator.status, .waiting)

        proxy.documentContextBeforeInput = "됬어. "
        coordinator.handleKeystroke(" ")
        XCTAssertEqual(coordinator.status, .waiting)
        XCTAssertEqual(sleeper.pendingCount, 1)

        sleeper.resumeAll()
        await waitUntil {
            coordinator.status == .corrected(original: "됬어.", corrected: "됐어.")
        }

        XCTAssertEqual(corrector.callCount, 1)
        XCTAssertEqual(proxy.documentContextBeforeInput, "됐어. ")
        XCTAssertEqual(
            coordinator.undoEntry,
            UndoEntry(original: "됬어.", corrected: "됐어.", trailingWhitespace: " ")
        )
    }

    func testTrailingSpaceDoesNotCancelInFlightSentenceCorrection() async {
        let proxy = MockTextDocumentProxy(text: "됬어.")
        let corrector = MockSentenceCorrector(
            map: ["됬어.": "됐어."],
            delayMilliseconds: 80
        )
        let coordinator = CorrectionCoordinator(
            proxy: proxy,
            corrector: corrector,
            settingsStore: makeTestSettingsStore(),
            sleeper: ImmediateSleeper()
        )

        coordinator.handleKeystroke(".")
        await waitUntil { coordinator.status == .correcting }

        proxy.documentContextBeforeInput = "됬어. "
        coordinator.handleKeystroke(" ")
        await waitUntil {
            coordinator.status == .corrected(original: "됬어.", corrected: "됐어.")
        }

        XCTAssertEqual(proxy.documentContextBeforeInput, "됐어. ")
        XCTAssertEqual(corrector.callCount, 1)
    }

    func testLetterAfterPeriodStillCancelsCorrection() async {
        let sleeper = ControlledSleeper()
        let proxy = MockTextDocumentProxy(text: "됬어.")
        let corrector = MockSentenceCorrector(map: ["됬어.": "됐어."])
        let coordinator = CorrectionCoordinator(
            proxy: proxy,
            corrector: corrector,
            settingsStore: makeTestSettingsStore(debounceMilliseconds: 250),
            sleeper: sleeper
        )

        coordinator.handleKeystroke(".")
        await sleeper.waitForSleepCount(1)
        proxy.documentContextBeforeInput = "됬어.가"
        coordinator.handleKeystroke("가")
        await sleeper.waitForPendingCount(0)
        sleeper.resumeAll()
        try? await Task.sleep(for: .milliseconds(20))

        XCTAssertEqual(coordinator.status, .idle)
        XCTAssertEqual(corrector.callCount, 0)
        XCTAssertEqual(proxy.documentContextBeforeInput, "됬어.가")
    }
}
