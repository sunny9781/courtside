package ca.sunny9781.courtside

import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Shader
import android.graphics.Typeface
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics

/**
 * 3.162: one of the [PremiumPictures], as wide as the modifier says (16:9). Only a picture: no focus, no taps.
 * `after` = how many screen refreshes to wait before drawing it (its space is kept), so opening the Premium tab doesn't
 * draw all of them at once on an older Fire Stick.
 */
@Composable
fun PremiumPicture(feature: Premium.Feature, modifier: Modifier = Modifier, after: Int = 0) {
    val pen = remember { Pen() }
    var ready by remember { mutableStateOf(after == 0) }
    LaunchedEffect(Unit) { repeat(after) { withFrameNanos { } }; ready = true }
    if (!ready) Box(modifier.aspectRatio(16f / 9f))
    else Canvas(modifier.aspectRatio(16f / 9f).semantics { contentDescription = PremiumPictures.describe(feature) }) {
        val canvas = drawContext.canvas.nativeCanvas
        val saved = canvas.save()
        canvas.scale(size.width / 320f, size.width / 320f)
        pen.canvas = canvas
        PremiumPictures.draw(pen, feature)
        canvas.restoreToCount(saved)
    }
}

/** The few things the pictures are drawn with. Plain Android drawing, the same on every version from 7.1 up. */
class Pen {
    lateinit var canvas: Canvas
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
    private val ink = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG)

    private fun solid(colour: Long) = fill.apply { shader = null; color = colour.toInt() }
    private fun thin(width: Float, colour: Long) = stroke.apply { shader = null; strokeWidth = width; color = colour.toInt() }

    fun box(x: Float, y: Float, w: Float, h: Float, round: Float, colour: Long) =
        canvas.drawRoundRect(x, y, x + w, y + h, round, round, solid(colour))

    fun gradient(x: Float, y: Float, w: Float, h: Float, round: Float, from: Long, to: Long, down: Boolean) {
        fill.color = 0xFF000000.toInt()
        fill.shader = LinearGradient(x, y, if (down) x else x + w, if (down) y + h else y, from.toInt(), to.toInt(), Shader.TileMode.CLAMP)
        canvas.drawRoundRect(x, y, x + w, y + h, round, round, fill)
    }

    /** Drawn just inside the box, from `colour` on the left to `to` on the right. */
    fun outline(x: Float, y: Float, w: Float, h: Float, round: Float, width: Float, colour: Long, to: Long = colour) {
        val paint = thin(width, colour)
        if (to != colour) { paint.color = 0xFF000000.toInt(); paint.shader = LinearGradient(x, y, x + w, y, colour.toInt(), to.toInt(), Shader.TileMode.CLAMP) }
        canvas.drawRoundRect(x + width / 2, y + width / 2, x + w - width / 2, y + h - width / 2, round, round, paint)
    }

    fun circle(x: Float, y: Float, radius: Float, colour: Long) = canvas.drawCircle(x, y, radius, solid(colour))
    fun ring(x: Float, y: Float, radius: Float, width: Float, colour: Long) = canvas.drawCircle(x, y, radius, thin(width, colour))
    fun oval(x: Float, y: Float, w: Float, h: Float, width: Float, colour: Long) = canvas.drawOval(x, y, x + w, y + h, thin(width, colour))
    fun arc(x: Float, y: Float, radius: Float, start: Float, sweep: Float, width: Float, colour: Long) =
        canvas.drawArc(x - radius, y - radius, x + radius, y + radius, start, sweep, false, thin(width, colour))
    fun line(x: Float, y: Float, toX: Float, toY: Float, width: Float, colour: Long) = canvas.drawLine(x, y, toX, toY, thin(width, colour))

    /** A filled shape through these points (x, y, x, y, …). */
    fun shape(colour: Long, vararg points: Float) {
        val path = Path()
        path.moveTo(points[0], points[1])
        for (i in 2 until points.size step 2) path.lineTo(points[i], points[i + 1])
        path.close()
        canvas.drawPath(path, solid(colour))
    }

    fun width(text: String, size: Float): Float { ink.textSize = size; ink.typeface = Typeface.DEFAULT_BOLD; return ink.measureText(text) }

    /** `y` is the line the letters stand on. */
    fun text(text: String, x: Float, y: Float, size: Float, colour: Long, bold: Boolean = false, right: Boolean = false, centre: Boolean = false) {
        ink.textSize = size
        ink.typeface = if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
        ink.color = colour.toInt()
        ink.textAlign = if (right) Paint.Align.RIGHT else if (centre) Paint.Align.CENTER else Paint.Align.LEFT
        canvas.drawText(text, x, y, ink)
    }

    /** Whatever `draw` draws stays inside this box. */
    fun inside(x: Float, y: Float, w: Float, h: Float, round: Float, draw: () -> Unit) {
        val saved = canvas.save()
        if (round > 0f) canvas.clipPath(Path().apply { addRoundRect(x, y, x + w, y + h, round, round, Path.Direction.CW) })
        else canvas.clipRect(x, y, x + w, y + h)
        draw()
        canvas.restoreToCount(saved)
    }

    // ---- Little signs, each about 2 x `r` across, centred on x, y

    fun play(x: Float, y: Float, r: Float, colour: Long) = shape(colour, x - r * 0.7f, y - r, x + r, y, x - r * 0.7f, y + r)

    fun heart(x: Float, y: Float, r: Float, colour: Long) {
        circle(x - r * 0.46f, y - r * 0.28f, r * 0.52f, colour)
        circle(x + r * 0.46f, y - r * 0.28f, r * 0.52f, colour)
        shape(colour, x - r * 0.90f, y, x - r * 0.4f, y - r * 0.30f, x + r * 0.4f, y - r * 0.30f, x + r * 0.90f, y, x, y + r * 0.88f)
    }

    fun lock(x: Float, y: Float, r: Float, colour: Long) {
        arc(x, y - r * 0.25f, r * 0.5f, 180f, 180f, r * 0.24f, colour)
        box(x - r * 0.78f, y - r * 0.2f, r * 1.56f, r * 1.2f, r * 0.25f, colour)
    }

    /** An eye with a line through it: hidden. */
    fun eyeOff(x: Float, y: Float, r: Float, colour: Long) {
        oval(x - r, y - r * 0.58f, r * 2, r * 1.16f, r * 0.16f, colour)
        circle(x, y, r * 0.3f, colour)
        line(x - r * 0.8f, y - r * 0.8f, x + r * 0.8f, y + r * 0.8f, r * 0.18f, colour)
    }

    fun flame(x: Float, y: Float, r: Float, colour: Long) {
        circle(x, y + r * 0.3f, r * 0.62f, colour)
        shape(colour, x - r * 0.60f, y + r * 0.15f, x - r * 0.42f, y - r * 0.35f, x - r * 0.18f, y - r * 0.1f, x + r * 0.08f, y - r, x + r * 0.62f, y + r * 0.25f)
        circle(x, y + r * 0.48f, r * 0.26f, 0xFF241F3A)
    }
}
