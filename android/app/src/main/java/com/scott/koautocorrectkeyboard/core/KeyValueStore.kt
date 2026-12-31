package com.scott.koautocorrectkeyboard.core

interface KeyValueStore {
    fun getString(k: String): String?
    fun putString(k: String, v: String?)
    fun getBoolean(k: String, d: Boolean): Boolean
    fun putBoolean(k: String, v: Boolean)
}

class InMemoryKeyValueStore : KeyValueStore {
    private val values = mutableMapOf<String, Any>()

    @Synchronized
    override fun getString(k: String): String? = values[k] as? String

    @Synchronized
    override fun putString(k: String, v: String?) {
        if (v == null) {
            values.remove(k)
        } else {
            values[k] = v
        }
    }

    @Synchronized
    override fun getBoolean(k: String, d: Boolean): Boolean =
        values[k] as? Boolean ?: d

    @Synchronized
    override fun putBoolean(k: String, v: Boolean) {
        values[k] = v
    }
}
