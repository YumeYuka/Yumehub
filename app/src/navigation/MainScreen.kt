package moe.yumeyuka.yumehub.navigation

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.nestedscroll.nestedScroll
import io.github.neoruaa.glasmio.glass.LocalBlurBackdrop
import io.github.neoruaa.glasmio.glass.LocalGlassBackdrop
import io.github.neoruaa.glasmio.glass.rememberSharedGlassBackdrop
import io.github.neoruaa.glasmio.scaffold.rememberGlasmioNavigationScrollState
import io.github.neoruaa.glasmio.ui.GlasmioSegmentedControl
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.ui.navigation.floatingBottomInset

/** 可用宽度由 Glasmio 根据两侧操作组的实测宽度计算。 */
@Composable
internal fun MainTopTabs(navigator: AppNavigator) {
    val strings = LocalAppStrings.current
    GlasmioSegmentedControl(
        items = remember(strings) { MainTab.entries.map { it to it.title(strings) } },
        selected = navigator.mainTab,
        onSelected = navigator::selectTab,
        backdrop = LocalGlassBackdrop.current,
        modifier = Modifier.fillMaxWidth().mainTabTapOnly(),
    )
}

/** 每个标签由 Glasmio 常驻；底栏与自己的列表共用滚动状态和采样层。 */
@Composable
internal fun MainScreen(tab: MainTab, entry: RouteEntry, navigator: AppNavigator) {
    val args = LocalNavigationShellArgs.current
    val fallbackListState = rememberLazyListState()
    val navigationScrollState =
        rememberGlasmioNavigationScrollState(
            listState = args.component.state.mainListStates[tab] ?: fallbackListState,
            enabled = !args.topTabs && !args.keepBottomBarExpanded,
        )
    val onExpand = remember(navigationScrollState) { navigationScrollState::expand }
    val expandedProgress = remember { mutableFloatStateOf(0f) }

    Box(modifier = Modifier.fillMaxSize()) {
        Box(Modifier.fillMaxSize().nestedScroll(navigationScrollState.nestedScrollConnection)) {
            AppRouteContent(entry, navigator)
        }
        if (!args.topTabs) {
            val navBackdrop =
                rememberSharedGlassBackdrop(args.glassBase, args.pageBackdrops.getValue(tab))
            CompositionLocalProvider(LocalBlurBackdrop provides navBackdrop) {
                MainBottomBar(
                    selectedTab = tab,
                    onSelected = navigator::selectTab,
                    backdrop = navBackdrop,
                    bottomInset = floatingBottomInset(args.navigationInset),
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
}
