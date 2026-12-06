package ca.sunny9781.courtside

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.unit.dp

/**
 * The Home tab's icon (3.11): a court seen from above (outline, half-court line, centre circle, both keys), in place of
 * the house, so the tab reads as games and scores. Matches the Apple apps' "sportscourt.fill" symbol.
 */
val CourtIcon: ImageVector by lazy {
    ImageVector.Builder("Court", 24.dp, 24.dp, 24f, 24f).apply {
        path(stroke = SolidColor(Color.Black), strokeLineWidth = 1.8f, strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round) {
            // Outline with rounded corners.
            moveTo(4f, 5f); lineTo(20f, 5f)
            arcTo(2f, 2f, 0f, false, true, 22f, 7f); lineTo(22f, 17f)
            arcTo(2f, 2f, 0f, false, true, 20f, 19f); lineTo(4f, 19f)
            arcTo(2f, 2f, 0f, false, true, 2f, 17f); lineTo(2f, 7f)
            arcTo(2f, 2f, 0f, false, true, 4f, 5f); close()
            // Half-court line.
            moveTo(12f, 5f); lineTo(12f, 19f)
            // Centre circle.
            moveTo(14.5f, 12f)
            arcTo(2.5f, 2.5f, 0f, true, true, 9.5f, 12f)
            arcTo(2.5f, 2.5f, 0f, true, true, 14.5f, 12f)
            // The keys at each end.
            moveTo(2f, 9.5f); lineTo(5.5f, 9.5f); lineTo(5.5f, 14.5f); lineTo(2f, 14.5f)
            moveTo(22f, 9.5f); lineTo(18.5f, 9.5f); lineTo(18.5f, 14.5f); lineTo(22f, 14.5f)
        }
    }.build()
}
