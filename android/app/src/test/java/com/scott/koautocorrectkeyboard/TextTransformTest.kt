package com.scott.koautocorrectkeyboard

import com.scott.koautocorrectkeyboard.core.AIEditorTab
import com.scott.koautocorrectkeyboard.core.ClaudeSentenceCorrector
import com.scott.koautocorrectkeyboard.core.CorrectionException
import com.scott.koautocorrectkeyboard.core.CorrectionHints
import com.scott.koautocorrectkeyboard.core.CorrectionProvider
import com.scott.koautocorrectkeyboard.core.CorrectionUnavailableException
import com.scott.koautocorrectkeyboard.core.GeminiSentenceCorrector
import com.scott.koautocorrectkeyboard.core.ManagedProxySentenceCorrector
import com.scott.koautocorrectkeyboard.core.OpenAISentenceCorrector
import com.scott.koautocorrectkeyboard.core.SentenceCorrectorFactory
import com.scott.koautocorrectkeyboard.core.StylePreset
import com.scott.koautocorrectkeyboard.core.TextTransformPromptBuilder
import com.scott.koautocorrectkeyboard.core.TextTransformRequest
import com.scott.koautocorrectkeyboard.core.TonePreference
import com.scott.koautocorrectkeyboard.core.TranslationLanguage
import com.scott.koautocorrectkeyboard.core.UnavailableTransformer
import kotlinx.coroutines.runBlocking
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.net.URI

class TextTransformPromptTest {
    @Test
    fun testDisplayNamesAndPromptNames() {
        assertEquals(
            listOf("수정", "스타일", "번역"),
            AIEditorTab.entries.map { it.displayName }
        )
        assertEquals(
            listOf("비즈니스", "친근하게", "간결하게", "정중하게", "유머"),
            StylePreset.entries.map { it.displayName }
        )
        assertEquals(
            listOf("영어", "일본어", "중국어", "한국어", "스페인어"),
            TranslationLanguage.entries.map { it.displayName }
        )
        assertEquals("English", TranslationLanguage.ENGLISH.promptName)
        assertEquals("Japanese", TranslationLanguage.JAPANESE.promptName)
        assertEquals("Simplified Chinese", TranslationLanguage.CHINESE.promptName)
        assertEquals("Korean", TranslationLanguage.KOREAN.promptName)
        assertEquals("Spanish", TranslationLanguage.SPANISH.promptName)
    }

    @Test
    fun testTabIconNames() {
        assertEquals(
            listOf("wand.and.stars", "sparkles", "globe"),
            AIEditorTab.entries.map { it.iconName }
        )
        assertEquals("wand.and.stars", AIEditorTab.CORRECT.iconName)
        assertEquals("sparkles", AIEditorTab.STYLE.iconName)
        assertEquals("globe", AIEditorTab.TRANSLATE.iconName)
    }

    @Test
    fun testStylePresetEmojis() {
        assertEquals(
            listOf("💼", "😊", "🎯", "🙇", "😄"),
            StylePreset.entries.map { it.emoji }
        )
        assertEquals("💼", StylePreset.BUSINESS.emoji)
        assertEquals("😊", StylePreset.FRIENDLY.emoji)
        assertEquals("🎯", StylePreset.CONCISE.emoji)
        assertEquals("🙇", StylePreset.POLITE.emoji)
        assertEquals("😄", StylePreset.WITTY.emoji)
    }

    @Test
    fun testTranslationLanguageEmojis() {
        assertEquals(
            listOf("🇺🇸", "🇯🇵", "🇨🇳", "🇰🇷", "🇪🇸"),
            TranslationLanguage.entries.map { it.emoji }
        )
        assertEquals(
            TranslationLanguage.entries.map { it.emoji },
            TranslationLanguage.entries.map { it.flag }
        )
        assertEquals("EN", TranslationLanguage.ENGLISH.shortCode)
        assertEquals("JA", TranslationLanguage.JAPANESE.shortCode)
        assertEquals("ZH", TranslationLanguage.CHINESE.shortCode)
        assertEquals("KO", TranslationLanguage.KOREAN.shortCode)
        assertEquals("ES", TranslationLanguage.SPANISH.shortCode)
    }

    @Test
    fun testSystemPromptsForAllTabsEndWithOutputOnlyInstruction() {
        val correct = TextTransformRequest(text = "안녕하세요.", mode = AIEditorTab.CORRECT)
        val correctPrompt = TextTransformPromptBuilder.systemPrompt(correct)
        assertTrue(correctPrompt.contains("맞춤법"))
        assertTrue(correctPrompt.contains("띄어쓰기"))
        assertTrue(correctPrompt.contains("문법"))
        assertTrue(correctPrompt.contains("어색한 표현"))
        assertTrue(correctPrompt.contains("말투"))
        assertTrue(correctPrompt.contains("언어"))
        assertTrue(correctPrompt.endsWith(TextTransformPromptBuilder.outputOnlyInstruction))

        val style = TextTransformRequest(text = "안녕하세요.", mode = AIEditorTab.STYLE, style = StylePreset.FRIENDLY)
        val stylePrompt = TextTransformPromptBuilder.systemPrompt(style)
        assertTrue(stylePrompt.contains("부드럽고 친근한 말투"))
        assertTrue(stylePrompt.endsWith(TextTransformPromptBuilder.outputOnlyInstruction))

        val translate = TextTransformRequest(
            text = "안녕하세요.",
            mode = AIEditorTab.TRANSLATE,
            language = TranslationLanguage.JAPANESE
        )
        val translatePrompt = TextTransformPromptBuilder.systemPrompt(translate)
        assertTrue(translatePrompt.contains("번역"))
        assertTrue(translatePrompt.contains("Japanese"))
        assertTrue(translatePrompt.contains("줄바꿈"))
        assertTrue(translatePrompt.endsWith(TextTransformPromptBuilder.outputOnlyInstruction))

        for (request in listOf(correct, style, translate)) {
            assertEquals(1024, TextTransformPromptBuilder.maxOutputTokens(request))
            assertEquals(
                "[변환 대상]\n${request.text}",
                TextTransformPromptBuilder.userPrompt(request)
            )
        }
    }

    @Test
    fun testEveryStylePresetIsIncludedInPrompt() {
        for (style in StylePreset.entries) {
            val request = TextTransformRequest(text = "안녕하세요.", mode = AIEditorTab.STYLE, style = style)
            val prompt = TextTransformPromptBuilder.systemPrompt(request)
            assertTrue(style.rawValue, prompt.contains(style.promptDescription))
            assertTrue(style.rawValue, prompt.contains("의미와 언어는 유지"))
            assertTrue(style.rawValue, prompt.endsWith(TextTransformPromptBuilder.outputOnlyInstruction))
        }
    }

    @Test
    fun testEveryLanguageIsIncludedInPrompt() {
        for (language in TranslationLanguage.entries) {
            val request = TextTransformRequest(
                text = "안녕하세요.",
                mode = AIEditorTab.TRANSLATE,
                language = language
            )
            val prompt = TextTransformPromptBuilder.systemPrompt(request)
            assertTrue(language.rawValue, prompt.contains(language.promptName))
            assertTrue(language.rawValue, prompt.contains("줄바꿈"))
            assertTrue(language.rawValue, prompt.endsWith(TextTransformPromptBuilder.outputOnlyInstruction))
        }
    }

    @Test
    fun testEmojiToggleAddsAndRemovesRule() {
        val off = TextTransformRequest(text = "안녕하세요.", mode = AIEditorTab.CORRECT, emojify = false)
        val offPrompt = TextTransformPromptBuilder.systemPrompt(off)
        assertFalse(offPrompt.contains("이모지"))
        assertFalse(offPrompt.contains("1~3개"))

        val on = TextTransformRequest(text = "안녕하세요.", mode = AIEditorTab.CORRECT, emojify = true)
        val onPrompt = TextTransformPromptBuilder.systemPrompt(on)
        assertTrue(onPrompt.contains("이모지"))
        assertTrue(onPrompt.contains("1~3개"))
        assertTrue(onPrompt.endsWith(TextTransformPromptBuilder.outputOnlyInstruction))
    }

    @Test
    fun testHintsIncludeProtectedWordsAndToneWithoutRecentSentences() {
        val hints = CorrectionHints(protectedWords = listOf("유비온", "노리"), tone = TonePreference.POLITE)
        val correct = TextTransformRequest(text = "안녕하세요.", mode = AIEditorTab.CORRECT, hints = hints)
        val correctPrompt = TextTransformPromptBuilder.systemPrompt(correct)
        assertTrue(correctPrompt.contains("[보호 단어]\n유비온\n노리"))
        assertTrue(correctPrompt.contains("존댓말 유지"))
        assertTrue(correctPrompt.endsWith(TextTransformPromptBuilder.outputOnlyInstruction))

        val translate = TextTransformRequest(
            text = "안녕하세요.",
            mode = AIEditorTab.TRANSLATE,
            hints = hints
        )
        val translatePrompt = TextTransformPromptBuilder.systemPrompt(translate)
        assertTrue(translatePrompt.contains("[보호 단어]"))
        assertFalse(translatePrompt.contains("존댓말 유지"))

        val autoHints = CorrectionHints(protectedWords = emptyList(), tone = TonePreference.AUTO)
        val autoPrompt = TextTransformPromptBuilder.systemPrompt(
            TextTransformRequest(text = "안녕", mode = AIEditorTab.CORRECT, hints = autoHints)
        )
        assertFalse(autoPrompt.contains("말투 설정"))
        assertFalse(autoPrompt.contains("[보호 단어]"))
    }

    @Test
    fun testInputCappingKeepsLastFiveHundredCharactersTrimmed() {
        val prefix = "앞부분 "
        val long = "  $prefix" + "가".repeat(600) + " \n"
        val capped = TextTransformPromptBuilder.cappedInput(long)
        assertEquals(500, capped.length)
        assertEquals("가".repeat(500), capped)

        val exact = "  " + "나".repeat(500) + "\n"
        assertEquals("나".repeat(500), TextTransformPromptBuilder.cappedInput(exact))

        val request = TextTransformRequest(
            text = prefix + "다".repeat(600),
            mode = AIEditorTab.CORRECT
        )
        val prompt = TextTransformPromptBuilder.userPrompt(request)
        assertTrue(prompt.startsWith("[변환 대상]\n"))
        assertFalse(prompt.contains(prefix))
        assertEquals("[변환 대상]\n" + "다".repeat(500), prompt)
    }

    @Test
    fun testOutputCleaningAndAcceptability() {
        assertEquals(
            "안녕하세요.",
            TextTransformPromptBuilder.cleanOutput("```text\n안녕하세요.\n```", "안녕하세요")
        )
        assertEquals(
            "안녕하세요.",
            TextTransformPromptBuilder.cleanOutput("\"안녕하세요.\"", "안녕하세요")
        )
        assertEquals(
            "안녕하세요.",
            TextTransformPromptBuilder.cleanOutput("\u201C안녕하세요.\u201D", "안녕하세요")
        )
        assertEquals(
            "\"안녕하세요.\"",
            TextTransformPromptBuilder.cleanOutput("\"안녕하세요.\"", "\"안녕하세요.\"")
        )
        assertFalse(TextTransformPromptBuilder.isAcceptableOutput(""))
        assertFalse(TextTransformPromptBuilder.isAcceptableOutput("   \n"))
        assertTrue(TextTransformPromptBuilder.isAcceptableOutput("가".repeat(2000)))
        assertFalse(TextTransformPromptBuilder.isAcceptableOutput("가".repeat(2001)))
    }
}

class TextTransformProviderTest {
    private fun geminiResponse(text: String): String =
        JSONObject().put(
            "candidates",
            JSONArray().put(
                JSONObject().put(
                    "content",
                    JSONObject().put(
                        "parts",
                        JSONArray().put(JSONObject().put("text", text))
                    )
                )
            )
        ).toString()

    private fun claudeResponse(text: String): String =
        JSONObject().put(
            "content",
            JSONArray().put(
                JSONObject().put("type", "text").put("text", text)
            )
        ).toString()

    private fun openAIResponse(text: String): String =
        JSONObject().put(
            "choices",
            JSONArray().put(
                JSONObject().put("message", JSONObject().put("role", "assistant").put("content", text))
            )
        ).toString()

    private fun managedTransformResponse(result: String): String =
        JSONObject().put("result", result).toString()

    @Test
    fun testClaudeTransformSendsPromptAndAcceptsLengthChange() = runBlocking {
        val transport = FakeHttpTransport()
        val response = claudeResponse("가".repeat(80))
        transport.enqueue(200, response)
        val corrector = ClaudeSentenceCorrector(
            apiKey = "test-anthropic-key",
            model = "claude-haiku-5-5",
            transport = transport
        )
        val request = TextTransformRequest(
            text = "  짧은 문장입니다.  ",
            mode = AIEditorTab.STYLE,
            style = StylePreset.FRIENDLY
        )
        val result = corrector.transform(request)
        assertEquals("가".repeat(80), result)

        val captured = transport.lastRequest!!
        assertEquals("https://api.anthropic.com/v1/messages", captured.url)
        assertEquals("test-anthropic-key", captured.headers["x-api-key"])
        assertEquals("2023-06-01", captured.headers["anthropic-version"])
        val json = JSONObject(captured.body!!)
        assertEquals(1024, json.getInt("max_tokens"))
        assertEquals(TextTransformPromptBuilder.systemPrompt(request), json.getString("system"))
        val messages = json.getJSONArray("messages")
        assertEquals(1, messages.length())
        assertEquals("user", messages.getJSONObject(0).getString("role"))
        assertEquals(
            TextTransformPromptBuilder.userPrompt(request),
            messages.getJSONObject(0).getString("content")
        )
        assertEquals("disabled", json.getJSONObject("thinking").getString("type"))
    }

    @Test
    fun testClaudeTransformCleansOutputAndValidatesOutput() = runBlocking {
        val cleanTransport = FakeHttpTransport()
        cleanTransport.enqueue(200, claudeResponse("```text\nHello.\n```"))
        val cleanCorrector = ClaudeSentenceCorrector(apiKey = "k", transport = cleanTransport)
        assertEquals(
            "Hello.",
            cleanCorrector.transform(TextTransformRequest("안녕하세요.", AIEditorTab.TRANSLATE))
        )

        val tooLongTransport = FakeHttpTransport()
        tooLongTransport.enqueue(200, claudeResponse("가".repeat(2001)))
        val invalidCorrector = ClaudeSentenceCorrector(apiKey = "k", transport = tooLongTransport)
        try {
            invalidCorrector.transform(TextTransformRequest("안녕하세요.", AIEditorTab.TRANSLATE))
            fail("Expected invalid response")
        } catch (error: CorrectionException) {
            assertEquals("변환 결과를 받지 못했어요", error.message)
        }

        try {
            invalidCorrector.transform(TextTransformRequest("   ", AIEditorTab.CORRECT))
            fail("Expected empty input")
        } catch (error: CorrectionException) {
            assertEquals("변환할 문장이 비어 있습니다.", error.message)
        }

        val missingKey = ClaudeSentenceCorrector(apiKey = null, transport = FakeHttpTransport())
        try {
            missingKey.transform(TextTransformRequest("안녕하세요.", AIEditorTab.CORRECT))
            fail("Expected unavailable")
        } catch (error: CorrectionUnavailableException) {
            assertEquals("Claude API 키가 설정되지 않았습니다.", error.message)
        }
    }

    @Test
    fun testGeminiTransformSendsPromptAndMaxOutputTokens() = runBlocking {
        val transport = FakeHttpTransport()
        transport.enqueue(200, geminiResponse("Hello."))
        val corrector = GeminiSentenceCorrector(
            apiKey = "test-gemini-key",
            model = "gemini-test-model",
            transport = transport
        )
        val request = TextTransformRequest(
            text = "안녕하세요.",
            mode = AIEditorTab.CORRECT,
            emojify = true,
            hints = CorrectionHints(protectedWords = listOf("유비온"), tone = TonePreference.CASUAL)
        )
        assertEquals("Hello.", corrector.transform(request))

        val captured = transport.lastRequest!!
        val uri = URI(captured.url)
        assertEquals("/v1beta/models/gemini-test-model:generateContent", uri.path)
        assertNull(uri.rawQuery)
        assertEquals("test-gemini-key", captured.headers["x-goog-api-key"])
        val json = JSONObject(captured.body!!)
        val systemInstruction = json.getJSONObject("systemInstruction")
        val systemParts = systemInstruction.getJSONArray("parts")
        assertEquals(
            TextTransformPromptBuilder.systemPrompt(request),
            systemParts.getJSONObject(0).getString("text")
        )
        val contents = json.getJSONArray("contents")
        val contentParts = contents.getJSONObject(0).getJSONArray("parts")
        assertEquals(
            TextTransformPromptBuilder.userPrompt(request),
            contentParts.getJSONObject(0).getString("text")
        )
        val generationConfig = json.getJSONObject("generationConfig")
        assertEquals(0.0, generationConfig.getDouble("temperature"), 0.0001)
        assertEquals(1024, generationConfig.getInt("maxOutputTokens"))
        assertEquals(
            "minimal",
            generationConfig.getJSONObject("thinkingConfig").getString("thinkingLevel")
        )
    }

    @Test
    fun testGeminiCorrectRequestOmitsMaxOutputTokens() = runBlocking {
        val transport = FakeHttpTransport()
        transport.enqueue(200, geminiResponse("오늘 날씨가 좋아요."))
        val corrector = GeminiSentenceCorrector(apiKey = "test-gemini-key", transport = transport)
        corrector.correct("오늘날씨가좋아요.")
        val json = JSONObject(transport.lastRequest!!.body!!)
        assertFalse(json.getJSONObject("generationConfig").has("maxOutputTokens"))
    }

    @Test
    fun testOpenAITransformSendsPromptWithoutMaxTokens() = runBlocking {
        val transport = FakeHttpTransport()
        transport.enqueue(200, openAIResponse("Hello."))
        val corrector = OpenAISentenceCorrector(
            apiKey = "test-openai-key",
            model = "gpt-6-luna",
            transport = transport
        )
        val request = TextTransformRequest(
            text = "안녕하세요.",
            mode = AIEditorTab.TRANSLATE,
            language = TranslationLanguage.ENGLISH
        )
        assertEquals("Hello.", corrector.transform(request))

        val captured = transport.lastRequest!!
        assertEquals("https://api.openai.com/v1/chat/completions", captured.url)
        assertEquals("Bearer test-openai-key", captured.headers["Authorization"])
        val json = JSONObject(captured.body!!)
        assertEquals("gpt-6-luna", json.getString("model"))
        assertFalse(json.has("max_tokens"))
        val messages = json.getJSONArray("messages")
        assertEquals(2, messages.length())
        assertEquals("system", messages.getJSONObject(0).getString("role"))
        assertEquals(
            TextTransformPromptBuilder.systemPrompt(request),
            messages.getJSONObject(0).getString("content")
        )
        assertEquals("user", messages.getJSONObject(1).getString("role"))
        assertEquals(
            TextTransformPromptBuilder.userPrompt(request),
            messages.getJSONObject(1).getString("content")
        )
    }

    @Test
    fun testOpenAICorrectRequestOmitsMaxTokens() = runBlocking {
        val transport = FakeHttpTransport()
        transport.enqueue(200, openAIResponse("오늘 날씨가 좋아요."))
        val corrector = OpenAISentenceCorrector(
            apiKey = "test-openai-key",
            model = "gpt-6-luna",
            transport = transport
        )
        corrector.correct("오늘날씨가좋아요.")
        val json = JSONObject(transport.lastRequest!!.body!!)
        assertFalse(json.has("max_tokens"))
    }

    @Test
    fun testManagedProxyTransformRequestFormatting() = runBlocking {
        val transport = FakeHttpTransport()
        transport.enqueue(200, managedTransformResponse("Hello."))
        val corrector = ManagedProxySentenceCorrector(
            token = "test-token",
            baseUrl = "https://proxy.example.com",
            transport = transport
        )

        val correctRequest = TextTransformRequest(text = "안녕하세요.", mode = AIEditorTab.CORRECT)
        assertEquals("Hello.", corrector.transform(correctRequest))
        transport.enqueue(200, managedTransformResponse("Hello."))
        val captured = transport.lastRequest!!
        assertEquals("https://proxy.example.com/v1/transform", captured.url)
        assertEquals("Bearer test-token", captured.headers["Authorization"])
        val json = JSONObject(captured.body!!)
        assertEquals("안녕하세요.", json.getString("text"))
        assertEquals("correct", json.getString("mode"))
        assertFalse(json.getBoolean("emojify"))
        assertFalse(json.has("style"))
        assertFalse(json.has("language"))
        assertFalse(json.has("protectedWords"))
        assertFalse(json.has("tone"))

        val styleRequest = TextTransformRequest(
            text = "안녕하세요.",
            mode = AIEditorTab.STYLE,
            style = StylePreset.WITTY,
            emojify = true,
            hints = CorrectionHints(protectedWords = listOf("유비온"), tone = TonePreference.POLITE)
        )
        transport.enqueue(200, managedTransformResponse("Hello."))
        corrector.transform(styleRequest)
        val styleJson = JSONObject(transport.lastRequest!!.body!!)
        assertEquals("style", styleJson.getString("mode"))
        assertEquals("witty", styleJson.getString("style"))
        assertFalse(styleJson.has("language"))
        assertTrue(styleJson.getBoolean("emojify"))
        assertEquals("유비온", styleJson.getJSONArray("protectedWords").getString(0))
        assertEquals("polite", styleJson.getString("tone"))

        val translateRequest = TextTransformRequest(
            text = "안녕하세요.",
            mode = AIEditorTab.TRANSLATE,
            language = TranslationLanguage.JAPANESE
        )
        corrector.transform(translateRequest)
        val translateJson = JSONObject(transport.lastRequest!!.body!!)
        assertEquals("translate", translateJson.getString("mode"))
        assertEquals("japanese", translateJson.getString("language"))
        assertFalse(translateJson.has("style"))
        assertFalse(translateJson.has("protectedWords"))
        assertFalse(translateJson.has("tone"))
    }

    @Test
    fun testManagedProxyCorrectRequestRemainsUnchanged() = runBlocking {
        val transport = FakeHttpTransport()
        transport.enqueue(200, JSONObject().put("corrected", "됐어.").toString())
        val corrector = ManagedProxySentenceCorrector(
            token = "test-token",
            baseUrl = "https://proxy.example.com",
            transport = transport
        )
        corrector.correct("됬어.")
        val captured = transport.lastRequest!!
        assertEquals("https://proxy.example.com/v1/correct", captured.url)
        val json = JSONObject(captured.body!!)
        assertEquals("됬어.", json.getString("text"))
        assertFalse(json.getBoolean("manual"))
        assertFalse(json.has("mode"))
        assertFalse(json.has("emojify"))
    }

    @Test
    fun testManagedProxyTransformErrorsAndCleaning() = runBlocking {
        val cleanTransport = FakeHttpTransport()
        cleanTransport.enqueue(200, managedTransformResponse("\"Clean result.\""))
        val cleaner = ManagedProxySentenceCorrector(
            token = "test-token",
            baseUrl = "https://proxy.example.com",
            transport = cleanTransport
        )
        assertEquals(
            "Clean result.",
            cleaner.transform(TextTransformRequest("안녕하세요.", AIEditorTab.TRANSLATE))
        )

        for ((status, message) in listOf(
            401 to ManagedProxySentenceCorrector.AUTH_EXPIRED_MESSAGE,
            429 to ManagedProxySentenceCorrector.QUOTA_EXCEEDED_MESSAGE
        )) {
            val transport = FakeHttpTransport()
            transport.enqueue(status, "{}")
            val failing = ManagedProxySentenceCorrector(
                token = "test-token",
                baseUrl = "https://proxy.example.com",
                transport = transport
            )
            try {
                failing.transform(TextTransformRequest("안녕하세요.", AIEditorTab.CORRECT))
                fail("Expected failure")
            } catch (error: CorrectionException) {
                assertEquals(message, error.message)
            }
        }

        val missing = ManagedProxySentenceCorrector(token = null, transport = FakeHttpTransport())
        try {
            missing.transform(TextTransformRequest("안녕하세요.", AIEditorTab.CORRECT))
            fail("Expected unavailable")
        } catch (error: CorrectionUnavailableException) {
            assertEquals(
                ManagedProxySentenceCorrector.MISSING_TOKEN_MESSAGE,
                error.message
            )
        }

        try {
            cleaner.transform(TextTransformRequest("  ", AIEditorTab.CORRECT))
            fail("Expected empty input")
        } catch (error: CorrectionException) {
            assertEquals("변환할 문장이 비어 있습니다.", error.message)
        }
    }

    @Test
    fun testUnavailableTransformerThrowsUnavailable() = runBlocking {
        val transformer = UnavailableTransformer("사용할 수 없습니다.")
        try {
            transformer.transform(TextTransformRequest("안녕하세요.", AIEditorTab.CORRECT))
            fail("Expected unavailable")
        } catch (error: CorrectionUnavailableException) {
            assertEquals("사용할 수 없습니다.", error.message)
        }
    }

    @Test
    fun testCreateTransformerReturnsUnavailableForMissingKeys() = runBlocking {
        val cases = listOf(
            CorrectionProvider.GEMINI to "Gemini API 키가 설정되지 않았습니다.",
            CorrectionProvider.OPENAI to "OpenAI API 키가 설정되지 않았습니다.",
            CorrectionProvider.CLAUDE to "Claude API 키가 설정되지 않았습니다.",
            CorrectionProvider.MANAGED_PROXY to ManagedProxySentenceCorrector.MISSING_TOKEN_MESSAGE
        )
        for ((provider, message) in cases) {
            val transformer = SentenceCorrectorFactory.createTransformer(
                provider = provider,
                geminiModel = null,
                openAIModel = null,
                claudeModel = null,
                apiKey = null,
                transport = FakeHttpTransport()
            )
            assertTrue(provider.name, transformer is UnavailableTransformer)
            try {
                transformer.transform(TextTransformRequest("안녕하세요.", AIEditorTab.CORRECT))
                fail("Expected unavailable for $provider")
            } catch (error: CorrectionUnavailableException) {
                assertEquals(message, error.message)
            }
        }
    }
}
