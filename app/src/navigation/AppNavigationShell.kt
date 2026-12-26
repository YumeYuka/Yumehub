package moe.yumeyuka.yumehub.navigation

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.neoruaa.glasmio.core.LocalGlassColors
import io.github.neoruaa.glasmio.glass.GlasmioBackdropProvider
import io.github.neoruaa.glasmio.glass.LocalBlurBackdrop
import io.github.neoruaa.glasmio.glass.LocalGlassBackdrop
import io.github.neoruaa.glasmio.glass.render.Backdrop
import io.github.neoruaa.glasmio.glass.render.backdrops.rememberCanvasBackdrop
import io.github.neoruaa.glasmio.glass.render.backdrops.rememberLayerBackdrop
import io.github.neoruaa.glasmio.scaffold.GlasmioAdaptiveNavigationDefaults
import io.github.neoruaa.glasmio.scaffold.GlasmioAdaptiveNavigationScaffold
import io.github.neoruaa.glasmio.scaffold.GlasmioNavigationBarWithTrailingItem
import io.github.neoruaa.glasmio.scaffold.GlasmioNavigationLayout
import io.github.neoruaa.glasmio.scaffold.glasmioNavigationBarStyle
import io.github.neoruaa.glasmio.scaffold.glasmioNavigationLayout
import io.github.neoruaa.glasmio.scaffold.glasmioNavigationScrollHint
import io.github.neoruaa.glasmio.scaffold.rememberGlasmioAdaptiveNavigationState
import io.github.neoruaa.glasmio.ui.CompactBottomControlSize
import io.github.neoruaa.glasmio.ui.GlasmioNavigationBarStyle
import io.github.neoruaa.glasmio.ui.GlasmioTabItem
import io.github.yumeyucca.lucide.*
import kotlinx.coroutines.flow.StateFlow
import moe.yumeyuka.yumehub.data.storage.mmkv.AccountAvatar
import moe.yumeyuka.yumehub.feature.profile.SettingsViewModel
import moe.yumeyuka.yumehub.locale.AppStrings
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.ui.component.AccountAvatars
import moe.yumeyuka.yumehub.ui.component.AppIcon
import moe.yumeyuka.yumehub.ui.navigation.floatingBottomInset

internal enum class MainTab(val icon: ImageVector? = null) {
    Home(Lucide.House),
    Notifications(Lucide.Inbox),
    Explore(Lucide.Telescope),
    Profile;

    fun title(strings: AppStrings): String =
        when (this) {
            Home -> strings.Home.Title
            Notifications -> strings.Notifications.Title
            Explore -> strings.Explore.Title
            Profile -> strings.Profile.Title
        }
}

private val BottomBarBottomMargin = 8.dp

/**
 * List inset above the system navigation inset, as in MeiloX: capsule + its bottom margin.
 * GlasmioPinnedListPage adds its own 24dp gap on top of this.
 */
internal fun mainBottomBarClearance(style: GlasmioNavigationBarStyle): Dp =
    style.surfaceHeight + BottomBarBottomMargin

/**
 * 已登录外壳：只负责脚手架、玻璃采样源和路由环境。
 *
 * 底栏由导航外壳持有，标签页淡入时不替换指示器。
 */
@Composable
internal fun AppNavigationShell(
    navigationComponent: AppNavigationComponent,
    currentLogin: String,
    accounts: StateFlow<List<AccountAvatar>>,
    onAddAccount: () -> Unit,
    onSwitchAccount: (String) -> Unit,
    onSignOut: () -> Unit,
    settingsViewModel: SettingsViewModel,
    modifier: Modifier = Modifier,
) {
    val keepBottomBarExpanded by
        settingsViewModel.keepBottomBarExpanded.collectAsStateWithLifecycle()
    // MeiloX wiring: page content is recorded into its own layer; the bar samples only the
    // visible tab's layer over a static material, so hidden tabs never bleed into it.
    val home = rememberLayerBackdrop()
    val notifications = rememberLayerBackdrop()
    val explore = rememberLayerBackdrop()
    val profile = rememberLayerBackdrop()
    val pageBackdrops =
        remember(home, notifications, explore, profile) {
            mapOf(
                MainTab.Home to home,
                MainTab.Notifications to notifications,
                MainTab.Explore to explore,
                MainTab.Profile to profile,
            )
        }
    val glassBase = rememberCanvasBackdrop(LocalGlassColors.current.groupedBackground)
    val adaptiveNavigation = rememberGlasmioAdaptiveNavigationState()
    val navigationLayout = glasmioNavigationLayout()
    val topTabs = navigationLayout == GlasmioNavigationLayout.TopTabs
    val bottomBarStyle = glasmioNavigationBarStyle()
    val navigationBars = WindowInsets.navigationBars
    val navigationInset = navigationBars.asPaddingValues().calculateBottomPadding()
    val bottomBarSafeArea = navigationBars.union(WindowInsets.displayCutout)
    val bottomBarInset =
        floatingBottomInset(bottomBarSafeArea.asPaddingValues().calculateBottomPadding())
    val pageReports =
        remember(navigationComponent) { PageInteractionLocks(navigationComponent.state) }
    val latestOnSignOut by rememberUpdatedState(onSignOut)
    val signOut: () -> Unit = remember { { latestOnSignOut() } }
    // 只在真正会变的入参变化时换对象；路由内容经 CompositionLocal 读取，谁读到变化谁重组。
    val shellArgs =
        remember(
            navigationComponent,
            pageReports,
            topTabs,
            bottomBarStyle,
            navigationInset,
            bottomBarInset,
            currentLogin,
            accounts,
            onAddAccount,
            onSwitchAccount,
            keepBottomBarExpanded,
            pageBackdrops,
            glassBase,
        ) {
            NavigationShellArgs(
                component = navigationComponent,
                pageReports = pageReports,
                topTabs = topTabs,
                bottomBarStyle = bottomBarStyle,
                navigationInset = navigationInset,
                bottomBarInset = bottomBarInset,
                currentLogin = currentLogin,
                accounts = accounts,
                onAddAccount = onAddAccount,
                onSwitchAccount = onSwitchAccount,
                keepBottomBarExpanded = keepBottomBarExpanded,
                pageBackdrops = pageBackdrops,
                glassBase = glassBase,
                onSignOut = signOut,
            )
        }

    GlasmioAdaptiveNavigationScaffold(
        state = adaptiveNavigation,
        layout = navigationLayout,
        sidebarEnabled = false,
        // 主页已提供内容采样，避免脚手架再录制包含底栏的整个外壳。
        contentBackdrop = home,
        modifier = modifier,
        sidebar = {},
    ) {
        CompositionLocalProvider(
            LocalGlassBackdrop provides glassBase,
            LocalBlurBackdrop provides glassBase,
            LocalNavigationShellArgs provides shellArgs,
        ) {
            AppNavContainer(
                component = navigationComponent,
                modifier = Modifier.fillMaxSize().clipToBounds(),
            )
        }
    }
}

@Composable
internal fun MainBottomBar(
    selectedTab: MainTab,
    onSelected: (MainTab) -> Unit,
    backdrop: Backdrop,
    accounts: StateFlow<List<AccountAvatar>>,
    compactProgress: State<Float>,
    scrollHintProgress: State<Float>,
    onExpand: () -> Unit,
    style: GlasmioNavigationBarStyle,
    bottomInset: Dp,
    modifier: Modifier = Modifier,
) {
    val strings = LocalAppStrings.current
    val mainTabSelected by rememberUpdatedState(selectedTab != MainTab.Profile)
    val mainTabItems =
        remember(strings) {
            MainTab.entries.mapNotNull { tab ->
                val icon = tab.icon ?: return@mapNotNull null
                val title = tab.title(strings)
                GlasmioTabItem(
                    key = tab,
                    label = title,
                    iconContent = { iconModifier, iconSize, tint ->
                        AppIcon(
                            imageVector = icon,
                            contentDescription = title,
                            size = iconSize,
                            // The collapsed main capsule is an expand control on the profile tab.
                            tint = if (mainTabSelected) tint else LocalGlassColors.current.content,
                            modifier = iconModifier,
                        )
                    },
                )
            }
        }
    val label = strings.Profile.Title
    val profile =
        remember(label, accounts, compactProgress) {
            GlasmioTabItem(
                MainTab.Profile,
                label = label,
                iconContent = { iconModifier, size, _ ->
                    val avatars by accounts.collectAsStateWithLifecycle()
                    AccountAvatars(
                        avatars,
                        activeAvatarUrl = null,
                        size = size + 2.dp,
                        compactProgress = compactProgress,
                        modifier = iconModifier,
                    )
                },
            )
        }
    val horizontalMargin =
        if (style == GlasmioNavigationBarStyle.Horizontal)
            GlasmioAdaptiveNavigationDefaults.HorizontalLayoutSideMargin
        else GlasmioAdaptiveNavigationDefaults.PortraitLayoutSideMargin
    Box(modifier) {
        GlasmioBackdropProvider(backdrop) {
            GlasmioNavigationBarWithTrailingItem(
                items = mainTabItems,
                trailingItem = profile,
                selectedKey = selectedTab,
                onSelected = onSelected,
                onExpand = onExpand,
                compactProgress = compactProgress,
                style = style,
                detachTrailingItem = true,
                compactSize = CompactBottomControlSize,
                backdrop = backdrop,
                modifier =
                    Modifier.fillMaxWidth()
                        .padding(horizontal = horizontalMargin)
                        .padding(bottom = BottomBarBottomMargin)
                        .glasmioNavigationScrollHint(scrollHintProgress)
                        .windowInsetsPadding(
                            WindowInsets.safeDrawing
                                .only(WindowInsetsSides.Horizontal)
                                .union(WindowInsets(bottom = bottomInset)),
                        ),
            )
        }
    }
}
