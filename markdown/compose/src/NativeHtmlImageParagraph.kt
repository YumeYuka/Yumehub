package moe.yumeyuka.markdown.compose

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import moe.yumeyuka.markdown.core.HtmlElement
import moe.yumeyuka.markdown.core.HtmlNode
import moe.yumeyuka.markdown.core.HtmlText

internal data class NativeHtmlParagraphImage(
    val element: HtmlElement,
    val link: String?,
    val picture: HtmlElement? = null,
)

internal data class NativeHtmlImageLine(
    val nodes: List<HtmlNode>,
    val images: List<NativeHtmlParagraphImage>?,
)

/** 只把独占硬换行的图片行取出；真正的图文混排继续交给行内文本布局。 */
internal fun nativeHtmlImageParagraphLines(
    nodes: List<HtmlNode>,
    context: NativeHtmlRenderContext,
): List<NativeHtmlImageLine>? {
    fun images(node: HtmlNode, link: String? = null): List<NativeHtmlParagraphImage>? =
        when (node) {
            is HtmlText -> if (node.text.isBlank()) emptyList() else null
            is HtmlElement ->
                when {
                    node.key in context.excludedImageKeys ||
                        node.isHidden(context.style.palette.isDark) -> emptyList()
                    node.tag == "img" -> listOf(NativeHtmlParagraphImage(node, link))
                    node.tag == "picture" ->
                        node.children
                            .filterIsInstance<HtmlElement>()
                            .firstOrNull { it.tag == "img" }
                            ?.let { listOf(NativeHtmlParagraphImage(it, link, node)) }
                    node.tag in setOf("a", "span", "strong", "b", "em", "i", "del", "s") -> {
                        val children = node.children.map { images(it, node.attr("href") ?: link) }
                        if (children.any { it == null }) null
                        else children.filterNotNull().flatten()
                    }
                    else -> null
                }
        }
    val lines = mutableListOf<List<HtmlNode>>()
    var pending = mutableListOf<HtmlNode>()
    nodes.forEach { node ->
        if (node is HtmlElement && node.tag == "br") {
            lines += pending.toList()
            pending = mutableListOf()
        } else pending += node
    }
    if (pending.isNotEmpty()) lines += pending.toList()
    val result = lines.map { line ->
        val candidates = line.map { images(it) }
        val pictures =
            if (candidates.any { it == null }) null else candidates.filterNotNull().flatten()
        NativeHtmlImageLine(line, pictures?.takeIf { it.isNotEmpty() })
    }
    return result.takeIf { it.any { line -> line.images != null } }
}

/** 图片段里每张图的盒子：WebView 兜底（动画 SVG）没有固有尺寸，必须由外层给出高度。 */
internal data class NativeHtmlImageBox(
    val width: Dp,
    val height: Dp?,
    val aspectRatio: Float?,
)

/** 计算图片段中一张图的宽度与高度来源。没有显式 `height` 时返回固有宽高比，让 WebView 兜底也能拿到高度； 否则动画 SVG 会被量成 0 高度而整块空白。 */
internal fun nativeHtmlImageBox(
    widthAttribute: Dp?,
    heightAttribute: Dp?,
    intrinsic: IntSize?,
    availableWidth: Dp,
    fallbackWidth: Dp = 16.dp,
): NativeHtmlImageBox {
    val ratio =
        intrinsic
            ?.takeIf { it.height > 0 }
            ?.let { it.width.toFloat() / it.height }
            ?.takeIf { it.isFinite() && it > 0f }
    val requested = widthAttribute ?: heightAttribute?.let { height -> ratio?.let { height * it } }
    return NativeHtmlImageBox(
        width = minOf(requested ?: intrinsic?.width?.dp ?: fallbackWidth, availableWidth),
        height = heightAttribute,
        aspectRatio = if (heightAttribute != null) null else ratio,
    )
}

/** 高图片使用真实布局高度，避免多张图的基线被同一个文本行高压缩。 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun NativeHtmlImageParagraph(
    lines: List<NativeHtmlImageLine>,
    context: NativeHtmlRenderContext,
    modifier: Modifier,
) {
    val gap = context.cssTypography.emSpacing(context.textStyle.fontSize, .25f)
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(gap)) {
        lines.forEach { line ->
            val images = line.images
            if (images == null) {
                NativeHtmlText(line.nodes, context, Modifier.fillMaxWidth())
            } else {
                val renderImages: @Composable (Dp) -> Unit = { availableWidth ->
                    val density = LocalDensity.current
                    FlowRow(
                        Modifier.fillMaxWidth(),
                        horizontalArrangement =
                            Arrangement.spacedBy(
                                gap,
                                when (context.textStyle.textAlign) {
                                    TextAlign.Center -> Alignment.CenterHorizontally
                                    TextAlign.Right,
                                    TextAlign.End -> Alignment.End
                                    else -> Alignment.Start
                                },
                            ),
                        verticalArrangement = Arrangement.spacedBy(gap),
                    ) {
                        images.forEach { image ->
                            val element = image.element
                            val intrinsicState =
                                remember(context.layoutCache, element.key) {
                                    context.layoutCache.imageSizeState("para:${element.key}")
                                }
                            val intrinsic = intrinsicState.value
                            val widthAttribute =
                                element
                                    .nativeHtmlCssLength(
                                        "width",
                                        availableWidth,
                                        context.textStyle.fontSize,
                                        density,
                                    )
                                    ?.takeIf { it > 0.dp }
                            val heightAttribute =
                                element
                                    .nativeHtmlCssLength(
                                        "height",
                                        availableWidth,
                                        context.textStyle.fontSize,
                                        density,
                                    )
                                    ?.takeIf { it > 0.dp }
                            val box =
                                nativeHtmlImageBox(
                                    widthAttribute = widthAttribute,
                                    heightAttribute = heightAttribute,
                                    intrinsic = intrinsic,
                                    availableWidth = availableWidth,
                                )
                            val link = image.link
                            val imageModifier =
                                Modifier.width(box.width)
                                    .then(
                                        when {
                                            box.height != null -> Modifier.height(box.height)
                                            box.aspectRatio != null ->
                                                Modifier.aspectRatio(box.aspectRatio)
                                            else -> Modifier
                                        },
                                    )
                                    .align(
                                        when (element.cssProperty("vertical-align")) {
                                            "top",
                                            "text-top" -> Alignment.Top
                                            "middle" -> Alignment.CenterVertically
                                            else -> Alignment.Bottom
                                        },
                                    )
                                    .then(
                                        if (link == null) Modifier
                                        else
                                            Modifier.clickable {
                                                if (link.startsWith('#')) context.onOpenAnchor(link)
                                                else context.actions.onOpenLink(link)
                                            },
                                    )
                            NativeHtmlImage(
                                element,
                                context,
                                nativeHtmlNodeModifier(element, context, imageModifier),
                                picture = image.picture,
                                onIntrinsicSize = { w, h ->
                                    val size = IntSize(w, h)
                                    if (w > 0 && h > 0 && intrinsicState.value != size) {
                                        intrinsicState.value = size
                                    }
                                },
                            )
                        }
                    }
                }
                if (context.allowSubcompose) {
                    BoxWithConstraints(Modifier.fillMaxWidth()) { renderImages(maxWidth) }
                } else {
                    val fallbackWidth =
                        context.viewportWidthCssPx.takeIf { it.isFinite() && it > 0f }?.dp ?: 320.dp
                    renderImages(fallbackWidth)
                }
            }
        }
    }
}
