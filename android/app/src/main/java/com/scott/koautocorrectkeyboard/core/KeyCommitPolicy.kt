package com.scott.koautocorrectkeyboard.core

enum class KeyCommitPhase { DOWN, UP }

object KeyCommitPolicy {
    fun commitPhase(kind: KeyKind): KeyCommitPhase = when (kind) {
        KeyKind.CHARACTER, KeyKind.SHIFT, KeyKind.BACKSPACE -> KeyCommitPhase.DOWN
        KeyKind.MODE_SWITCH, KeyKind.LANGUAGE, KeyKind.SPACE, KeyKind.RETURN -> KeyCommitPhase.UP
    }
}
