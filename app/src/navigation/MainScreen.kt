package moe.yumeyuka.yumehub.navigation

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.PagerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.layout.LocalPinnableContainer
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.rememberLifecycleOwner
import io.github.neoruaa.glasmio.glass.LocalBlurBackdrop
import io.github.neoruaa.glasmio.glass.LocalGlassBackdrop
import io.github.neoruaa.glasmio.scaffold.rememberGlasmioNavigationScrollState
import io.github.neoruaa.glasmio.ui.GlasmioSegmentedControl
import kotlinx.coroutines.launch
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.ui.navigation.AppBackHandler

/** 可用宽度由 Glasmio 根据两侧操作组的实测宽度计算。 */
@Composable
internal fun MainTopTabs(navigator: AppNavigator) {
    val strings = LocalAppStrings.current
    GlasmioSegmentedControl(
        items = remember(strings) { MainTab.entries.map { it to it.title(strings) } },
        selected = navigator.mainTab,
        onSelected = navigator::selectTab,
        backdrop = LocalGlassBackdrop.current,
        modifier = Modifier.fillMaxWidth(),
    )
}

/** 只有根页面参与横向翻页，详情页的交互返回仍由 Glasmio 处理。 */
@Composable
internal fun MainTabPager(
    navigator: AppNavigator,
    enabled: Boolean,
    content: @Composable (MainTab) -> Unit,
) {
    val selected = navigator.mainTab
    val tabs = MainTab.entries
    // 页码随当前账号的导航栈恢复，不另存一份可能过期的选中状态。
    val pager = remember(navigator) { PagerState(currentPage = selected.ordinal) { tabs.size } }
    AppBackHandler(enabled = navigator.activeStack.size == 1 && selected != MainTab.Home) {
        navigator.pop()
    }
    LaunchedEffect(pager, selected, enabled) {
        if (!enabled) {
            pager.scrollToPage(selected.ordinal)
            return@LaunchedEffect
        }
        // 点击标签或外部跳转先驱动翻页。手势可以中断动画，但不能取消后续监听。
        if (pager.currentPage != selected.ordinal || pager.currentPageOffsetFraction != 0f) {
            launch { pager.animateScrollToPage(selected.ordinal) }.join()
        }
        snapshotFlow { if (pager.isScrollInProgress) null else pager.settledPage }
            .collect { page ->
                if (page != null && navigator.mainTab == selected && page != selected.ordinal) {
                    navigator.selectTab(tabs[page])
                }
            }
    }

    HorizontalPager(
        state = pager,
        modifier = Modifier.fillMaxSize(),
        key = { tabs[it].name },
        userScrollEnabled = enabled,
        overscrollEffect = null,
    ) { index ->
        val tab = tabs[index]
        // 只保留已经组合过的页面，离屏后暂停前台订阅。
        val container = LocalPinnableContainer.current
        DisposableEffect(container) {
            val handle = container?.pin()
            onDispose { handle?.release() }
        }
        val owner =
            rememberLifecycleOwner(
                maxLifecycle =
                    if (tab == selected) Lifecycle.State.RESUMED else Lifecycle.State.CREATED,
            )
        CompositionLocalProvider(LocalLifecycleOwner provides owner) { content(tab) }
    }
}

/** 底栏留在翻页区域之外，所有标签共用同一个指示器。 */
@Composable
internal fun MainNavigationLayout(
    navigator: AppNavigator,
    modifier: Modifier = Modifier,
    content: @Composable () -> Unit,
) {
    val args = LocalNavigationShellArgs.current
    val selectedTab = navigator.mainTab
    val showBottomBar = !args.topTabs && navigator.activeStack.size == 1
    val scrollEnabled = showBottomBar && !args.keepBottomBarExpanded
    val navigationScrollState =
        rememberGlasmioNavigationScrollState(
            scrollState = args.component.state.mainListStates[selectedTab],
            enabled = scrollEnabled,
        )
    val onSelected = remember(navigator) { navigator::selectTab }
    val onExpand = remember(navigationScrollState) { navigationScrollState::expand }
    val expandedProgress = remember { mutableFloatStateOf(0f) }
    val scrollModifier =
        if (scrollEnabled) Modifier.nestedScroll(navigationScrollState.nestedScrollConnection)
        else Modifier

    Box(modifier) {
        Box(Modifier.fillMaxSize().then(scrollModifier)) { content() }
        if (showBottomBar) {
            MainBottomBar(
                selectedTab = selectedTab,
                onSelected = onSelected,
                backdrop = LocalBlurBackdrop.current,
                style = args.bottomBarStyle,
                bottomInset = args.bottomBarInset,
                accounts = args.accounts,
                compactProgress =
                    if (args.keepBottomBarExpanded) expandedProgress
                    else navigationScrollState.compactProgress,
                scrollHintProgress =
                    if (args.keepBottomBarExpanded) expandedProgress
                    else navigationScrollState.scrollHintProgress,
                onExpand = onExpand,
                modifier = Modifier.align(Alignment.BottomCenter),
            )
        }
    }
}
