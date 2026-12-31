import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import HangulKeyboardCore
import XCTest

private final class AIEditorCaptureBox: @unchecked Sendable {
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

private func aieditorBodyData(of request: URLRequest) -> Data? {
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

private func claudeResponseData(text: String) throws -> Data {
    let object: [String: Any] = [
        "content": [["type": "text", "text": text]]
    ]
    return try JSONSerialization.data(withJSONObject: object)
}

private func geminiResponseData(text: String) throws -> Data {
    let object: [String: Any] = [
        "candidates": [
            ["content": ["parts": [["text": text]]]]
        ]
    ]
    return try JSONSerialization.data(withJSONObject: object)
}

private func openAIResponseData(text: String) throws -> Data {
    let object: [String: Any] = [
        "choices": [
            ["message": ["role": "assistant", "content": text]]
        ]
    ]
    return try JSONSerialization.data(withJSONObject: object)
}

private func managedProxyTransformData(result: String) throws -> Data {
    let object: [String: Any] = [
        "result": result,
        "usage": [
            "dailyUsed": 1,
            "dailyLimit": 250,
            "monthlyUsed": 1,
            "monthlyLimit": 5000
        ]
    ]
    return try JSONSerialization.data(withJSONObject: object)
}

private func makeHTTPResponse(
    for request: URLRequest,
    status: Int = 200
) -> HTTPURLResponse {
    let url = request.url ?? URL(string: "https://example.invalid")!
    return HTTPURLResponse(
        url: url,
        statusCode: status,
        httpVersion: nil,
        headerFields: ["Content-Type": "application/json"]
    )!
}

private func makeIsolatedDefaults(prefix: String) -> (defaults: UserDefaults, suiteName: String) {
    let suiteName = "HangulKeyboardCoreTests.\(prefix).\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName) ?? .standard
    defaults.removePersistentDomain(forName: suiteName)
    return (defaults, suiteName)
}

final class AIEditorTests: XCTestCase {
    // MARK: - Prompt building

    func testDisplayNamesAndPromptNames() {
        XCTAssertEqual(
            AIEditorTab.allCases.map(\.displayName),
            ["수정", "스타일", "번역"]
        )
        XCTAssertEqual(
            StylePreset.allCases.map(\.displayName),
            ["비즈니스", "친근하게", "간결하게", "정중하게", "유머"]
        )
        XCTAssertEqual(
            TranslationLanguage.allCases.map(\.displayName),
            ["영어", "일본어", "중국어", "한국어", "스페인어"]
        )
        XCTAssertEqual(TranslationLanguage.english.promptName, "English")
        XCTAssertEqual(TranslationLanguage.japanese.promptName, "Japanese")
        XCTAssertEqual(TranslationLanguage.chinese.promptName, "Simplified Chinese")
        XCTAssertEqual(TranslationLanguage.korean.promptName, "Korean")
        XCTAssertEqual(TranslationLanguage.spanish.promptName, "Spanish")
    }

    func testTabIconNames() {
        XCTAssertEqual(
            AIEditorTab.allCases.map(\.iconName),
            ["wand.and.stars", "sparkles", "globe"]
        )
        XCTAssertEqual(AIEditorTab.correct.iconName, "wand.and.stars")
        XCTAssertEqual(AIEditorTab.style.iconName, "sparkles")
        XCTAssertEqual(AIEditorTab.translate.iconName, "globe")
    }

    func testStylePresetEmojis() {
        XCTAssertEqual(
            StylePreset.allCases.map(\.emoji),
            ["💼", "😊", "🎯", "🙇", "😄"]
        )
        XCTAssertEqual(StylePreset.business.emoji, "💼")
        XCTAssertEqual(StylePreset.friendly.emoji, "😊")
        XCTAssertEqual(StylePreset.concise.emoji, "🎯")
        XCTAssertEqual(StylePreset.polite.emoji, "🙇")
        XCTAssertEqual(StylePreset.witty.emoji, "😄")
    }

    func testTranslationLanguageEmojis() {
        XCTAssertEqual(
            TranslationLanguage.allCases.map(\.emoji),
            ["🇺🇸", "🇯🇵", "🇨🇳", "🇰🇷", "🇪🇸"]
        )
        XCTAssertEqual(TranslationLanguage.english.emoji, "🇺🇸")
        XCTAssertEqual(TranslationLanguage.japanese.emoji, "🇯🇵")
        XCTAssertEqual(TranslationLanguage.chinese.emoji, "🇨🇳")
        XCTAssertEqual(TranslationLanguage.korean.emoji, "🇰🇷")
        XCTAssertEqual(TranslationLanguage.spanish.emoji, "🇪🇸")
        XCTAssertEqual(TranslationLanguage.allCases.map(\.flag), TranslationLanguage.allCases.map(\.emoji))
    }

    func testSystemPromptsForAllTabsEndWithOutputOnlyInstruction() {
        let correct = TextTransformRequest(text: "안녕하세요.", mode: .correct)
        let correctPrompt = TextTransformPromptBuilder.systemPrompt(for: correct)
        XCTAssertTrue(correctPrompt.contains("맞춤법"))
        XCTAssertTrue(correctPrompt.contains("띄어쓰기"))
        XCTAssertTrue(correctPrompt.contains("문법"))
        XCTAssertTrue(correctPrompt.contains("어색한 표현"))
        XCTAssertTrue(correctPrompt.contains("말투"))
        XCTAssertTrue(correctPrompt.contains("언어"))
        XCTAssertTrue(correctPrompt.hasSuffix(TextTransformPromptBuilder.outputOnlyInstruction))

        let style = TextTransformRequest(text: "안녕하세요.", mode: .style, style: .friendly)
        let stylePrompt = TextTransformPromptBuilder.systemPrompt(for: style)
        XCTAssertTrue(stylePrompt.contains("부드럽고 친근한 말투"))
        XCTAssertTrue(stylePrompt.hasSuffix(TextTransformPromptBuilder.outputOnlyInstruction))

        let translate = TextTransformRequest(text: "안녕하세요.", mode: .translate, language: .japanese)
        let translatePrompt = TextTransformPromptBuilder.systemPrompt(for: translate)
        XCTAssertTrue(translatePrompt.contains("번역"))
        XCTAssertTrue(translatePrompt.contains("Japanese"))
        XCTAssertTrue(translatePrompt.contains("줄바꿈"))
        XCTAssertTrue(translatePrompt.hasSuffix(TextTransformPromptBuilder.outputOnlyInstruction))

        for request in [correct, style, translate] {
            XCTAssertEqual(TextTransformPromptBuilder.maxOutputTokens(for: request), 1024)
            XCTAssertEqual(
                TextTransformPromptBuilder.userPrompt(for: request),
                "[변환 대상]\n\(request.text)"
            )
        }
    }

    func testEveryStylePresetIsIncludedInPrompt() {
        for style in StylePreset.allCases {
            let request = TextTransformRequest(text: "안녕하세요.", mode: .style, style: style)
            let prompt = TextTransformPromptBuilder.systemPrompt(for: request)
            XCTAssertTrue(prompt.contains(style.promptDescription), style.rawValue)
            XCTAssertTrue(prompt.contains("의미와 언어는 유지"), style.rawValue)
            XCTAssertTrue(prompt.hasSuffix(TextTransformPromptBuilder.outputOnlyInstruction))
        }
    }

    func testEveryLanguageIsIncludedInPrompt() {
        for language in TranslationLanguage.allCases {
            let request = TextTransformRequest(
                text: "안녕하세요.",
                mode: .translate,
                language: language
            )
            let prompt = TextTransformPromptBuilder.systemPrompt(for: request)
            XCTAssertTrue(prompt.contains(language.promptName), language.rawValue)
            XCTAssertTrue(prompt.contains("줄바꿈"), language.rawValue)
            XCTAssertTrue(prompt.hasSuffix(TextTransformPromptBuilder.outputOnlyInstruction))
        }
    }

    func testEmojiToggleAddsAndRemovesRule() {
        let off = TextTransformRequest(text: "안녕하세요.", mode: .correct, emojify: false)
        let offPrompt = TextTransformPromptBuilder.systemPrompt(for: off)
        XCTAssertFalse(offPrompt.contains("이모지"))
        XCTAssertFalse(offPrompt.contains("1~3개"))

        let on = TextTransformRequest(text: "안녕하세요.", mode: .correct, emojify: true)
        let onPrompt = TextTransformPromptBuilder.systemPrompt(for: on)
        XCTAssertTrue(onPrompt.contains("이모지"))
        XCTAssertTrue(onPrompt.contains("1~3개"))
        XCTAssertTrue(onPrompt.hasSuffix(TextTransformPromptBuilder.outputOnlyInstruction))
    }

    func testHintsIncludeBoundedProtectedWordsAndToneWithoutRecentSentences() {
        let hints = CorrectionHints(
            recentSentences: ["이전 문장은 보내지 않습니다."],
            protectedWords: ["유비온", "노리"],
            tone: .polite
        )
        let correct = TextTransformRequest(
            text: "안녕하세요.",
            mode: .correct,
            hints: hints
        )
        let correctPrompt = TextTransformPromptBuilder.systemPrompt(for: correct)
        XCTAssertTrue(correctPrompt.contains("[보호 단어]\n유비온\n노리"))
        XCTAssertTrue(correctPrompt.contains("존댓말 유지"))
        XCTAssertFalse(correctPrompt.contains("이전 문장은 보내지 않습니다."))
        XCTAssertTrue(correctPrompt.hasSuffix(TextTransformPromptBuilder.outputOnlyInstruction))

        let style = TextTransformRequest(
            text: "안녕하세요.",
            mode: .style,
            style: .business,
            hints: hints
        )
        let stylePrompt = TextTransformPromptBuilder.systemPrompt(for: style)
        XCTAssertTrue(stylePrompt.contains("[보호 단어]"))
        XCTAssertTrue(stylePrompt.contains("존댓말 유지"))

        let translate = TextTransformRequest(
            text: "안녕하세요.",
            mode: .translate,
            hints: hints
        )
        let translatePrompt = TextTransformPromptBuilder.systemPrompt(for: translate)
        XCTAssertTrue(translatePrompt.contains("[보호 단어]"))
        XCTAssertFalse(translatePrompt.contains("존댓말 유지"))
        XCTAssertFalse(translatePrompt.contains("이전 문장은 보내지 않습니다."))

        let autoHints = CorrectionHints(protectedWords: [], tone: .auto)
        let autoPrompt = TextTransformPromptBuilder.systemPrompt(
            for: TextTransformRequest(text: "안녕", mode: .correct, hints: autoHints)
        )
        XCTAssertFalse(autoPrompt.contains("말투 설정"))
        XCTAssertFalse(autoPrompt.contains("[보호 단어]"))

        let manyWords = (0..<60).map { "보호단어" + String(format: "%02d", $0) + String(repeating: "가", count: 40) }
        let bounded = CorrectionHints(protectedWords: manyWords, tone: .casual)
        XCTAssertLessThanOrEqual(bounded.protectedWords.count, 40)
        XCTAssertTrue(bounded.protectedWords.allSatisfy { $0.count <= 30 })
        XCTAssertLessThanOrEqual(
            bounded.protectedWords.reduce(0) { $0 + $1.count },
            360
        )
        let boundedPrompt = TextTransformPromptBuilder.systemPrompt(
            for: TextTransformRequest(text: "안녕", mode: .correct, hints: bounded)
        )
        XCTAssertTrue(boundedPrompt.contains("[보호 단어]"))
        for word in bounded.protectedWords {
            XCTAssertTrue(boundedPrompt.contains(word))
        }
    }

    func testInputCappingKeepsLastFiveHundredCharactersTrimmed() {
        let prefix = "앞부분 "
        let long = "  " + prefix + String(repeating: "가", count: 600) + " \n"
        let capped = TextTransformPromptBuilder.cappedInput(long)
        XCTAssertEqual(capped.count, 500)
        XCTAssertEqual(capped, String(repeating: "가", count: 500))

        let exact = "  " + String(repeating: "나", count: 500) + "\n"
        XCTAssertEqual(TextTransformPromptBuilder.cappedInput(exact), String(repeating: "나", count: 500))

        let request = TextTransformRequest(
            text: prefix + String(repeating: "다", count: 600),
            mode: .correct
        )
        let prompt = TextTransformPromptBuilder.userPrompt(for: request)
        XCTAssertTrue(prompt.hasPrefix("[변환 대상]\n"))
        XCTAssertFalse(prompt.contains(prefix))
        XCTAssertEqual(prompt, "[변환 대상]\n" + String(repeating: "다", count: 500))
    }

    func testOutputCleaningAndAcceptability() {
        XCTAssertEqual(
            TextTransformPromptBuilder.cleanOutput(
                "```text\n안녕하세요.\n```",
                original: "안녕하세요"
            ),
            "안녕하세요."
        )
        XCTAssertEqual(
            TextTransformPromptBuilder.cleanOutput(
                "\"안녕하세요.\"",
                original: "안녕하세요"
            ),
            "안녕하세요."
        )
        XCTAssertEqual(
            TextTransformPromptBuilder.cleanOutput(
                "\u{201C}안녕하세요.\u{201D}",
                original: "안녕하세요"
            ),
            "안녕하세요."
        )
        XCTAssertEqual(
            TextTransformPromptBuilder.cleanOutput(
                "\"안녕하세요.\"",
                original: "\"안녕하세요.\""
            ),
            "\"안녕하세요.\""
        )
        XCTAssertFalse(TextTransformPromptBuilder.isAcceptableOutput(""))
        XCTAssertFalse(TextTransformPromptBuilder.isAcceptableOutput("   \n"))
        XCTAssertTrue(
            TextTransformPromptBuilder.isAcceptableOutput(String(repeating: "가", count: 2000))
        )
        XCTAssertFalse(
            TextTransformPromptBuilder.isAcceptableOutput(String(repeating: "가", count: 2001))
        )
    }

    // MARK: - Preferences

    func testPreferencesPersistenceRememberOnAndOff() {
        let (defaults, suiteName) = makeIsolatedDefaults(prefix: "AIEditorPrefs")
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = AIEditorPreferencesStore(defaults: defaults)
        XCTAssertEqual(store.load(), AIEditorPreferences())
        XCTAssertEqual(store.initialConfig(), AIEditorPreferences())

        store.record(tab: .style, style: .witty, language: .spanish, emojify: true)
        let saved = AIEditorPreferences(
            rememberLastAIEditorConfig: true,
            lastTab: .style,
            lastStyle: .witty,
            lastLanguage: .spanish,
            lastEmojify: true
        )
        XCTAssertEqual(store.load(), saved)
        XCTAssertEqual(store.initialConfig(), saved)

        let reloaded = AIEditorPreferencesStore(defaults: defaults)
        XCTAssertEqual(reloaded.load(), saved)

        reloaded.setRememberLastAIEditorConfig(false)
        reloaded.record(tab: .translate, style: .polite, language: .korean, emojify: false)
        XCTAssertEqual(reloaded.load().lastTab, .style)
        XCTAssertEqual(
            reloaded.initialConfig(),
            AIEditorPreferences(rememberLastAIEditorConfig: false)
        )

        reloaded.setRememberLastAIEditorConfig(true)
        XCTAssertEqual(reloaded.initialConfig(), saved)

        reloaded.record(tab: .translate, style: .polite, language: .korean, emojify: false)
        XCTAssertEqual(reloaded.load().lastTab, .translate)
        XCTAssertEqual(reloaded.load().lastLanguage, .korean)

        reloaded.reset()
        XCTAssertEqual(reloaded.load(), AIEditorPreferences())
    }

    func testInvalidStoredRawValuesFallBackToDefaults() {
        let (defaults, suiteName) = makeIsolatedDefaults(prefix: "AIEditorInvalid")
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("invalid-tab", forKey: AIEditorPreferencesStore.lastTabKey)
        defaults.set("invalid-style", forKey: AIEditorPreferencesStore.lastStyleKey)
        defaults.set("invalid-language", forKey: AIEditorPreferencesStore.lastLanguageKey)
        defaults.set(false, forKey: AIEditorPreferencesStore.rememberKey)
        let store = AIEditorPreferencesStore(defaults: defaults)
        let loaded = store.load()
        XCTAssertEqual(loaded.lastTab, .correct)
        XCTAssertEqual(loaded.lastStyle, .business)
        XCTAssertEqual(loaded.lastLanguage, .english)
        XCTAssertEqual(loaded.lastEmojify, false)
        XCTAssertFalse(loaded.rememberLastAIEditorConfig)
    }

    // MARK: - Target extraction

    func testTargetExtractionTakesCurrentParagraphAndTrailingWhitespace() {
        let target = AIEditorTargetExtractor.extract(from: "첫 줄\n둘째 문장  ")
        XCTAssertEqual(target, AIEditorTarget(body: "둘째 문장", trailingWhitespace: "  "))

        let noNewline = AIEditorTargetExtractor.extract(from: "안녕하세요 ")
        XCTAssertEqual(noNewline, AIEditorTarget(body: "안녕하세요", trailingWhitespace: " "))

        let indented = AIEditorTargetExtractor.extract(from: "첫 줄\n  \t둘째 문장  ")
        XCTAssertEqual(indented, AIEditorTarget(body: "둘째 문장", trailingWhitespace: "  "))

        let leadingOnly = AIEditorTargetExtractor.extract(from: "   \t")
        XCTAssertNil(leadingOnly)

        let newlineOnly = AIEditorTargetExtractor.extract(from: "첫 줄\n")
        XCTAssertNil(newlineOnly)

        XCTAssertNil(AIEditorTargetExtractor.extract(from: nil))
        XCTAssertNil(AIEditorTargetExtractor.extract(from: ""))
        XCTAssertNil(AIEditorTargetExtractor.extract(from: "   \n\t "))
    }

    func testTargetExtractionCapsAtFiveHundredCharacters() {
        let long = String(repeating: "가", count: 600)
        let capped = AIEditorTargetExtractor.extract(from: long + " ")
        XCTAssertEqual(capped?.body.count, 500)
        XCTAssertEqual(capped?.body, String(repeating: "가", count: 500))
        XCTAssertEqual(capped?.trailingWhitespace, " ")

        let withBoundary = String(repeating: "a", count: 100)
            + String(repeating: "b", count: 10)
            + " "
            + String(repeating: "c", count: 489)
        XCTAssertEqual(withBoundary.count, 600)
        let boundaryTarget = AIEditorTargetExtractor.extract(from: withBoundary)
        XCTAssertEqual(boundaryTarget?.body, String(repeating: "c", count: 489))

        let boundaryPastSearchWindow = String(repeating: "a", count: 100)
            + String(repeating: "b", count: 50)
            + " "
            + String(repeating: "c", count: 449)
        let pastWindow = AIEditorTargetExtractor.extract(from: boundaryPastSearchWindow)
        XCTAssertEqual(pastWindow?.body.count, 500)
        XCTAssertTrue(pastWindow?.body.hasPrefix("bbbb") == true)
    }

    // MARK: - Coordinator

    @MainActor
    func testCoordinatorApplyAndUndoDoesNotLearnPersonalization() async throws {
        let (defaults, suiteName) = makeIsolatedDefaults(prefix: "AIEditorCoordinator")
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileStore = PersonalizationStore(defaults: defaults)
        let proxy = MockTextDocumentProxy(text: "원래 문장. ")
        let coordinator = CorrectionCoordinator(
            proxy: proxy,
            corrector: MockSentenceCorrector(),
            settingsStore: makeTestSettingsStore(),
            sleeper: ImmediateSleeper(),
            personalizationStore: profileStore
        )

        let target = try XCTUnwrap(coordinator.aiEditorTarget())
        XCTAssertEqual(target, AIEditorTarget(body: "원래 문장.", trailingWhitespace: " "))
        XCTAssertTrue(
            coordinator.applyAIEditorResult(target: target, transformed: "새로운 문장.")
        )
        XCTAssertEqual(proxy.documentContextBeforeInput, "새로운 문장. ")
        XCTAssertEqual(
            coordinator.status,
            .corrected(original: "원래 문장.", corrected: "새로운 문장.")
        )
        XCTAssertEqual(
            coordinator.undoEntry,
            UndoEntry(
                original: "원래 문장.",
                corrected: "새로운 문장.",
                trailingWhitespace: " ",
                learnsPersonalization: false
            )
        )
        XCTAssertTrue(coordinator.canUndo)

        coordinator.undo()
        XCTAssertEqual(proxy.documentContextBeforeInput, "원래 문장. ")
        XCTAssertNil(coordinator.undoEntry)
        XCTAssertTrue(profileStore.load().words.isEmpty)
        XCTAssertTrue(profileStore.load().enabled)
    }

    @MainActor
    func testCoordinatorApplyRefusesStaleContextAndSkipsIdenticalEdit() async throws {
        let proxy = MockTextDocumentProxy(text: "원래 문장. ")
        let coordinator = CorrectionCoordinator(
            proxy: proxy,
            corrector: MockSentenceCorrector(),
            settingsStore: makeTestSettingsStore(),
            sleeper: ImmediateSleeper()
        )
        let target = try XCTUnwrap(coordinator.aiEditorTarget())

        XCTAssertTrue(
            coordinator.applyAIEditorResult(target: target, transformed: target.body)
        )
        XCTAssertEqual(proxy.deleteBackwardCount, 0)
        XCTAssertTrue(proxy.insertedTexts.isEmpty)
        XCTAssertFalse(coordinator.canUndo)
        XCTAssertEqual(coordinator.status, .idle)

        proxy.documentContextBeforeInput = "다른 문장. "
        XCTAssertFalse(
            coordinator.applyAIEditorResult(target: target, transformed: "새 문장.")
        )
        XCTAssertEqual(proxy.deleteBackwardCount, 0)
        XCTAssertTrue(proxy.insertedTexts.isEmpty)
        XCTAssertFalse(coordinator.canUndo)
    }

    @MainActor
    func testCoordinatorTargetAndHintsRespectSensitiveAndDisabledPersonalization() async throws {
        let sensitiveProxy = MockTextDocumentProxy(
            text: "비밀번호",
            inputTraits: InputTraits(isSecureTextEntry: true)
        )
        let sensitiveCoordinator = CorrectionCoordinator(
            proxy: sensitiveProxy,
            corrector: MockSentenceCorrector(),
            settingsStore: makeTestSettingsStore(),
            sleeper: ImmediateSleeper()
        )
        XCTAssertTrue(sensitiveCoordinator.isSensitiveInput)
        XCTAssertNil(sensitiveCoordinator.aiEditorTarget())
        XCTAssertNil(sensitiveCoordinator.aiEditorHints())

        let (defaults, suiteName) = makeIsolatedDefaults(prefix: "AIEditorHints")
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileStore = PersonalizationStore(defaults: defaults)
        profileStore.addManualWord("유비온")
        profileStore.setTone(.polite)
        let proxy = MockTextDocumentProxy(text: "유비온 문장입니다.")
        let coordinator = CorrectionCoordinator(
            proxy: proxy,
            corrector: MockSentenceCorrector(),
            settingsStore: makeTestSettingsStore(),
            sleeper: ImmediateSleeper(),
            personalizationStore: profileStore
        )
        let hints = try XCTUnwrap(coordinator.aiEditorHints())
        XCTAssertEqual(hints.protectedWords, ["유비온"])
        XCTAssertEqual(hints.tone, .polite)
        XCTAssertTrue(hints.recentSentences.isEmpty)

        profileStore.setEnabled(false)
        XCTAssertNil(coordinator.aiEditorHints())
    }

    @MainActor
    func testCoordinatorTransformerFactoryMatchesSelectedProvider() async throws {
        let store = makeTestSettingsStore(consentGranted: true)
        store.setSelectedProvider(.claude)
        let keyStore = InMemoryAPIKeyStore(keys: [.claude: "claude-key"])
        let coordinator = CorrectionCoordinator(
            proxy: MockTextDocumentProxy(text: "안녕하세요."),
            corrector: MockSentenceCorrector(),
            settingsStore: store,
            sleeper: ImmediateSleeper(),
            keyStore: keyStore
        )
        XCTAssertTrue(
            SentenceCorrectorFactory.unwrapped(
                coordinator.makeAIEditorTransformer()
            ) is ClaudeSentenceCorrector
        )

        store.setSelectedProvider(.appleIntelligence)
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            XCTAssertTrue(
                SentenceCorrectorFactory.unwrapped(
                    coordinator.makeAIEditorTransformer()
                ) is FoundationModelsSentenceCorrector
            )
        } else {
            XCTAssertTrue(
                SentenceCorrectorFactory.unwrapped(
                    coordinator.makeAIEditorTransformer()
                ) is UnavailableSentenceCorrector
            )
        }
        #else
        XCTAssertTrue(
            SentenceCorrectorFactory.unwrapped(
                coordinator.makeAIEditorTransformer()
            ) is UnavailableSentenceCorrector
        )
        #endif
    }

    // MARK: - Providers

    func testClaudeTransformSendsPromptAndAcceptsLengthChange() async throws {
        let capture = AIEditorCaptureBox()
        let responseData = try claudeResponseData(text: String(repeating: "가", count: 80))
        let corrector = ClaudeSentenceCorrector(
            apiKey: "test-anthropic-key",
            model: "claude-haiku-5-5",
            transport: { request in
                capture.set(request)
                return (responseData, makeHTTPResponse(for: request))
            },
            timeout: 5
        )
        let request = TextTransformRequest(
            text: "  짧은 문장입니다.  ",
            mode: .style,
            style: .friendly
        )
        let result = try await corrector.transform(request)
        XCTAssertEqual(result, String(repeating: "가", count: 80))

        let captured = try XCTUnwrap(capture.request)
        XCTAssertEqual(captured.url?.absoluteString, "https://api.anthropic.com/v1/messages")
        XCTAssertEqual(captured.value(forHTTPHeaderField: "x-api-key"), "test-anthropic-key")
        XCTAssertEqual(captured.value(forHTTPHeaderField: "anthropic-version"), "2023-06-01")
        let body = try XCTUnwrap(aieditorBodyData(of: captured))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["max_tokens"] as? Int, 1024)
        XCTAssertEqual(
            json["system"] as? String,
            TextTransformPromptBuilder.systemPrompt(for: request)
        )
        let messages = try XCTUnwrap(json["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(messages[0]["role"] as? String, "user")
        XCTAssertEqual(
            messages[0]["content"] as? String,
            TextTransformPromptBuilder.userPrompt(for: request)
        )
        let thinking = try XCTUnwrap(json["thinking"] as? [String: Any])
        XCTAssertEqual(thinking["type"] as? String, "disabled")
    }

    func testClaudeTransformCleansOutputAndValidatesOutput() async throws {
        let fenced = try claudeResponseData(text: "```text\nHello.\n```")
        let cleanCorrector = ClaudeSentenceCorrector(
            apiKey: "k",
            transport: { request in
                (fenced, makeHTTPResponse(for: request))
            }
        )
        let cleaned = try await cleanCorrector.transform(
            TextTransformRequest(text: "안녕하세요.", mode: .translate)
        )
        XCTAssertEqual(cleaned, "Hello.")

        let tooLong = try claudeResponseData(text: String(repeating: "가", count: 2001))
        let invalidCorrector = ClaudeSentenceCorrector(
            apiKey: "k",
            transport: { request in
                (tooLong, makeHTTPResponse(for: request))
            }
        )
        do {
            _ = try await invalidCorrector.transform(
                TextTransformRequest(text: "안녕하세요.", mode: .translate)
            )
            XCTFail("Expected invalidResponse")
        } catch let error as CorrectionError {
            XCTAssertEqual(error, .invalidResponse("변환 결과를 받지 못했어요"))
        }

        do {
            _ = try await invalidCorrector.transform(
                TextTransformRequest(text: "   ", mode: .correct)
            )
            XCTFail("Expected emptyInput")
        } catch let error as CorrectionError {
            XCTAssertEqual(error, .emptyInput)
        }

        let missingKey = ClaudeSentenceCorrector(apiKey: nil, keyStore: InMemoryAPIKeyStore())
        do {
            _ = try await missingKey.transform(
                TextTransformRequest(text: "안녕하세요.", mode: .correct)
            )
            XCTFail("Expected unavailable")
        } catch let error as CorrectionError {
            XCTAssertEqual(error, .unavailable("Claude API 키가 설정되지 않았습니다."))
        }
    }

    func testClaudeCorrectRequestRemainsUnchanged() async throws {
        let capture = AIEditorCaptureBox()
        let responseData = try claudeResponseData(text: "됐어.")
        let corrector = ClaudeSentenceCorrector(
            apiKey: "test-anthropic-key",
            model: "claude-haiku-5-5",
            transport: { request in
                capture.set(request)
                return (responseData, makeHTTPResponse(for: request))
            }
        )
        _ = try await corrector.correct("됬어.")
        let captured = try XCTUnwrap(capture.request)
        let body = try XCTUnwrap(aieditorBodyData(of: captured))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["max_tokens"] as? Int, 1024)
        XCTAssertEqual(json["system"] as? String, CorrectionPromptBuilder.baseInstructions)
        XCTAssertFalse(json.keys.contains("temperature"))
        let messages = try XCTUnwrap(json["messages"] as? [[String: Any]])
        XCTAssertEqual(
            messages[0]["content"] as? String,
            CorrectionPromptBuilder.userPrompt("됬어.", hints: .none)
        )
    }

    func testGeminiTransformSendsPromptAndMaxOutputTokens() async throws {
        let capture = AIEditorCaptureBox()
        let responseData = try geminiResponseData(text: "Hello.")
        let corrector = GeminiSentenceCorrector(
            apiKey: "test-gemini-key",
            model: "gemini-test-model",
            transport: { request in
                capture.set(request)
                return (responseData, makeHTTPResponse(for: request))
            }
        )
        let request = TextTransformRequest(
            text: "안녕하세요.",
            mode: .correct,
            emojify: true,
            hints: CorrectionHints(protectedWords: ["유비온"], tone: .casual)
        )
        let result = try await corrector.transform(request)
        XCTAssertEqual(result, "Hello.")

        let captured = try XCTUnwrap(capture.request)
        let url = try XCTUnwrap(captured.url)
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.path, "/v1beta/models/gemini-test-model:generateContent")
        XCTAssertEqual(
            components.queryItems?.first(where: { $0.name == "key" })?.value,
            "test-gemini-key"
        )
        let body = try XCTUnwrap(aieditorBodyData(of: captured))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let systemInstruction = try XCTUnwrap(json["systemInstruction"] as? [String: Any])
        let systemParts = try XCTUnwrap(systemInstruction["parts"] as? [[String: Any]])
        XCTAssertEqual(
            systemParts.first?["text"] as? String,
            TextTransformPromptBuilder.systemPrompt(for: request)
        )
        let contents = try XCTUnwrap(json["contents"] as? [[String: Any]])
        let contentParts = try XCTUnwrap(contents.first?["parts"] as? [[String: Any]])
        XCTAssertEqual(
            contentParts.first?["text"] as? String,
            TextTransformPromptBuilder.userPrompt(for: request)
        )
        let generationConfig = try XCTUnwrap(json["generationConfig"] as? [String: Any])
        XCTAssertEqual((generationConfig["temperature"] as? NSNumber)?.doubleValue, 0)
        XCTAssertEqual(generationConfig["maxOutputTokens"] as? Int, 1024)
        let thinkingConfig = try XCTUnwrap(generationConfig["thinkingConfig"] as? [String: Any])
        XCTAssertEqual(thinkingConfig["thinkingLevel"] as? String, "minimal")
    }

    func testGeminiCorrectRequestOmitsMaxOutputTokens() async throws {
        let capture = AIEditorCaptureBox()
        let responseData = try geminiResponseData(text: "오늘 날씨가 좋아요.")
        let corrector = GeminiSentenceCorrector(
            apiKey: "test-gemini-key",
            transport: { request in
                capture.set(request)
                return (responseData, makeHTTPResponse(for: request))
            }
        )
        _ = try await corrector.correct("오늘날씨가좋아요.")
        let captured = try XCTUnwrap(capture.request)
        let body = try XCTUnwrap(aieditorBodyData(of: captured))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let generationConfig = try XCTUnwrap(json["generationConfig"] as? [String: Any])
        XCTAssertFalse(generationConfig.keys.contains("maxOutputTokens"))
    }

    func testOpenAITransformSendsPromptWithoutMaxTokens() async throws {
        let capture = AIEditorCaptureBox()
        let responseData = try openAIResponseData(text: "Hello.")
        let corrector = OpenAISentenceCorrector(
            apiKey: "test-openai-key",
            model: "gpt-6-luna",
            transport: { request in
                capture.set(request)
                return (responseData, makeHTTPResponse(for: request))
            }
        )
        let request = TextTransformRequest(
            text: "안녕하세요.",
            mode: .translate,
            language: .english
        )
        let result = try await corrector.transform(request)
        XCTAssertEqual(result, "Hello.")

        let captured = try XCTUnwrap(capture.request)
        XCTAssertEqual(captured.url?.absoluteString, "https://api.openai.com/v1/chat/completions")
        XCTAssertEqual(captured.value(forHTTPHeaderField: "Authorization"), "Bearer test-openai-key")
        let body = try XCTUnwrap(aieditorBodyData(of: captured))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["model"] as? String, "gpt-6-luna")
        XCTAssertFalse(json.keys.contains("max_tokens"))
        let messages = try XCTUnwrap(json["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.count, 2)
        XCTAssertEqual(messages[0]["role"] as? String, "system")
        XCTAssertEqual(
            messages[0]["content"] as? String,
            TextTransformPromptBuilder.systemPrompt(for: request)
        )
        XCTAssertEqual(messages[1]["role"] as? String, "user")
        XCTAssertEqual(
            messages[1]["content"] as? String,
            TextTransformPromptBuilder.userPrompt(for: request)
        )
    }

    func testOpenAICorrectRequestOmitsMaxTokens() async throws {
        let capture = AIEditorCaptureBox()
        let responseData = try openAIResponseData(text: "오늘 날씨가 좋아요.")
        let corrector = OpenAISentenceCorrector(
            apiKey: "test-openai-key",
            model: "gpt-6-luna",
            transport: { request in
                capture.set(request)
                return (responseData, makeHTTPResponse(for: request))
            }
        )
        _ = try await corrector.correct("오늘날씨가좋아요.")
        let captured = try XCTUnwrap(capture.request)
        let body = try XCTUnwrap(aieditorBodyData(of: captured))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertFalse(json.keys.contains("max_tokens"))
    }

    func testManagedProxyTransformRequestFormatting() async throws {
        let capture = AIEditorCaptureBox()
        let responseData = try managedProxyTransformData(result: "Hello.")
        let corrector = ManagedProxySentenceCorrector(
            token: "test-token",
            baseURL: "https://proxy.example.com",
            transport: { request in
                capture.set(request)
                return (responseData, makeHTTPResponse(for: request))
            }
        )
        let correctRequest = TextTransformRequest(
            text: "안녕하세요.",
            mode: .correct
        )
        let result = try await corrector.transform(correctRequest)
        XCTAssertEqual(result, "Hello.")

        let captured = try XCTUnwrap(capture.request)
        XCTAssertEqual(captured.url?.absoluteString, "https://proxy.example.com/v1/transform")
        XCTAssertEqual(captured.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
        let body = try XCTUnwrap(aieditorBodyData(of: captured))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["text"] as? String, "안녕하세요.")
        XCTAssertEqual(json["mode"] as? String, "correct")
        XCTAssertEqual(json["emojify"] as? Bool, false)
        XCTAssertFalse(json.keys.contains("style"))
        XCTAssertFalse(json.keys.contains("language"))
        XCTAssertFalse(json.keys.contains("protectedWords"))
        XCTAssertFalse(json.keys.contains("tone"))

        let styleRequest = TextTransformRequest(
            text: "안녕하세요.",
            mode: .style,
            style: .witty,
            emojify: true,
            hints: CorrectionHints(protectedWords: ["유비온"], tone: .polite)
        )
        _ = try await corrector.transform(styleRequest)
        let styleBody = try XCTUnwrap(aieditorBodyData(of: try XCTUnwrap(capture.request)))
        let styleJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: styleBody) as? [String: Any])
        XCTAssertEqual(styleJSON["mode"] as? String, "style")
        XCTAssertEqual(styleJSON["style"] as? String, "witty")
        XCTAssertFalse(styleJSON.keys.contains("language"))
        XCTAssertEqual(styleJSON["emojify"] as? Bool, true)
        XCTAssertEqual(styleJSON["protectedWords"] as? [String], ["유비온"])
        XCTAssertEqual(styleJSON["tone"] as? String, "polite")

        let translateRequest = TextTransformRequest(
            text: "안녕하세요.",
            mode: .translate,
            language: .japanese
        )
        _ = try await corrector.transform(translateRequest)
        let translateBody = try XCTUnwrap(aieditorBodyData(of: try XCTUnwrap(capture.request)))
        let translateJSON = try XCTUnwrap(
            JSONSerialization.jsonObject(with: translateBody) as? [String: Any]
        )
        XCTAssertEqual(translateJSON["mode"] as? String, "translate")
        XCTAssertEqual(translateJSON["language"] as? String, "japanese")
        XCTAssertFalse(translateJSON.keys.contains("style"))
        XCTAssertFalse(translateJSON.keys.contains("protectedWords"))
        XCTAssertFalse(translateJSON.keys.contains("tone"))
    }

    func testManagedProxyCorrectRequestRemainsUnchanged() async throws {
        let capture = AIEditorCaptureBox()
        let responseData = try JSONSerialization.data(withJSONObject: ["corrected": "됐어."])
        let corrector = ManagedProxySentenceCorrector(
            token: "test-token",
            baseURL: "https://proxy.example.com",
            transport: { request in
                capture.set(request)
                return (responseData, makeHTTPResponse(for: request))
            }
        )
        _ = try await corrector.correct("됬어.")
        let captured = try XCTUnwrap(capture.request)
        XCTAssertEqual(captured.url?.absoluteString, "https://proxy.example.com/v1/correct")
        let body = try XCTUnwrap(aieditorBodyData(of: captured))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["text"] as? String, "됬어.")
        XCTAssertEqual(json["manual"] as? Bool, false)
        XCTAssertFalse(json.keys.contains("mode"))
        XCTAssertFalse(json.keys.contains("emojify"))
    }

    func testManagedProxyTransformErrorsAndCleaning() async throws {
        let responseData = try managedProxyTransformData(result: "\"Clean result.\"")
        let cleaner = ManagedProxySentenceCorrector(
            token: "test-token",
            baseURL: "https://proxy.example.com",
            transport: { request in
                (responseData, makeHTTPResponse(for: request))
            }
        )
        let cleaned = try await cleaner.transform(
            TextTransformRequest(text: "안녕하세요.", mode: .translate)
        )
        XCTAssertEqual(cleaned, "Clean result.")

        for (status, message) in [
            (401, ManagedProxySentenceCorrector.authExpiredMessage),
            (429, ManagedProxySentenceCorrector.quotaExceededMessage)
        ] {
            let failing = ManagedProxySentenceCorrector(
                token: "test-token",
                baseURL: "https://proxy.example.com",
                transport: { request in
                    (Data("{}".utf8), makeHTTPResponse(for: request, status: status))
                }
            )
            do {
                _ = try await failing.transform(
                    TextTransformRequest(text: "안녕하세요.", mode: .correct)
                )
                XCTFail("Expected failure")
            } catch let error as CorrectionError {
                XCTAssertEqual(error.errorDescription, message)
            }
        }

        let missing = ManagedProxySentenceCorrector(
            token: nil,
            keyStore: InMemoryAPIKeyStore()
        )
        do {
            _ = try await missing.transform(
                TextTransformRequest(text: "안녕하세요.", mode: .correct)
            )
            XCTFail("Expected unavailable")
        } catch let error as CorrectionError {
            XCTAssertEqual(error, .unavailable(ManagedProxySentenceCorrector.missingTokenMessage))
        }

        do {
            _ = try await cleaner.transform(
                TextTransformRequest(text: "  ", mode: .correct)
            )
            XCTFail("Expected emptyInput")
        } catch let error as CorrectionError {
            XCTAssertEqual(error, .emptyInput)
        }
    }

    func testUnavailableCorrectorTransformThrowsUnavailable() async {
        let corrector = UnavailableSentenceCorrector(
            availability: .unavailable("사용할 수 없습니다.")
        )
        do {
            _ = try await corrector.transform(
                TextTransformRequest(text: "안녕하세요.", mode: .correct)
            )
            XCTFail("Expected unavailable")
        } catch let error as CorrectionError {
            XCTAssertEqual(error, .unavailable("사용할 수 없습니다."))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
