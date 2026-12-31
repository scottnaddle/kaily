package com.scott.koautocorrectkeyboard.core

data class KeyRect(
    val left: Float,
    val top: Float,
    val right: Float,
    val bottom: Float
) {
    val width: Float get() = right - left
    val height: Float get() = bottom - top

    fun contains(x: Float, y: Float): Boolean =
        x >= left && x < right && y >= top && y < bottom
}

data class GridKey(
    val key: KeyDefinition,
    val rect: KeyRect,
    val row: Int,
    val index: Int
) {
    val id: String get() = "$row-$index"
}

object KeyGridLayout {
    class Result(
        val keys: List<GridKey>,
        val rows: List<List<GridKey>>
    ) {
        fun hitTest(x: Float, y: Float): GridKey? = KeyGridLayout.hitTest(this, x, y)
    }

    fun layout(
        rows: List<List<KeyDefinition>>,
        widthPx: Float,
        density: Float,
        m: KeyboardMetrics.Spec
    ): Result {
        val horizontalPadding = m.horizontalPaddingDp * density
        val horizontalGap = m.horizontalGapDp * density
        val verticalGap = m.verticalGapDp * density
        val topInset = m.topInsetDp * density
        val rowHeight = m.rowHeightDp * density
        val rowWidth = maxOf(widthPx - horizontalPadding * 2f, 0f)

        val allKeys = mutableListOf<GridKey>()
        val rowsResult = mutableListOf<List<GridKey>>()

        rows.forEachIndexed { rowIndex, row ->
            if (row.isEmpty()) return@forEachIndexed
            val frames = KeyboardRowGeometry.frames(
                rowWidth = rowWidth.toDouble(),
                horizontalGap = horizontalGap.toDouble(),
                keys = row.map { it.rowDescriptor }
            )
            val y = topInset + rowIndex * (rowHeight + verticalGap)
            val rowKeys = mutableListOf<GridKey>()
            row.forEachIndexed { keyIndex, key ->
                if (keyIndex >= frames.size) return@forEachIndexed
                val frame = frames[keyIndex]
                val left = horizontalPadding + frame.x.toFloat()
                val rect = KeyRect(
                    left = left,
                    top = y,
                    right = left + frame.width.toFloat(),
                    bottom = y + rowHeight
                )
                val gridKey = GridKey(key, rect, rowIndex, keyIndex)
                rowKeys.add(gridKey)
                allKeys.add(gridKey)
            }
            if (rowKeys.isNotEmpty()) rowsResult.add(rowKeys)
        }

        return Result(allKeys, rowsResult)
    }

    fun hitTest(result: Result, x: Float, y: Float): GridKey? {
        if (result.keys.isEmpty()) return null

        for (key in result.keys) {
            if (key.rect.contains(x, y)) return key
        }

        var nearestRow: List<GridKey>? = null
        var nearestRowDistance = Float.MAX_VALUE

        for (row in result.rows) {
            val first = row.first()
            val minY = first.rect.top
            val maxY = first.rect.bottom
            val distance = when {
                y < minY -> minY - y
                y > maxY -> y - maxY
                else -> 0f
            }
            if (distance < nearestRowDistance) {
                nearestRowDistance = distance
                nearestRow = row
            }
        }

        val row = nearestRow ?: return null
        var nearestKey = row.first()
        var nearestHorizontalDistance = Float.MAX_VALUE

        for (key in row) {
            val distance = when {
                x < key.rect.left -> key.rect.left - x
                x > key.rect.right -> x - key.rect.right
                else -> 0f
            }
            if (distance < nearestHorizontalDistance) {
                nearestHorizontalDistance = distance
                nearestKey = key
            }
        }
        return nearestKey
    }

    fun hitTest(keys: List<GridKey>, x: Float, y: Float): GridKey? {
        if (keys.isEmpty()) return null
        val rows = keys.groupBy { it.row }.toSortedMap().values.toList()
        return hitTest(Result(keys, rows), x, y)
    }
}
