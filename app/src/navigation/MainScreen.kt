package moe.yumeyuka.yumehub.navigation

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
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

/** Keep one selection indicator above the retained pages, outside their crossfade. */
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
            val navBackdrop =
                rememberSharedGlassBackdrop(
                    args.glassBase,
                    args.pageBackdrops.getValue(selectedTab),
                )
            CompositionLocalProvider(LocalBlurBackdrop provides navBackdrop) {
                MainBottomBar(
                    selectedTab = selectedTab,
                    onSelected = onSelected,
                    backdrop = navBackdrop,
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
}
