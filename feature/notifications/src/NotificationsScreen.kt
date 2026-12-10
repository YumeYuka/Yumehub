package moe.yumeyuka.yumehub.feature.notifications

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import io.github.neoruaa.glasmio.ui.*
import moe.yumeyuka.yumehub.data.api.dto.NotificationDto
import moe.yumeyuka.yumehub.data.api.dto.NotificationPreviewDto
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.locale.NotificationsStrings
import moe.yumeyuka.yumehub.ui.component.EmptyScene
import moe.yumeyuka.yumehub.ui.component.EmptyState
import moe.yumeyuka.yumehub.ui.component.ReadFailureState
import moe.yumeyuka.yumehub.ui.component.cardItemMotion
import moe.yumeyuka.yumehub.ui.component.isEmptyStateNetworkFailure

internal fun LazyListScope.NotificationsScreen(
    strings: NotificationsStrings,
    state: NotificationsUiState,
    notifications: List<NotificationDto>,
    hasActiveSearch: Boolean,
    onLoadMore: () -> Unit,
    onLoadPrevious: () -> Unit,
    onOpenNotification: (NotificationDto, NotificationTarget) -> Unit,
    onThreadActions: (NotificationDto) -> Unit,
    onRetryAction: () -> Unit,
    onRetryInitialLoad: () -> Unit,
    onRetryWindow: () -> Unit,
    retryLabel: String,
    rowKeys: List<String>,
    onReconcileUncertain: () -> Unit = {},
    onAcknowledgeUncertain: () -> Unit = {},
) {
    if (state.uncertainThreadIds.isNotEmpty()) {
        item(key = "notifications-uncertain-banner") {
            val common = LocalAppStrings.current.Common
            GlasmioGroupedList {
                GlasmioListRow(
                    title = common.MutationUncertain,
                    subtitle = "${state.uncertainThreadIds.size}",
                    systemName = null,
                )
                GlasmioListRow(
                    title = common.MutationReconcile,
                    systemName = null,
                    onClick = onReconcileUncertain,
                )
                GlasmioListRow(
                    title = common.MutationAcknowledged,
                    systemName = null,
                    onClick = onAcknowledgeUncertain,
                )
            }
        }
    }
    state.actionError?.let { message ->
        notificationStatus(
            "notifications-action-error",
            strings.ActionFailed,
            message,
            onRetryAction,
        )
    }
    state.loadError?.let { error ->
        if (!state.hasCachedContent) {
            item(key = "notifications-offline") {
                ReadFailureState(
                    offline = error.isEmptyStateNetworkFailure(),
                    message = error.messageForUser(),
                    retry = onRetryInitialLoad,
                    modifier = Modifier.fillParentMaxHeight(),
                )
            }
        }
    }
    if (
        rowKeys.isEmpty() &&
            notifications.isEmpty() &&
            state.hasCachedContent &&
            state.appendError == null
    ) {
        val hasActiveFilters =
            hasActiveSearch ||
                state.repository != null ||
                state.reasonFilter != NotificationReasonFilter.All
        item(key = "notifications-empty", contentType = "notifications-empty") {
            EmptyState(
                scene = if (hasActiveFilters) EmptyScene.Search else EmptyScene.Done,
                title = if (hasActiveFilters) strings.NoMatches else strings.Empty,
                description = strings.EmptyHint.takeUnless { hasActiveFilters },
                modifier =
                    if (hasActiveSearch && (state.hasMore || state.hasPrevious)) Modifier
                    else Modifier.fillParentMaxHeight(),
            )
        }
    }
    items(
        count = rowKeys.size,
        key = { rowKeys[it] },
        contentType = { "notification-card" },
    ) { index ->
        val notification = notifications.getOrNull(index)
        Box(cardItemMotion()) {
            NotificationRow(
                notification,
                notification?.let { state.previews[it] },
                notification?.threadId in state.pendingThreadIds,
                notification?.threadId in state.uncertainThreadIds,
                onOpenNotification,
                onThreadActions,
            )
        }
    }
    if (state.hasPrevious) {
        notificationStatus(
            "notifications-previous-page",
            strings.Previous,
            onClick =
                onLoadPrevious.takeIf {
                    !state.isRefreshing && !state.isLoadingMore
                },
        )
    }
    val appendError = state.appendError
    if (appendError != null) {
        notificationStatus(
            "notifications-next-page-error",
            retryLabel,
            appendError,
            onRetryWindow.takeUnless { state.isLoadingMore },
        )
    } else if (state.hasMore && !state.isLoadingMore) {
        notificationStatus(
            "notifications-next-page",
            strings.More,
            onClick = onLoadMore.takeUnless { state.isRefreshing },
        )
    }
}

@Composable
internal fun NotificationsControls(
    state: NotificationsUiState,
    onFilterChange: (NotificationFilter) -> Unit,
) {
    val strings = LocalAppStrings.current.Notifications
    val filterItems =
        remember(strings) { NotificationFilter.entries.map { it to it.label(strings) } }
    GlasmioSegmentedControl(
        items = filterItems,
        selected = state.filter,
        onSelected = onFilterChange,
        modifier = Modifier.fillMaxWidth(),
        height = 36.dp,
    )
}

private fun LazyListScope.notificationStatus(
    key: String,
    title: String,
    message: String? = null,
    onClick: (() -> Unit)? = null,
) {
    item(key = key) {
        GlasmioGroupedList {
            GlasmioListRow(title = title, subtitle = message, systemName = null, onClick = onClick)
        }
    }
}

@Composable
private fun NotificationRow(
    notification: NotificationDto?,
    preview: NotificationPreviewDto?,
    pending: Boolean,
    uncertain: Boolean,
    onOpenNotification: (NotificationDto, NotificationTarget) -> Unit,
    onThreadActions: (NotificationDto) -> Unit,
) {
    val target = remember(notification) { notification?.toTarget() }
    val threadId = notification?.threadId
    val enabled = !pending && !uncertain
    NotificationCard(
        notification = notification,
        preview = preview,
        onLongClick =
            if (enabled && threadId != null) {
                { onThreadActions(notification) }
            } else null,
        onClick =
            if (notification != null && target != null) {
                { onOpenNotification(notification, target) }
            } else null,
    )
}
