package com.scott.koautocorrectkeyboard.core

data class ComposerDelta(
    val deleteCount: Int,
    val insertText: String
) {
    companion object {
        val EMPTY = ComposerDelta(0, "")
    }
}

class HangulComposer {
    private sealed class Unit {
        data class Consonant(val initial: Int) : Unit()
        data class Vowel(val medial: Int) : Unit()
        data class Syllable(
            val initial: Int,
            val medial: Int,
            val final: Int? = null
        ) : Unit()
    }

    private sealed class Jamo {
        data class Consonant(val initial: Int) : Jamo()
        data class Vowel(val medial: Int) : Jamo()
    }

    private val units = mutableListOf<Unit>()

    @get:Synchronized
    val preedit: String
        get() = render(units)

    @Synchronized
    fun process(ascii: Char): ComposerDelta {
        val old = render(units)
        val jamo = jamoFor(ascii)
        if (jamo == null) {
            units.clear()
            return ComposerDelta(0, ascii.toString())
        }
        when (jamo) {
            is Jamo.Consonant -> processConsonant(jamo.initial)
            is Jamo.Vowel -> processVowel(jamo.medial)
        }
        val new = render(units)
        return delta(old, new)
    }

    @Synchronized
    fun backspace(): ComposerDelta? {
        if (units.isEmpty()) return null
        val old = render(units)
        val last = units.last()
        when (last) {
            is Unit.Consonant -> units.removeAt(units.lastIndex)
            is Unit.Vowel -> {
                val base = MEDIAL_BACKSPACE_BASE[last.medial]
                if (base != null) {
                    units[units.lastIndex] = Unit.Vowel(base)
                } else {
                    units.removeAt(units.lastIndex)
                }
            }
            is Unit.Syllable -> {
                val final = last.final
                if (final != null) {
                    val base = FINAL_BACKSPACE_BASE[final]
                    units[units.lastIndex] = last.copy(final = base)
                } else {
                    val base = MEDIAL_BACKSPACE_BASE[last.medial]
                    if (base != null) {
                        units[units.lastIndex] = last.copy(medial = base)
                    } else {
                        units[units.lastIndex] = Unit.Consonant(last.initial)
                    }
                }
            }
        }
        val new = render(units)
        return delta(old, new)
    }

    @Synchronized
    fun flush(): ComposerDelta {
        if (units.isEmpty()) return ComposerDelta.EMPTY
        units.clear()
        return ComposerDelta.EMPTY
    }

    @Synchronized
    fun reset() {
        units.clear()
    }

    private fun processConsonant(initial: Int) {
        if (units.isEmpty()) {
            units.add(Unit.Consonant(initial))
            return
        }
        when (val last = units.last()) {
            is Unit.Syllable -> {
                if (last.medial == NO_MEDIAL) {
                    units[units.lastIndex] = Unit.Syllable(last.initial, 0)
                    return
                }
                val newFinal = INITIAL_TO_FINAL[initial]
                if (last.final == null && newFinal >= 0) {
                    units[units.lastIndex] = last.copy(final = newFinal)
                } else if (last.final != null && newFinal >= 0) {
                    val combined = composeFinal(last.final, newFinal)
                    if (combined != null) {
                        units[units.lastIndex] = last.copy(final = combined)
                    } else {
                        units.add(Unit.Consonant(initial))
                    }
                } else {
                    units.add(Unit.Consonant(initial))
                }
            }
            is Unit.Consonant -> {
                units.add(Unit.Consonant(initial))
            }
            is Unit.Vowel -> {
                units.add(Unit.Consonant(initial))
            }
        }
    }

    private fun processVowel(medial: Int) {
        if (units.isEmpty()) {
            units.add(Unit.Vowel(medial))
            return
        }
        when (val last = units.last()) {
            is Unit.Consonant -> {
                units[units.lastIndex] = Unit.Syllable(last.initial, medial)
            }
            is Unit.Vowel -> {
                val combined = composeMedial(last.medial, medial)
                if (combined != null) {
                    units[units.lastIndex] = Unit.Vowel(combined)
                } else {
                    units.add(Unit.Vowel(medial))
                }
            }
            is Unit.Syllable -> {
                if (last.final != null) {
                    val split = splitFinal(last.final)
                    units[units.lastIndex] = last.copy(final = split.first)
                    units.add(Unit.Syllable(split.second, medial))
                } else {
                    val combined = composeMedial(last.medial, medial)
                    if (combined != null) {
                        units[units.lastIndex] = last.copy(medial = combined)
                    } else {
                        units.add(Unit.Vowel(medial))
                    }
                }
            }
        }
    }

    private fun splitFinal(final: Int): Pair<Int?, Int> {
        val parts = FINAL_SPLIT[final]
        if (parts != null) {
            return Pair(parts.first, parts.second)
        }
        val initial = FINAL_TO_INITIAL[final]
        return Pair(null, initial)
    }

    private fun render(list: List<Unit>): String {
        val builder = StringBuilder()
        for (unit in list) {
            when (unit) {
                is Unit.Consonant -> builder.append(CHOSEONG[unit.initial])
                is Unit.Vowel -> builder.append(JUNGSEONG[unit.medial])
                is Unit.Syllable -> {
                    val t = if (unit.final == null) 0 else unit.final + 1
                    val code = 0xAC00 + (unit.initial * 21 + unit.medial) * 28 + t
                    builder.append(code.toChar())
                }
            }
        }
        return builder.toString()
    }

    private fun delta(from: String, to: String): ComposerDelta {
        var common = 0
        val max = minOf(from.length, to.length)
        while (common < max && from[common] == to[common]) {
            common++
        }
        return ComposerDelta(
            deleteCount = from.length - common,
            insertText = to.substring(common)
        )
    }

    private fun jamoFor(ascii: Char): Jamo? {
        val initial = CONSONANT_KEYS[ascii]
        if (initial != null) return Jamo.Consonant(initial)
        val medial = VOWEL_KEYS[ascii]
        if (medial != null) return Jamo.Vowel(medial)
        return null
    }

    private fun composeFinal(first: Int, second: Int): Int? {
        for (entry in FINAL_COMPOUNDS) {
            if (entry.first == first && entry.second == second) {
                return entry.third
            }
        }
        return null
    }

    private fun composeMedial(first: Int, second: Int): Int? {
        for (entry in MEDIAL_COMPOUNDS) {
            if (entry.first == first && entry.second == second) {
                return entry.third
            }
        }
        return null
    }

    companion object {
        private const val NO_MEDIAL = -1

        private val CHOSEONG = charArrayOf(
            'ㄱ', 'ㄲ', 'ㄴ', 'ㄷ', 'ㄸ', 'ㄹ', 'ㅁ', 'ㅂ', 'ㅃ', 'ㅅ',
            'ㅆ', 'ㅇ', 'ㅈ', 'ㅉ', 'ㅊ', 'ㅋ', 'ㅌ', 'ㅍ', 'ㅎ'
        )

        private val JUNGSEONG = charArrayOf(
            'ㅏ', 'ㅐ', 'ㅑ', 'ㅒ', 'ㅓ', 'ㅔ', 'ㅕ', 'ㅖ', 'ㅗ', 'ㅘ',
            'ㅙ', 'ㅚ', 'ㅛ', 'ㅜ', 'ㅝ', 'ㅞ', 'ㅟ', 'ㅠ', 'ㅡ', 'ㅢ', 'ㅣ'
        )

        // Index matches the Hangul syllable T-index minus one.
        private val JONGSEONG = charArrayOf(
            'ㄱ', 'ㄲ', 'ㄳ', 'ㄴ', 'ㄵ', 'ㄶ', 'ㄷ', 'ㄹ', 'ㄺ', 'ㄻ',
            'ㄼ', 'ㄽ', 'ㄾ', 'ㄿ', 'ㅀ', 'ㅁ', 'ㅂ', 'ㅄ', 'ㅅ', 'ㅆ',
            'ㅇ', 'ㅈ', 'ㅊ', 'ㅋ', 'ㅌ', 'ㅍ', 'ㅎ'
        )

        private val CONSONANT_KEYS: Map<Char, Int> = mapOf(
            'q' to 7, 'Q' to 8,
            'w' to 12, 'W' to 13,
            'e' to 3, 'E' to 4,
            'r' to 0, 'R' to 1,
            't' to 9, 'T' to 10,
            'a' to 6, 'A' to 6,
            's' to 2, 'S' to 2,
            'd' to 11, 'D' to 11,
            'f' to 5, 'F' to 5,
            'g' to 18, 'G' to 18,
            'z' to 15, 'Z' to 15,
            'x' to 16, 'X' to 16,
            'c' to 14, 'C' to 14,
            'v' to 17, 'V' to 17
        )

        private val VOWEL_KEYS: Map<Char, Int> = mapOf(
            'y' to 12, 'Y' to 12,
            'u' to 6, 'U' to 6,
            'i' to 2, 'I' to 2,
            'o' to 1, 'O' to 3,
            'p' to 5, 'P' to 7,
            'h' to 8, 'H' to 8,
            'j' to 4, 'J' to 4,
            'k' to 0, 'K' to 0,
            'l' to 20, 'L' to 20,
            'b' to 17, 'B' to 17,
            'n' to 13, 'N' to 13,
            'm' to 18, 'M' to 18
        )

        private val INITIAL_TO_FINAL = intArrayOf(
            0, 1, 3, 6, -1, 7, 15, 16, -1, 18,
            19, 20, 21, -1, 22, 23, 24, 25, 26
        )

        private val FINAL_TO_INITIAL = intArrayOf(
            0, 1, -1, 2, -1, -1, 3, 5, -1, -1,
            -1, -1, -1, -1, -1, 6, 7, -1, 9, 10,
            11, 12, 14, 15, 16, 17, 18
        )

        private val FINAL_COMPOUNDS = listOf(
            Triple(0, 18, 2),   // ㄱ + ㅅ = ㄳ
            Triple(3, 21, 4),   // ㄴ + ㅈ = ㄵ
            Triple(3, 26, 5),   // ㄴ + ㅎ = ㄶ
            Triple(7, 0, 8),    // ㄹ + ㄱ = ㄺ
            Triple(7, 15, 9),   // ㄹ + ㅁ = ㄻ
            Triple(7, 16, 10),  // ㄹ + ㅂ = ㄼ
            Triple(7, 18, 11),  // ㄹ + ㅅ = ㄽ
            Triple(7, 24, 12),  // ㄹ + ㅌ = ㄾ
            Triple(7, 25, 13),  // ㄹ + ㅍ = ㄿ
            Triple(7, 26, 14),  // ㄹ + ㅎ = ㅀ
            Triple(16, 18, 17)  // ㅂ + ㅅ = ㅄ
        )

        private val MEDIAL_COMPOUNDS = listOf(
            Triple(8, 0, 9),    // ㅗ + ㅏ = ㅘ
            Triple(8, 1, 10),   // ㅗ + ㅐ = ㅙ
            Triple(8, 20, 11),  // ㅗ + ㅣ = ㅚ
            Triple(13, 4, 14),  // ㅜ + ㅓ = ㅝ
            Triple(13, 5, 15),  // ㅜ + ㅔ = ㅞ
            Triple(13, 20, 16), // ㅜ + ㅣ = ㅟ
            Triple(18, 20, 19)  // ㅡ + ㅣ = ㅢ
        )

        private val MEDIAL_BACKSPACE_BASE = mapOf(
            9 to 8,
            10 to 8,
            11 to 8,
            14 to 13,
            15 to 13,
            16 to 13,
            19 to 18
        )

        private val FINAL_BACKSPACE_BASE = mapOf(
            2 to 0,
            4 to 3,
            5 to 3,
            8 to 7,
            9 to 7,
            10 to 7,
            11 to 7,
            12 to 7,
            13 to 7,
            14 to 7,
            17 to 16
        )

        private val FINAL_SPLIT: Map<Int, Pair<Int, Int>> = mapOf(
            2 to Pair(0, 9),    // ㄳ -> ㄱ + ㅅ
            4 to Pair(3, 12),   // ㄵ -> ㄴ + ㅈ
            5 to Pair(3, 18),   // ㄶ -> ㄴ + ㅎ
            8 to Pair(7, 0),    // ㄺ -> ㄹ + ㄱ
            9 to Pair(7, 6),    // ㄻ -> ㄹ + ㅁ
            10 to Pair(7, 7),   // ㄼ -> ㄹ + ㅂ
            11 to Pair(7, 9),   // ㄽ -> ㄹ + ㅅ
            12 to Pair(7, 16),  // ㄾ -> ㄹ + ㅌ
            13 to Pair(7, 17),  // ㄿ -> ㄹ + ㅍ
            14 to Pair(7, 18),  // ㅀ -> ㄹ + ㅎ
            17 to Pair(16, 9)   // ㅄ -> ㅂ + ㅅ
        )
    }
}
