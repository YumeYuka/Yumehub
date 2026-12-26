package moe.yumeyuka.yumehub.navigation

import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.updateTransition
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.layout
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.rememberLifecycleOwner
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.navigationevent.compose.LocalNavigationEventDispatcherOwner
import io.github.neoruaa.glasmio.glass.LocalBlurBackdrop
import io.github.neoruaa.glasmio.glass.rememberSharedGlassBackdrop
import io.github.neoruaa.glasmio.scaffold.rememberGlasmioNavigationScrollState
import io.github.neoruaa.glasmio.ui.GlasmioSegmentedControl
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.ui.navigation.AppBackHandler
import moe.yumeyuka.yumehub.ui.navigation.AppPageState
import moe.yumeyuka.yumehub.ui.navigation.LocalAppPageState
import moe.yumeyuka.yumehub.ui.navigation.LocalCardMotionEnabled
import moe.yumeyuka.yumehub.ui.navigation.LocalHeaderEntryKey
import moe.yumeyuka.yumehub.ui.navigation.LocalPageBackdrop
import moe.yumeyuka.yumehub.ui.navigation.LocalSkeletonEntrance
import moe.yumeyuka.yumehub.ui.navigation.floatingBottomInset
import moe.yumeyuka.yumehub.ui.navigation.recordSkeletonEntrance

/** 主标签同属主根路由，按标签保存列表偏移。 */
private class MainTabPageStateViewModel : ViewModel() {
    val pageState = AppPageState()
}

/** 四个主标签共用一个根路由；只有详情页进入外层导航栈。 */
@Composable
internal fun MainScreen(navigator: AppNavigator) {
    val args = LocalNavigationShellArgs.current
    val component = args.component
    val topTabs = args.topTabs
    val currentTab = component.mainTab
    val navBackdrop =
        rememberSharedGlassBackdrop(args.glassBase, args.pageBackdrops.getValue(currentTab))
    // 绑定引用每次重组都是新对象，记住它才能让底栏跳过。
    val selectTab = remember(component) { component::selectTab }

    // 非首页主标签先回首页，首页交还系统默认返回。它先于各标签页注册，页面自己的拦截优先。
    AppBackHandler(enabled = currentTab != MainTab.Home) {
        component.selectTab(MainTab.Home)
    }

    val fallbackListState = rememberLazyListState()
    val navigationScrollState =
        rememberGlasmioNavigationScrollState(
            listState = component.state.mainListStates[currentTab] ?: fallbackListState,
            enabled = !topTabs && !args.keepBottomBarExpanded,
        )
    val onExpand = remember(navigationScrollState) { navigationScrollState::expand }
    val expandedProgress = remember { mutableFloatStateOf(0f) }

    Box(modifier = Modifier.fillMaxSize()) {
        MainTabContent(
            currentTab,
            navigator,
            Modifier.fillMaxSize().nestedScroll(navigationScrollState.nestedScrollConnection),
        )
        if (topTabs) {
            val strings = LocalAppStrings.current
            GlasmioSegmentedControl(
                items = remember(strings) { MainTab.entries.map { it to it.title(strings) } },
                selected = currentTab,
                onSelected = selectTab,
                backdrop = navBackdrop,
                modifier =
                    Modifier.align(Alignment.TopCenter)
                        .statusBarsPadding()
                        .padding(top = 10.dp)
                        .widthIn(max = 720.dp)
                        .fillMaxWidth(0.55f)
                        .mainTabTapOnly(),
            )
        } else {
            CompositionLocalProvider(LocalBlurBackdrop provides navBackdrop) {
                MainBottomBar(
                    selectedTab = currentTab,
                    onSelected = selectTab,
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

// 与 Glasmio 的 retained tab 一致：隐藏时不测量子树；切换时只有新页面需要透明合成。
private val UnplacedTab = Modifier.layout { _, _ -> layout(0, 0) {} }
private val CancelTabGesturesOnDetach = Modifier.pointerInput(Unit) {}

@Composable
private fun MainTabContent(currentTab: MainTab, navigator: AppNavigator, modifier: Modifier) {
    val transition = updateTransition(currentTab, label = "main tabs")
    val visited = remember { mutableSetOf<MainTab>() }
    SideEffect { visited.add(currentTab) }
    Box(modifier) {
        for (tab in MainTab.entries) {
            val selected = tab == currentTab
            if (!selected && tab !in visited) continue
            key(tab) {
                val outgoing = tab == transition.currentState
                val opacity =
                    transition.animateFloat(
                        transitionSpec = { spring(stiffness = Spring.StiffnessMediumLow) },
                        label = tab.name,
                    ) {
                        if (it == tab) 1f else 0f
                    }
                Box(
                    Modifier.fillMaxSize()
                        .zIndex(if (selected) 1f else 0f)
                        .then(
                            if (selected) CancelTabGesturesOnDetach
                            else Modifier.clearAndSetSemantics {},
                        )
                        .then(if (selected || outgoing) Modifier else UnplacedTab)
                        .graphicsLayer {
                            alpha = if (selected && !outgoing) opacity.value else 1f
                        },
                ) {
                    MainTabPage(tab, navigator)
                }
            }
        }
    }
}

/** 后台标签降低生命周期并关闭自己的返回 dispatcher；每个标签只订阅自己是否被选中。 */
@Composable
private fun MainTabPage(tab: MainTab, navigator: AppNavigator) {
    val component = LocalNavigationShellArgs.current.component
    val isActive = component.mainTab == tab
    val lifecycleOwner =
        rememberLifecycleOwner(
            maxLifecycle =
                if (isActive && LocalRouteChild.current.isTop) Lifecycle.State.RESUMED
                else Lifecycle.State.CREATED,
        )
    val dispatcherOwner =
        rememberChildDispatcherOwner(
            parent = checkNotNull(LocalNavigationEventDispatcherOwner.current),
            enabled = isActive,
        )
    val pageBackdrop = LocalNavigationShellArgs.current.pageBackdrops.getValue(tab)
    val state =
        viewModel<MainTabPageStateViewModel>(key = "main-tab-${tab.name}") {
            MainTabPageStateViewModel()
        }
    val entrance = state.pageState.skeletonEntrance
    val animate = isActive && LocalCardMotionEnabled.current
    CompositionLocalProvider(
        LocalLifecycleOwner provides lifecycleOwner,
        LocalNavigationEventDispatcherOwner provides dispatcherOwner,
        LocalCardMotionEnabled provides animate,
        LocalAppPageState provides state.pageState,
        LocalSkeletonEntrance provides entrance,
        LocalPageBackdrop provides pageBackdrop,
        LocalBlurBackdrop provides pageBackdrop,
        LocalHeaderEntryKey provides tab,
    ) {
        Box(if (animate) Modifier.recordSkeletonEntrance(entrance) else Modifier) {
            AppRouteContent(route = tab.rootRoute(), navigator = navigator)
        }
    }
}
