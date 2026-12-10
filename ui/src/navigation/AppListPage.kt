/*
 * Layout adapted from Glasmio 0.1.2:
 * IosPinnedListPage.kt, GlasmioNavigationScaffold.kt and PageOverscrollHost.kt.
 * Apache-2.0; see third_party/glasmio/LICENSE.
 * Modified to use Miuix's native overscroll before the app-bar scroll behavior.
 */
package moe.yumeyuka.yumehub.ui.navigation

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.LocalBringIntoViewSpec
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.rememberScrollableState
import androidx.compose.foundation.gestures.scrollable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.text.selection.DisableSelection
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.text.selection.rememberSelectionState
import androidx.compose.material3.LocalContentColor
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.movableContentOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import io.github.neoruaa.glasmio.core.GlasmioTheme
import io.github.neoruaa.glasmio.glass.LocalGlassBackdrop
import io.github.neoruaa.glasmio.glass.render.backdrops.LayerBackdrop
import io.github.neoruaa.glasmio.glass.render.backdrops.rememberLayerBackdrop
import io.github.neoruaa.glasmio.glass.trackBackdropPosition
import io.github.neoruaa.glasmio.scaffold.glasmioAdaptiveContent
import kotlinx.coroutines.flow.StateFlow
import moe.yumeyuka.yumehub.data.repository.RevalidationState
import moe.yumeyuka.yumehub.ui.component.LocalMarkdownCardRetention
import moe.yumeyuka.yumehub.ui.component.LocalMarkdownSelectionHosted
import moe.yumeyuka.yumehub.ui.component.MarkdownCardRetention
import moe.yumeyuka.yumehub.ui.component.recordBackdropSource
import top.yukonga.miuix.kmp.basic.MiuixScrollBehavior
import top.yukonga.miuix.kmp.basic.Scaffold
import top.yukonga.miuix.kmp.basic.TopAppBarState
import top.yukonga.miuix.kmp.basic.rememberTopAppBarState
import top.yukonga.miuix.kmp.utils.overScrollVertical

data class PagingRevalidationBinding(
    val state: StateFlow<RevalidationState>,
    val onRetry: () -> Unit,
)

val LocalPagingRevalidation = staticCompositionLocalOf<PagingRevalidationBinding?> { null }

/** 页面内容统一外边距；分组行仍保留 Glasmio 的 16dp 内部对齐。 */
private val PageHorizontalPadding = 12.dp

/** 主标签将正文采样同时提供给本页顶栏和主根底栏；详情使用自己的源。 */
val LocalPageBackdrop = staticCompositionLocalOf<LayerBackdrop?> { null }

internal fun listPageContentPadding(
    topBarPadding: PaddingValues,
    horizontalPadding: Dp,
    bottomPadding: Dp,
): PaddingValues =
    object : PaddingValues {
        override fun calculateLeftPadding(layoutDirection: LayoutDirection): Dp = horizontalPadding

        override fun calculateTopPadding(): Dp = topBarPadding.calculateTopPadding() + 12.dp

        override fun calculateRightPadding(layoutDirection: LayoutDirection): Dp = horizontalPadding

        override fun calculateBottomPadding(): Dp = bottomPadding + 24.dp
    }

@Composable
@OptIn(ExperimentalFoundationApi::class)
internal fun AppListPage(
    title: String,
    listState: LazyListState,
    bottomPadding: Dp,
    topBarState: TopAppBarState? = null,
    modifier: Modifier = Modifier,
    showTitle: Boolean = true,
    smallTitle: String? = null,
    titleSuffix: String? = null,
    largeTitleOptions: LargeTitleOptions = LargeTitleOptions(),
    navigation: @Composable () -> Unit = {},
    actions: @Composable RowScope.() -> Unit = {},
    horizontalPadding: Dp = PageHorizontalPadding,
    itemSpacing: Dp = 10.dp,
    backgroundColor: Color? = null,
    contentHeader: (@Composable () -> Unit)? = null,
    bottomContent: (@Composable () -> Unit)? = null,
    viewportContent: (@Composable ColumnScope.() -> Unit)? = null,
    content: LazyListScope.() -> Unit,
) {
    val scrollBehavior =
        key(showTitle) {
            if (showTitle) {
                // 顶栏偏移按页面保留：页面被覆盖后回来，大标题不会在正文已滚动时重新展开。
                MiuixScrollBehavior(state = topBarState ?: rememberTopAppBarState())
            } else {
                val state =
                    rememberTopAppBarState(
                        initialHeightOffsetLimit = -Float.MAX_VALUE,
                        initialHeightOffset = -Float.MAX_VALUE,
                    )
                MiuixScrollBehavior(state = state, canScroll = { false })
            }
        }
    val colors = GlasmioTheme.colors
    val pageBackground = backgroundColor ?: colors.groupedBackground
    val backdrop = LocalPageBackdrop.current ?: rememberLayerBackdrop()
    var bottomContentHeight by remember { mutableIntStateOf(0) }
    val density = LocalDensity.current
    val effectiveBottomPadding =
        if (bottomContent == null) bottomPadding else floatingBottomInset(bottomPadding)
    val bottomClearance =
        if (bottomContent == null) 0.dp else with(density) { bottomContentHeight.toDp() }
    val barState = scrollBehavior.state
    // 短列表可先折叠顶栏而不移动首项；此时仍需要顶栏遮罩。
    val isContentScrolled by
        remember(listState, barState) {
            derivedStateOf {
                listState.canScrollBackward ||
                    barState.heightOffset < 0f ||
                    barState.overscrollOffset < -1f
            }
        }
    val markdownCards =
        if (viewportContent == null) remember(listState) { MarkdownCardRetention() } else null
    CompositionLocalProvider(
        LocalContentColor provides colors.content,
        LocalMarkdownCardRetention provides markdownCards,
    ) {
        Scaffold(
            modifier = modifier.fillMaxSize(),
            containerColor = pageBackground,
            contentWindowInsets = WindowInsets(0, 0, 0, 0),
            popupHost = {},
            topBar = {
                CompositionLocalProvider(LocalGlassBackdrop provides backdrop) {
                    PageTopBar(
                        title = smallTitle ?: if (showTitle) title else "",
                        largeTitle = if (showTitle) title else "",
                        largeTitleSuffix = if (showTitle) titleSuffix else null,
                        largeTitleOptions = largeTitleOptions,
                        backgroundColor = pageBackground,
                        scrollBehavior = scrollBehavior,
                        isContentScrolled = isContentScrolled,
                        navigation = navigation,
                        actions = actions,
                        modifier = Modifier.fillMaxWidth(),
                        contentModifier =
                            if (showTitle) Modifier
                            else
                                Modifier.onSizeChanged {
                                    scrollBehavior.state.heightOffset =
                                        scrollBehavior.state.heightOffsetLimit
                                },
                    )
                }
            },
        ) { topBarPadding ->
            val padding =
                remember(
                    topBarPadding,
                    horizontalPadding,
                    effectiveBottomPadding,
                    bottomClearance,
                ) {
                    listPageContentPadding(
                        topBarPadding,
                        horizontalPadding,
                        effectiveBottomPadding + bottomClearance,
                    )
                }
            Box(Modifier.fillMaxSize()) {
                val bodyModifier =
                    Modifier.fillMaxSize()
                        .recordBackdropSource(backdrop)
                        .trackBackdropPosition(backdrop)
                        .background(pageBackground)
                        .glasmioAdaptiveContent()
                if (viewportContent != null) {
                    Column(
                        bodyModifier
                            .nestedScroll(scrollBehavior.nestedScrollConnection)
                            // Dispatch drags on blank space to the top bar without moving the body.
                            .scrollable(
                                state = rememberScrollableState { 0f },
                                orientation = Orientation.Vertical,
                                enabled = LocalAppPageHost.current?.isCurrent != false,
                            )
                            .padding(padding),
                        content = viewportContent,
                    )
                } else {
                    val active = LocalAppPageHost.current?.isCurrent != false
                    val routeState = LocalAppPageState.current
                    val section =
                        remember(routeState, listState) {
                            routeState?.contentStateKey(listState)
                        }
                    val sections = rememberSaveableStateHolder()
                    val savedSections = rememberSaveable { arrayListOf<String>() }
                    DisposableEffect(section) {
                        if (section != null) {
                            savedSections.remove(section)
                            savedSections.add(section)
                            if (savedSections.size > MaxKeyedListStates)
                                sections.removeState(savedSections.removeAt(0))
                        }
                        onDispose {}
                    }
                    val onOverscrollOffsetChanged: (Float) -> Unit =
                        remember(barState) { { barState.overscrollOffset = it } }
                    ScrollingListHeader(
                        listState = listState,
                        horizontalPadding = horizontalPadding,
                        header = contentHeader,
                        modifier =
                            bodyModifier.then(
                                if (contentHeader != null)
                                    Modifier.overScrollVertical(
                                            onOffsetChanged = onOverscrollOffsetChanged,
                                        )
                                        .nestedScroll(scrollBehavior.nestedScrollConnection)
                                else Modifier,
                            ),
                    ) { headerHeight ->
                        val body: @Composable () -> Unit = {
                            val upstream = LocalBringIntoViewSpec.current
                            val currentPadding = rememberUpdatedState(padding)
                            val currentDensity = rememberUpdatedState(LocalDensity.current)
                            val readingSpec =
                                remember(upstream) {
                                    ReadingBringIntoViewSpec(
                                        upstream = upstream,
                                        topPaddingPx = {
                                            with(currentDensity.value) {
                                                currentPadding.value.calculateTopPadding().toPx()
                                            }
                                        },
                                        bottomPaddingPx = {
                                            with(currentDensity.value) {
                                                currentPadding.value.calculateBottomPadding().toPx()
                                            }
                                        },
                                    )
                                }
                            val selectionState = rememberSelectionState()
                            SideEffect { if (!active) selectionState.clear() }
                            val latestRows = rememberUpdatedState(content)
                            val latestListState = rememberUpdatedState(listState)
                            val latestContentHeader = rememberUpdatedState(contentHeader)
                            val latestHeaderHeight = rememberUpdatedState(headerHeight)
                            val latestItemSpacing = rememberUpdatedState(itemSpacing)
                            val latestActive = rememberUpdatedState(active)
                            val latestScrollBehavior = rememberUpdatedState(scrollBehavior)
                            val latestOverscrollChanged =
                                rememberUpdatedState(onOverscrollOffsetChanged)
                            val latestUpstream = rememberUpdatedState(upstream)
                            val listBody = remember {
                                movableContentOf {
                                    val hasHeader = latestContentHeader.value != null
                                    LazyColumn(
                                        state = latestListState.value,
                                        modifier =
                                            Modifier.fillMaxSize()
                                                .then(
                                                    if (!hasHeader)
                                                        Modifier.overScrollVertical(
                                                                onOffsetChanged =
                                                                    latestOverscrollChanged.value,
                                                            )
                                                            .nestedScroll(
                                                                latestScrollBehavior.value
                                                                    .nestedScrollConnection,
                                                            )
                                                    else Modifier,
                                                ),
                                        contentPadding = currentPadding.value,
                                        verticalArrangement =
                                            Arrangement.spacedBy(latestItemSpacing.value),
                                        userScrollEnabled = latestActive.value,
                                        overscrollEffect = null,
                                    ) {
                                        if (hasHeader) {
                                            item(
                                                key = ScrollingContentHeaderKey,
                                                contentType = ScrollingContentHeaderKey,
                                            ) {
                                                Spacer(
                                                    Modifier.fillMaxWidth()
                                                        .height(latestHeaderHeight.value),
                                                )
                                            }
                                        }
                                        ReadingLazyListScope(this, latestUpstream.value)
                                            .apply(latestRows.value)
                                    }
                                }
                            }
                            CompositionLocalProvider(
                                LocalBringIntoViewSpec provides readingSpec,
                                LocalMarkdownSelectionHosted provides true,
                            ) {
                                SelectionContainer(
                                    state = selectionState,
                                    modifier = Modifier.fillMaxSize(),
                                ) {
                                    // 失活时只切换禁选环境，避免重建列表项与滚动状态。
                                    if (active) listBody() else DisableSelection { listBody() }
                                }
                            }
                        }
                        if (section != null) sections.SaveableStateProvider(section, body)
                        else key(listState) { body() }
                    }
                }
                if (bottomContent != null) {
                    CompositionLocalProvider(LocalGlassBackdrop provides backdrop) {
                        Box(
                            Modifier.align(Alignment.BottomCenter)
                                .fillMaxWidth()
                                .padding(bottom = effectiveBottomPadding)
                                .onSizeChanged { bottomContentHeight = it.height },
                        ) {
                            bottomContent()
                        }
                    }
                }
            }
        }
    }
}
