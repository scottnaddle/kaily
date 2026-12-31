package com.scott.koautocorrectkeyboard.settings

import android.content.SharedPreferences
import com.scott.koautocorrectkeyboard.core.KeyValueStore

class SharedPreferencesKeyValueStore(
    private val prefs: SharedPreferences
) : KeyValueStore {
    override fun getString(k: String): String? = prefs.getString(k, null)

    override fun putString(k: String, v: String?) {
        val editor = prefs.edit()
        if (v == null) {
            editor.remove(k)
        } else {
            editor.putString(k, v)
        }
        editor.apply()
    }

    override fun getBoolean(k: String, d: Boolean): Boolean = prefs.getBoolean(k, d)

    override fun putBoolean(k: String, v: Boolean) {
        prefs.edit().putBoolean(k, v).apply()
    }
}
