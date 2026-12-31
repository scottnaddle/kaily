package com.scott.koautocorrectkeyboard.core

object KeyboardMetrics {
    data class Spec(
        val topBarHeightDp: Float,
        val gridHeightDp: Float,
        val horizontalPaddingDp: Float,
        val horizontalGapDp: Float,
        val verticalGapDp: Float,
        val topInsetDp: Float,
        val bottomInsetDp: Float,
        val characterLabelSizeDp: Float,
        val functionLabelSizeDp: Float,
        val glyphSizeDp: Float,
        val cornerRadiusDp: Float = 8.5f,
        val shadowOffsetDp: Float = 1f,
        val previewWidthDp: Float = 44f,
        val previewHeightDp: Float = 56f,
        val previewLabelSizeSp: Float = 32f,
        val previewCornerRadiusDp: Float = 10f,
        val previewElevationDp: Float = 3f,
        val minLabelScale: Float = 0.55f
    ) {
        val rowHeightDp: Float
            get() = (gridHeightDp - topInsetDp - bottomInsetDp - verticalGapDp * 3f) / 4f

        val totalHeightDp: Float
            get() = topBarHeightDp + gridHeightDp
    }

    val portrait = Spec(
        topBarHeightDp = 44f,
        gridHeightDp = 236f,
        horizontalPaddingDp = 3f,
        horizontalGapDp = 6f,
        verticalGapDp = 11f,
        topInsetDp = 8f,
        bottomInsetDp = 5f,
        characterLabelSizeDp = 24f,
        functionLabelSizeDp = 18f,
        glyphSizeDp = 20f
    )

    val landscape = Spec(
        topBarHeightDp = 36f,
        gridHeightDp = 176f,
        horizontalPaddingDp = 3f,
        horizontalGapDp = 4f,
        verticalGapDp = 7f,
        topInsetDp = 2f,
        bottomInsetDp = 3f,
        characterLabelSizeDp = 22f,
        functionLabelSizeDp = 17f,
        glyphSizeDp = 19f
    )

    fun spec(landscape: Boolean): Spec = if (landscape) this.landscape else portrait

    fun topBarHeightDp(landscape: Boolean): Float = spec(landscape).topBarHeightDp

    fun gridHeightDp(landscape: Boolean): Float = spec(landscape).gridHeightDp
}
