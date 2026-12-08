package moe.yumeyuka.markdown.compose

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import moe.yumeyuka.markdown.core.HtmlDocument
import moe.yumeyuka.markdown.core.HtmlElement
import moe.yumeyuka.markdown.core.HtmlNode
import moe.yumeyuka.markdown.core.HtmlSemanticKind

/** 一个可独立虚拟化的顶层块切片，保留从纯结构容器继承的对齐、方向、类名与锚点归属。 */
@Immutable
data class NativeHtmlBlockSlice(
    val key: String,
    val nodes: List<HtmlNode>,
    val anchorKeys: Set<String>,
    val ancestorAlign: TextAlign? = null,
    val ancestorDirection: TextDirection? = null,
    val ancestorClasses: List<Set<String>> = emptyList(),
    val floatGroup: Boolean = false,
)

private val PureFlowContainerTags = setOf("div", "article", "section", "main", "center")

private fun HtmlElement.isUnwrappableFlowContainer(dark: Boolean): Boolean {
    if (semantic.kind != HtmlSemanticKind.GENERIC) return false
    if (tag !in PureFlowContainerTags) return false
    if (
        hasClass("rounded") ||
            hasClass("tlb") ||
            hasClass("tlb-border") ||
            hasClass("tlb-rounded-header") ||
            hasClass("tlb-text") ||
            hasClass("d-flex") ||
            hasClass("highlight") ||
            hasClass("markdown-heading") ||
            hasClass("my-2") ||
            cssProperty("display") == "flex"
    ) {
        return false
    }
    return children.any { it !is HtmlElement || !it.isHidden(dark) }
}

private fun collectNodeKeys(nodes: List<HtmlNode>, out: MutableSet<String>) {
    val stack = ArrayDeque<HtmlNode>()
    nodes.forEach(stack::addLast)
    while (stack.isNotEmpty()) {
        val node = stack.removeLast()
        out.add(node.key)
        if (node is HtmlElement) node.children.forEach(stack::addLast)
    }
}

/** 将文档拆分为顶层可虚拟化切片；纯结构容器会展开，浮图上下文保持在同一切片内以维持图文绕排。 */
fun nativeHtmlBlockSlices(document: HtmlDocument, dark: Boolean): List<NativeHtmlBlockSlice> {
    val result = mutableListOf<NativeHtmlBlockSlice>()
    val pendingAnchors = linkedSetOf<String>()

    fun emit(
        nodes: List<HtmlNode>,
        align: TextAlign?,
        direction: TextDirection?,
        classes: List<Set<String>>,
    ) {
        val visible = nodes.filterNot { it is HtmlElement && it.isHidden(dark) }
        val groups = htmlFlowGroups(visible)
        if (groups.isEmpty()) return
        if (groups.any { nativeHtmlFloatImages(it, dark).isNotEmpty() }) {
            val keys = linkedSetOf<String>()
            keys.addAll(pendingAnchors)
            pendingAnchors.clear()
            collectNodeKeys(visible, keys)
            result +=
                NativeHtmlBlockSlice(
                    key = "float:${groups.first().first().key}",
                    nodes = visible,
                    anchorKeys = keys,
                    ancestorAlign = align,
                    ancestorDirection = direction,
                    ancestorClasses = classes,
                    floatGroup = true,
                )
            return
        }
        groups.forEach { group ->
            val element = group.singleOrNull() as? HtmlElement
            if (element != null && element.isUnwrappableFlowContainer(dark)) {
                pendingAnchors.add(element.key)
                val nextAlign = nativeHtmlTextAlign(element) ?: align
                val nextDirection =
                    when (element.attr("dir")) {
                        "rtl" -> TextDirection.Rtl
                        "ltr" -> TextDirection.Ltr
                        else -> direction
                    }
                val nextClasses = classes + listOf(element.classes())
                emit(element.children, nextAlign, nextDirection, nextClasses)
            } else {
                val keys = linkedSetOf<String>()
                keys.addAll(pendingAnchors)
                pendingAnchors.clear()
                collectNodeKeys(group, keys)
                result +=
                    NativeHtmlBlockSlice(
                        key = group.first().key,
                        nodes = group,
                        anchorKeys = keys,
                        ancestorAlign = align,
                        ancestorDirection = direction,
                        ancestorClasses = classes,
                        floatGroup = false,
                    )
            }
        }
    }

    emit(document.children, null, null, emptyList())
    if (pendingAnchors.isNotEmpty() && result.isNotEmpty()) {
        val last = result.last()
        result[result.lastIndex] = last.copy(anchorKeys = last.anchorKeys + pendingAnchors)
    }
    return result
}

fun resolveNativeHtmlAnchorSliceIndex(
    document: HtmlDocument,
    slices: List<NativeHtmlBlockSlice>,
    anchor: String,
): Int? {
    val target = document.resolveAnchor(anchor) ?: return null
    val index = slices.indexOfFirst { target.nodeKey in it.anchorKeys }
    return index.takeIf { it >= 0 }
}

/** 供宿主 LazyColumn 复用的已解析块级渲染状态。 */
@Stable
class NativeHtmlBlocksState
internal constructor(
    val document: HtmlDocument,
    val style: HtmlStyles,
    val slices: List<NativeHtmlBlockSlice>,
    internal val baseContext: NativeHtmlRenderContext,
    internal val expandedDetails: MutableMap<String, Boolean>,
) {
    fun resolveAnchorIndex(anchor: String): Int? =
        resolveNativeHtmlAnchorSliceIndex(document, slices, anchor)

    fun expandAncestorsForAnchor(anchor: String) {
        val target = document.resolveAnchor(anchor) ?: return
        target.ancestorKeys.forEach { expandedDetails[it] = true }
    }

    fun contentType(index: Int): String {
        val slice = slices.getOrNull(index) ?: return "markdown-empty"
        if (slice.floatGroup) return "markdown-float"
        val element = slice.nodes.singleOrNull() as? HtmlElement ?: return "markdown-text"
        return when {
            element.semantic.kind != HtmlSemanticKind.GENERIC ->
                "markdown-${element.semantic.kind.name}"
            element.isNativeBlock() -> "markdown-${element.tag}"
            else -> "markdown-text"
        }
    }
}

@Composable
fun rememberNativeHtmlBlocksState(
    content: HtmlDocument,
    style: HtmlStyles,
    actions: NativeHtmlActions = NativeHtmlActions(),
    slots: NativeHtmlSlots = NativeHtmlSlots(),
    onOpenAnchor: (String) -> Unit = {},
    documentRevision: Any? = null,
): NativeHtmlBlocksState {
    val density = LocalDensity.current
    val viewportWidthCssPx = LocalConfiguration.current.screenWidthDp.toFloat().coerceAtLeast(1f)
    val expanded = remember(content, documentRevision) { mutableStateMapOf<String, Boolean>() }
    val requesters =
        remember(content, documentRevision) { mutableMapOf<String, BringIntoViewRequester>() }
    val layoutCache = remember(content, documentRevision) { NativeHtmlLayoutCache() }
    val cssTypography =
        remember(style, density.density, density.fontScale) { HtmlCssTypography(style, density) }
    val slices =
        remember(content, style.palette.isDark) {
            nativeHtmlBlockSlices(content, style.palette.isDark)
        }
    val baseContext =
        remember(
            style,
            actions,
            slots,
            expanded,
            requesters,
            layoutCache,
            cssTypography,
            onOpenAnchor,
            viewportWidthCssPx,
        ) {
            NativeHtmlRenderContext(
                style = style,
                actions = actions,
                slots = slots,
                expandedDetails = expanded,
                anchorRequesters = requesters,
                textStyle = cssTypography.bodyStyle(),
                onOpenAnchor = onOpenAnchor,
                viewportWidthCssPx = viewportWidthCssPx,
                cssTypography = cssTypography,
                layoutCache = layoutCache,
            )
        }
    return remember(content, style, slices, baseContext, expanded) {
        NativeHtmlBlocksState(
            document = content,
            style = style,
            slices = slices,
            baseContext = baseContext,
            expandedDetails = expanded,
        )
    }
}

@Composable
private fun NativeHtmlBlockSlice.sliceMargins(context: NativeHtmlRenderContext): Pair<Dp, Dp> {
    if (floatGroup) return 0.dp to 0.dp
    val element = nodes.singleOrNull() as? HtmlElement
    return element?.takeIf(HtmlElement::isNativeBlock)?.nativeMargins(context) ?: (0.dp to 0.dp)
}

/** 渲染单个顶层块切片，自带独立 SelectionContainer，避免整篇文档落入单个超大 LazyColumn 条目。 */
@Composable
fun NativeHtmlBlockItem(
    state: NativeHtmlBlocksState,
    index: Int,
    modifier: Modifier = Modifier,
) {
    val slice = state.slices.getOrNull(index) ?: return
    val baseContext = state.baseContext
    val sliceContext =
        remember(baseContext, slice) {
            var ctx = baseContext
            var accumulatedAncestors = emptyList<Set<String>>()
            slice.ancestorClasses.forEach { classSet ->
                ctx =
                    ctx.withInlineStyle(
                        state.style.inlineStyleForClasses(classSet, accumulatedAncestors),
                    )
                accumulatedAncestors = accumulatedAncestors + listOf(classSet)
            }
            ctx.copy(
                textStyle =
                    ctx.textStyle.copy(
                        textAlign = slice.ancestorAlign ?: ctx.textStyle.textAlign,
                        textDirection = slice.ancestorDirection ?: ctx.textStyle.textDirection,
                    ),
                ancestorClasses = slice.ancestorClasses,
            )
        }
    val topGap =
        if (index == 0) 0.dp
        else {
            val previousBottom = state.slices[index - 1].sliceMargins(baseContext).second
            val currentTop = slice.sliceMargins(sliceContext).first
            maxOf(previousBottom, currentTop)
        }
    SelectionContainer(modifier = modifier.fillMaxWidth()) {
        Column(Modifier.fillMaxWidth()) {
            if (topGap > 0.dp) Spacer(Modifier.height(topGap))
            if (slice.floatGroup) {
                NativeHtmlFloatFlow(
                    groups = htmlFlowGroups(slice.nodes),
                    context = sliceContext,
                    modifier = Modifier.fillMaxWidth(),
                    trimEdges = true,
                )
            } else {
                val element = slice.nodes.singleOrNull() as? HtmlElement
                if (element != null && element.isNativeBlock()) {
                    NativeHtmlBlock(element, sliceContext)
                } else {
                    NativeHtmlText(slice.nodes, sliceContext, Modifier.fillMaxWidth())
                }
            }
        }
    }
}
