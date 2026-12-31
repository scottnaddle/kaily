package com.scott.koautocorrectkeyboard

import com.scott.koautocorrectkeyboard.core.KeyGridLayout
import com.scott.koautocorrectkeyboard.core.KeyboardLayouts
import com.scott.koautocorrectkeyboard.core.KeyboardMetrics
import com.scott.koautocorrectkeyboard.core.KeyboardMode
import com.scott.koautocorrectkeyboard.core.ShiftState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class KeyGridLayoutTest {
    private val rows = KeyboardLayouts.rows(
        mode = KeyboardMode.HANGUL,
        shift = ShiftState.OFF,
        lastLetterMode = KeyboardMode.HANGUL,
        returnLabel = "리턴"
    )

    @Test
    fun rowGeometryMatchesSpecAt412dp() {
        val density = 2f
        val widthPx = 412f * density
        val spec = KeyboardMetrics.portrait
        val result = KeyGridLayout.layout(rows, widthPx, density, spec)

        assertEquals(10 + 9 + 9 + 4, result.keys.size)
        assertEquals(listOf(10, 9, 9, 4), result.rows.map { it.size })

        val rowHeight = 47.5f * density
        assertEquals(rowHeight, spec.rowHeightDp * density, 1e-4f)
        val expectedRowTops = listOf(8f, 66.5f, 125f, 183.5f).map { it * density }
        for ((rowIndex, expectedTop) in expectedRowTops.withIndex()) {
            val row = result.rows[rowIndex]
            for (key in row) {
                assertEquals(expectedTop, key.rect.top, 1e-3f)
                assertEquals(expectedTop + rowHeight, key.rect.bottom, 1e-3f)
            }
        }
        assertEquals(3f * density, result.rows[0].first().rect.left, 1e-3f)
    }

    @Test
    fun hitTestResolvesExactKeys() {
        val result = KeyGridLayout.layout(rows, 412f, 1f, KeyboardMetrics.portrait)
        val target = result.rows[0][3]
        val x = (target.rect.left + target.rect.right) / 2f
        val y = (target.rect.top + target.rect.bottom) / 2f
        assertEquals(target.id, result.hitTest(x, y)?.id)
    }

    @Test
    fun hitTestResolvesHorizontalGutterToNearestKey() {
        val result = KeyGridLayout.layout(rows, 412f, 1f, KeyboardMetrics.portrait)
        val row2 = result.rows[1]
        val first = row2[0]
        val second = row2[1]
        assertTrue(first.rect.right < second.rect.left)
        val y = (first.rect.top + first.rect.bottom) / 2f

        assertEquals("ㅁ", result.hitTest(first.rect.right + 1f, y)?.key?.label)
        assertEquals("ㄴ", result.hitTest(second.rect.left - 1f, y)?.key?.label)
    }

    @Test
    fun hitTestResolvesVerticalGutterToNearerRow() {
        val result = KeyGridLayout.layout(rows, 412f, 1f, KeyboardMetrics.portrait)
        val row1Key = result.rows[0][4]
        val row2Key = result.rows[1][4]
        assertTrue(row1Key.rect.bottom < row2Key.rect.top)
        val x = (row1Key.rect.left + row1Key.rect.right) / 2f

        assertEquals(0, result.hitTest(x, row1Key.rect.bottom + 1f)?.row)
        assertEquals(1, result.hitTest(x, row2Key.rect.top - 1f)?.row)
    }

    @Test
    fun hitTestLeftOfRow2ChoosesFirstKey() {
        val result = KeyGridLayout.layout(rows, 412f, 1f, KeyboardMetrics.portrait)
        val first = result.rows[1][0]
        val y = (first.rect.top + first.rect.bottom) / 2f
        assertEquals("ㅁ", result.hitTest(3f, y)?.key?.label)
    }

    @Test
    fun hitTestRightEdgeChoosesLastRow2Key() {
        val result = KeyGridLayout.layout(rows, 412f, 1f, KeyboardMetrics.portrait)
        val first = result.rows[1][0]
        val y = (first.rect.top + first.rect.bottom) / 2f
        assertEquals("ㅣ", result.hitTest(420f, y)?.key?.label)
    }

    @Test
    fun hitTestAboveAndBelowGridChoosesEdgeRows() {
        val result = KeyGridLayout.layout(rows, 412f, 1f, KeyboardMetrics.portrait)
        val x = 200f
        assertEquals(0, result.hitTest(x, -5f)?.row)
        assertEquals(3, result.hitTest(x, 245f)?.row)
    }

    @Test
    fun hitTestRow3GapBetweenShiftAndFirstLetter() {
        val result = KeyGridLayout.layout(rows, 412f, 1f, KeyboardMetrics.portrait)
        val row3 = result.rows[2]
        val shift = row3[0]
        val firstLetter = row3[1]
        assertTrue(shift.rect.right < firstLetter.rect.left)
        val y = (shift.rect.top + shift.rect.bottom) / 2f
        assertEquals("⇧", result.hitTest(shift.rect.right + 1f, y)?.key?.label)
        assertEquals("ㅋ", result.hitTest(firstLetter.rect.left - 1f, y)?.key?.label)
    }

    @Test
    fun hitTestNeverReturnsNullAcrossAndBeyondGrid() {
        val width = 412f
        val height = 236f
        val result = KeyGridLayout.layout(rows, width, 1f, KeyboardMetrics.portrait)
        var x = -10f
        while (x <= width + 10f) {
            var y = -10f
            while (y <= height + 10f) {
                assertNotNull("null at $x,$y", result.hitTest(x, y))
                y += 5f
            }
            x += 5f
        }
    }
}
