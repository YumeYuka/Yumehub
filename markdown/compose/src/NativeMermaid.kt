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
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.sp
import moe.yumeyuka.markdown.core.HtmlElement
import moe.yumeyuka.markdown.core.MermaidDiagram.Direction
import moe.yumeyuka.markdown.core.MermaidDiagram.Shape
import moe.yumeyuka.markdown.core.parseMermaidDiagram

@Composable
internal fun NativeMermaid(
    element: HtmlElement,
    context: NativeHtmlRenderContext,
    modifier: Modifier,
) {
    val source = element.semantic.mermaid?.source.orEmpty()
    val diagram = remember(source) { parseMermaidDiagram(source) }
    if (diagram == null) {
        NativeHtmlCode(element = element, context = context, modifier = modifier, source = source)
        return
    }
    val palette = context.style.palette
    val density = LocalDensity.current
    val unit = density.density
    val measurer = rememberTextMeasurer()
    val labels =
        remember(diagram, measurer, palette, density) {
            (diagram.nodes.map { it.label } + diagram.edges.map { it.label })
                .distinct()
                .associateWith {
                    measurer.measure(
                        it,
                        TextStyle(
                            color = palette.textPrimary,
                            fontSize = 14.sp,
                            textAlign = TextAlign.Center,
                        ),
                        constraints = Constraints(maxWidth = (unit * 180).toInt()),
                    )
                }
        }
    val sequence = diagram.direction == Direction.SEQUENCE
    val horizontal = diagram.direction in setOf(Direction.LR, Direction.RL)
    val reverse = diagram.direction in setOf(Direction.RL, Direction.BT)
    val layers = diagram.nodes.groupBy { it.rank }
    val lanes = layers.values.maxOf { it.size }
    val diameter =
        diagram.nodes
            .filter { it.shape == Shape.CIRCLE }
            .maxOfOrNull {
                val label = labels.getValue(it.label)
                Offset(label.size.width.toFloat(), label.size.height.toFloat()).getDistance() +
                    20 * unit
            } ?: 0f
    val width =
        maxOf(
            diameter,
            diagram.nodes.maxOf {
                labels.getValue(it.label).size.width * (if (it.shape == Shape.DECISION) 2f else 1f)
            } + unit * 32,
        )
    val height =
        maxOf(
            diameter,
            labels.values.maxOf { it.size.height } *
                (if (diagram.nodes.any { it.shape == Shape.DECISION }) 2f else 1f) + unit * 20,
        )
    val edgeWidth = diagram.edges.maxOfOrNull { labels.getValue(it.label).size.width } ?: 0
    val edgeHeight =
        diagram.edges
            .filter { it.label.isNotEmpty() }
            .maxOfOrNull { labels.getValue(it.label).size.height } ?: 0
    val stepX =
        if (sequence || !horizontal) maxOf(width, edgeWidth.toFloat() * 2) + unit * 32
        else width + edgeWidth + unit * 40
    val stepY = height + unit * 44 + if (!horizontal && !sequence) edgeHeight else 0
    val gridWidth = if (horizontal) layers.size * stepX else lanes * stepX
    val gridHeight =
        when {
            sequence -> height + (diagram.edges.size + 1) * stepY
            horizontal -> lanes * stepY
            else -> layers.size * stepY
        }
    val nodes = diagram.nodes.associateBy { it.id }
    val outer =
        diagram.edges
            .withIndex()
            .filter { (_, edge) ->
                !sequence && nodes.getValue(edge.to).rank != nodes.getValue(edge.from).rank + 1
            }
            .map { it.index }
    val track = unit * 18 + if (horizontal) edgeHeight else edgeWidth
    val canvasWidth = gridWidth + if (horizontal) 0f else track * outer.size
    val canvasHeight = gridHeight + if (horizontal) track * outer.size else 0f
    if (canvasWidth > 24000 || canvasHeight > 16000) {
        NativeHtmlCode(element = element, context = context, modifier = modifier, source = source)
        return
    }
    val centers =
        diagram.nodes.associate { node ->
            val layer = layers.getValue(node.rank)
            val rank = (if (reverse) layers.size - 1 - node.rank else node.rank) + .5f
            val lane = layer.indexOf(node) + .5f + (lanes - layer.size) / 2f
            node.id to
                when {
                    sequence -> Offset(lane * stepX, height / 2 + unit * 6)
                    horizontal -> Offset(rank * stepX, lane * stepY)
                    else -> Offset(lane * stepX, rank * stepY)
                }
        }
    Box(
        modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
        contentAlignment = Alignment.Center,
    ) {
        Canvas(
            Modifier.size(
                    with(density) { canvasWidth.toDp() },
                    with(density) { canvasHeight.toDp() },
                )
                .semantics { contentDescription = source },
        ) {
            val dash = PathEffect.dashPathEffect(floatArrayOf(unit * 5, unit * 4))
            val stroke = unit * 1.5f
            val half = Offset(width / 2, height / 2)
            for (node in diagram.nodes) {
                val center = centers.getValue(node.id)
                if (sequence)
                    drawLine(
                        palette.textSecondary,
                        center,
                        Offset(center.x, size.height),
                        stroke,
                        pathEffect = dash,
                    )
                if (node.shape == Shape.CIRCLE) {
                    drawCircle(palette.codeBackground, diameter / 2, center)
                    drawCircle(palette.link, diameter / 2, center, style = Stroke(stroke))
                } else if (node.shape == Shape.DECISION) {
                    val diamond =
                        Path().apply {
                            moveTo(center.x - width / 2, center.y)
                            lineTo(center.x, center.y - height / 2)
                            lineTo(center.x + width / 2, center.y)
                            lineTo(center.x, center.y + height / 2)
                            close()
                        }
                    drawPath(diamond, palette.codeBackground)
                    drawPath(diamond, palette.link, style = Stroke(stroke))
                } else {
                    val radius =
                        CornerRadius(if (node.shape == Shape.ROUND) height / 2 else unit * 4)
                    drawRoundRect(
                        palette.codeBackground,
                        center - half,
                        Size(width, height),
                        radius,
                    )
                    drawRoundRect(
                        palette.link,
                        center - half,
                        Size(width, height),
                        radius,
                        style = Stroke(stroke),
                    )
                }
                val label = labels.getValue(node.label)
                drawText(
                    label,
                    topLeft = center - Offset(label.size.width / 2f, label.size.height / 2f),
                )
            }
            diagram.edges.forEachIndexed { index, edge ->
                val from = centers.getValue(edge.from)
                val to = centers.getValue(edge.to)
                val direction =
                    (if (horizontal) Offset(1f, 0f) else Offset(0f, 1f)) *
                        (if (reverse) -1f else 1f)
                val extent = if (horizontal) width / 2 else height / 2
                fun radius(id: String) =
                    if (nodes.getValue(id).shape == Shape.CIRCLE) diameter / 2 else extent
                val y = height + (index + 1) * stepY
                val a = if (sequence) Offset(from.x, y) else from + direction * radius(edge.from)
                val b = if (sequence) Offset(to.x, y) else to - direction * radius(edge.to)
                val lane = outer.indexOf(index)
                val gap = extent + 12 * unit
                val start = from + direction * gap
                val end = to - direction * gap
                val points =
                    when {
                        sequence -> listOf(a, b)
                        lane < 0 -> listOf(a, start, end, b)
                        else -> {
                            val offset = (lane + .5f) * track
                            fun outside(p: Offset) =
                                if (horizontal) Offset(p.x, gridHeight + offset)
                                else Offset(gridWidth + offset, p.y)
                            listOf(a, start, outside(start), outside(end), end, b)
                        }
                    }
                val lineWidth = if (edge.thick) stroke * 2 else stroke
                val path =
                    Path().apply {
                        moveTo(a.x, a.y)
                        for (i in 1..points.lastIndex) lineTo(points[i].x, points[i].y)
                    }
                drawPath(
                    path,
                    palette.textSecondary,
                    style = Stroke(lineWidth, pathEffect = if (edge.dashed) dash else null),
                )
                if (edge.arrow) {
                    val tip =
                        (if (sequence) (b - a) / (b - a).getDistance() else direction) * (unit * 9)
                    val wing = Offset(tip.y, -tip.x) * .5f
                    drawLine(palette.textSecondary, b, b - tip + wing, lineWidth)
                    drawLine(palette.textSecondary, b, b - tip - wing, lineWidth)
                }
                if (edge.label.isNotEmpty()) {
                    val label = labels.getValue(edge.label)
                    val middle = points.size / 2
                    val pos =
                        (points[middle - 1] + points[middle]) * .5f -
                            Offset(
                                label.size.width / 2f,
                                if (sequence) label.size.height + 4 * unit
                                else label.size.height / 2f,
                            )
                    drawRect(
                        palette.background,
                        pos,
                        Size(label.size.width.toFloat(), label.size.height.toFloat()),
                    )
                    drawText(label, topLeft = pos)
                }
            }
        }
    }
}
