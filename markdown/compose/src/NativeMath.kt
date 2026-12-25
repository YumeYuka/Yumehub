package moe.yumeyuka.markdown.compose

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.sp
import moe.yumeyuka.markdown.core.HtmlElement
import moe.yumeyuka.markdown.core.HtmlMath
import moe.yumeyuka.markdown.core.MathExpression

/** Each child is positioned relative to its mathematical axis, not the top of its parent. */
internal class FormulaBox(
    val width: Float,
    val above: Float,
    val below: Float,
    val paint: DrawScope.(Float, Float) -> Unit,
) {
    val height
        get() = above + below
}

private class FormulaLayout(
    val measurer: TextMeasurer,
    val color: Color,
    val pxPerSp: Float,
    val display: Boolean,
) {
    fun layout(term: MathExpression, size: Float): FormulaBox {
        val em = size * pxPerSp
        val gap = em * .12f
        val small = (size * .72f).coerceAtLeast(9f)
        return when (term) {
            is MathExpression.Operator ->
                layout(
                    MathExpression.Text(term.value),
                    if (display && term.value.length == 1) size * 1.35f else size,
                )
            is MathExpression.Delimited -> {
                val body = layout(term.body, size)
                val left =
                    term.left
                        .takeIf { it.isNotEmpty() }
                        ?.let { layout(MathExpression.Text(it), size) }
                val right =
                    term.right
                        .takeIf { it.isNotEmpty() }
                        ?.let { layout(MathExpression.Text(it), size) }
                val side = maxOf(body.above, body.below, em * .6f)
                val inset = left?.width ?: 0f
                FormulaBox(inset + body.width + (right?.width ?: 0f), side, side) { x, y ->
                    fun bracket(box: FormulaBox, at: Float) {
                        scale(1f, 2 * side / box.height, pivot = Offset(at, y)) {
                            box.paint(this, at, y + (box.above - box.below) / 2)
                        }
                    }
                    if (left != null) bracket(left, x)
                    body.paint(this, x + inset, y)
                    if (right != null) bracket(right, x + inset + body.width)
                }
            }
            is MathExpression.Grid -> {
                val rows = term.rows.map { row -> row.map { layout(it, size) } }
                val widths = rows.first().indices.map { col -> rows.maxOf { it[col].width } }
                val above = rows.map { row -> row.maxOf { it.above } }
                val below = rows.map { row -> row.maxOf { it.below } }
                val spacing = if (term.environment == "aligned") gap else em
                val width = widths.sum() + spacing * widths.lastIndex
                val height = above.sum() + below.sum() + gap * rows.lastIndex
                FormulaBox(width, height / 2, height / 2) { x, y ->
                    var top = y - height / 2
                    rows.forEachIndexed { i, row ->
                        var left = x
                        row.forEachIndexed { j, cell ->
                            val extra = widths[j] - cell.width
                            val offset =
                                when (term.environment) {
                                    "aligned" -> if (j % 2 == 0) extra else 0f
                                    "cases" -> 0f
                                    else -> extra / 2
                                }
                            cell.paint(this, left + offset, top + above[i])
                            left += widths[j] + spacing
                        }
                        top += above[i] + below[i] + gap
                    }
                }
            }
            is MathExpression.Text -> {
                val result =
                    measurer.measure(
                        term.value,
                        TextStyle(color = color, fontSize = size.sp, fontFamily = FontFamily.Serif),
                        softWrap = false,
                    )
                val axis = result.firstBaseline - em * .28f
                FormulaBox(result.size.width.toFloat(), axis, result.size.height - axis) { x, y ->
                    drawText(result, topLeft = Offset(x, y - axis))
                }
            }
            is MathExpression.Row -> {
                val parts = term.items.map { layout(it, size) }
                FormulaBox(
                    parts.sumOf { it.width.toDouble() }.toFloat(),
                    parts.maxOf { it.above },
                    parts.maxOf { it.below },
                ) { x, y ->
                    var left = x
                    for (part in parts) {
                        part.paint(this, left, y)
                        left += part.width
                    }
                }
            }
            is MathExpression.Scripts -> {
                val base = layout(term.base, size)
                val upper = term.upper?.let { layout(it, small) }
                val lower = term.lower?.let { layout(it, small) }
                if (display && term.base is MathExpression.Operator) {
                    val w = maxOf(base.width, upper?.width ?: 0f, lower?.width ?: 0f)
                    return FormulaBox(
                        w,
                        base.above + (upper?.height ?: 0f),
                        base.below + (lower?.height ?: 0f),
                    ) { x, y ->
                        base.paint(this, x + (w - base.width) / 2, y)
                        upper
                            ?.paint
                            ?.invoke(this, x + (w - upper.width) / 2, y - base.above - upper.below)
                        lower
                            ?.paint
                            ?.invoke(this, x + (w - lower.width) / 2, y + base.below + lower.above)
                    }
                }
                val rise = maxOf(base.above * .7f, (upper?.below ?: 0f) + gap)
                val drop = maxOf(base.below * .7f, (lower?.above ?: 0f) + gap)
                FormulaBox(
                    base.width + maxOf(upper?.width ?: 0f, lower?.width ?: 0f),
                    maxOf(base.above, upper?.let { rise + it.above } ?: 0f),
                    maxOf(base.below, lower?.let { drop + it.below } ?: 0f),
                ) { x, y ->
                    base.paint(this, x, y)
                    upper?.paint?.invoke(this, x + base.width, y - rise)
                    lower?.paint?.invoke(this, x + base.width, y + drop)
                }
            }
            is MathExpression.Fraction -> {
                val top = layout(term.top, maxOf(10f, size * .9f))
                val bottom = layout(term.bottom, maxOf(10f, size * .9f))
                val w = maxOf(top.width, bottom.width) + 4 * gap
                FormulaBox(w, top.height + gap, bottom.height + gap) { x, y ->
                    top.paint(this, x + (w - top.width) / 2, y - gap - top.below)
                    bottom.paint(this, x + (w - bottom.width) / 2, y + gap + bottom.above)
                    drawLine(color, Offset(x + gap, y), Offset(x + w - gap, y), em * .055f)
                }
            }
            is MathExpression.Root -> {
                val body = layout(term.body, size)
                val degree = term.degree?.let { layout(it, small) }
                val inset = ((degree?.width ?: 0f) - em * .32f).coerceAtLeast(0f)
                val width = body.width + em
                val above = maxOf(body.above + gap * 2, (degree?.height ?: 0f) + 2 * gap)
                FormulaBox(width + inset, above, body.below) { start, y ->
                    val x = start + inset
                    degree?.paint?.invoke(this, start, y - 2 * gap - degree.below)
                    val top = y - body.above - gap
                    val path =
                        listOf(
                            Offset(x, y),
                            Offset(x + em * .18f, y - gap),
                            Offset(x + em * .42f, y + body.below - gap),
                            Offset(x + em * .75f, top),
                            Offset(x + width, top),
                        )
                    path.zipWithNext { a, b -> drawLine(color, a, b, em * .06f) }
                    body.paint(this, x + em * .85f, y)
                }
            }
        }
    }
}

@Composable
internal fun rememberFormula(
    math: HtmlMath,
    context: NativeHtmlRenderContext,
): FormulaBox? {
    val density = LocalDensity.current
    val measurer = rememberTextMeasurer()
    val color = context.style.palette.textPrimary
    val size = context.textStyle.fontSize.value.takeIf { it.isFinite() }?.coerceIn(12f, 32f) ?: 16f
    return remember(math, measurer, density, color, size) {
        math.expression?.let {
            FormulaLayout(measurer, color, with(density) { 1.sp.toPx() }, math.display)
                .layout(it, size)
        }
    }
}

@Composable
internal fun FormulaCanvas(source: String, box: FormulaBox, modifier: Modifier) {
    Canvas(modifier.semantics { contentDescription = source }) {
        scale(minOf(size.width / box.width, size.height / box.height), pivot = Offset.Zero) {
            box.paint(this, 0f, box.above)
        }
    }
}

@Composable
internal fun NativeMath(
    element: HtmlElement,
    context: NativeHtmlRenderContext,
    modifier: Modifier,
) {
    val math = requireNotNull(element.semantic.math)
    val source = math.source
    val box = rememberFormula(math, context)
    if (box == null || box.width > 24000 || box.height > 10000) {
        NativeHtmlCode(element = element, context = context, modifier = modifier, source = source)
        return
    }
    Box(
        modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
        contentAlignment = Alignment.Center,
    ) {
        with(LocalDensity.current) {
            FormulaCanvas(source, box, Modifier.size(box.width.toDp(), box.height.toDp()))
        }
    }
}
