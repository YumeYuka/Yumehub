package moe.yumeyuka.yumehub.navigation

import moe.yumeyuka.yumehub.feature.profile.ProfileRoute
import moe.yumeyuka.yumehub.ui.navigation.AppRoute

/** 主标签的根页面分别由 Glasmio 常驻。 */
internal data object HomeTabRoute : AppRoute

internal data object NotificationsTabRoute : AppRoute

internal data object ExploreTabRoute : AppRoute

internal fun MainTab.rootRoute(): AppRoute =
    when (this) {
        MainTab.Home -> HomeTabRoute
        MainTab.Notifications -> NotificationsTabRoute
        MainTab.Explore -> ExploreTabRoute
        MainTab.Profile -> ProfileRoute
    }

/** 标签根所属的主标签；详情页返回 null。 */
internal fun AppRoute.mainTab(): MainTab? =
    when (this) {
        HomeTabRoute -> MainTab.Home
        NotificationsTabRoute -> MainTab.Notifications
        ExploreTabRoute -> MainTab.Explore
        ProfileRoute -> MainTab.Profile
        else -> null
    }
