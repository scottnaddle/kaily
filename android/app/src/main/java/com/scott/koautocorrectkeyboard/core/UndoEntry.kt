package com.scott.koautocorrectkeyboard.core

data class UndoEntry(
    val original: String,
    val corrected: String,
    val trailingWhitespace: String,
    val learnsPersonalization: Boolean = true
)
