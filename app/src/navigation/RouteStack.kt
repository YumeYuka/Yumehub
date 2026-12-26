package moe.yumeyuka.yumehub.navigation

import androidx.compose.animation.AnimatedContentTransitionScope
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.navigation3.rememberViewModelStoreNavEntryDecorator
import androidx.navigation3.runtime.NavEntry
import androidx.navigation3.runtime.rememberDecoratedNavEntries
import androidx.navigation3.runtime.rememberSaveableStateHolderNavEntryDecorator
import androidx.navigation3.scene.Scene
import androidx.navigationevent.compose.LocalNavigationEventDispatcherOwner
import androidx.navigationevent.compose.rememberNavigationEventDispatcherOwner
import io.github.neoruaa.glasmio.core.GlasmioTheme
import io.github.neoruaa.glasmio.glass.LocalBlurBackdrop
import io.github.neoruaa.glasmio.glass.render.backdrops.rememberLayerBackdrop
import io.github.neoruaa.glasmio.scaffold.GlasmioHeaderSpec
import io.github.neoruaa.glasmio.scaffold.GlasmioNavigationOperation
import io.github.neoruaa.glasmio.scaffold.GlasmioNavigationPhase
import io.github.neoruaa.glasmio.scaffold.GlasmioNavigationScaffold
import io.github.neoruaa.glasmio.scaffold.GlasmioPageTitle
import io.github.neoruaa.glasmio.scaffold.navigation.GlasmioDecoratedNavDisplay
import io.github.neoruaa.glasmio.scaffold.navigation.GlasmioNavHeaderMotion
import io.github.neoruaa.glasmio.scaffold.navigation.iosPopTransitionSpec
import io.github.neoruaa.glasmio.scaffold.navigation.iosPredictivePopTransitionSpec
import io.github.neoruaa.glasmio.scaffold.navigation.iosTransitionSpec
import moe.yumeyuka.yumehub.ui.component.LocalEditorFocusReady
import moe.yumeyuka.yumehub.ui.navigation.AppBackHandler
import moe.yumeyuka.yumehub.ui.navigation.LocalAppPageState
import moe.yumeyuka.yumehub.ui.navigation.LocalCardMotionEnabled
import moe.yumeyuka.yumehub.ui.navigation.LocalPageBackHandlers
import moe.yumeyuka.yumehub.ui.navigation.LocalPageBackdrop
import moe.yumeyuka.yumehub.ui.navigation.LocalPageHeader
import moe.yumeyuka.yumehub.ui.navigation.LocalRouteEntryReady
import moe.yumeyuka.yumehub.ui.navigation.LocalSkeletonEntrance
import moe.yumeyuka.yumehub.ui.navigation.PageHeader
import moe.yumeyuka.yumehub.ui.navigation.recordSkeletonEntrance

private val tabKeys = MainTab.entries.mapTo(mutableSetOf<Any>()) { it.name }
private val emptyHeader = GlasmioHeaderSpec(title = "")

private fun isTabChange(from: Any, to: Any) = from in tabKeys && to in tabKeys

private fun AnimatedContentTransitionScope<Scene<RouteEntry>>.changesTab() =
    isTabChange(initialState.entries.last().contentKey, targetState.entries.last().contentKey)

@Composable
internal fun AppNavContainer(component: AppNavigationComponent, modifier: Modifier = Modifier) {
    val locked = component.state.locked
    // 提交时系统返回由外层消费，页面和 NavDisplay 均不参与预测手势。
    AppBackHandler(enabled = locked) {}
    val dispatcher = rememberNavigationEventDispatcherOwner(enabled = !locked)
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
    val motion =
        remember(navigator) {
            GlasmioNavHeaderMotion(navigator.current.id) { from, to, pop ->
                when {
                    isTabChange(from, to) -> GlasmioNavigationOperation.Tab
                    pop -> GlasmioNavigationOperation.Pop
                    else -> GlasmioNavigationOperation.Push
                }
            }
        }
    val headers = remember(navigator) { mutableStateMapOf<Any, PageHeader>() }
    val direction = LocalLayoutDirection.current
    val density = LocalDensity.current.density
    val focus = LocalFocusManager.current
    val selected = navigator.mainTab
    val topTabs = LocalNavigationShellArgs.current.topTabs && navigator.activeStack.size == 1
    DisposableEffect(selected) { onDispose { focus.clearFocus(force = true) } }

    GlasmioNavigationScaffold(
        modifier = modifier,
        motion = motion,
        header = { headers[it]?.spec ?: emptyHeader },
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
        val stack = tabs.getValue(selected)
        val entries = if (selected == MainTab.Home) stack else tabs.getValue(MainTab.Home) + stack
        val current = navigator.current
        GlasmioDecoratedNavDisplay(
            entries = entries,
            motion = motion,
            modifier = Modifier.fillMaxSize(),
            retainedTabKeys = tabKeys,
            swipeBackEnabled = stack.size > 1 && !locked && !current.backHandlers.active,
            onBack = {
                if (navigator.current === current && !current.backHandlers.active) navigator.pop()
            },
            transitionSpec = {
                if (changesTab()) fadeIn() togetherWith fadeOut()
                else iosTransitionSpec<RouteEntry>(direction, density).invoke(this)
            },
            popTransitionSpec = {
                if (changesTab()) fadeIn() togetherWith fadeOut()
                else iosPopTransitionSpec<RouteEntry>(direction, density).invoke(this)
            },
            predictivePopTransitionSpec = { edge ->
                if (changesTab()) fadeIn() togetherWith fadeOut()
                else
                    iosPredictivePopTransitionSpec<RouteEntry>(direction, density)
                        .invoke(this, edge)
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
    val top by remember(entry) { derivedStateOf { navigator.current === entry } }
    val settled by
        remember(entry, motion) {
            derivedStateOf {
                val frame = motion.frame.value
                frame.phase == GlasmioNavigationPhase.Idle && frame.toEntryKey == entry.id
            }
        }
    val active = top && settled
    LaunchedEffect(entry, active) {
        if (active && !entry.entered) entry.markEntered()
    }
    val dispatcher = rememberNavigationEventDispatcherOwner(enabled = top)
    val tab = entry.route.mainTab()
    val backdrop =
        if (tab == null) rememberLayerBackdrop()
        else LocalNavigationShellArgs.current.pageBackdrops.getValue(tab)
    val entrance = entry.pageState.skeletonEntrance
    CompositionLocalProvider(
        LocalNavigationEventDispatcherOwner provides dispatcher,
        LocalPageBackHandlers provides entry.backHandlers,
        LocalAppPageState provides entry.pageState,
        LocalPageBackdrop provides backdrop,
        LocalBlurBackdrop provides backdrop,
        LocalRouteEntryReady provides (entry.entered || settled || !top),
        LocalCardMotionEnabled provides active,
        LocalEditorFocusReady provides active,
        LocalSkeletonEntrance provides entrance,
    ) {
        Box(
            Modifier.fillMaxSize()
                .clipToBounds()
                .background(GlasmioTheme.colors.groupedBackground)
                .focusProperties { onEnter = { if (!top) cancelFocusChange() } }
                .focusGroup()
                .then(if (top) Modifier else Modifier.clearAndSetSemantics {})
                .then(if (active) Modifier.recordSkeletonEntrance(entrance) else Modifier),
        ) {
            AppRouteContent(entry, navigator)
            GlasmioPageTitle(entry.id)
        }
    }
}
