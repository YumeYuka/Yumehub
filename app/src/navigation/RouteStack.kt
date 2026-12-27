package moe.yumeyuka.yumehub.navigation

import androidx.compose.foundation.background
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.navigation3.rememberViewModelStoreNavEntryDecorator
import androidx.navigation3.runtime.NavEntry
import androidx.navigation3.runtime.rememberDecoratedNavEntries
import androidx.navigation3.runtime.rememberSaveableStateHolderNavEntryDecorator
import androidx.navigationevent.NavigationEventDispatcher
import androidx.navigationevent.NavigationEventDispatcherOwner
import androidx.navigationevent.compose.LocalNavigationEventDispatcherOwner
import io.github.neoruaa.glasmio.core.GlasmioTheme
import io.github.neoruaa.glasmio.scaffold.GlasmioHeaderSpec
import io.github.neoruaa.glasmio.scaffold.GlasmioNavigationPhase
import io.github.neoruaa.glasmio.scaffold.GlasmioNavigationScaffold
import io.github.neoruaa.glasmio.scaffold.GlasmioPageTitle
import io.github.neoruaa.glasmio.scaffold.navigation.GlasmioDecoratedNavDisplay
import io.github.neoruaa.glasmio.scaffold.navigation.GlasmioNavHeaderMotion
import moe.yumeyuka.yumehub.ui.component.LocalEditorFocusReady
import moe.yumeyuka.yumehub.ui.navigation.AppBackHandler
import moe.yumeyuka.yumehub.ui.navigation.LocalAppPageState
import moe.yumeyuka.yumehub.ui.navigation.LocalCardMotionEnabled
import moe.yumeyuka.yumehub.ui.navigation.LocalPageBackHandlers
import moe.yumeyuka.yumehub.ui.navigation.LocalPageHeader
import moe.yumeyuka.yumehub.ui.navigation.LocalRouteEntryReady
import moe.yumeyuka.yumehub.ui.navigation.PageHeader

private const val MainTabsKey = "MainTabs"
private val retainedKeys = setOf<Any>(MainTabsKey)
private val emptyHeader = GlasmioHeaderSpec(title = "")

private val RouteEntry.sceneKey: String
    get() = if (route.mainTab() != null) MainTabsKey else id

@Composable
private fun rememberRouteDispatcherOwner(enabled: Boolean): NavigationEventDispatcherOwner {
    val parent = checkNotNull(LocalNavigationEventDispatcherOwner.current).navigationEventDispatcher
    val owner =
        remember(parent) {
            object : NavigationEventDispatcherOwner {
                override val navigationEventDispatcher = NavigationEventDispatcher(parent)
            }
        }
    val dispatcher = owner.navigationEventDispatcher
    // 在本次组合提交时同步更新，避免异步更新在父分发器销毁后才执行。
    SideEffect { dispatcher.isEnabled = enabled }
    DisposableEffect(dispatcher) { onDispose { dispatcher.dispose() } }
    return owner
}

@Composable
internal fun AppNavContainer(component: AppNavigationComponent, modifier: Modifier = Modifier) {
    val locked = component.state.locked
    // 提交时系统返回由外层消费，页面和 NavDisplay 均不参与预测手势。
    AppBackHandler(enabled = locked) {}
    val dispatcher = rememberRouteDispatcherOwner(enabled = !locked)
    CompositionLocalProvider(LocalNavigationEventDispatcherOwner provides dispatcher) {
        val navigator = component.navigator
        key(component.navigationSessionId) {
            MainNavigationLayout(navigator, modifier) {
                NavigationDisplay(navigator, locked, Modifier.fillMaxSize())
            }
        }
    }
}

@Composable
private fun NavigationDisplay(navigator: AppNavigator, locked: Boolean, modifier: Modifier) {
    val motion = remember(navigator) { GlasmioNavHeaderMotion(navigator.current.sceneKey) }
    val headers = remember(navigator) { mutableStateMapOf<Any, PageHeader>() }
    val focus = LocalFocusManager.current
    val selected = navigator.mainTab
    val args = LocalNavigationShellArgs.current
    val topTabs = args.topTabs && navigator.activeStack.size == 1
    DisposableEffect(selected) { onDispose { focus.clearFocus(force = true) } }

    GlasmioNavigationScaffold(
        modifier = modifier,
        motion = motion,
        contentBackdrop = args.navigationBackdrop,
        header = { headers[if (it == MainTabsKey) selected.name else it]?.spec ?: emptyHeader },
        topBarPreferredWidth = if (topTabs) 400.dp else null,
        topBar = if (topTabs) ({ _ -> MainTopTabs(navigator) }) else null,
    ) {
        // 所有标签独立装饰，未选中的根仍持有自己的 SaveableState 和 ViewModelStore。
        val tabs =
            MainTab.entries.associateWith { tab ->
                key(tab) {
                    rememberDecoratedNavEntries(
                        backStack = navigator.stacks.getValue(tab),
                        entryDecorators =
                            listOf(
                                rememberSaveableStateHolderNavEntryDecorator<RouteEntry>(),
                                rememberViewModelStoreNavEntryDecorator<RouteEntry>(),
                            ),
                    ) { entry ->
                        NavEntry(key = entry, contentKey = entry.id) {
                            val header = remember(entry) { PageHeader() }
                            DisposableEffect(entry) {
                                headers[entry.id] = header
                                onDispose { headers.remove(entry.id) }
                            }
                            CompositionLocalProvider(LocalPageHeader provides header) {
                                RouteContent(entry, navigator, motion)
                            }
                        }
                    }
                }
            }
        // Glasmio 只保留一个主场景，切换标签时不再叠加第二次转场。
        val latestTabs by rememberUpdatedState(tabs)
        val mainScene =
            remember(navigator) {
                NavEntry(
                    key = navigator.stacks.getValue(MainTab.Home).first(),
                    contentKey = MainTabsKey,
                ) {
                    val state = LocalNavigationShellArgs.current.component.state
                    val idle by remember {
                        derivedStateOf { motion.frame.value.phase == GlasmioNavigationPhase.Idle }
                    }
                    MainTabPager(
                        navigator,
                        enabled = navigator.activeStack.size == 1 && !state.locked && idle,
                    ) { tab ->
                        latestTabs.getValue(tab).first().Content()
                    }
                    GlasmioPageTitle(MainTabsKey)
                }
            }
        val stack = tabs.getValue(selected)
        val current = navigator.current
        GlasmioDecoratedNavDisplay(
            entries = listOf(mainScene) + stack.drop(1),
            motion = motion,
            modifier = Modifier.fillMaxSize(),
            retainedTabKeys = retainedKeys,
            swipeBackEnabled = stack.size > 1 && !locked && !current.backHandlers.active,
            onBack = {
                if (navigator.current === current && !current.backHandlers.active) navigator.pop()
            },
        )
    }
}

@Composable
private fun RouteContent(
    entry: RouteEntry,
    navigator: AppNavigator,
    motion: GlasmioNavHeaderMotion,
) {
    // 页面和回调共用同一个栈顶判断，切换账号也会立即撤销旧条目的操作权。
    val component = LocalNavigationShellArgs.current.component
    val top by
        remember(component, entry) { derivedStateOf { component.navigator.current === entry } }
    val isCurrent = remember(component, entry) { { top } }
    val settled by
        remember(entry, motion) {
            derivedStateOf {
                val frame = motion.frame.value
                frame.phase == GlasmioNavigationPhase.Idle && frame.toEntryKey == entry.sceneKey
            }
        }
    val active = top && settled
    LaunchedEffect(entry, active) {
        if (active && !entry.entered) entry.markEntered()
    }
    val dispatcher = rememberRouteDispatcherOwner(enabled = top)
    CompositionLocalProvider(
        LocalNavigationEventDispatcherOwner provides dispatcher,
        LocalPageBackHandlers provides entry.backHandlers,
        LocalAppPageState provides entry.pageState,
        LocalRouteEntryReady provides (settled || !top || entry.entered),
        LocalCardMotionEnabled provides active,
        LocalEditorFocusReady provides active,
    ) {
        Box(
            Modifier.fillMaxSize()
                .clipToBounds()
                .background(GlasmioTheme.colors.groupedBackground)
                .focusProperties { onEnter = { if (!top) cancelFocusChange() } }
                .focusGroup()
                .then(if (top) Modifier else Modifier.clearAndSetSemantics {}),
        ) {
            AppRouteContent(entry, navigator, isCurrent)
            if (entry.sceneKey != MainTabsKey) GlasmioPageTitle(entry.id)
        }
    }
}
