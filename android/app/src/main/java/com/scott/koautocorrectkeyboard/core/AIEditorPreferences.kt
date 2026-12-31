package com.scott.koautocorrectkeyboard.core

data class AIEditorPreferences(
    val rememberLastAIEditorConfig: Boolean = true,
    val lastTab: AIEditorTab = AIEditorTab.CORRECT,
    val lastStyle: StylePreset = StylePreset.BUSINESS,
    val lastLanguage: TranslationLanguage = TranslationLanguage.ENGLISH,
    val lastEmojify: Boolean = false
)

class AIEditorPreferencesStore(private val store: KeyValueStore) {
    @Synchronized
    fun load(): AIEditorPreferences {
        val remember = store.getBoolean(rememberKey, true)
        val tab = AIEditorTab.fromRaw(store.getString(lastTabKey)) ?: AIEditorTab.CORRECT
        val style = StylePreset.fromRaw(store.getString(lastStyleKey)) ?: StylePreset.BUSINESS
        val language = TranslationLanguage.fromRaw(store.getString(lastLanguageKey))
            ?: TranslationLanguage.ENGLISH
        val emojify = store.getBoolean(lastEmojifyKey, false)
        return AIEditorPreferences(
            rememberLastAIEditorConfig = remember,
            lastTab = tab,
            lastStyle = style,
            lastLanguage = language,
            lastEmojify = emojify
        )
    }

    @Synchronized
    fun initialConfig(): AIEditorPreferences {
        val stored = load()
        if (!stored.rememberLastAIEditorConfig) {
            return AIEditorPreferences(rememberLastAIEditorConfig = false)
        }
        return stored
    }

    @Synchronized
    fun record(
        tab: AIEditorTab,
        style: StylePreset,
        language: TranslationLanguage,
        emojify: Boolean
    ) {
        val remember = store.getBoolean(rememberKey, true)
        if (!remember) return
        store.putString(lastTabKey, tab.rawValue)
        store.putString(lastStyleKey, style.rawValue)
        store.putString(lastLanguageKey, language.rawValue)
        store.putBoolean(lastEmojifyKey, emojify)
    }

    @Synchronized
    fun setRememberLastAIEditorConfig(remember: Boolean) {
        store.putBoolean(rememberKey, remember)
    }

    @Synchronized
    fun reset() {
        store.putBoolean(rememberKey, true)
        store.putString(lastTabKey, null)
        store.putString(lastStyleKey, null)
        store.putString(lastLanguageKey, null)
        store.putBoolean(lastEmojifyKey, false)
    }

    companion object {
        const val rememberKey = "aiEditor.rememberLastConfig"
        const val lastTabKey = "aiEditor.lastTab"
        const val lastStyleKey = "aiEditor.lastStyle"
        const val lastLanguageKey = "aiEditor.lastLanguage"
        const val lastEmojifyKey = "aiEditor.lastEmojify"
    }
}
