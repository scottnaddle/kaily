package com.scott.koautocorrectkeyboard.core

enum class RowKeyKind { CHARACTER, SHIFT, BACKSPACE, MODE_SWITCH, GLOBE, SPACE, RETURN }

data class RowKeyDescriptor(
    val kind: RowKeyKind,
    val widthMultiplier: Double = 1.0
)

data class RowKeyFrame(
    val x: Double,
    val width: Double
)

object KeyboardRowGeometry {
    const val STANDARD_ROW_KEY_COUNT = 10
    const val SIDE_KEY_WIDTH_MULTIPLIER = 1.25

    fun frames(
        rowWidth: Double,
        horizontalGap: Double,
        keys: List<RowKeyDescriptor>
    ): List<RowKeyFrame> {
        if (keys.isEmpty()) return emptyList()

        val width = maxOf(rowWidth, 0.0)
        val gap = maxOf(horizontalGap, 0.0)
        val base = (width - (STANDARD_ROW_KEY_COUNT - 1) * gap) / STANDARD_ROW_KEY_COUNT

        if (base > 0) {
            if (keys.size == 9 && keys.all { it.kind == RowKeyKind.CHARACTER }) {
                val inset = (width - (9 * base + 8 * gap)) / 2
                return (0 until 9).map { index ->
                    RowKeyFrame(inset + index * (base + gap), base)
                }
            }

            if (keys.size == 9 &&
                keys.first().kind == RowKeyKind.SHIFT &&
                keys.last().kind == RowKeyKind.BACKSPACE &&
                keys.subList(1, 8).all { it.kind == RowKeyKind.CHARACTER }
            ) {
                val letterBlockWidth = 7 * base + 6 * gap
                val sideArea = (width - letterBlockWidth) / 2
                val maximumSideKeyWidth = sideArea - gap
                if (maximumSideKeyWidth > 0) {
                    val side = minOf(SIDE_KEY_WIDTH_MULTIPLIER * base, maximumSideKeyWidth)
                    return buildList {
                        add(RowKeyFrame(0.0, side))
                        for (index in 0 until 7) {
                            add(RowKeyFrame(sideArea + index * (base + gap), base))
                        }
                        add(RowKeyFrame(width - side, side))
                    }
                }
            }
        }

        return proportionalFrames(width, gap, keys)
    }

    private fun proportionalFrames(
        rowWidth: Double,
        gap: Double,
        keys: List<RowKeyDescriptor>
    ): List<RowKeyFrame> {
        val totalGaps = gap * maxOf(keys.size - 1, 0)
        val availableWidth = maxOf(rowWidth - totalGaps, 0.0)
        val totalUnits = keys.sumOf { it.widthMultiplier }
        var x = 0.0
        return keys.map { key ->
            val keyWidth = if (totalUnits > 0.0) {
                availableWidth * key.widthMultiplier / totalUnits
            } else {
                0.0
            }
            val frame = RowKeyFrame(x, keyWidth)
            x += keyWidth + gap
            frame
        }
    }
}
