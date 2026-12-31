package com.scott.koautocorrectkeyboard.settings

import android.content.Context
import android.content.SharedPreferences
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import com.scott.koautocorrectkeyboard.core.AutoAssistMode
import com.scott.koautocorrectkeyboard.core.CorrectionProvider
import com.scott.koautocorrectkeyboard.core.CorrectionSettings
import com.scott.koautocorrectkeyboard.core.CorrectionSettingsProvider
import com.scott.koautocorrectkeyboard.core.ClaudeSentenceCorrector
import com.scott.koautocorrectkeyboard.core.GeminiSentenceCorrector
import com.scott.koautocorrectkeyboard.core.KeyValueStore
import com.scott.koautocorrectkeyboard.core.ManagedProxySentenceCorrector
import com.scott.koautocorrectkeyboard.core.ManagedSubscriptionStorage
import com.scott.koautocorrectkeyboard.core.ManagedUsageSnapshot
import com.scott.koautocorrectkeyboard.core.OpenAISentenceCorrector
import com.scott.koautocorrectkeyboard.core.TranslationLanguage
import com.scott.koautocorrectkeyboard.core.maskedKey
import com.scott.koautocorrectkeyboard.core.normalizedAPIKeyValue
import org.json.JSONObject
import java.security.KeyStore
import java.util.Base64
import java.util.Locale
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class SettingsRepository(context: Context) :
    CorrectionSettingsProvider, ManagedSubscriptionStorage {
    private val prefs: SharedPreferences =
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    val keyValueStore: KeyValueStore = SharedPreferencesKeyValueStore(prefs)

    var selectedProvider: CorrectionProvider
        get() = CorrectionProvider.fromStored(prefs.getString(KEY_SELECTED_PROVIDER, null))
        set(value) {
            prefs.edit().putString(KEY_SELECTED_PROVIDER, value.name.lowercase(Locale.ROOT)).apply()
        }

    var geminiModel: String
        get() = normalizedModel(
            prefs.getString(KEY_GEMINI_MODEL, null),
            DEFAULT_GEMINI_MODEL
        )
        set(value) {
            prefs.edit()
                .putString(KEY_GEMINI_MODEL, normalizedModel(value, DEFAULT_GEMINI_MODEL))
                .apply()
        }

    var openAIModel: String
        get() = normalizedOpenAIModel(prefs.getString(KEY_OPENAI_MODEL, null))
        set(value) {
            prefs.edit()
                .putString(KEY_OPENAI_MODEL, normalizedOpenAIModel(value))
                .apply()
        }

    var claudeModel: String
        get() = normalizedModel(
            prefs.getString(KEY_CLAUDE_MODEL, null),
            DEFAULT_CLAUDE_MODEL
        )
        set(value) {
            prefs.edit()
                .putString(KEY_CLAUDE_MODEL, normalizedModel(value, DEFAULT_CLAUDE_MODEL))
                .apply()
        }

    override var proxyBaseUrl: String
        get() = normalizedProxyBaseUrl(prefs.getString(KEY_PROXY_BASE_URL, null))
        set(value) {
            prefs.edit()
                .putString(KEY_PROXY_BASE_URL, normalizedProxyBaseUrl(value))
                .apply()
        }

    var autoAssistMode: AutoAssistMode
        get() {
            val stored = prefs.getString(KEY_AUTO_ASSIST_MODE, null)
            AutoAssistMode.fromRaw(stored)?.let { return it }
            val legacyAutoCorrect = prefs.getBoolean(KEY_AUTO_CORRECT, true)
            return if (legacyAutoCorrect) AutoAssistMode.CORRECT else AutoAssistMode.OFF
        }
        set(value) {
            prefs.edit()
                .putString(KEY_AUTO_ASSIST_MODE, value.rawValue)
                .putBoolean(KEY_AUTO_CORRECT, value == AutoAssistMode.CORRECT)
                .apply()
        }

    var autoTranslateLanguage: TranslationLanguage
        get() = TranslationLanguage.fromRaw(prefs.getString(KEY_AUTO_TRANSLATE_LANGUAGE, null))
            ?: TranslationLanguage.ENGLISH
        set(value) {
            prefs.edit().putString(KEY_AUTO_TRANSLATE_LANGUAGE, value.rawValue).apply()
        }

    var autoCorrectEnabled: Boolean
        get() = autoAssistMode == AutoAssistMode.CORRECT
        set(value) {
            autoAssistMode = if (value) AutoAssistMode.CORRECT else AutoAssistMode.OFF
        }

    fun cycleAutoAssistMode(): AutoAssistMode {
        val next = autoAssistMode.next
        autoAssistMode = next
        return next
    }

    fun selectAutoTranslateLanguage(language: TranslationLanguage) {
        autoTranslateLanguage = language
    }

    var triggerOnPunctuation: Boolean
        get() = prefs.getBoolean(KEY_TRIGGER_PUNCTUATION, true)
        set(value) {
            prefs.edit().putBoolean(KEY_TRIGGER_PUNCTUATION, value).apply()
        }

    var triggerOnReturn: Boolean
        get() = prefs.getBoolean(KEY_TRIGGER_RETURN, true)
        set(value) {
            prefs.edit().putBoolean(KEY_TRIGGER_RETURN, value).apply()
        }

    var debounceMilliseconds: Int
        get() = clampDebounce(prefs.getInt(KEY_DEBOUNCE, DEFAULT_DEBOUNCE_MS))
        set(value) {
            prefs.edit().putInt(KEY_DEBOUNCE, clampDebounce(value)).apply()
        }

    override fun loadCorrectionSettings(): CorrectionSettings {
        return CorrectionSettings(
            autoAssistMode = autoAssistMode,
            autoTranslateLanguage = autoTranslateLanguage,
            triggerOnPunctuation = triggerOnPunctuation,
            triggerOnReturn = triggerOnReturn,
            debounceMilliseconds = debounceMilliseconds
        )
    }

    fun modelFor(provider: CorrectionProvider): String {
        return when (provider) {
            CorrectionProvider.GEMINI -> geminiModel
            CorrectionProvider.OPENAI -> openAIModel
            CorrectionProvider.CLAUDE -> claudeModel
            CorrectionProvider.MANAGED_PROXY -> ""
        }
    }

    fun setModelFor(provider: CorrectionProvider, model: String) {
        when (provider) {
            CorrectionProvider.GEMINI -> geminiModel = model
            CorrectionProvider.OPENAI -> openAIModel = model
            CorrectionProvider.CLAUDE -> claudeModel = model
            CorrectionProvider.MANAGED_PROXY -> Unit
        }
    }

    fun getApiKey(provider: CorrectionProvider): String? {
        val stored = prefs.getString(apiKeyPrefKey(provider), null) ?: return null
        val decoded = when {
            stored.startsWith(ENCRYPTED_PREFIX) -> {
                try {
                    decrypt(stored.removePrefix(ENCRYPTED_PREFIX))
                } catch (_: Exception) {
                    null
                }
            }
            stored.startsWith(PLAIN_PREFIX) -> stored.removePrefix(PLAIN_PREFIX)
            else -> stored
        }
        return normalizedAPIKeyValue(decoded)
    }

    fun saveApiKey(provider: CorrectionProvider, rawKey: String) {
        val normalized = normalizedAPIKeyValue(rawKey)
            ?: throw IllegalArgumentException("API 키가 비어 있습니다.")
        val stored = try {
            ENCRYPTED_PREFIX + encrypt(normalized)
        } catch (_: Exception) {
            PLAIN_PREFIX + normalized
        }
        prefs.edit().putString(apiKeyPrefKey(provider), stored).apply()
    }

    fun deleteApiKey(provider: CorrectionProvider) {
        prefs.edit().remove(apiKeyPrefKey(provider)).apply()
    }

    fun hasApiKey(provider: CorrectionProvider): Boolean = getApiKey(provider) != null

    override fun getProxyToken(): String? = getApiKey(CorrectionProvider.MANAGED_PROXY)

    override fun saveProxyToken(rawToken: String) {
        saveApiKey(CorrectionProvider.MANAGED_PROXY, rawToken)
    }

    override fun managedDeviceId(): String {
        val existing = prefs.getString(KEY_MANAGED_DEVICE_ID, null)
        if (existing != null && runCatching { UUID.fromString(existing) }.isSuccess) {
            return existing
        }
        val generated = UUID.randomUUID().toString()
        prefs.edit().putString(KEY_MANAGED_DEVICE_ID, generated).apply()
        return generated
    }

    @Synchronized
    override fun loadManagedUsageSnapshot(): ManagedUsageSnapshot? {
        val raw = prefs.getString(KEY_MANAGED_USAGE_SNAPSHOT, null) ?: return null
        return try {
            val json = JSONObject(raw)
            val expiresAt = if (json.has("expiresAt") && !json.isNull("expiresAt")) {
                json.optLong("expiresAt")
            } else {
                null
            }
            ManagedUsageSnapshot(
                plan = json.optString("plan", "none"),
                expiresAtMillis = expiresAt,
                dailyUsed = json.optInt("dailyUsed", 0),
                dailyLimit = json.optInt("dailyLimit", 0),
                monthlyUsed = json.optInt("monthlyUsed", 0),
                monthlyLimit = json.optInt("monthlyLimit", 0)
            )
        } catch (_: Exception) {
            null
        }
    }

    @Synchronized
    override fun saveManagedUsageSnapshot(snapshot: ManagedUsageSnapshot) {
        val json = JSONObject().apply {
            put("plan", snapshot.plan)
            snapshot.expiresAtMillis?.let { put("expiresAt", it) }
            put("dailyUsed", snapshot.dailyUsed)
            put("dailyLimit", snapshot.dailyLimit)
            put("monthlyUsed", snapshot.monthlyUsed)
            put("monthlyLimit", snapshot.monthlyLimit)
        }
        prefs.edit().putString(KEY_MANAGED_USAGE_SNAPSHOT, json.toString()).apply()
    }

    @Synchronized
    override fun clearManagedUsageSnapshot() {
        prefs.edit().remove(KEY_MANAGED_USAGE_SNAPSHOT).apply()
    }

    fun deleteProxyToken() {
        deleteApiKey(CorrectionProvider.MANAGED_PROXY)
    }

    fun proxyTokenStatusText(): String = keyStatusText(CorrectionProvider.MANAGED_PROXY)

    fun keyStatusText(provider: CorrectionProvider): String {
        val key = getApiKey(provider) ?: return "미설정"
        return "저장됨 (${maskedKey(key)})"
    }

    fun keyStatus(provider: CorrectionProvider): String {
        return keyStatusText(provider)
    }

    private fun apiKeyPrefKey(provider: CorrectionProvider): String {
        return when (provider) {
            CorrectionProvider.GEMINI -> KEY_GEMINI_API
            CorrectionProvider.OPENAI -> KEY_OPENAI_API
            CorrectionProvider.CLAUDE -> KEY_CLAUDE_API
            CorrectionProvider.MANAGED_PROXY -> KEY_PROXY_TOKEN
        }
    }

    private fun encrypt(value: String): String {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateSecretKey())
        val iv = cipher.iv
        val ciphertext = cipher.doFinal(value.toByteArray(Charsets.UTF_8))
        val combined = ByteArray(iv.size + ciphertext.size)
        System.arraycopy(iv, 0, combined, 0, iv.size)
        System.arraycopy(ciphertext, 0, combined, iv.size, ciphertext.size)
        return Base64.getEncoder().encodeToString(combined)
    }

    private fun decrypt(payload: String): String {
        val combined = Base64.getDecoder().decode(payload)
        if (combined.size <= GCM_IV_LENGTH) {
            throw IllegalArgumentException("Invalid encrypted payload")
        }
        val iv = combined.copyOfRange(0, GCM_IV_LENGTH)
        val ciphertext = combined.copyOfRange(GCM_IV_LENGTH, combined.size)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, getOrCreateSecretKey(), GCMParameterSpec(128, iv))
        return String(cipher.doFinal(ciphertext), Charsets.UTF_8)
    }

    private fun getOrCreateSecretKey(): SecretKey {
        val keyStore = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        val existing = keyStore.getEntry(KEY_ALIAS, null) as? KeyStore.SecretKeyEntry
        if (existing != null) return existing.secretKey
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE)
        val spec = KeyGenParameterSpec.Builder(
            KEY_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setRandomizedEncryptionRequired(true)
            .build()
        generator.init(spec)
        return generator.generateKey()
    }

    companion object {
        const val DEFAULT_DEBOUNCE_MS = 250
        const val MIN_DEBOUNCE_MS = 100
        const val MAX_DEBOUNCE_MS = 2000
        const val DEFAULT_GEMINI_MODEL = GeminiSentenceCorrector.defaultModel
        const val DEFAULT_OPENAI_MODEL = OpenAISentenceCorrector.defaultModel
        const val DEFAULT_CLAUDE_MODEL = ClaudeSentenceCorrector.defaultModel
        const val DEFAULT_PROXY_BASE_URL = ManagedProxySentenceCorrector.defaultBaseUrl

        val GEMINI_MODEL_PRESETS: List<String> = listOf("gemini-3.5-flash-lite")
        val OPENAI_MODEL_PRESETS: List<String> = listOf(
            "gpt-6-luna",
            "gpt-6.1-terra",
            "gpt-4o-mini"
        )
        val CLAUDE_MODEL_PRESETS: List<String> = listOf(
            "claude-haiku-5-5",
            "claude-sonnet-5-5"
        )

        private const val PREFS_NAME = "ko_autocorrect_settings"
        private const val KEY_SELECTED_PROVIDER = "selectedProvider"
        private const val KEY_GEMINI_MODEL = "geminiModel"
        private const val KEY_OPENAI_MODEL = "openAIModel"
        private const val KEY_CLAUDE_MODEL = "claudeModel"
        private const val KEY_PROXY_BASE_URL = "proxyBaseUrl"
        private const val KEY_AUTO_CORRECT = "autoCorrectEnabled"
        private const val KEY_AUTO_ASSIST_MODE = "autoAssistMode"
        private const val KEY_AUTO_TRANSLATE_LANGUAGE = "autoTranslateLanguage"
        private const val KEY_MANAGED_DEVICE_ID = "managedDeviceID"
        private const val KEY_MANAGED_USAGE_SNAPSHOT = "managedUsageSnapshot"
        private const val KEY_TRIGGER_PUNCTUATION = "triggerOnPunctuation"
        private const val KEY_TRIGGER_RETURN = "triggerOnReturn"
        private const val KEY_DEBOUNCE = "debounceMilliseconds"
        private const val KEY_GEMINI_API = "geminiApiKey"
        private const val KEY_OPENAI_API = "openAIApiKey"
        private const val KEY_CLAUDE_API = "claudeApiKey"
        private const val KEY_PROXY_TOKEN = "proxyToken"
        private const val ENCRYPTED_PREFIX = "enc:"
        private const val PLAIN_PREFIX = "plain:"
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
        private const val KEY_ALIAS = "ko_autocorrect_api_key"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"
        private const val GCM_IV_LENGTH = 12

        fun clampDebounce(milliseconds: Int): Int =
            milliseconds.coerceIn(MIN_DEBOUNCE_MS, MAX_DEBOUNCE_MS)

        fun normalizedModel(raw: String?, fallback: String): String {
            if (raw == null) return fallback
            val trimmed = raw.trim()
            if (trimmed.isEmpty() || trimmed.startsWith("$") || trimmed.startsWith("\"")) {
                return fallback
            }
            return trimmed
        }

        fun normalizedProxyBaseUrl(raw: String?): String {
            if (raw == null) return DEFAULT_PROXY_BASE_URL
            var trimmed = raw.trim()
            if (trimmed.isEmpty() || trimmed.startsWith("$") || trimmed.startsWith("\"")) {
                return DEFAULT_PROXY_BASE_URL
            }
            while (trimmed.endsWith("/")) {
                trimmed = trimmed.dropLast(1)
            }
            return trimmed.ifEmpty { DEFAULT_PROXY_BASE_URL }
        }

        fun normalizedOpenAIModel(raw: String?): String {
            val model = normalizedModel(raw, DEFAULT_OPENAI_MODEL)
            if (model.lowercase(Locale.ROOT) == "gpt-4.1-nano") {
                return DEFAULT_OPENAI_MODEL
            }
            return model
        }
    }
}
