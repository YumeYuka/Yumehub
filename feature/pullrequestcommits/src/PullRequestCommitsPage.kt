package moe.yumeyuka.yumehub.feature.pullrequestcommits

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.paging.LoadState
import io.github.neoruaa.glasmio.ui.GlasmioGroupedList
import moe.yumeyuka.yumehub.data.cache.DataDomain
import moe.yumeyuka.yumehub.data.repository.RepositoryActivityEntry
import moe.yumeyuka.yumehub.data.repository.WorkDetailReviewChangedException
import moe.yumeyuka.yumehub.data.repository.invalidatesCachedContent
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.ui.component.CommitSummary
import moe.yumeyuka.yumehub.ui.component.EmptyScene
import moe.yumeyuka.yumehub.ui.component.EmptyState
import moe.yumeyuka.yumehub.ui.component.IdlePagingRevalidation
import moe.yumeyuka.yumehub.ui.component.PagingContent
import moe.yumeyuka.yumehub.ui.component.ReadFailureRow
import moe.yumeyuka.yumehub.ui.component.ReadFailureState
import moe.yumeyuka.yumehub.ui.component.collaborationPagingStatus
import moe.yumeyuka.yumehub.ui.component.formatActivityTime
import moe.yumeyuka.yumehub.ui.component.isEmptyStateNetworkFailure
import moe.yumeyuka.yumehub.ui.component.pagingItems
import moe.yumeyuka.yumehub.ui.component.placeholders.LoadingCard
import moe.yumeyuka.yumehub.ui.component.placeholders.WorkspaceCommitPlaceholder
import moe.yumeyuka.yumehub.ui.component.rememberPagingSlots
import moe.yumeyuka.yumehub.ui.navigation.AppPage
import moe.yumeyuka.yumehub.ui.navigation.AppRoute
import moe.yumeyuka.yumehub.ui.navigation.LocalAppPageHost
import moe.yumeyuka.yumehub.ui.navigation.PageRefreshEffect
import org.koin.androidx.compose.koinViewModel
import org.koin.core.module.dsl.viewModel
import org.koin.core.parameter.parametersOf
import org.koin.dsl.module

data class PullRequestCommitsRoute(
    val owner: String,
    val name: String,
    val number: Int,
    val activityCommits: List<RepositoryActivityEntry>? = null,
) : AppRoute

@Composable
fun PullRequestCommitsPage(
    route: PullRequestCommitsRoute,
    account: String,
    onOpenCommit: (String) -> Unit,
) {
    val strings = LocalAppStrings.current
    val host = requireNotNull(LocalAppPageHost.current)
    val activityCommits = route.activityCommits
    // 时间线已携带这组提交的快照；不查询当前 PR 的完整提交列表。
    if (activityCommits != null) {
        AppPage(
            title = strings.WorkDetail.Commits,
            smallTitle = strings.WorkDetail.Commits,
            showTitle = false,
            itemSpacing = 12.dp,
        ) {
            if (activityCommits.isEmpty()) {
                item(key = "pr-commits-empty") {
                    EmptyState(
                        scene = EmptyScene.Inbox,
                        title = strings.Workspaces.NoCommitHistory,
                        modifier = Modifier.fillParentMaxHeight(),
                    )
                }
            }
            items(
                count = activityCommits.size,
                key = { activityCommits[it].id },
                contentType = { "pr-commit" },
            ) { index ->
                val entry = activityCommits[index]
                GlasmioGroupedList {
                    PullRequestCommitSummary(
                        entry,
                        onClick =
                            if (host.navigationEnabled && entry.id.isNotBlank()) {
                                { onOpenCommit(entry.id) }
                            } else null,
                    )
                }
            }
        }
        return
    }

    val viewModel: PullRequestCommitsViewModel =
        koinViewModel(
            key = "pr-commits:$account:$route",
            parameters = { parametersOf(route, account) },
        )
    val state by viewModel.state.collectAsStateWithLifecycle()
    // 首屏由 ViewModel init 发起；首次激活再强刷会作废刚创建的分页。
    PageRefreshEffect(
        viewModel,
        DataDomain.Work,
        refreshOnFirstActivation = false,
        onRefresh = viewModel::refresh,
    )
    val denied = state.error?.invalidatesCachedContent() == true
    val head = state.data?.head?.sha?.takeIf { it.isNotBlank() && !denied }
    val missingHead = head == null && state.data != null && !denied
    val contentKey = "pr-commits:$account:$route:$head"
    val source = remember(viewModel, head) { viewModel.commits(head) }
    val sync =
        remember(viewModel, head) {
            head?.let(viewModel::revalidation) ?: IdlePagingRevalidation
        }
    PagingContent(
        source,
        contentKey = contentKey,
        revalidation = sync,
        onRetryRevalidation = head?.let { { viewModel.retryRevalidation(it) } },
    ) { paging ->
        val pages = paging.items
        val slots =
            rememberPagingSlots(
                pages,
                contentKey,
                if (head == null) state.data == null && state.error == null
                else paging.initialLoading,
                contentReady = head != null,
                autoRefresh = false,
            ) {
                it.id
            }
        val loads = pages.loadState
        val pageError =
            slots.accessDeniedError
                ?: (loads.refresh as? LoadState.Error)?.error
                ?: (loads.append as? LoadState.Error)?.error
                ?: (loads.prepend as? LoadState.Error)?.error
        val revisionChanged = pageError is WorkDetailReviewChangedException
        val restart: () -> Unit = {
            viewModel.refresh()
            if (revisionChanged) pages.refresh() else slots.refresh()
        }
        val currentPage = host.isCurrent
        LaunchedEffect(viewModel, head, revisionChanged, currentPage) {
            if (currentPage && revisionChanged) viewModel.recoverRevision(head)
        }
        AppPage(
            title = strings.WorkDetail.Commits,
            smallTitle = strings.WorkDetail.Commits,
            showTitle = false,
            listState = paging.listState,
            itemSpacing = 12.dp,
        ) {
            if (head != null || (state.data == null && state.error == null))
                pagingItems(slots, contentType = "pr-commit") { entry ->
                    LoadingCard(
                        loading = entry == null,
                        placeholder = { WorkspaceCommitPlaceholder() },
                    ) {
                        if (entry != null) {
                            PullRequestCommitSummary(
                                entry,
                                onClick =
                                    if (!revisionChanged && head != null && entry.id.isNotBlank()) {
                                        {
                                            if (
                                                host.navigationEnabled &&
                                                    viewModel.canOpenCommit(head, entry.id)
                                            ) {
                                                onOpenCommit(entry.id)
                                            }
                                        }
                                    } else null,
                            )
                        }
                    }
                }
            if (!state.loading && (state.error != null || missingHead)) {
                item(key = "pr-commits-detail-error") {
                    if (head == null) {
                        ReadFailureState(
                            offline = state.error?.isEmptyStateNetworkFailure() == true,
                            message = strings.WorkDetail.LoadFailed,
                            retry = viewModel::refresh,
                            modifier = Modifier.fillParentMaxHeight(),
                        )
                    } else ReadFailureRow(strings.WorkDetail.LoadFailed, viewModel::refresh)
                }
            }
            if (head != null) {
                collaborationPagingStatus(
                    slots,
                    strings.WorkDetail.Commits,
                    emptyMessage = strings.Workspaces.NoCommitHistory,
                    onRetryPaging = restart.takeIf { revisionChanged },
                )
            }
        }
    }
}

@Composable
private fun PullRequestCommitSummary(entry: RepositoryActivityEntry, onClick: (() -> Unit)?) {
    val strings = LocalAppStrings.current
    CommitSummary(
        message = entry.title.ifBlank { strings.Activity.Unavailable },
        author = entry.login ?: strings.Workspaces.UnknownAuthor,
        avatarUrl = entry.avatarUrl,
        time = entry.timestamp?.let(::formatActivityTime),
        onClick = onClick,
    )
}

val pullRequestCommitsFeatureModule = module {
    viewModel { (route: PullRequestCommitsRoute, account: String) ->
        PullRequestCommitsViewModel(get(), route, account)
    }
}
