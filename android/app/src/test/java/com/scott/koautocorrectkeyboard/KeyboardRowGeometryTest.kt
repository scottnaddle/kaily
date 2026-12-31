package com.scott.koautocorrectkeyboard

import com.scott.koautocorrectkeyboard.core.KeyboardRowGeometry
import com.scott.koautocorrectkeyboard.core.RowKeyDescriptor
import com.scott.koautocorrectkeyboard.core.RowKeyFrame
import com.scott.koautocorrectkeyboard.core.RowKeyKind
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class KeyboardRowGeometryTest {
    private val horizontalPadding = 3.0

    private fun row1Keys(): List<RowKeyDescriptor> =
        List(10) { RowKeyDescriptor(RowKeyKind.CHARACTER) }

    private fun row2Keys(): List<RowKeyDescriptor> =
        List(9) { RowKeyDescriptor(RowKeyKind.CHARACTER) }

    private fun row3Keys(): List<RowKeyDescriptor> =
        listOf(RowKeyDescriptor(RowKeyKind.SHIFT, 1.4)) +
            List(7) { RowKeyDescriptor(RowKeyKind.CHARACTER) } +
            listOf(RowKeyDescriptor(RowKeyKind.BACKSPACE, 1.4))

    private fun bottomRowKeys(hasGlobe: Boolean = true): List<RowKeyDescriptor> {
        val keys = mutableListOf(RowKeyDescriptor(RowKeyKind.MODE_SWITCH, 1.2))
        if (hasGlobe) {
            keys.add(RowKeyDescriptor(RowKeyKind.GLOBE, 1.0))
        } else {
            keys.add(RowKeyDescriptor(RowKeyKind.MODE_SWITCH, 1.0))
        }
        keys.add(RowKeyDescriptor(RowKeyKind.SPACE, 4.5))
        keys.add(RowKeyDescriptor(RowKeyKind.RETURN, 1.6))
        return keys
    }

    private fun symbolRow3Keys(): List<RowKeyDescriptor> =
        listOf(RowKeyDescriptor(RowKeyKind.MODE_SWITCH, 1.4)) +
            List(5) { RowKeyDescriptor(RowKeyKind.CHARACTER) } +
            listOf(RowKeyDescriptor(RowKeyKind.BACKSPACE, 1.4))

    private fun proportionalFrames(
        rowWidth: Double,
        horizontalGap: Double,
        keys: List<RowKeyDescriptor>
    ): List<RowKeyFrame> {
        val totalGaps = horizontalGap * maxOf(keys.size - 1, 0)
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
            x += keyWidth + horizontalGap
            frame
        }
    }

    private fun assertFramesEqual(
        actual: List<RowKeyFrame>,
        expected: List<RowKeyFrame>,
        accuracy: Double = 1e-9
    ) {
        assertEquals(expected.size, actual.size)
        for ((lhs, rhs) in actual.zip(expected)) {
            assertEquals(rhs.x, lhs.x, accuracy)
            assertEquals(rhs.width, lhs.width, accuracy)
        }
    }

    private fun assertNoOverlaps(
        frames: List<RowKeyFrame>,
        rowWidth: Double
    ) {
        for (frame in frames) {
            assertTrue(frame.width >= 0)
            assertTrue(frame.x >= 0)
            assertTrue(frame.x.isFinite() && frame.width.isFinite())
        }
        for (index in 0 until frames.size - 1) {
            val lhs = frames[index]
            val rhs = frames[index + 1]
            assertTrue(lhs.x + lhs.width <= rhs.x + 1e-9)
        }
        for (frame in frames) {
            if (frame.width > 0) {
                assertTrue(frame.x + frame.width <= rowWidth + 1e-9)
            }
        }
    }

    @Test
    fun portraitAndLandscapeCharacterKeyWidthsAndCentering() {
        val cases = listOf(402.0 to 6.0, 874.0 to 4.0)
        for ((totalWidth, gap) in cases) {
            val rowWidth = totalWidth - horizontalPadding * 2
            val baseWidth = (rowWidth - 9 * gap) / 10

            val row1 = KeyboardRowGeometry.frames(rowWidth, gap, row1Keys())
            val row2 = KeyboardRowGeometry.frames(rowWidth, gap, row2Keys())
            val row3 = KeyboardRowGeometry.frames(rowWidth, gap, row3Keys())

            assertEquals(10, row1.size)
            assertEquals(9, row2.size)
            assertEquals(9, row3.size)
            for (frame in row1) assertEquals(baseWidth, frame.width, 1e-9)
            for (frame in row2) assertEquals(baseWidth, frame.width, 1e-9)
            for (index in 1..7) assertEquals(baseWidth, row3[index].width, 1e-9)

            val expectedRow2Inset = (baseWidth + gap) / 2
            assertEquals(expectedRow2Inset, row2[0].x, 1e-9)
            assertEquals(
                expectedRow2Inset,
                rowWidth - (row2[8].x + row2[8].width),
                1e-9
            )

            val letterBlockWidth = 7 * baseWidth + 6 * gap
            val expectedBlockStart = (rowWidth - letterBlockWidth) / 2
            val actualBlockEnd = row3[7].x + row3[7].width
            assertEquals(expectedBlockStart, row3[1].x, 1e-9)
            assertEquals(expectedBlockStart, rowWidth - actualBlockEnd, 1e-9)
            assertEquals(0.0, row3[0].x, 1e-9)
            assertEquals(rowWidth, row3[8].x + row3[8].width, 1e-9)

            val sideArea = expectedBlockStart
            val expectedSideWidth = minOf(1.25 * baseWidth, sideArea - gap)
            assertEquals(expectedSideWidth, row3[0].width, 1e-9)
            assertEquals(expectedSideWidth, row3[8].width, 1e-9)

            val leftSideGap = row3[1].x - (row3[0].x + row3[0].width)
            val rightSideGap = row3[8].x - (row3[7].x + row3[7].width)
            assertEquals(leftSideGap, rightSideGap, 1e-9)
            assertTrue(leftSideGap >= gap - 1e-9)

            assertNoOverlaps(row1, rowWidth)
            assertNoOverlaps(row2, rowWidth)
            assertNoOverlaps(row3, rowWidth)
        }
    }

    @Test
    fun iPhone17PortraitKeyCenters() {
        val totalWidth = 402.0
        val rowWidth = totalWidth - horizontalPadding * 2
        val gap = 6.0
        val baseWidth = (rowWidth - 9 * gap) / 10

        val row2 = KeyboardRowGeometry.frames(rowWidth, gap, row2Keys())
        val expectedLeadingInset = (baseWidth + gap) / 2
        val expectedIx = horizontalPadding +
            expectedLeadingInset +
            8 * (baseWidth + gap) +
            baseWidth / 2
        val iCenterX = horizontalPadding + row2[8].x + row2[8].width / 2
        assertEquals(expectedIx, iCenterX, 1e-9)
        assertEquals(361.8, iCenterX, 1e-9)

        val row3 = KeyboardRowGeometry.frames(rowWidth, gap, row3Keys())
        val expectedTieutCenterX = 120.6
        val tieutCenterX = horizontalPadding + row3[2].x + row3[2].width / 2
        assertEquals(expectedTieutCenterX, tieutCenterX, 1e-9)
    }

    @Test
    fun row3ShiftAndBackspaceGeometry() {
        val rowWidth = 396.0
        val gap = 6.0
        val baseWidth = (rowWidth - 9 * gap) / 10
        val frames = KeyboardRowGeometry.frames(rowWidth, gap, row3Keys())

        assertEquals(9, frames.size)
        assertEquals(0.0, frames[0].x, 1e-9)
        assertEquals(1.25 * baseWidth, frames[0].width, 1e-9)
        assertEquals(42.75, frames[0].width, 1e-9)
        assertEquals(rowWidth - frames[8].width, frames[8].x, 1e-9)
        assertEquals(frames[0].width, frames[8].width, 1e-9)

        val blockStart = frames[1].x
        val blockEnd = frames[7].x + frames[7].width
        assertEquals(rowWidth - blockEnd, blockStart, 1e-9)
        assertEquals(7 * baseWidth + 6 * gap, blockEnd - blockStart, 1e-9)

        val leftGap = blockStart - (frames[0].x + frames[0].width)
        val rightGap = frames[8].x - blockEnd
        assertEquals(rightGap, leftGap, 1e-9)
        assertEquals(17.55, leftGap, 1e-9)

        assertNoOverlaps(frames, rowWidth)
    }

    @Test
    fun row4AndSymbolRowsMatchProportionalLayout() {
        val rowWidth = 396.0
        val gap = 6.0
        val rows = listOf(
            row1Keys(),
            bottomRowKeys(hasGlobe = true),
            bottomRowKeys(hasGlobe = false),
            symbolRow3Keys()
        )
        for (keys in rows) {
            val actual = KeyboardRowGeometry.frames(rowWidth, gap, keys)
            val expected = proportionalFrames(rowWidth, gap, keys)
            assertFramesEqual(actual, expected)
        }
    }

    @Test
    fun narrowWidthsHaveNoNegativeWidthsOrOverlaps() {
        val gaps = listOf(6.0, 4.0)
        val widths = listOf(396.0, 220.0, 120.0, 80.0, 60.0, 54.0, 40.0, 20.0, 9.0, 0.0)
        val rows = listOf(
            row1Keys(),
            row2Keys(),
            row3Keys(),
            bottomRowKeys(hasGlobe = true),
            symbolRow3Keys()
        )
        for (gap in gaps) {
            for (rowWidth in widths) {
                for (keys in rows) {
                    val frames = KeyboardRowGeometry.frames(rowWidth, gap, keys)
                    assertEquals(keys.size, frames.size)
                    assertNoOverlaps(frames, rowWidth)
                }
            }
        }
    }

    @Test
    fun row3FallsBackToProportionalLayoutWhenTooNarrow() {
        val gap = 6.0
        val keys = row3Keys()
        for (rowWidth in listOf(54.0, 48.0, 20.0, 0.0)) {
            val actual = KeyboardRowGeometry.frames(rowWidth, gap, keys)
            val expected = proportionalFrames(rowWidth, gap, keys)
            assertFramesEqual(actual, expected)
        }
    }

    @Test
    fun android360dpWidthRowsStayInside() {
        val rowWidth = 360.0 - horizontalPadding * 2
        val gap = 6.0
        val rows = listOf(
            row1Keys(),
            row2Keys(),
            row3Keys(),
            bottomRowKeys(hasGlobe = false),
            symbolRow3Keys()
        )
        for (keys in rows) {
            val frames = KeyboardRowGeometry.frames(rowWidth, gap, keys)
            assertNoOverlaps(frames, rowWidth)
            assertTrue(frames.first().x >= 0.0)
            assertTrue(frames.last().let { it.x + it.width } <= rowWidth + 1e-9)
        }
    }
}
