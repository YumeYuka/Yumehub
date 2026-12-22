package moe.yumeyuka.markdown.compose

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import moe.yumeyuka.markdown.core.SvgMotion
import moe.yumeyuka.markdown.core.SvgRectAnimation
import moe.yumeyuka.markdown.core.SvgTyping

/**
 * One frame source per mounted Markdown document. Individual SVGs only subscribe while they are
 * visible, so a document with no visible animation does not keep a frame loop alive.
 */
@Stable
internal class NativeSvgAnimationClock(private val scope: CoroutineScope) {
    private var subscribers = 0
    private var ticker: Job? = null
    var timeMillis by mutableLongStateOf(0L)
        private set

    // Subscriptions and callbacks run on the composition's main thread.
    fun subscribe(): AutoCloseable {
        if (++subscribers == 1) {
            ticker = scope.launch {
                var previous = withFrameMillis { it }
                while (isActive) withFrameMillis { now ->
                    timeMillis += (now - previous).coerceAtLeast(0L)
                    previous = now
                }
            }
        }
        var closed = false
        return AutoCloseable {
            if (!closed && --subscribers == 0) {
                ticker?.cancel()
                ticker = null
            }
            closed = true
        }
    }
}

internal val LocalNativeSvgAnimationClock =
    staticCompositionLocalOf<NativeSvgAnimationClock?> { null }

@Composable
internal fun rememberNativeSvgAnimationClock(): NativeSvgAnimationClock {
    val scope = rememberCoroutineScope()
    return remember(scope) { NativeSvgAnimationClock(scope) }
}

/**
 * Read only in draw/layer scopes or snapshotFlow. Freeze each image independently even when another
 * subscriber keeps the document ticker alive.
 */
@Composable
fun rememberNativeSvgElapsed(playing: Boolean): () -> Long {
    val clock = LocalNativeSvgAnimationClock.current ?: rememberNativeSvgAnimationClock()
    var paused by remember(clock) { mutableLongStateOf(0L) }
    var start by remember(clock) { mutableLongStateOf(0L) }
    DisposableEffect(clock, playing) {
        if (!playing) return@DisposableEffect onDispose {}
        start = clock.timeMillis - paused
        val subscription = clock.subscribe()
        onDispose {
            paused = clock.timeMillis - start
            subscription.close()
        }
    }
    return remember(clock, playing) { { if (playing) clock.timeMillis - start else paused } }
}

@Composable
private fun rememberSvgPhase(duration: Long, active: Boolean, visible: Boolean): () -> Float {
    val elapsed = rememberNativeSvgElapsed(active && visible && duration > 0L)
    return remember(elapsed, duration) {
        { if (duration > 0L) (elapsed() % duration).toFloat() / duration else 0f }
    }
}

/** Play a single layer without decoding its SVG again on each frame. */
@Composable
fun NativeSvgMotion(
    bitmap: ImageBitmap,
    alt: String?,
    motion: SvgMotion,
    active: Boolean,
    modifier: Modifier = Modifier,
) {
    var visible by remember { mutableStateOf(false) }
    val phase = rememberSvgPhase(motion.durationMillis, active, visible)
    Box(
        modifier.clipToBounds().onGloballyPositioned { visible = !it.boundsInWindow().isEmpty },
        contentAlignment = Alignment.Center,
    ) {
        Image(
            bitmap,
            alt,
            Modifier.aspectRatio(bitmap.width.toFloat() / bitmap.height).graphicsLayer {
                val t = phase()
                translationX = size.width * motion.dx * t
                translationY = size.height * motion.dy * t
                rotationZ = motion.rotation * t
                transformOrigin = TransformOrigin(motion.pivotX, motion.pivotY)
                alpha = motion.startAlpha + (motion.endAlpha - motion.startAlpha) * t
            },
        )
    }
}

/** Render a parsed CSS rectangle timeline in SVG user coordinates, with xMidYMid meet sizing. */
@Composable
fun NativeSvgRectAnimation(
    animation: SvgRectAnimation,
    alt: String?,
    active: Boolean,
    modifier: Modifier = Modifier,
) {
    var visible by remember { mutableStateOf(false) }
    val phase = rememberSvgPhase(animation.durationMillis, active, visible)
    val box = animation.viewport
    val grid = remember(animation) { GridLayer(animation) }
    Canvas(
        modifier
            .aspectRatio(box.width / box.height)
            .clipToBounds()
            .onGloballyPositioned { visible = !it.boundsInWindow().isEmpty }
            .semantics { if (alt != null) contentDescription = alt },
    ) {
        val scale = minOf(size.width / box.width, size.height / box.height)
        val canvas = drawContext.canvas.nativeCanvas
        val saved = canvas.save()
        canvas.translate(
            (size.width - box.width * scale) / 2,
            (size.height - box.height * scale) / 2,
        )
        canvas.scale(scale, scale)
        canvas.translate(-box.x, -box.y)
        grid.draw(canvas, phase())
        canvas.restoreToCount(saved)
    }
}

private fun blendGridColors(a: Int, b: Int, f: Float) = lerp(Color(a), Color(b), f).toArgb()

/** Cache the fixed-geometry prefix. A moving head or growing bar never re-records the grid. */
private class GridLayer(animation: SvgRectAnimation) {
    private val cells = animation.rects
    private val fixed =
        cells
            .takeWhile { rect -> rect.frames.all { it.dx == 0f && it.dy == 0f && it.scaleX == 1f } }
            .size
    private val colors = IntArray(fixed)
    private val fill = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG)
    private val border =
        android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
            style = android.graphics.Paint.Style.STROKE
        }
    private val box = animation.viewport
    private val display =
        android.graphics.RenderNode("SVG grid").apply {
            setPosition(
                0,
                0,
                kotlin.math.ceil(box.width).toInt(),
                kotlin.math.ceil(box.height).toInt(),
            )
            setUseCompositingLayer(true, null)
        }

    fun draw(canvas: android.graphics.Canvas, time: Float) {
        var dirty = !display.hasDisplayList()
        for (i in 0 until fixed) {
            val cell = cells[i]
            val index = cell.frameIndex(time)
            val a = cell.frames[index]
            val b = cell.frames.getOrNull(index + 1) ?: a
            val color =
                if (a.argb == b.argb) a.argb
                else blendGridColors(a.argb, b.argb, (time - a.time) / (b.time - a.time))
            if (colors[i] != color) {
                colors[i] = color
                dirty = true
            }
        }
        if (fixed > 0 && box.width <= 2048 && box.height <= 2048 && canvas.isHardwareAccelerated) {
            if (dirty) {
                val recording = display.beginRecording()
                recording.translate(-box.x, -box.y)
                try {
                    for (i in 0 until fixed) rect(recording, cells[i], colors[i], 0f, 0f, 1f)
                } finally {
                    display.endRecording()
                }
            }
            canvas.translate(box.x, box.y)
            canvas.drawRenderNode(display)
            canvas.translate(-box.x, -box.y)
        } else for (i in 0 until fixed) rect(canvas, cells[i], colors[i], 0f, 0f, 1f)
        for (i in fixed until cells.size) {
            val cell = cells[i]
            val index = cell.frameIndex(time)
            val a = cell.frames[index]
            val b = cell.frames.getOrNull(index + 1) ?: a
            val f = if (b.time > a.time) (time - a.time) / (b.time - a.time) else 0f
            val color = if (a.argb == b.argb) a.argb else blendGridColors(a.argb, b.argb, f)
            rect(
                canvas,
                cell,
                color,
                a.dx + (b.dx - a.dx) * f,
                a.dy + (b.dy - a.dy) * f,
                a.scaleX + (b.scaleX - a.scaleX) * f,
            )
        }
    }

    private fun rect(
        canvas: android.graphics.Canvas,
        cell: moe.yumeyuka.markdown.core.SvgAnimatedRect,
        color: Int,
        dx: Float,
        dy: Float,
        sx: Float,
    ) {
        val x = cell.x + dx
        val y = cell.y + dy
        fill.color = color
        canvas.drawRoundRect(x, y, x + cell.width * sx, y + cell.height, cell.rx, cell.ry, fill)
        cell.stroke?.let {
            border.color = it
            border.strokeWidth = cell.strokeWidth
            canvas.drawRoundRect(
                x,
                y,
                x + cell.width * sx,
                y + cell.height,
                cell.rx,
                cell.ry,
                border,
            )
        }
    }
}

/** Draw each complete line once per frame with an animated text-path clipping edge. */
@Composable
fun NativeSvgTyping(
    typing: SvgTyping,
    alt: String?,
    active: Boolean,
    modifier: Modifier = Modifier,
) {
    var visible by remember { mutableStateOf(false) }
    val phase = rememberSvgPhase(typing.lineMillis * typing.lines.size, active, visible)
    val box = typing.viewport
    val paint = remember {
        android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
            typeface = android.graphics.Typeface.MONOSPACE
        }
    }
    Canvas(
        modifier
            .aspectRatio(box.width / box.height)
            .clipToBounds()
            .onGloballyPositioned { visible = !it.boundsInWindow().isEmpty }
            .semantics { contentDescription = alt ?: typing.lines.first().text },
    ) {
        val time = phase() * typing.lines.size
        val index = time.toInt().coerceAtMost(typing.lines.lastIndex)
        val line = typing.lines[index]
        val t = time - index
        val fraction =
            when {
                t < line.reveal -> t / line.reveal
                t <= line.erase -> 1f
                else -> (1f - t) / (1f - line.erase)
            }
        val scale = minOf(size.width / box.width, size.height / box.height)
        paint.textSize = line.size * scale
        paint.color = line.color
        val width = box.width * scale
        val start = (size.width - width) / 2
        val x = start + if (line.centered) (width - paint.measureText(line.text)) / 2 else 0f
        val baseline =
            (size.height - box.height * scale) / 2 + line.y * scale -
                (paint.ascent() + paint.descent()) / 2
        clipRect(start, 0f, start + width * fraction, size.height) {
            drawContext.canvas.nativeCanvas.drawText(line.text, x, baseline, paint)
        }
    }
}
