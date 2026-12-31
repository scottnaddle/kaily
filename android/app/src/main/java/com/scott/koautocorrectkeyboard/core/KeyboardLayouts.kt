package com.scott.koautocorrectkeyboard.core

enum class KeyKind { CHARACTER, SHIFT, BACKSPACE, MODE_SWITCH, LANGUAGE, SPACE, RETURN }

data class KeyDefinition(
    val kind: KeyKind,
    val label: String,
    val shiftedLabel: String? = label,
    val asciiInput: Char? = null,
    val widthMultiplier: Double = 1.0,
    val longPressLabel: String? = null
) {
    val rowDescriptor: RowKeyDescriptor
        get() = RowKeyDescriptor(kind.rowKind, widthMultiplier)
}

val KeyKind.rowKind: RowKeyKind
    get() = when (this) {
        KeyKind.CHARACTER -> RowKeyKind.CHARACTER
        KeyKind.SHIFT -> RowKeyKind.SHIFT
        KeyKind.BACKSPACE -> RowKeyKind.BACKSPACE
        KeyKind.MODE_SWITCH -> RowKeyKind.MODE_SWITCH
        KeyKind.LANGUAGE -> RowKeyKind.MODE_SWITCH
        KeyKind.SPACE -> RowKeyKind.SPACE
        KeyKind.RETURN -> RowKeyKind.RETURN
    }

object KeyboardLayouts {
    private data class ShiftedEntry(
        val label: String,
        val shiftedLabel: String,
        val ascii: Char,
        val shiftedAscii: Char
    )

    private val hangulRow1 = listOf(
        ShiftedEntry("ㅂ", "ㅃ", 'q', 'Q'),
        ShiftedEntry("ㅈ", "ㅉ", 'w', 'W'),
        ShiftedEntry("ㄷ", "ㄸ", 'e', 'E'),
        ShiftedEntry("ㄱ", "ㄲ", 'r', 'R'),
        ShiftedEntry("ㅅ", "ㅆ", 't', 'T'),
        ShiftedEntry("ㅛ", "ㅛ", 'y', 'y'),
        ShiftedEntry("ㅕ", "ㅕ", 'u', 'u'),
        ShiftedEntry("ㅑ", "ㅑ", 'i', 'i'),
        ShiftedEntry("ㅐ", "ㅒ", 'o', 'O'),
        ShiftedEntry("ㅔ", "ㅖ", 'p', 'P')
    )

    private val hangulRow2 = listOf(
        Triple("ㅁ", 'a', 'A'),
        Triple("ㄴ", 's', 'S'),
        Triple("ㅇ", 'd', 'D'),
        Triple("ㄹ", 'f', 'F'),
        Triple("ㅎ", 'g', 'G'),
        Triple("ㅗ", 'h', 'H'),
        Triple("ㅓ", 'j', 'J'),
        Triple("ㅏ", 'k', 'K'),
        Triple("ㅣ", 'l', 'L')
    )

    private val hangulRow3 = listOf(
        Triple("ㅋ", 'z', 'Z'),
        Triple("ㅌ", 'x', 'X'),
        Triple("ㅊ", 'c', 'C'),
        Triple("ㅍ", 'v', 'V'),
        Triple("ㅠ", 'b', 'B'),
        Triple("ㅜ", 'n', 'N'),
        Triple("ㅡ", 'm', 'M')
    )

    private val numberRow1 = listOf("1", "2", "3", "4", "5", "6", "7", "8", "9", "0")
    private val numberRow2 = listOf("-", "/", ":", ";", "(", ")", "₩", "&", "@", "\"")
    private val punctuationRow = listOf(".", ",", "?", "!", "'")
    private val symbolRow1 = listOf("[", "]", "{", "}", "#", "%", "^", "*", "+", "=")
    private val symbolRow2 = listOf("_", "\\", "|", "~", "<", ">", "$", "€", "£", "·")

    fun rows(
        mode: KeyboardMode,
        shift: ShiftState,
        lastLetterMode: KeyboardMode,
        returnLabel: String
    ): List<List<KeyDefinition>> {
        return when (mode) {
            KeyboardMode.HANGUL -> hangulRows(shift, returnLabel)
            KeyboardMode.ENGLISH -> englishRows(shift, returnLabel)
            KeyboardMode.NUMBERS -> numberRows(lastLetterMode, returnLabel)
            KeyboardMode.SYMBOLS -> symbolRows(lastLetterMode, returnLabel)
        }
    }

    private fun hangulRows(
        shift: ShiftState,
        returnLabel: String
    ): List<List<KeyDefinition>> {
        val shifted = shift.isActive

        val row1 = hangulRow1.map { entry ->
            KeyDefinition(
                kind = KeyKind.CHARACTER,
                label = if (shifted) entry.shiftedLabel else entry.label,
                shiftedLabel = entry.shiftedLabel,
                asciiInput = if (shifted) entry.shiftedAscii else entry.ascii,
                longPressLabel = entry.shiftedLabel
            )
        }

        val row2 = hangulRow2.map { (label, lower, upper) ->
            KeyDefinition(
                kind = KeyKind.CHARACTER,
                label = label,
                shiftedLabel = label,
                asciiInput = if (shifted) upper else lower
            )
        }

        val row3 = mutableListOf(
            KeyDefinition(
                kind = KeyKind.SHIFT,
                label = if (shift == ShiftState.LOCKED) "⇪" else "⇧",
                widthMultiplier = 1.4
            )
        )
        row3.addAll(hangulRow3.map { (label, lower, upper) ->
            KeyDefinition(
                kind = KeyKind.CHARACTER,
                label = label,
                shiftedLabel = label,
                asciiInput = if (shifted) upper else lower
            )
        })
        row3.add(KeyDefinition(kind = KeyKind.BACKSPACE, label = "⌫", widthMultiplier = 1.4))

        val row4 = listOf(
            KeyDefinition(kind = KeyKind.MODE_SWITCH, label = "123", widthMultiplier = 1.2),
            KeyDefinition(kind = KeyKind.LANGUAGE, label = "한/영", widthMultiplier = 1.0),
            KeyDefinition(
                kind = KeyKind.SPACE,
                label = "한글",
                widthMultiplier = 4.5
            ),
            KeyDefinition(
                kind = KeyKind.RETURN,
                label = returnLabel,
                widthMultiplier = 1.6
            )
        )

        return listOf(row1, row2, row3, row4)
    }

    private fun englishRows(
        shift: ShiftState,
        returnLabel: String
    ): List<List<KeyDefinition>> {
        val uppercase = shift.isActive

        fun letterKey(ch: Char): KeyDefinition {
            val lower = ch.lowercaseChar()
            val upper = ch.uppercaseChar()
            return KeyDefinition(
                kind = KeyKind.CHARACTER,
                label = if (uppercase) upper.toString() else lower.toString(),
                shiftedLabel = upper.toString(),
                asciiInput = if (uppercase) upper else lower
            )
        }

        val row1 = "qwertyuiop".map(::letterKey)
        val row2 = "asdfghjkl".map(::letterKey)
        val row3 = mutableListOf(
            KeyDefinition(
                kind = KeyKind.SHIFT,
                label = if (shift == ShiftState.LOCKED) "⇪" else "⇧",
                widthMultiplier = 1.4
            )
        )
        row3.addAll("zxcvbnm".map(::letterKey))
        row3.add(KeyDefinition(kind = KeyKind.BACKSPACE, label = "⌫", widthMultiplier = 1.4))
        val row4 = listOf(
            KeyDefinition(kind = KeyKind.MODE_SWITCH, label = "123", widthMultiplier = 1.2),
            KeyDefinition(kind = KeyKind.LANGUAGE, label = "한/영", widthMultiplier = 1.0),
            KeyDefinition(kind = KeyKind.SPACE, label = "space", widthMultiplier = 4.5),
            KeyDefinition(
                kind = KeyKind.RETURN,
                label = returnLabel,
                widthMultiplier = 1.6
            )
        )
        return listOf(row1, row2, row3, row4)
    }

    private fun characterSpec(label: String): KeyDefinition {
        return KeyDefinition(
            kind = KeyKind.CHARACTER,
            label = label,
            shiftedLabel = label,
            asciiInput = label[0],
            longPressLabel = if (label == ".") "…" else label
        )
    }

    private fun numberRows(
        lastLetterMode: KeyboardMode,
        returnLabel: String
    ): List<List<KeyDefinition>> {
        val row1 = numberRow1.map(::characterSpec)
        val row2 = numberRow2.map(::characterSpec)
        val row3 = mutableListOf(
            KeyDefinition(kind = KeyKind.MODE_SWITCH, label = "#+=", widthMultiplier = 1.4)
        )
        row3.addAll(punctuationRow.map(::characterSpec))
        row3.add(KeyDefinition(kind = KeyKind.BACKSPACE, label = "⌫", widthMultiplier = 1.4))
        return listOf(row1, row2, row3, bottomSymbolRow(lastLetterMode, returnLabel))
    }

    private fun symbolRows(
        lastLetterMode: KeyboardMode,
        returnLabel: String
    ): List<List<KeyDefinition>> {
        val row1 = symbolRow1.map(::characterSpec)
        val row2 = symbolRow2.map(::characterSpec)
        val row3 = mutableListOf(
            KeyDefinition(kind = KeyKind.MODE_SWITCH, label = "123", widthMultiplier = 1.4)
        )
        row3.addAll(punctuationRow.map(::characterSpec))
        row3.add(KeyDefinition(kind = KeyKind.BACKSPACE, label = "⌫", widthMultiplier = 1.4))
        return listOf(row1, row2, row3, bottomSymbolRow(lastLetterMode, returnLabel))
    }

    private fun bottomSymbolRow(
        lastLetterMode: KeyboardMode,
        returnLabel: String
    ): List<KeyDefinition> {
        val switchLabel = if (lastLetterMode == KeyboardMode.ENGLISH) "ABC" else "한글"
        return listOf(
            KeyDefinition(kind = KeyKind.MODE_SWITCH, label = switchLabel, widthMultiplier = 1.2),
            KeyDefinition(kind = KeyKind.SPACE, label = "space", widthMultiplier = 4.5),
            KeyDefinition(
                kind = KeyKind.RETURN,
                label = returnLabel,
                widthMultiplier = 1.6
            )
        )
    }
}
