package moe.yumeyuka.markdown.compose

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.SnapshotStateMap
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.IntSize
import moe.yumeyuka.markdown.core.HtmlDocument
import moe.yumeyuka.markdown.core.HtmlElement

/** 正文拥有自己的选择容器；页面宿主负责纵向滚动，渲染器不再嵌套滚动。 */
@Composable
fun NativeHtmlDocument(
    content: HtmlDocument,
    style: HtmlStyles,
    modifier: Modifier = Modifier,
    actions: NativeHtmlActions = NativeHtmlActions(),
    slots: NativeHtmlSlots = NativeHtmlSlots(),
    scrollToAnchor: String? = null,
    maxViewportHeightPx: Int = Int.MAX_VALUE,
    documentRevision: Any? = null,
) {
    require(maxViewportHeightPx > 0)
    val documentModifier =
        if (maxViewportHeightPx < Int.MAX_VALUE) {
            val maxHeight = with(LocalDensity.current) { maxViewportHeightPx.toDp() }
            modifier.heightIn(max = maxHeight)
        } else {
            modifier
        }
    NativeHtmlContainer(
        content = content,
        style = style,
        modifier = documentModifier,
        actions = actions,
        slots = slots,
        scrollToAnchor = scrollToAnchor,
        contentPadding = PaddingValues(),
        documentRevision = documentRevision,
    )
}

/** 预览的高度由宿主固定，正文在视口内按顶层块虚拟化滚动，避免长文档触及单节点高度限制。 */
@Composable
fun NativeHtmlViewport(
    content: HtmlDocument,
    style: HtmlStyles,
    modifier: Modifier = Modifier,
    actions: NativeHtmlActions = NativeHtmlActions(),
    slots: NativeHtmlSlots = NativeHtmlSlots(),
    contentPadding: PaddingValues = PaddingValues(),
    scrollToAnchor: String? = null,
    documentRevision: Any? = null,
) {
    val listState = rememberLazyListState()
    val latestActions by rememberUpdatedState(actions)
    var ready by remember(content, documentRevision) { mutableStateOf(false) }
    var requestedAnchor by remember { mutableStateOf<String?>(null) }
    var anchorRequestVersion by remember { mutableIntStateOf(0) }
    val openAnchor: (String) -> Unit = remember {
        { anchor ->
            requestedAnchor = anchor
            anchorRequestVersion++
        }
    }
    val blocksState =
        rememberNativeHtmlBlocksState(
            content = content,
            style = style,
            actions = actions,
            slots = slots,
            onOpenAnchor = openAnchor,
            documentRevision = documentRevision,
        )
    LaunchedEffect(scrollToAnchor) {
        if (scrollToAnchor != null) {
            requestedAnchor = scrollToAnchor
            anchorRequestVersion++
        }
    }
    LaunchedEffect(content, blocksState, requestedAnchor, anchorRequestVersion) {
        val anchor = requestedAnchor ?: return@LaunchedEffect
        blocksState.expandAncestorsForAnchor(anchor)
        val index = blocksState.resolveAnchorIndex(anchor) ?: return@LaunchedEffect
        listState.animateScrollToItem(index)
    }
    LazyColumn(
        state = listState,
        contentPadding = contentPadding,
        modifier =
            modifier.fillMaxSize().testTag("native-html:viewport-scroll").onGloballyPositioned {
                coordinates ->
                if (!ready && coordinates.size.width > 0 && coordinates.size.height > 0) {
                    ready = true
                    latestActions.onReady?.invoke()
                }
            },
    ) {
        items(
            count = blocksState.slices.size,
            key = { blocksState.slices[it].key },
            contentType = { blocksState.contentType(it) },
        ) { index ->
            NativeHtmlBlockItem(blocksState, index)
        }
    }
}

@Composable
private fun NativeHtmlContainer(
    content: HtmlDocument,
    style: HtmlStyles,
    modifier: Modifier,
    actions: NativeHtmlActions,
    slots: NativeHtmlSlots,
    scrollToAnchor: String?,
    contentPadding: PaddingValues,
    documentRevision: Any?,
) {
    val expanded = remember(content, documentRevision) { mutableStateMapOf<String, Boolean>() }
    val requesters =
        remember(content, documentRevision) { mutableMapOf<String, BringIntoViewRequester>() }
    val layoutCache = remember(content, documentRevision) { NativeHtmlLayoutCache() }
    val density = LocalDensity.current
    val cssTypography =
        remember(style, density.density, density.fontScale) { HtmlCssTypography(style, density) }
    val minimumHeight = with(density) { 1.toDp() }
    val latestActions by rememberUpdatedState(actions)
    var ready by remember(content, documentRevision) { mutableStateOf(false) }
    var requestedAnchor by remember { mutableStateOf<String?>(null) }
    var anchorRequestVersion by remember { mutableIntStateOf(0) }
    val openAnchor: (String) -> Unit = remember {
        { anchor ->
            requestedAnchor = anchor
            anchorRequestVersion++
        }
    }
    LaunchedEffect(scrollToAnchor) {
        requestedAnchor = scrollToAnchor
        anchorRequestVersion++
    }
    LaunchedEffect(content, requestedAnchor, anchorRequestVersion) {
        val target = requestedAnchor?.let(content::resolveAnchor) ?: return@LaunchedEffect
        // 锚点位于折叠内容时先展开祖先；等实际布局完成后再向父容器请求可见。
        target.ancestorKeys.forEach { expanded[it] = true }
        withFrameNanos {}
        withFrameNanos {}
        requesters[target.nodeKey]?.bringIntoView()
    }
    BoxWithConstraints(
        modifier =
            modifier.fillMaxWidth().heightIn(min = minimumHeight).onGloballyPositioned { coordinates
                ->
                if (!ready && coordinates.size.width > 0 && coordinates.size.height > 0) {
                    ready = true
                    latestActions.onReady?.invoke()
                }
            },
        propagateMinConstraints = true,
    ) {
        val context =
            NativeHtmlRenderContext(
                style,
                actions,
                slots,
                expanded,
                requesters,
                cssTypography.bodyStyle(),
                openAnchor,
                viewportWidthCssPx = maxWidth.value,
                cssTypography = cssTypography,
                layoutCache = layoutCache,
            )
        SelectionContainer {
            Column(Modifier.fillMaxWidth().padding(contentPadding)) {
                NativeHtmlChildren(content.children, context)
            }
        }
    }
}

/** 文档级缓存：跨 LazyColumn 回收保留图片固有尺寸、横滑位置与制表符宽度，且按 key 隔离状态通知。 */
@Stable
internal class NativeHtmlLayoutCache {
    private val imageSizes = HashMap<String, MutableState<IntSize?>>()
    private val scrollStates = HashMap<String, ScrollState>()
    private val tabWidthMaps = HashMap<String, SnapshotStateMap<String, Float>>()

    fun imageSizeState(key: String): MutableState<IntSize?> =
        imageSizes.getOrPut(key) { mutableStateOf(null) }

    fun scrollState(key: String): ScrollState = scrollStates.getOrPut(key) { ScrollState(0) }

    fun tabWidths(key: String): SnapshotStateMap<String, Float> =
        tabWidthMaps.getOrPut(key) { mutableStateMapOf() }
}

internal data class NativeHtmlRenderContext(
    val style: HtmlStyles,
    val actions: NativeHtmlActions,
    val slots: NativeHtmlSlots,
    val expandedDetails: MutableMap<String, Boolean>,
    val anchorRequesters: MutableMap<String, BringIntoViewRequester>,
    val textStyle: TextStyle,
    val onOpenAnchor: (String) -> Unit,
    val viewportWidthCssPx: Float,
    val cssTypography: HtmlCssTypography,
    val ancestorClasses: List<Set<String>> = emptyList(),
    val alertKind: String? = null,
    val listDepth: Int = 0,
    val inCode: Boolean = false,
    val inHeading: Boolean = false,
    val excludedImageKeys: Set<String> = emptySet(),
    val textExclusion: NativeHtmlTextExclusion? = null,
    val allowSubcompose: Boolean = true,
    val layoutCache: NativeHtmlLayoutCache = NativeHtmlLayoutCache(),
)

@Composable
internal fun nativeHtmlNodeModifier(
    element: HtmlElement,
    context: NativeHtmlRenderContext,
    modifier: Modifier = Modifier,
): Modifier {
    val requester = remember(element.key) { BringIntoViewRequester() }
    DisposableEffect(element.key, context.anchorRequesters) {
        context.anchorRequesters[element.key] = requester
        onDispose {
            if (context.anchorRequesters[element.key] === requester) {
                context.anchorRequesters.remove(element.key)
            }
        }
    }
    val id = element.attr("data-fixture-id") ?: element.attr("id") ?: element.key
    return modifier.bringIntoViewRequester(requester).testTag("html:$id")
}

internal fun HtmlElement.classes(): Set<String> =
    attr("class")?.splitToSequence(' ', '\t', '\r', '\n')?.filter(String::isNotEmpty)?.toSet()
        ?: emptySet()

internal fun HtmlElement.cssProperty(name: String): String? =
    attr("style")
        ?.split(';')
        ?.mapNotNull { declaration ->
            val separator = declaration.indexOf(':')
            if (separator < 0) null
            else
                declaration.take(separator).trim().lowercase() to
                    declaration.drop(separator + 1).trim()
        }
        ?.lastOrNull { it.first == name.lowercase() }
        ?.second

internal fun HtmlElement.cssDimension(name: String): Float? =
    (cssProperty(name) ?: attr(name))?.trim()?.removeSuffix("px")?.toFloatOrNull()

internal fun HtmlElement.isHidden(dark: Boolean): Boolean {
    if (attr("hidden") != null) return true
    if (cssProperty("display") == "none" || cssProperty("visibility") == "hidden") return true
    if (
        classes().any {
            it == "anchor" || it == "email-hidden-toggle" || it == "email-hidden-reply"
        }
    ) {
        return true
    }
    val target = attr("href") ?: attr("src")
    if (dark && target?.endsWith("#gh-light-mode-only") == true) return true
    if (!dark && target?.endsWith("#gh-dark-mode-only") == true) return true
    return false
}
