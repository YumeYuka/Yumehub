package moe.yumeyuka.yumehub.ui.component

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.text.selection.DisableSelection
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.kyant.capsule.ContinuousRoundedRectangle
import io.github.neoruaa.glasmio.core.GlasmioTheme
import io.github.neoruaa.glasmio.ui.GlasmioGroupedList
import kotlin.math.roundToInt
import moe.yumeyuka.yumehub.ui.navigation.readingItem
import moe.yumeyuka.yumehub.ui.navigation.readingItems
import moe.yumeyuka.yumehub.ui.platform.rememberPageLinkHandler

internal val ReadingGroupShape: Shape = ContinuousRoundedRectangle(26.dp)

/** 交接播放时按进度裁出高度；只重排/裁剪，不缩放或模糊文字。 */
internal fun Modifier.revealHeight(progress: () -> Float): Modifier =
    clipToBounds().layout { measurable, constraints ->
        val placeable = measurable.measure(constraints)
        val height = (placeable.height * progress().coerceIn(0f, 1f)).roundToInt()
        layout(placeable.width, height) { placeable.placeRelative(0, 0) }
    }

/** A receipt belongs to a mounted renderer, not just to data in a cache. */
internal class ReadingReceipt {
    var drawnBy by mutableStateOf<Any?>(null)
}

internal val LocalReadingReceipt = staticCompositionLocalOf<ReadingReceipt?> { null }

/** One document and its dependent controls. Null means there is no document to wait for. */
@Composable
fun ReadingUnit(documentKey: Any?, content: @Composable () -> Unit) {
    val receipt = if (documentKey == null) null else remember(documentKey) { ReadingReceipt() }
    CompositionLocalProvider(LocalReadingReceipt provides receipt, content = content)
}

@Composable
fun ReadingFooter(content: @Composable () -> Unit) {
    val receipt = LocalReadingReceipt.current
    if (receipt == null || receipt.drawnBy != null) content()
}

@Composable
fun ReadingGroup(
    modifier: Modifier = Modifier,
    onFooterClick: (() -> Unit)? = null,
    footerEnabled: Boolean = true,
    footer: @Composable () -> Unit = {},
    onHeaderClick: (() -> Unit)? = null,
    header: @Composable () -> Unit = {},
    documentKey: Any? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    val colors = GlasmioTheme.colors
    val presses =
        if (onFooterClick != null || onHeaderClick != null) remember { MutableInteractionSource() }
        else null
    val background =
        if (presses?.collectIsPressedAsState()?.value == true) {
            colors.content.copy(alpha = 0.08f).compositeOver(colors.elevatedBackground)
        } else colors.elevatedBackground
    GlasmioGroupedList(
        modifier = modifier.clip(ReadingGroupShape).background(background),
        framed = false,
    ) {
        if (onHeaderClick != null) {
            Box(
                Modifier.clickable(
                    interactionSource = presses,
                    indication = null,
                    role = Role.Button,
                    onClick = onHeaderClick,
                ),
            ) {
                header()
            }
        } else header()
        ReadingUnit(documentKey) {
            content()
            if (onFooterClick != null) {
                ReadingFooter {
                    Box(
                        Modifier.clickable(
                            interactionSource = presses,
                            indication = null,
                            enabled = footerEnabled,
                            role = Role.Button,
                            onClick = onFooterClick,
                        ),
                    ) {
                        footer()
                    }
                }
            }
        }
    }
}

/** 页面只依赖此契约；官方 GFM HTML 的原生排版由独立 feature 经 app 注入 */
@Composable
fun MarkdownBody(
    text: String,
    modifier: Modifier = Modifier,
    pageUrl: String? = null,
    repositoryRootUrl: String? = null,
    html: String? = null,
    nodeId: String? = null,
    preview: Boolean = false,
    readme: Boolean = false,
    ref: String? = null,
    scrollToAnchor: String? = null,
    transparentBackground: Boolean = false,
    compactBodyTypography: Boolean = false,
    onTaskChanged: ((position: Int, checked: Boolean) -> Unit)? = null,
    onCommitSuggestion: ((suggestionId: String, previewHtml: String) -> Unit)? = null,
    onReady: (() -> Unit)? = null,
) {
    val renderer =
        requireNotNull(LocalMarkdownRenderer.current) {
            "MarkdownBody 必须由 app 注册官方 HTML 渲染模块"
        }
    renderer.Render(
        content =
            MarkdownContent(
                text = text,
                html = html.takeUnless { preview },
                nodeId = nodeId,
                pageUrl = pageUrl,
                repositoryRootUrl = repositoryRootUrl,
                preview = preview,
                readme = readme,
                ref = ref,
                scrollToAnchor = scrollToAnchor,
                transparentBackground = transparentBackground,
                compactBodyTypography = compactBodyTypography,
            ),
        modifier = modifier,
        actions =
            MarkdownActions(
                onOpenLink = rememberPageLinkHandler(),
                onTaskChanged = onTaskChanged,
                onCommitSuggestion = onCommitSuggestion,
                onReady = onReady,
            ),
    )
}

/** 为 LazyColumn 中的长文档准备顶层块虚拟化句柄；[enabled] 为 false 时不触发加载。 */
@Composable
fun rememberMarkdownBlockDocument(
    text: String,
    enabled: Boolean = true,
    pageUrl: String? = null,
    repositoryRootUrl: String? = null,
    html: String? = null,
    nodeId: String? = null,
    preview: Boolean = false,
    readme: Boolean = false,
    ref: String? = null,
    scrollToAnchor: String? = null,
    transparentBackground: Boolean = false,
    compactBodyTypography: Boolean = false,
    onTaskChanged: ((position: Int, checked: Boolean) -> Unit)? = null,
    onCommitSuggestion: ((suggestionId: String, previewHtml: String) -> Unit)? = null,
    onReady: (() -> Unit)? = null,
    onJumpToAnchor: ((String) -> Unit)? = null,
): MarkdownBlockDocument? {
    if (!enabled) return null
    val renderer =
        requireNotNull(LocalMarkdownRenderer.current) {
            "rememberMarkdownBlockDocument 必须由 app 注册官方 HTML 渲染模块"
        }
    return renderer.rememberBlockDocument(
        content =
            MarkdownContent(
                text = text,
                html = html.takeUnless { preview },
                nodeId = nodeId,
                pageUrl = pageUrl,
                repositoryRootUrl = repositoryRootUrl,
                preview = preview,
                readme = readme,
                ref = ref,
                scrollToAnchor = scrollToAnchor,
                transparentBackground = transparentBackground,
                compactBodyTypography = compactBodyTypography,
            ),
        actions =
            MarkdownActions(
                onOpenLink = rememberPageLinkHandler(),
                onTaskChanged = onTaskChanged,
                onCommitSuggestion = onCommitSuggestion,
                onReady = onReady,
            ),
        onJumpToAnchor = onJumpToAnchor,
    )
}

@Composable
private fun ReadingCardSlice(
    topRounded: Boolean,
    bottomRounded: Boolean,
    modifier: Modifier = Modifier,
    background: Color = GlasmioTheme.colors.elevatedBackground,
    content: @Composable ColumnScope.() -> Unit,
) {
    val sliceModifier =
        if (topRounded || bottomRounded) {
            val shape =
                when {
                    topRounded && bottomRounded -> GroupedRowSingleShape
                    topRounded -> GroupedRowTopShape
                    else -> GroupedRowBottomShape
                }
            modifier.clip(shape).background(background)
        } else {
            modifier.background(background, RectangleShape)
        }
    GlasmioGroupedList(modifier = sliceModifier, framed = false, content = content)
}

/**
 * 将长 Markdown 文档按顶层块拆成多个无缝拼接的 LazyColumn 条目，保持 ReadingGroup 卡片圆角和背景， 同时消除整篇文档放在单个条目里时的高度、裁剪与横滑手势上限。
 */
fun LazyListScope.markdownReadingGroup(
    keyPrefix: String,
    document: MarkdownBlockDocument?,
    loading: Boolean = false,
    topSpacing: Dp = 0.dp,
    bodyPadding: PaddingValues = PaddingValues(16.dp),
    placeholder: @Composable () -> Unit,
    onHeaderClick: (() -> Unit)? = null,
    header: (@Composable () -> Unit)? = null,
    footer: (@Composable () -> Unit)? = null,
    emptyContent: (@Composable () -> Unit)? = null,
) {
    val spacingModifier = if (topSpacing > 0.dp) Modifier.padding(top = topSpacing) else Modifier
    val awaitingDocument = loading || (document != null && !document.ready && document.loading)
    if (awaitingDocument) {
        readingItem(key = "$keyPrefix:loading") {
            ReadingGroup(
                modifier = spacingModifier,
                onHeaderClick = onHeaderClick,
                header = { header?.invoke() },
            ) {
                placeholder()
            }
        }
        return
    }
    if (document == null || !document.ready || document.blockCount == 0) {
        readingItem(key = "$keyPrefix:fallback") {
            ReadingGroup(
                modifier = spacingModifier,
                onHeaderClick = onHeaderClick,
                header = { header?.invoke() },
            ) {
                if (document != null && !document.ready) {
                    document.Fallback(Modifier.fillMaxWidth().padding(bodyPadding))
                } else {
                    emptyContent?.invoke()
                }
                footer?.invoke()
            }
        }
        return
    }
    if (header != null) {
        readingItem(key = "$keyPrefix:header", contentType = "markdown-card-header") {
            DisableSelection {
                val colors = GlasmioTheme.colors
                val presses =
                    if (onHeaderClick != null) remember { MutableInteractionSource() } else null
                val background =
                    if (presses?.collectIsPressedAsState()?.value == true) {
                        colors.content.copy(alpha = 0.08f).compositeOver(colors.elevatedBackground)
                    } else colors.elevatedBackground
                ReadingCardSlice(
                    topRounded = true,
                    bottomRounded = false,
                    modifier = spacingModifier.fillMaxWidth(),
                    background = background,
                ) {
                    if (onHeaderClick != null) {
                        Box(
                            Modifier.clickable(
                                interactionSource = presses,
                                indication = null,
                                role = Role.Button,
                                onClick = onHeaderClick,
                            ),
                        ) {
                            header()
                        }
                    } else {
                        header()
                    }
                }
            }
        }
    }
    val revealActive = document.revealActive
    val revealProgress = document.revealProgress
    readingItems(
        count = document.blockCount,
        key = { index -> "$keyPrefix:block:${document.blockKey(index)}" },
        contentType = { index -> document.blockContentType(index) },
    ) { index ->
        val layoutDirection = LocalLayoutDirection.current
        val isFirst = index == 0 && header == null
        val revealing = revealActive?.value == true && revealProgress != null
        val isLast = index == document.blockCount - 1 && footer == null && !revealing
        val startPad = bodyPadding.calculateLeftPadding(layoutDirection)
        val endPad = bodyPadding.calculateRightPadding(layoutDirection)
        val topPad = if (index == 0) bodyPadding.calculateTopPadding() else 0.dp
        val bottomPad =
            if (index == document.blockCount - 1) bodyPadding.calculateBottomPadding() else 0.dp
        ReadingCardSlice(
            topRounded = isFirst,
            bottomRounded = isLast,
            modifier = (if (isFirst) spacingModifier else Modifier).fillMaxWidth(),
        ) {
            Column(
                Modifier.fillMaxWidth()
                    .padding(start = startPad, end = endPad, top = topPad, bottom = bottomPad),
            ) {
                document.Block(index, Modifier.fillMaxWidth())
            }
        }
    }
    if (revealActive != null && revealProgress != null) {
        readingItem(key = "$keyPrefix:reveal", contentType = "markdown-card-reveal") {
            if (revealActive.value) {
                ReadingCardSlice(
                    topRounded = false,
                    bottomRounded = footer == null,
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Column(
                        Modifier.fillMaxWidth().revealHeight { 1f - revealProgress.value },
                    ) {
                        placeholder()
                    }
                }
            }
        }
    }
    if (footer != null) {
        readingItem(key = "$keyPrefix:footer", contentType = "markdown-card-footer") {
            DisableSelection {
                ReadingCardSlice(
                    topRounded = false,
                    bottomRounded = true,
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    footer()
                }
            }
        }
    }
}

/** 编辑器草稿预览。[text] 变化才重新请求官方 GFM 渲染；隐藏时保持放置，调用方以不透明层遮住， 重新显示时复用已解析正文和滚动状态。 */
@Composable
fun MarkdownPreview(
    text: String,
    visible: Boolean,
    modifier: Modifier = Modifier,
    pageUrl: String? = null,
    repositoryRootUrl: String? = null,
    scrollToAnchor: String? = null,
    contentPadding: PaddingValues = PaddingValues(),
    transparentBackground: Boolean = false,
    html: String? = null,
    onOpenLink: ((String) -> Boolean)? = null,
) {
    // Do not create a renderer for an editor tab that has never been opened. Once opened,
    // retain the same mounted preview behind the editor and suspend its interactions.
    var visited by remember { mutableStateOf(false) }
    if (!visible && !visited) return
    if (visible && !visited) SideEffect { visited = true }
    val renderer =
        requireNotNull(LocalMarkdownRenderer.current) {
            "MarkdownPreview 必须由 app 注册官方 HTML 渲染模块"
        }
    val openLink = rememberPageLinkHandler()
    val handleLink: (String) -> Unit =
        remember(onOpenLink, openLink) {
            { url -> if (onOpenLink?.invoke(url) != true) openLink(url) }
        }
    renderer.Preview(
        content =
            MarkdownContent(
                text = text,
                pageUrl = pageUrl,
                repositoryRootUrl = repositoryRootUrl,
                scrollToAnchor = scrollToAnchor,
                html = html,
                preview = html == null,
                transparentBackground = transparentBackground,
            ),
        visible = visible,
        contentPadding = contentPadding,
        modifier = modifier,
        actions = MarkdownActions(onOpenLink = handleLink),
    )
}
