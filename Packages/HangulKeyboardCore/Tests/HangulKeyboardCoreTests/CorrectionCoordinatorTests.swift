import HangulKeyboardCore
import XCTest

@MainActor
final class CorrectionCoordinatorTests: XCTestCase {
    private func makeCoordinator(
        proxy: MockTextDocumentProxy,
        corrector: MockSentenceCorrector,
        settingsStore: SharedSettingsStore = makeTestSettingsStore(),
        sleeper: any Sleeper = ImmediateSleeper()
    ) -> CorrectionCoordinator {
        CorrectionCoordinator(
            proxy: proxy,
            corrector: corrector,
            settingsStore: settingsStore,
            sleeper: sleeper
        )
    }

    func testAutoTriggersOnPunctuation() async {
        for terminator in [".", "?", "!"] {
            let original = "됬어" + terminator
            let corrected = "됐어" + terminator
            let proxy = MockTextDocumentProxy(text: original)
            let corrector = MockSentenceCorrector(map: [original: corrected])
            let coordinator = makeCoordinator(proxy: proxy, corrector: corrector)

            coordinator.handleKeystroke(terminator)
            await waitUntil {
                coordinator.status == .corrected(original: original, corrected: corrected)
            }

            XCTAssertEqual(coordinator.status, .corrected(original: original, corrected: corrected))
            XCTAssertEqual(proxy.documentContextBeforeInput, corrected)
            XCTAssertEqual(corrector.callCount, 1)
            XCTAssertEqual(proxy.insertedTexts, [corrected])
        }
    }

    func testAutoTriggerOnReturn() async {
        let proxy = MockTextDocumentProxy(text: "됬어\n")
        let corrector = MockSentenceCorrector(map: ["됬어": "됐어"])
        let coordinator = makeCoordinator(proxy: proxy, corrector: corrector)

        coordinator.handleKeystroke("\n")
        await waitUntil {
            coordinator.status == .corrected(original: "됬어", corrected: "됐어")
        }

        XCTAssertEqual(coordinator.status, .corrected(original: "됬어", corrected: "됐어"))
        XCTAssertEqual(proxy.documentContextBeforeInput, "됐어\n")
        XCTAssertEqual(corrector.callCount, 1)
    }

    func testTriggerTogglesDisableAutoTriggers() async {
        let proxy = MockTextDocumentProxy(text: "됬어.")
        let corrector = MockSentenceCorrector(map: ["됬어.": "됐어."])
        let store = makeTestSettingsStore(
            triggerOnPunctuation: false,
            triggerOnReturn: false
        )
        let coordinator = makeCoordinator(
            proxy: proxy,
            corrector: corrector,
            settingsStore: store
        )

        coordinator.handleKeystroke(".")
        try? await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(coordinator.status, .idle)
        XCTAssertEqual(corrector.callCount, 0)
        XCTAssertEqual(proxy.documentContextBeforeInput, "됬어.")

        proxy.documentContextBeforeInput = "됬어\n"
        coordinator.handleKeystroke("\n")
        try? await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(coordinator.status, .idle)
        XCTAssertEqual(corrector.callCount, 0)
        XCTAssertEqual(proxy.documentContextBeforeInput, "됬어\n")
    }

    func testAutoCorrectDisabledSkipsAutomaticButAllowsManual() async {
        let proxy = MockTextDocumentProxy(text: "됬어.")
        let corrector = MockSentenceCorrector(map: ["됬어.": "됐어."])
        let store = makeTestSettingsStore(autoCorrectEnabled: false)
        let coordinator = makeCoordinator(
            proxy: proxy,
            corrector: corrector,
            settingsStore: store
        )

        coordinator.handleKeystroke(".")
        try? await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(coordinator.status, .idle)
        XCTAssertEqual(corrector.callCount, 0)
        XCTAssertEqual(proxy.documentContextBeforeInput, "됬어.")

        coordinator.requestManualCorrection()
        await waitUntil {
            coordinator.status == .corrected(original: "됬어.", corrected: "됐어.")
        }
        XCTAssertEqual(coordinator.status, .corrected(original: "됬어.", corrected: "됐어."))
        XCTAssertEqual(proxy.documentContextBeforeInput, "됐어.")
        XCTAssertEqual(corrector.callCount, 1)
    }

    func testRapidTriggersDebounceIntoSingleCorrection() async {
        let sleeper = ControlledSleeper()
        let proxy = MockTextDocumentProxy(text: "됬어.")
        let corrector = MockSentenceCorrector(map: ["됬어.": "됐어."])
        let store = makeTestSettingsStore(debounceMilliseconds: 250)
        let coordinator = makeCoordinator(
            proxy: proxy,
            corrector: corrector,
            settingsStore: store,
            sleeper: sleeper
        )

        coordinator.handleKeystroke(".")
        await sleeper.waitForSleepCount(1)
        XCTAssertEqual(sleeper.requestedMilliseconds, [250])
        XCTAssertEqual(coordinator.status, .waiting)
        XCTAssertEqual(corrector.callCount, 0)

        coordinator.handleKeystroke(".")
        await sleeper.waitForSleepCount(2)
        try? await Task.sleep(for: .milliseconds(10))
        await sleeper.waitForPendingCount(1)
        XCTAssertEqual(coordinator.status, .waiting)
        XCTAssertEqual(corrector.callCount, 0)

        sleeper.resumeAll()
        await waitUntil {
            coordinator.status == .corrected(original: "됬어.", corrected: "됐어.")
        }

        XCTAssertEqual(coordinator.status, .corrected(original: "됬어.", corrected: "됐어."))
        XCTAssertEqual(corrector.callCount, 1)
        XCTAssertEqual(proxy.documentContextBeforeInput, "됐어.")
    }

    func testKeystrokeCancelsPendingDebounce() async {
        let sleeper = ControlledSleeper()
        let proxy = MockTextDocumentProxy(text: "됬어.")
        let corrector = MockSentenceCorrector(map: ["됬어.": "됐어."])
        let store = makeTestSettingsStore(debounceMilliseconds: 250)
        let coordinator = makeCoordinator(
            proxy: proxy,
            corrector: corrector,
            settingsStore: store,
            sleeper: sleeper
        )

        coordinator.handleKeystroke(".")
        await sleeper.waitForSleepCount(1)
        await sleeper.waitForPendingCount(1)

        coordinator.handleKeystroke("가")
        await sleeper.waitForPendingCount(0)
        sleeper.resumeAll()
        try? await Task.sleep(for: .milliseconds(20))

        XCTAssertEqual(coordinator.status, .idle)
        XCTAssertEqual(corrector.callCount, 0)
        XCTAssertEqual(proxy.documentContextBeforeInput, "됬어.")
    }

    func testTypingCancelsInFlightCorrectionAndDiscardsLateResult() async {
        let proxy = MockTextDocumentProxy(text: "됬어.")
        let corrector = MockSentenceCorrector(
            map: ["됬어.": "됐어."],
            delayMilliseconds: 100
        )
        let coordinator = makeCoordinator(proxy: proxy, corrector: corrector)

        coordinator.handleKeystroke(".")
        await waitUntil { coordinator.status == .correcting }
        XCTAssertEqual(coordinator.status, .correcting)
        XCTAssertEqual(corrector.callCount, 1)

        coordinator.handleKeystroke("가")
        try? await Task.sleep(for: .milliseconds(150))

        XCTAssertEqual(coordinator.status, .idle)
        XCTAssertEqual(proxy.documentContextBeforeInput, "됬어.")
        XCTAssertTrue(proxy.insertedTexts.isEmpty)
        XCTAssertNil(coordinator.undoEntry)
    }

    func testManualCorrectionSkipsDebounce() async {
        let sleeper = ControlledSleeper()
        let proxy = MockTextDocumentProxy(text: "됬어.")
        let corrector = MockSentenceCorrector(map: ["됬어.": "됐어."])
        let store = makeTestSettingsStore(debounceMilliseconds: 250)
        let coordinator = makeCoordinator(
            proxy: proxy,
            corrector: corrector,
            settingsStore: store,
            sleeper: sleeper
        )

        coordinator.requestManualCorrection()
        await waitUntil {
            coordinator.status == .corrected(original: "됬어.", corrected: "됐어.")
        }

        XCTAssertEqual(coordinator.status, .corrected(original: "됬어.", corrected: "됐어."))
        XCTAssertEqual(sleeper.sleepCallCount, 0)
        XCTAssertEqual(corrector.callCount, 1)
        XCTAssertEqual(proxy.documentContextBeforeInput, "됐어.")
    }

    func testStaleContextAbortsReplacement() async {
        let proxy = MockTextDocumentProxy(text: "됬어.")
        let corrector = MockSentenceCorrector(
            map: ["됬어.": "됐어."],
            delayMilliseconds: 150
        )
        let coordinator = makeCoordinator(proxy: proxy, corrector: corrector)

        coordinator.handleKeystroke(".")
        await waitUntil { coordinator.status == .correcting }
        XCTAssertEqual(coordinator.status, .correcting)

        proxy.documentContextBeforeInput = "다른 문장."
        await waitUntil {
            if case .failed = coordinator.status { return true }
            return false
        }

        if case .failed = coordinator.status {
            // Expected stale-context failure.
        } else {
            XCTFail("Expected stale context to abort with .failed, got \(coordinator.status)")
        }
        XCTAssertEqual(proxy.documentContextBeforeInput, "다른 문장.")
        XCTAssertEqual(proxy.deleteBackwardCount, 0)
        XCTAssertTrue(proxy.insertedTexts.isEmpty)
        XCTAssertNil(coordinator.undoEntry)
    }

    func testSafeReplacementAndUndoPreserveTrailingWhitespace() async {
        let proxy = MockTextDocumentProxy(text: "됬어. ")
        let corrector = MockSentenceCorrector(map: ["됬어.": "됐어."])
        let coordinator = makeCoordinator(proxy: proxy, corrector: corrector)

        coordinator.handleKeystroke(".")
        await waitUntil {
            coordinator.status == .corrected(original: "됬어.", corrected: "됐어.")
        }

        XCTAssertEqual(proxy.documentContextBeforeInput, "됐어. ")
        XCTAssertEqual(proxy.deleteBackwardCount, 4)
        XCTAssertEqual(proxy.insertedTexts, ["됐어. "])
        XCTAssertEqual(
            coordinator.undoEntry,
            UndoEntry(original: "됬어.", corrected: "됐어.", trailingWhitespace: " ")
        )
        XCTAssertTrue(coordinator.canUndo)

        coordinator.undo()

        XCTAssertEqual(proxy.documentContextBeforeInput, "됬어. ")
        XCTAssertEqual(proxy.deleteBackwardCount, 8)
        XCTAssertEqual(proxy.insertedTexts, ["됐어. ", "됬어. "])
        XCTAssertNil(coordinator.undoEntry)
        XCTAssertFalse(coordinator.canUndo)

        let deletesBeforeSecondUndo = proxy.deleteBackwardCount
        coordinator.undo()
        XCTAssertEqual(proxy.deleteBackwardCount, deletesBeforeSecondUndo)
        XCTAssertEqual(proxy.documentContextBeforeInput, "됬어. ")
    }

    func testUndoRefusedWhenSuffixChanged() async {
        let proxy = MockTextDocumentProxy(text: "됬어.")
        let corrector = MockSentenceCorrector(map: ["됬어.": "됐어."])
        let coordinator = makeCoordinator(proxy: proxy, corrector: corrector)

        coordinator.handleKeystroke(".")
        await waitUntil {
            coordinator.status == .corrected(original: "됬어.", corrected: "됐어.")
        }
        XCTAssertTrue(coordinator.canUndo)

        proxy.documentContextBeforeInput = "다른 텍스트."
        let deletesBeforeUndo = proxy.deleteBackwardCount
        let insertsBeforeUndo = proxy.insertedTexts

        coordinator.undo()

        XCTAssertEqual(proxy.documentContextBeforeInput, "다른 텍스트.")
        XCTAssertEqual(proxy.deleteBackwardCount, deletesBeforeUndo)
        XCTAssertEqual(proxy.insertedTexts, insertsBeforeUndo)
        XCTAssertNil(coordinator.undoEntry)
        XCTAssertFalse(coordinator.canUndo)
    }

    func testAutoCorrectionIncludesMultipleSentencesAndUndoRestoresOriginal() async {
        let original = "그런것 같어. 나이 들었는데도 내력이 있어."
        let corrected = "그런 것 같아. 나이 들었는데도 매력이 있어."
        let proxy = MockTextDocumentProxy(text: original + " ")
        let corrector = MockSentenceCorrector(map: [original: corrected])
        let coordinator = makeCoordinator(proxy: proxy, corrector: corrector)

        coordinator.handleKeystroke(".")
        await waitUntil {
            coordinator.status == .corrected(original: original, corrected: corrected)
        }

        XCTAssertEqual(coordinator.status, .corrected(original: original, corrected: corrected))
        XCTAssertEqual(corrector.receivedSentences, [original])
        XCTAssertEqual(proxy.documentContextBeforeInput, corrected + " ")

        coordinator.undo()

        XCTAssertEqual(proxy.documentContextBeforeInput, original + " ")
        XCTAssertNil(coordinator.undoEntry)
        XCTAssertFalse(coordinator.canUndo)
    }

    func testAutomaticUses300CharLimitWhileManualUses500() async {
        let sentence = "가나다라마바사아자차카타파하."
        XCTAssertEqual(sentence.count, 15)
        let sentences = Array(repeating: sentence, count: 20)
        let paragraph = sentences.joined(separator: " ")
        XCTAssertEqual(paragraph.count, 319)
        XCTAssertGreaterThan(paragraph.count, 300)
        XCTAssertLessThanOrEqual(paragraph.count, 500)

        let autoProxy = MockTextDocumentProxy(text: paragraph)
        let autoCorrector = MockSentenceCorrector()
        let autoCoordinator = makeCoordinator(proxy: autoProxy, corrector: autoCorrector)

        autoCoordinator.handleKeystroke(".")
        await waitUntil { autoCorrector.callCount == 1 }
        await waitUntil { autoCoordinator.status == .unchanged }

        let expectedAutoBody = sentences[2...].joined(separator: " ")
        XCTAssertEqual(expectedAutoBody.count, 287)
        XCTAssertEqual(autoCorrector.receivedSentences, [expectedAutoBody])
        XCTAssertEqual(autoCorrector.receivedSentences.first?.count, 287)

        let manualProxy = MockTextDocumentProxy(text: paragraph)
        let manualCorrector = MockSentenceCorrector()
        let manualCoordinator = makeCoordinator(proxy: manualProxy, corrector: manualCorrector)

        manualCoordinator.requestManualCorrection()
        await waitUntil { manualCorrector.callCount == 1 }
        await waitUntil { manualCoordinator.status == .unchanged }

        XCTAssertEqual(manualCorrector.receivedSentences, [paragraph])
        XCTAssertEqual(manualCorrector.receivedSentences.first?.count, 319)
    }

    func testTypingInvalidatesUndo() async {
        let proxy = MockTextDocumentProxy(text: "됬어.")
        let corrector = MockSentenceCorrector(map: ["됬어.": "됐어."])
        let coordinator = makeCoordinator(proxy: proxy, corrector: corrector)

        coordinator.handleKeystroke(".")
        await waitUntil {
            coordinator.status == .corrected(original: "됬어.", corrected: "됐어.")
        }
        XCTAssertTrue(coordinator.canUndo)

        coordinator.handleKeystroke("가")

        XCTAssertNil(coordinator.undoEntry)
        XCTAssertFalse(coordinator.canUndo)
        XCTAssertEqual(coordinator.status, .idle)
        XCTAssertEqual(proxy.documentContextBeforeInput, "됐어.")
    }


    func testAutomaticCorrectionSkipsTrivialReplyWithoutCallingCorrector() async {
        for text in ["응.", "ㅋㅋ.", "123.", "네!"] {
            let proxy = MockTextDocumentProxy(text: text)
            let corrector = MockSentenceCorrector(map: [text: "바뀐 문장"])
            let coordinator = makeCoordinator(proxy: proxy, corrector: corrector)

            coordinator.handleKeystroke(String(text.last ?? "."))
            await waitUntil { coordinator.status == .unchanged }

            XCTAssertEqual(coordinator.status, .unchanged, text)
            XCTAssertEqual(corrector.callCount, 0, text)
            XCTAssertEqual(proxy.documentContextBeforeInput, text, text)
            XCTAssertNil(coordinator.undoEntry, text)
        }
    }

    func testManualCorrectionStillCallsCorrectorForTrivialReply() async {
        let proxy = MockTextDocumentProxy(text: "응.")
        let corrector = MockSentenceCorrector(map: ["응.": "응."])
        let coordinator = makeCoordinator(proxy: proxy, corrector: corrector)

        coordinator.requestManualCorrection()
        await waitUntil { corrector.callCount == 1 && coordinator.status == .unchanged }

        XCTAssertEqual(corrector.callCount, 1)
        XCTAssertEqual(corrector.receivedSentences, ["응."])
        XCTAssertEqual(coordinator.status, .unchanged)
        XCTAssertEqual(proxy.documentContextBeforeInput, "응.")
    }

    func testUnavailableCorrectorAndAllAvailabilityCasesReportUnavailableWithoutChanges() async {
        let cases: [CorrectorAvailability] = [
            .unsupportedOS,
            .deviceNotEligible,
            .appleIntelligenceNotEnabled,
            .modelNotReady,
            .unavailable("테스트 불가")
        ]

        for availability in cases {
            let proxy = MockTextDocumentProxy(text: "됬어.")
            let corrector = MockSentenceCorrector(
                availability: availability,
                map: ["됬어.": "됐어."]
            )
            let coordinator = makeCoordinator(proxy: proxy, corrector: corrector)

            coordinator.handleKeystroke(".")
            await waitUntil {
                if case .unavailable = coordinator.status { return true }
                return false
            }

            if case .unavailable(let message) = coordinator.status {
                XCTAssertFalse(message.isEmpty)
            } else {
                XCTFail("Expected .unavailable for \(availability), got \(coordinator.status)")
            }
            XCTAssertEqual(corrector.callCount, 0)
            XCTAssertEqual(proxy.documentContextBeforeInput, "됬어.")
            XCTAssertTrue(proxy.insertedTexts.isEmpty)
            XCTAssertNil(coordinator.undoEntry)
        }

        let proxy = MockTextDocumentProxy(text: "됬어.")
        let fallbackCorrector = UnavailableSentenceCorrector()
        let fallbackCoordinator = CorrectionCoordinator(
            proxy: proxy,
            corrector: fallbackCorrector,
            settingsStore: makeTestSettingsStore(),
            sleeper: ImmediateSleeper()
        )
        fallbackCoordinator.requestManualCorrection()
        await waitUntil {
            if case .unavailable = fallbackCoordinator.status { return true }
            return false
        }
        if case .unavailable = fallbackCoordinator.status {
            // Expected.
        } else {
            XCTFail("Expected .unavailable for UnavailableSentenceCorrector")
        }
        XCTAssertEqual(proxy.documentContextBeforeInput, "됬어.")
        XCTAssertTrue(proxy.insertedTexts.isEmpty)
    }

    func testUnavailableSentenceCorrectorThrowsUnavailable() async {
        let corrector = UnavailableSentenceCorrector()
        XCTAssertEqual(corrector.availability, .unsupportedOS)
        do {
            _ = try await corrector.correct("됬어.")
            XCTFail("Expected unavailable error")
        } catch let error as CorrectionError {
            if case .unavailable = error {
                // Expected.
            } else {
                XCTFail("Unexpected error: \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testCorrectorFailureReportsFailedStatus() async {
        let proxy = MockTextDocumentProxy(text: "됬어.")
        let corrector = MockSentenceCorrector(
            map: ["됬어.": "됐어."],
            error: CorrectionError.generationFailed("모델 오류")
        )
        let coordinator = CorrectionCoordinator(
            proxy: proxy,
            corrector: corrector,
            settingsStore: makeTestSettingsStore(),
            sleeper: ImmediateSleeper()
        )

        coordinator.handleKeystroke(".")
        await waitUntil {
            if case .failed = coordinator.status { return true }
            return false
        }

        if case .failed = coordinator.status {
            // Expected.
        } else {
            XCTFail("Expected .failed, got \(coordinator.status)")
        }
        XCTAssertEqual(proxy.documentContextBeforeInput, "됬어.")
        XCTAssertTrue(proxy.insertedTexts.isEmpty)
        XCTAssertNil(coordinator.undoEntry)
    }

    func testRefreshSettingsPicksUpSharedChanges() async {
        let proxy = MockTextDocumentProxy(text: "됬어.")
        let corrector = MockSentenceCorrector(map: ["됬어.": "됐어."])
        let store = makeTestSettingsStore(autoCorrectEnabled: true)
        let coordinator = makeCoordinator(
            proxy: proxy,
            corrector: corrector,
            settingsStore: store
        )

        store.setAutoCorrectEnabled(false)
        coordinator.refreshSettings()
        coordinator.handleKeystroke(".")
        try? await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(coordinator.status, .idle)
        XCTAssertEqual(corrector.callCount, 0)

        store.setAutoCorrectEnabled(true)
        coordinator.refreshSettings()
        coordinator.handleKeystroke(".")
        await waitUntil {
            coordinator.status == .corrected(original: "됬어.", corrected: "됐어.")
        }
        XCTAssertEqual(proxy.documentContextBeforeInput, "됐어.")
    }

    func testCancelAndExternalContextChangeResetState() async {
        let sleeper = ControlledSleeper()
        let proxy = MockTextDocumentProxy(text: "됬어.")
        let corrector = MockSentenceCorrector(map: ["됬어.": "됐어."])
        let coordinator = makeCoordinator(
            proxy: proxy,
            corrector: corrector,
            settingsStore: makeTestSettingsStore(debounceMilliseconds: 250),
            sleeper: sleeper
        )

        coordinator.handleKeystroke(".")
        await sleeper.waitForSleepCount(1)
        XCTAssertEqual(coordinator.status, .waiting)

        coordinator.cancel()
        await sleeper.waitForPendingCount(0)
        XCTAssertEqual(coordinator.status, .idle)

        coordinator.handleKeystroke(".")
        await sleeper.waitForSleepCount(2)
        coordinator.notifyExternalContextChange()
        await sleeper.waitForPendingCount(0)
        XCTAssertEqual(coordinator.status, .idle)
        XCTAssertNil(coordinator.undoEntry)
        XCTAssertEqual(corrector.callCount, 0)
    }
    func testReplacementUndoAndAIApplyUseSingleReplaceTrailingCall() async throws {
        let proxy = MockTextDocumentProxy(text: "됬어. ")
        let corrector = MockSentenceCorrector(map: ["됬어.": "됐어."])
        let coordinator = makeCoordinator(proxy: proxy, corrector: corrector)

        coordinator.handleKeystroke(".")
        await waitUntil {
            coordinator.status == .corrected(original: "됬어.", corrected: "됐어.")
        }
        XCTAssertEqual(proxy.replaceTrailingCallCount, 1)
        XCTAssertEqual(proxy.documentContextBeforeInput, "됐어. ")

        coordinator.undo()
        XCTAssertEqual(proxy.replaceTrailingCallCount, 2)
        XCTAssertEqual(proxy.documentContextBeforeInput, "됬어. ")

        let target = try XCTUnwrap(
            AIEditorTargetExtractor.extract(from: proxy.documentContextBeforeInput)
        )
        XCTAssertTrue(
            coordinator.applyAIEditorResult(target: target, transformed: "새 문장.")
        )
        XCTAssertEqual(proxy.replaceTrailingCallCount, 3)
        XCTAssertEqual(proxy.documentContextBeforeInput, "새 문장. ")
    }

    func testDefaultReplaceTrailingDeletesThenInserts() {
        let proxy = DefaultReplaceTrailingProxy(text: "abcd")
        proxy.replaceTrailing(deleteCount: 2, with: "XY")
        XCTAssertEqual(proxy.operations, ["delete", "delete", "insert:XY"])
        XCTAssertEqual(proxy.documentContextBeforeInput, "abXY")
    }

    func testInitAndReloadCorrectorDoNotReadKeyStore() {
        let store = makeTestSettingsStore(consentGranted: true)
        let keyStore = CountingAPIKeyStore(keys: [.gemini: "gemini-test-key"])
        let coordinator = CorrectionCoordinator(
            proxy: MockTextDocumentProxy(text: "됬어."),
            settingsStore: store,
            sleeper: ImmediateSleeper(),
            keyStore: keyStore
        )

        XCTAssertEqual(keyStore.readCount, 0)
        coordinator.reloadCorrector()
        XCTAssertEqual(keyStore.readCount, 0)

        XCTAssertEqual(coordinator.correctorAvailability, .available)
        XCTAssertEqual(keyStore.readProviders, [.managedProxy, .gemini])
    }

    func testNextCorrectionAfterReloadUsesNewlySelectedProvider() async {
        let store = makeTestSettingsStore(consentGranted: true)
        let keyStore = CountingAPIKeyStore(keys: [.gemini: "gemini-test-key"])
        let coordinator = CorrectionCoordinator(
            proxy: MockTextDocumentProxy(text: "됬어."),
            settingsStore: store,
            sleeper: ImmediateSleeper(),
            keyStore: keyStore
        )
        XCTAssertEqual(coordinator.correctorAvailability, .available)
        XCTAssertEqual(keyStore.readProviders, [.managedProxy, .gemini])

        store.setSelectedProvider(.openai)
        coordinator.reloadCorrector()
        XCTAssertEqual(keyStore.readProviders, [.managedProxy, .gemini])

        coordinator.requestManualCorrection()
        await waitUntil {
            if case .unavailable = coordinator.status { return true }
            return false
        }

        XCTAssertEqual(
            coordinator.status,
            .unavailable("OpenAI API 키가 설정되지 않았습니다.")
        )
        XCTAssertEqual(
            keyStore.readProviders,
            [.managedProxy, .gemini, .managedProxy, .openai]
        )
    }
}

private final class DefaultReplaceTrailingProxy: TextDocumentProxying {
    var documentContextBeforeInput: String?
    private(set) var operations: [String] = []

    init(text: String) {
        self.documentContextBeforeInput = text
    }

    func insertText(_ text: String) {
        operations.append("insert:\(text)")
        documentContextBeforeInput = (documentContextBeforeInput ?? "") + text
    }

    func deleteBackward() {
        operations.append("delete")
        if let text = documentContextBeforeInput, !text.isEmpty {
            documentContextBeforeInput = String(text.dropLast())
        }
    }
}
