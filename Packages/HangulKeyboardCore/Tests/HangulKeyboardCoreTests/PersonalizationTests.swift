import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import HangulKeyboardCore
import XCTest

private func makeIsolatedDefaults() -> (defaults: UserDefaults, suiteName: String) {
    let suiteName = "HangulKeyboardCoreTests.Personalization.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName) ?? .standard
    defaults.removePersistentDomain(forName: suiteName)
    return (defaults, suiteName)
}

private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ date: Date = Date(timeIntervalSince1970: 1_000_000)) {
        self.current = date
    }

    func now() -> Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func advance(_ seconds: TimeInterval) {
        lock.lock()
        current = current.addingTimeInterval(seconds)
        lock.unlock()
    }
}

private final class PersonalizationCaptureBox: @unchecked Sendable {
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

private func personalizationBodyData(of request: URLRequest) -> Data? {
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

private func makeHTTPResponse(for request: URLRequest, status: Int = 200) -> HTTPURLResponse {
    let url = request.url ?? URL(string: "https://example.invalid")!
    return HTTPURLResponse(
        url: url,
        statusCode: status,
        httpVersion: nil,
        headerFields: ["Content-Type": "application/json"]
    )!
}

final class PersonalizationTests: XCTestCase {
    func testTonePreferenceDisplayNames() {
        XCTAssertEqual(TonePreference.auto.displayName, "자동 유지")
        XCTAssertEqual(TonePreference.casual.displayName, "반말 유지")
        XCTAssertEqual(TonePreference.polite.displayName, "존댓말 유지")
        XCTAssertEqual(
            TonePreference.allCases.map(\.rawValue),
            ["auto", "casual", "polite"]
        )
    }

    func testCorrectionHintsIsEmpty() {
        XCTAssertTrue(CorrectionHints.none.isEmpty)
        XCTAssertFalse(CorrectionHints(recentSentences: ["이전."]).isEmpty)
        XCTAssertFalse(CorrectionHints(protectedWords: ["유비온"]).isEmpty)
        XCTAssertFalse(CorrectionHints(tone: .casual).isEmpty)
        XCTAssertTrue(CorrectionHints(tone: .auto).isEmpty)
    }

    func testCorrectionHintsCapsSentences() {
        let hints = CorrectionHints(
            recentSentences: ["하나.", "둘.", "셋.", "넷.", "다섯."]
        )
        XCTAssertEqual(hints.recentSentences, ["셋.", "넷.", "다섯."])

        let long = String(repeating: "가", count: 150)
        let longSecond = String(repeating: "나", count: 150)
        let capped = CorrectionHints(recentSentences: [long, longSecond])
        XCTAssertEqual(capped.recentSentences, [longSecond])

        let tooLong = "앞" + String(repeating: "가", count: 299)
        let suffixCapped = CorrectionHints(recentSentences: [tooLong])
        XCTAssertEqual(suffixCapped.recentSentences.count, 1)
        XCTAssertEqual(suffixCapped.recentSentences[0].count, 240)
        XCTAssertEqual(suffixCapped.recentSentences[0], String(tooLong.suffix(240)))
    }

    func testCorrectionHintsCapsAndSanitizesWords() {
        let words = (0..<45).map { String(format: "단어%02d", $0) }
        let hints = CorrectionHints(protectedWords: words)
        XCTAssertEqual(hints.protectedWords.count, 40)
        XCTAssertEqual(hints.protectedWords.first, "단어00")
        XCTAssertEqual(hints.protectedWords.last, "단어39")

        let longWord = String(repeating: "가", count: 45)
        let longHints = CorrectionHints(protectedWords: [longWord])
        XCTAssertEqual(longHints.protectedWords[0].count, 30)

        let profileWords = (0..<40).map { _ in String(repeating: "가", count: 15) }
        let profileHints = CorrectionHints(protectedWords: profileWords)
        XCTAssertEqual(profileHints.protectedWords.count, 24)

        let sanitized = CorrectionHints(
            recentSentences: ["이전[대화]\n다음\u{0007}"],
            protectedWords: ["[유비온]\n주식"]
        )
        XCTAssertEqual(sanitized.recentSentences, ["이전대화 다음"])
        XCTAssertEqual(sanitized.protectedWords, ["유비온 주식"])
    }

    func testPromptBuilderEmptyHintsMatchesLegacyPrompt() {
        let sentence = "됬어."
        XCTAssertEqual(
            CorrectionPromptBuilder.systemPrompt(.none),
            CorrectionPromptBuilder.baseInstructions
        )
        XCTAssertEqual(
            CorrectionPromptBuilder.userPrompt(sentence, hints: .none),
            "다음 한국어 텍스트를 문맥에 맞게 교정해 주세요:\n\(sentence)"
        )
        XCTAssertEqual(
            ClaudeSentenceCorrector.instructions,
            CorrectionPromptBuilder.baseInstructions
        )
        XCTAssertEqual(
            CorrectionPromptBuilder.baseInstructions,
            CorrectionPromptBuilder.systemPrompt(CorrectionHints(tone: .auto))
        )
    }

    func testPromptBuilderFormatsHintsDeterministically() {
        let hints = CorrectionHints(
            recentSentences: ["이전 문장.", "또 이전."],
            protectedWords: ["유비온", "노리"],
            tone: .polite
        )
        let system = CorrectionPromptBuilder.systemPrompt(hints)
        let expectedPrefix = CorrectionPromptBuilder.baseInstructions
            + "\n"
            + CorrectionPromptBuilder.contextRules
        XCTAssertTrue(system.hasPrefix(expectedPrefix))
        XCTAssertTrue(system.contains(CorrectionPromptBuilder.toneLine(.polite)))
        XCTAssertTrue(system.contains("[보호 단어]\n유비온\n노리"))
        XCTAssertLessThan(
            system.range(of: CorrectionPromptBuilder.contextRules)!.lowerBound,
            system.range(of: "[보호 단어]")!.lowerBound
        )
        XCTAssertEqual(CorrectionPromptBuilder.systemPrompt(hints), system)

        let user = CorrectionPromptBuilder.userPrompt("됬어.", hints: hints)
        XCTAssertEqual(
            user,
            "[이전 대화]\n이전 문장.\n또 이전.\n\n[교정 대상]\n다음 한국어 텍스트를 문맥에 맞게 교정해 주세요:\n됬어."
        )
    }

    func testStripEchoedContext() {
        let echoed = "[이전 대화]\n이전 문장.\n\n[교정 대상]\n다음 한국어 텍스트를 문맥에 맞게 교정해 주세요:\n됐어."
        XCTAssertEqual(CorrectionPromptBuilder.stripEchoedContext(from: echoed), "됐어.")
        XCTAssertEqual(
            CorrectionPromptBuilder.stripEchoedContext(from: "[교정 대상]\n됐어."),
            "됐어."
        )
        XCTAssertEqual(CorrectionPromptBuilder.stripEchoedContext(from: "됐어."), "됐어.")
    }

    func testRecentContextBufferCapsAndDedupes() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let buffer = RecentContextBuffer(defaults: defaults)

        buffer.record("하나.", scope: "doc")
        buffer.record("둘.", scope: "doc")
        buffer.record("셋.", scope: "doc")
        buffer.record("넷.", scope: "doc")
        XCTAssertEqual(
            buffer.recentSentences(scope: "doc", excluding: nil),
            ["둘.", "셋.", "넷."]
        )

        buffer.record("넷.", scope: "doc")
        XCTAssertEqual(
            buffer.recentSentences(scope: "doc", excluding: nil),
            ["둘.", "셋.", "넷."]
        )

        buffer.record("", scope: "doc")
        XCTAssertEqual(
            buffer.recentSentences(scope: "doc", excluding: "넷."),
            ["둘.", "셋."]
        )

        let longOne = String(repeating: "가", count: 150)
        let longTwo = String(repeating: "나", count: 150)
        buffer.clear()
        buffer.record(longOne, scope: "doc")
        buffer.record(longTwo, scope: "doc")
        XCTAssertEqual(
            buffer.recentSentences(scope: "doc", excluding: nil),
            [longTwo]
        )

        let newestTooLong = "앞" + String(repeating: "가", count: 299)
        buffer.clear()
        buffer.record(newestTooLong, scope: "doc")
        let stored = buffer.recentSentences(scope: "doc", excluding: nil)
        XCTAssertEqual(stored.count, 1)
        XCTAssertEqual(stored[0].count, 240)
        XCTAssertEqual(stored[0], String(newestTooLong.suffix(240)))
    }

    func testRecentContextBufferTTLAndScopeIsolation() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let clock = TestClock()
        let buffer = RecentContextBuffer(defaults: defaults, ttl: 900, now: { clock.now() })

        buffer.record("문서 A 문장.", scope: "doc-a")
        buffer.record("문서 B 문장.", scope: "doc-b")
        buffer.record("무시됨.", scope: nil)

        XCTAssertEqual(buffer.recentSentences(scope: "doc-a", excluding: nil), ["문서 A 문장."])
        XCTAssertEqual(buffer.recentSentences(scope: "doc-b", excluding: nil), ["문서 B 문장."])
        XCTAssertEqual(buffer.recentSentences(scope: nil, excluding: nil), [])
        XCTAssertEqual(buffer.recentSentences(scope: "doc-c", excluding: nil), [])

        clock.advance(899)
        XCTAssertEqual(buffer.recentSentences(scope: "doc-a", excluding: nil), ["문서 A 문장."])
        clock.advance(2)
        XCTAssertEqual(buffer.recentSentences(scope: "doc-a", excluding: nil), [])
        XCTAssertEqual(buffer.recentSentences(scope: "doc-b", excluding: nil), [])
    }

    func testRecentContextBufferReplaceRecordedSentence() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let buffer = RecentContextBuffer(defaults: defaults)
        buffer.record("이전.", scope: "doc")
        buffer.record("됐어.", scope: "doc")
        buffer.replaceRecordedSentence("됐어.", with: "됬어.", scope: "doc")
        XCTAssertEqual(
            buffer.recentSentences(scope: "doc", excluding: nil),
            ["이전.", "됬어."]
        )
    }

    func testPreviousSentenceExtractor() {
        let sentences = PreviousSentenceExtractor.precedingSentences(
            in: "안녕. 오늘 뭐 해? 지금.",
            currentBody: "지금.",
            currentTrailing: ""
        )
        XCTAssertEqual(sentences, ["안녕.", "오늘 뭐 해?"])

        let fromPreviousLine = PreviousSentenceExtractor.precedingSentences(
            in: "이전 문장.\n지금.",
            currentBody: "지금.",
            currentTrailing: ""
        )
        XCTAssertEqual(fromPreviousLine, ["이전 문장."])

        let noPrevious = PreviousSentenceExtractor.precedingSentences(
            in: "지금.",
            currentBody: "지금.",
            currentTrailing: ""
        )
        XCTAssertEqual(noPrevious, [])
    }

    func testSensitiveInputDetector() {
        XCTAssertTrue(
            SensitiveInputDetector.isSensitive(InputTraits(isSecureTextEntry: true))
        )
        for contentType in [
            "password",
            "newPassword",
            "new-password",
            "one-time-code",
            "cc-number",
            "cc-exp",
            "cc-csc",
            "CC-Number",
            "creditCardNumber",
            "creditCardExpiration",
            "creditCardExpirationMonth",
            "creditCardExpirationYear",
            "creditCardSecurityCode",
            "creditCardType",
            "creditCardName",
            "creditCardGivenName",
            "creditCardMiddleName",
            "creditCardFamilyName",
            "oneTimeCode"
        ] {
            XCTAssertTrue(
                SensitiveInputDetector.isSensitive(
                    InputTraits(textContentType: contentType)
                ),
                contentType
            )
        }
        for contentType in ["username", "emailAddress", "name", "telephoneNumber"] {
            XCTAssertFalse(
                SensitiveInputDetector.isSensitive(
                    InputTraits(textContentType: contentType)
                ),
                contentType
            )
        }
        XCTAssertFalse(
            SensitiveInputDetector.isSensitive(
                InputTraits(keyboardType: "asciiCapableNumberPad")
            )
        )
        XCTAssertFalse(SensitiveInputDetector.isSensitive(InputTraits()))
    }

    func testPersonalizationStoreDefaultsAndValidation() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = PersonalizationStore(defaults: defaults)

        let initial = store.load()
        XCTAssertTrue(initial.enabled)
        XCTAssertEqual(initial.tone, .auto)
        XCTAssertTrue(initial.words.isEmpty)

        for invalid in [
            "",
            "  ",
            "가",
            "123",
            "12,345",
            "010-0000-0000",
            "3.14",
            "!!",
            "😀😀",
            "ㅋㅋ",
            "ㄱ",
            "유비온 에서",
            "줄\n바꿈",
            String(repeating: "가", count: 31)
        ] {
            XCTAssertFalse(store.addManualWord(invalid), invalid)
        }

        XCTAssertTrue(store.addManualWord("유비온"))
        XCTAssertFalse(store.addManualWord("유비온"))
        XCTAssertFalse(store.addManualWord("  유비온  "))
        XCTAssertTrue(store.addManualWord("\"노리\","))
        XCTAssertEqual(store.load().words.map(\.text), ["노리", "유비온"])
        XCTAssertEqual(store.load().words.first?.source, .manual)
    }

    func testPersonalizationStoreWordCapsAndEviction() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = PersonalizationStore(defaults: defaults)

        XCTAssertTrue(store.addManualWord("manual01"))
        for index in 1...39 {
            let added = store.learnFromUndo(
                original: String(format: "learn%02d", index),
                corrected: String(format: "fixed%02d", index)
            )
            XCTAssertEqual(added.count, 1)
        }
        XCTAssertEqual(store.load().words.count, 40)

        let added = store.learnFromUndo(original: "learn40", corrected: "fixed40")
        XCTAssertEqual(added, ["learn40"])
        let words = store.load().words
        XCTAssertEqual(words.count, 40)
        XCTAssertTrue(words.contains { $0.text == "manual01" })
        XCTAssertFalse(words.contains { $0.text == "learn01" })
        XCTAssertTrue(words.contains { $0.text == "learn40" })

        let (manualDefaults, manualSuite) = makeIsolatedDefaults()
        defer { manualDefaults.removePersistentDomain(forName: manualSuite) }
        let manualStore = PersonalizationStore(defaults: manualDefaults)
        for index in 0...39 {
            XCTAssertTrue(manualStore.addManualWord(String(format: "manual%02d", index)))
        }
        XCTAssertFalse(manualStore.addManualWord("manual40"))
        let manualWords = manualStore.load().words
        XCTAssertEqual(manualWords.count, 40)
        XCTAssertTrue(manualWords.contains { $0.text == "manual00" })
        XCTAssertFalse(manualWords.contains { $0.text == "manual40" })
    }

    func testUndoLearningDiffAndNoiseRejection() {
        XCTAssertEqual(
            UndoLearning.learnedWords(original: "노리야 됬어", corrected: "노리야 됐어"),
            ["됬어"]
        )
        XCTAssertEqual(
            UndoLearning.learnedWords(
                original: "유비온 에서 회의 하자",
                corrected: "유비온에서 회의하자"
            ),
            []
        )
        XCTAssertEqual(
            UndoLearning.learnedWords(original: "유비온,", corrected: "유비온"),
            []
        )
        XCTAssertEqual(
            UndoLearning.learnedWords(original: "그런것 같어", corrected: "그런 것 같아"),
            ["같어"]
        )
        XCTAssertEqual(
            UndoLearning.learnedWords(original: "됬어.", corrected: "됐어."),
            ["됬어"]
        )
    }

    func testPersonalizationStoreUndoLearningDedupeAndReset() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = PersonalizationStore(defaults: defaults)
        let buffer = RecentContextBuffer(defaults: defaults)

        XCTAssertEqual(
            store.learnFromUndo(original: "노리야 됬어", corrected: "노리야 됐어"),
            ["됬어"]
        )
        XCTAssertEqual(
            store.learnFromUndo(original: "노리야 됬어", corrected: "노리야 됐어"),
            []
        )
        XCTAssertEqual(store.load().words.first?.text, "됬어")
        XCTAssertEqual(store.load().words.first?.source, .learned)

        store.setTone(.casual)
        store.setEnabled(false)
        store.addManualWord("유비온")
        buffer.record("최근 문장.", scope: "doc")

        store.reset()
        let profile = store.load()
        XCTAssertTrue(profile.words.isEmpty)
        XCTAssertFalse(profile.enabled)
        XCTAssertEqual(profile.tone, .casual)
        XCTAssertEqual(buffer.recentSentences(scope: "doc", excluding: nil), [])
    }

    func testPersonalizationStoreRemoveWordAndPersistence() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = PersonalizationStore(defaults: defaults)
        XCTAssertTrue(store.addManualWord("유비온"))
        XCTAssertTrue(store.addManualWord("노리"))

        store.setTone(.polite)
        store.setEnabled(false)
        store.removeWord("유비온")
        XCTAssertEqual(store.load().words.map(\.text), ["노리"])

        let reloaded = PersonalizationStore(defaults: defaults).load()
        XCTAssertEqual(reloaded.words.map(\.text), ["노리"])
        XCTAssertEqual(reloaded.tone, .polite)
        XCTAssertFalse(reloaded.enabled)
    }

    func testClaudeRequestIncludesHintsAndIsUnchangedWhenEmpty() async throws {
        let capture = PersonalizationCaptureBox()
        let responseData = try JSONSerialization.data(withJSONObject: [
            "content": [["type": "text", "text": "됐어."]]
        ])
        let transport: ClaudeTransport = { request in
            capture.set(request)
            return (responseData, makeHTTPResponse(for: request))
        }
        let corrector = ClaudeSentenceCorrector(apiKey: "test-key", transport: transport)
        let hints = CorrectionHints(
            recentSentences: ["이전 문장."],
            protectedWords: ["유비온"],
            tone: .casual
        )

        _ = try await corrector.correct("됬어.", manual: false, hints: hints)
        let hintedRequest = try XCTUnwrap(capture.request)
        let hintedBody = try XCTUnwrap(personalizationBodyData(of: hintedRequest))
        let hintedJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: hintedBody) as? [String: Any])

        let systemBlocks = try XCTUnwrap(hintedJSON["system"] as? [[String: Any]])
        XCTAssertEqual(systemBlocks.count, 2)
        XCTAssertEqual(systemBlocks[0]["type"] as? String, "text")
        XCTAssertEqual(systemBlocks[0]["text"] as? String, CorrectionPromptBuilder.baseInstructions)
        let firstCache = try XCTUnwrap(systemBlocks[0]["cache_control"] as? [String: Any])
        XCTAssertEqual(firstCache["type"] as? String, "ephemeral")
        XCTAssertEqual(systemBlocks[1]["type"] as? String, "text")
        let secondText = try XCTUnwrap(systemBlocks[1]["text"] as? String)
        XCTAssertTrue(secondText.contains(CorrectionPromptBuilder.contextRules))
        XCTAssertTrue(secondText.contains(CorrectionPromptBuilder.toneLine(.casual)))
        XCTAssertTrue(secondText.contains("유비온"))
        let secondCache = try XCTUnwrap(systemBlocks[1]["cache_control"] as? [String: Any])
        XCTAssertEqual(secondCache["type"] as? String, "ephemeral")

        let messages = try XCTUnwrap(hintedJSON["messages"] as? [[String: Any]])
        XCTAssertEqual(
            messages[0]["content"] as? String,
            CorrectionPromptBuilder.userPrompt("됬어.", hints: hints)
        )

        _ = try await corrector.correct("됬어.", manual: false, hints: .none)
        let plainRequest = try XCTUnwrap(capture.request)
        let plainBody = try XCTUnwrap(personalizationBodyData(of: plainRequest))
        let plainJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: plainBody) as? [String: Any])
        XCTAssertEqual(
            plainJSON["system"] as? String,
            CorrectionPromptBuilder.baseInstructions
        )
        let plainMessages = try XCTUnwrap(plainJSON["messages"] as? [[String: Any]])
        XCTAssertEqual(
            plainMessages[0]["content"] as? String,
            "다음 한국어 텍스트를 문맥에 맞게 교정해 주세요:\n됬어."
        )
    }

    func testGeminiAndOpenAIRequestsIncludeHints() async throws {
        let hints = CorrectionHints(
            recentSentences: ["이전 문장."],
            protectedWords: ["유비온"],
            tone: .polite
        )
        let expectedSystem = CorrectionPromptBuilder.systemPrompt(hints)
        let expectedUser = CorrectionPromptBuilder.userPrompt("됬어.", hints: hints)

        let geminiCapture = PersonalizationCaptureBox()
        let geminiData = try JSONSerialization.data(withJSONObject: [
            "candidates": [["content": ["parts": [["text": "됐어."]]]]]
        ])
        let geminiTransport: GeminiTransport = { request in
            geminiCapture.set(request)
            return (geminiData, makeHTTPResponse(for: request))
        }
        let gemini = GeminiSentenceCorrector(apiKey: "test-key", transport: geminiTransport)
        _ = try await gemini.correct("됬어.", manual: false, hints: hints)
        let geminiRequest = try XCTUnwrap(geminiCapture.request)
        let geminiBody = try XCTUnwrap(personalizationBodyData(of: geminiRequest))
        let geminiJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: geminiBody) as? [String: Any])
        let systemInstruction = try XCTUnwrap(geminiJSON["systemInstruction"] as? [String: Any])
        let systemParts = try XCTUnwrap(systemInstruction["parts"] as? [[String: Any]])
        XCTAssertEqual(systemParts[0]["text"] as? String, expectedSystem)
        let contents = try XCTUnwrap(geminiJSON["contents"] as? [[String: Any]])
        let contentParts = try XCTUnwrap(contents[0]["parts"] as? [[String: Any]])
        XCTAssertEqual(contentParts[0]["text"] as? String, expectedUser)

        let openAICapture = PersonalizationCaptureBox()
        let openAIData = try JSONSerialization.data(withJSONObject: [
            "choices": [["message": ["role": "assistant", "content": "됐어."]]]
        ])
        let openAITransport: OpenAITransport = { request in
            openAICapture.set(request)
            return (openAIData, makeHTTPResponse(for: request))
        }
        let openAI = OpenAISentenceCorrector(apiKey: "test-key", transport: openAITransport)
        _ = try await openAI.correct("됬어.", manual: false, hints: hints)
        let openAIRequest = try XCTUnwrap(openAICapture.request)
        let openAIBody = try XCTUnwrap(personalizationBodyData(of: openAIRequest))
        let openAIJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: openAIBody) as? [String: Any])
        let messages = try XCTUnwrap(openAIJSON["messages"] as? [[String: Any]])
        XCTAssertEqual(messages[0]["role"] as? String, "system")
        XCTAssertEqual(messages[0]["content"] as? String, expectedSystem)
        XCTAssertEqual(messages[1]["role"] as? String, "user")
        XCTAssertEqual(messages[1]["content"] as? String, expectedUser)
    }

    func testManagedProxyRequestIncludesHintsOnlyWhenPresent() async throws {
        let capture = PersonalizationCaptureBox()
        let responseData = try JSONSerialization.data(withJSONObject: ["corrected": "됐어."])
        let transport: ManagedProxyTransport = { request in
            capture.set(request)
            return (responseData, makeHTTPResponse(for: request))
        }
        let corrector = ManagedProxySentenceCorrector(
            token: "test-token",
            baseURL: "https://proxy.example.com",
            transport: transport
        )
        let hints = CorrectionHints(
            recentSentences: ["이전 문장."],
            protectedWords: ["유비온"],
            tone: .casual
        )

        _ = try await corrector.correct("됬어.", manual: false, hints: hints)
        let hintedRequest = try XCTUnwrap(capture.request)
        let hintedBody = try XCTUnwrap(personalizationBodyData(of: hintedRequest))
        let hintedJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: hintedBody) as? [String: Any])
        XCTAssertEqual(hintedJSON["context"] as? [String], ["이전 문장."])
        XCTAssertEqual(hintedJSON["protectedWords"] as? [String], ["유비온"])
        XCTAssertEqual(hintedJSON["tone"] as? String, "casual")

        _ = try await corrector.correct("됬어.", manual: false, hints: .none)
        let plainRequest = try XCTUnwrap(capture.request)
        let plainBody = try XCTUnwrap(personalizationBodyData(of: plainRequest))
        let plainJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: plainBody) as? [String: Any])
        XCTAssertEqual(plainJSON["text"] as? String, "됬어.")
        XCTAssertEqual(plainJSON["manual"] as? Bool, false)
        XCTAssertNil(plainJSON["context"])
        XCTAssertNil(plainJSON["protectedWords"])
        XCTAssertNil(plainJSON["tone"])
    }
}

@MainActor
final class PersonalizationCoordinatorTests: XCTestCase {
    private func makeCoordinator(
        proxy: MockTextDocumentProxy,
        corrector: MockSentenceCorrector,
        defaults: UserDefaults
    ) -> CorrectionCoordinator {
        CorrectionCoordinator(
            proxy: proxy,
            corrector: corrector,
            settingsStore: makeTestSettingsStore(),
            sleeper: ImmediateSleeper(),
            personalizationStore: PersonalizationStore(defaults: defaults),
            contextBuffer: RecentContextBuffer(defaults: defaults)
        )
    }

    func testSensitiveFieldSendsNoHintsAndRecordsNothing() async {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = PersonalizationStore(defaults: defaults)
        store.addManualWord("유비온")
        store.setTone(.casual)
        let buffer = RecentContextBuffer(defaults: defaults)
        buffer.record("이전 문장.", scope: "doc")

        let proxy = MockTextDocumentProxy(
            text: "됬어.",
            inputTraits: InputTraits(isSecureTextEntry: true),
            documentScope: "doc"
        )
        let corrector = MockSentenceCorrector(map: ["됬어.": "됐어."])
        let coordinator = makeCoordinator(
            proxy: proxy,
            corrector: corrector,
            defaults: defaults
        )

        coordinator.handleKeystroke(".")
        await waitUntil {
            coordinator.status == .corrected(original: "됬어.", corrected: "됐어.")
        }
        XCTAssertEqual(corrector.receivedHints, [.none])
        XCTAssertEqual(buffer.recentSentences(scope: "doc", excluding: nil), ["이전 문장."])

        coordinator.undo()
        XCTAssertTrue(store.load().words.map(\.text).contains("유비온"))
        XCTAssertFalse(store.load().words.map(\.text).contains("됬어"))
    }

    func testDisabledPersonalizationSendsNoHintsAndRecordsNothing() async {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = PersonalizationStore(defaults: defaults)
        store.addManualWord("유비온")
        store.setEnabled(false)
        let buffer = RecentContextBuffer(defaults: defaults)
        buffer.record("이전 문장.", scope: "doc")

        let proxy = MockTextDocumentProxy(text: "됬어.", documentScope: "doc")
        let corrector = MockSentenceCorrector(map: ["됬어.": "됐어."])
        let coordinator = makeCoordinator(
            proxy: proxy,
            corrector: corrector,
            defaults: defaults
        )

        coordinator.handleKeystroke(".")
        await waitUntil {
            coordinator.status == .corrected(original: "됬어.", corrected: "됐어.")
        }
        XCTAssertEqual(corrector.receivedHints, [.none])
        XCTAssertEqual(buffer.recentSentences(scope: "doc", excluding: nil), ["이전 문장."])
    }

    func testCoordinatorUsesBufferContextRecordsResultAndLearnsOnUndo() async {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = PersonalizationStore(defaults: defaults)
        store.addManualWord("유비온")
        store.setTone(.casual)
        let buffer = RecentContextBuffer(defaults: defaults)
        buffer.record("이전 문장.", scope: "doc")

        let proxy = MockTextDocumentProxy(text: "됬어.", documentScope: "doc")
        let corrector = MockSentenceCorrector(map: ["됬어.": "됐어."])
        let coordinator = makeCoordinator(
            proxy: proxy,
            corrector: corrector,
            defaults: defaults
        )

        coordinator.handleKeystroke(".")
        await waitUntil {
            coordinator.status == .corrected(original: "됬어.", corrected: "됐어.")
        }

        let hinted = corrector.receivedHints.first
        XCTAssertEqual(hinted?.recentSentences, ["이전 문장."])
        XCTAssertEqual(hinted?.protectedWords, ["유비온"])
        XCTAssertEqual(hinted?.tone, .casual)
        XCTAssertEqual(
            buffer.recentSentences(scope: "doc", excluding: nil),
            ["이전 문장.", "됐어."]
        )

        coordinator.undo()
        XCTAssertEqual(
            buffer.recentSentences(scope: "doc", excluding: nil),
            ["이전 문장.", "됬어."]
        )
        XCTAssertTrue(store.load().words.contains { $0.text == "됬어" && $0.source == .learned })
    }

    func testCoordinatorPrefersDocumentDerivedPrecedingSentences() async {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let buffer = RecentContextBuffer(defaults: defaults)
        buffer.record("버퍼 문장.", scope: "doc")

        let proxy = MockTextDocumentProxy(text: "이전 문장.\n됬어.", documentScope: "doc")
        let corrector = MockSentenceCorrector(map: ["됬어.": "됐어."])
        let coordinator = makeCoordinator(
            proxy: proxy,
            corrector: corrector,
            defaults: defaults
        )

        coordinator.handleKeystroke(".")
        await waitUntil {
            coordinator.status == .corrected(original: "됬어.", corrected: "됐어.")
        }
        XCTAssertEqual(corrector.receivedHints.first?.recentSentences, ["이전 문장."])
    }

    func testCoordinatorRecordsUnchangedResultAsContext() async {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let proxy = MockTextDocumentProxy(text: "오늘 날씨가 좋아요.", documentScope: "doc")
        let corrector = MockSentenceCorrector()
        let coordinator = makeCoordinator(
            proxy: proxy,
            corrector: corrector,
            defaults: defaults
        )

        coordinator.handleKeystroke(".")
        await waitUntil { coordinator.status == .unchanged }
        let buffer = RecentContextBuffer(defaults: defaults)
        XCTAssertEqual(
            buffer.recentSentences(scope: "doc", excluding: nil),
            ["오늘 날씨가 좋아요."]
        )
    }
    func testSensitiveDetectorRecognizesRawContentTypeValues() {
        for raw in ["new-password", "one-time-code", "cc-number", "cc-family-name"] {
            XCTAssertTrue(SensitiveInputDetector.isSensitive(InputTraits(textContentType: raw)), raw)
        }
    }

    func testDisablingPersonalizationClearsRecentContext() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = PersonalizationStore(defaults: defaults)
        let buffer = RecentContextBuffer(defaults: defaults)
        buffer.record("기억된 문장.", scope: "doc")
        store.setEnabled(false)
        XCTAssertEqual(buffer.recentSentences(scope: "doc", excluding: nil), [])
    }

    func testLearnedWordDoesNotEvictManualWordsWhenFull() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = PersonalizationStore(defaults: defaults)
        for index in 0..<40 {
            XCTAssertTrue(store.addManualWord(String(format: "manual%02d", index)))
        }
        let added = store.learnFromUndo(original: "노리야 됬어", corrected: "노리야 됐어")
        XCTAssertEqual(added, [])
        XCTAssertEqual(store.load().words.count, 40)
        XCTAssertTrue(store.load().words.allSatisfy { $0.source == .manual })
    }

    func testRecentContextBufferBoundsStoredScopes() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let buffer = RecentContextBuffer(defaults: defaults)
        for index in 0..<5 {
            buffer.record("문장 \(index).", scope: "doc\(index)")
        }
        XCTAssertEqual(buffer.recentSentences(scope: "doc4", excluding: nil), ["문장 4."])
        XCTAssertEqual(buffer.recentSentences(scope: "doc0", excluding: nil), [])
        XCTAssertEqual(buffer.recentSentences(scope: "doc1", excluding: nil), [])
    }

    func testPreviousSentenceExtractorReturnsEmptyWhenCurrentNotFound() {
        let sentences = PreviousSentenceExtractor.precedingSentences(
            in: "이전 문장. 다른 문장.",
            currentBody: "지금.",
            currentTrailing: ""
        )
        XCTAssertEqual(sentences, [])
    }

    func testResetClearsContextAndWordsButKeepsPreferences() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = PersonalizationStore(defaults: defaults)
        store.setTone(.polite)
        store.addManualWord("유비온")
        let buffer = RecentContextBuffer(defaults: defaults)
        buffer.record("기억된 문장.", scope: "doc")
        store.reset()
        XCTAssertEqual(store.load().words, [])
        XCTAssertEqual(store.load().tone, .polite)
        XCTAssertTrue(store.load().enabled)
        XCTAssertEqual(buffer.recentSentences(scope: "doc", excluding: nil), [])
    }
}
