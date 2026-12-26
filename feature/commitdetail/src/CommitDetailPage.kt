package moe.yumeyuka.yumehub.feature.commitdetail

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.paging.LoadState
import androidx.paging.compose.LazyPagingItems
import androidx.paging.compose.collectAsLazyPagingItems
import io.github.neoruaa.glasmio.core.GlasmioTheme
import io.github.neoruaa.glasmio.ui.*
import io.github.yumeyucca.lucide.AtSign
import io.github.yumeyucca.lucide.Copy
import io.github.yumeyucca.lucide.GitMerge
import io.github.yumeyucca.lucide.GitPullRequest
import io.github.yumeyucca.lucide.GitPullRequestClosed
import io.github.yumeyucca.lucide.GitPullRequestDraft
import io.github.yumeyucca.lucide.Lucide
import moe.yumeyuka.yumehub.data.cache.DataDomain
import moe.yumeyuka.yumehub.data.repository.*
import moe.yumeyuka.yumehub.locale.AppStrings
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.ui.component.*
import moe.yumeyuka.yumehub.ui.component.placeholders.LoadingCard
import moe.yumeyuka.yumehub.ui.component.placeholders.OrganizationRowPlaceholder
import moe.yumeyuka.yumehub.ui.component.placeholders.WorkspaceCommitPlaceholder
import moe.yumeyuka.yumehub.ui.component.skeleton.SkeletonSwap
import moe.yumeyuka.yumehub.ui.navigation.*
import moe.yumeyuka.yumehub.ui.platform.rememberCopyText
import moe.yumeyuka.yumehub.ui.platform.rememberPageLinkHandler
import moe.yumeyuka.yumehub.ui.theme.WorkColors
import moe.yumeyuka.yumehub.ui.theme.detailTitleStyle
import org.koin.androidx.compose.koinViewModel
import org.koin.core.module.dsl.viewModel
import org.koin.core.parameter.parametersOf
import org.koin.dsl.module

data class CommitDetailRoute(val owner: String, val name: String, val oid: String) : AppRoute

@Composable
fun CommitDetailPage(route: CommitDetailRoute, account: String) {
    val viewModel: CommitDetailViewModel =
        koinViewModel(
            key = "commit:$account:$route",
            parameters = { parametersOf(route, account) },
        )
    val state by viewModel.state.collectAsStateWithLifecycle()
    PageRefreshEffect(
        viewModel,
        DataDomain.Content,
        DataDomain.Work,
        refreshOnFirstActivation = false,
        onRefresh = viewModel::load,
    )
    val strings = LocalAppStrings.current
    val host = requireNotNull(LocalAppPageHost.current)
    val open = rememberPageLinkHandler()
    val copy = rememberCopyText()
    var section by rememberSaveable(account, route) { mutableStateOf(CommitSection.Files) }
    val revision = state.revision
    val expansions = rememberDiffExpansions(revision?.oid)
    val sectionKey = "commit:$account:$route:${section.name}"
    val listState =
        LocalAppPageState.current?.listState(sectionKey)
            ?: key(sectionKey) { rememberLazyListState() }
    val information = section == CommitSection.Details
    val files = if (!information) revision?.files?.collectRows { it.filename } else null
    val parents = if (information) revision?.parents?.collectRows { it.id } else null
    val pullRequests = if (information) revision?.pullRequests?.collectRows { it.id } else null
    val readyDetail = state.detail
    AppPage(
        // 标题来自提交正文：数据未到时走顶栏骨架，不再先闪一段短哈希再跳成两行标题。
        title = readyDetail?.title ?: if (state.failed) route.oid.take(7) else "",
        titleMaxLines = 2,
        titleLoading = readyDetail == null && !state.failed,
        titleStyle = detailTitleStyle(FontWeight.ExtraBold),
        smallTitle = (readyDetail?.oid ?: route.oid).take(7),
        listState = listState,
        itemSpacing = if (information) 12.dp else 8.dp,
        contentHeader = {
            val sectionItems =
                remember(strings) {
                    listOf(
                        CommitSection.Files to strings.WorkDetail.Changes,
                        CommitSection.Details to strings.Activity.Details,
                    )
                }
            GlasmioSegmentedControl(
                items = sectionItems,
                selected = section,
                onSelected = { if (host.navigationEnabled) section = it },
                modifier = Modifier.fillMaxWidth(),
            )
        },
    ) {
        if (state.failed) {
            item(key = "commit-detail-error") {
                if (revision == null) {
                    ReadFailureState(
                        offline = state.failure?.isEmptyStateNetworkFailure() == true,
                        message = strings.Activity.LoadFailed,
                        retry = viewModel::load,
                        modifier = Modifier.fillParentMaxHeight(),
                    )
                } else {
                    ReadFailureRow(strings.Activity.LoadFailed, viewModel::load)
                }
            }
            if (revision == null) return@AppPage
        }
        if (!information) {
            if (readyDetail != null || !state.failed) {
                readingItem(key = "commit-author") {
                    GlasmioGroupedList {
                        SkeletonSwap(
                            loading = readyDetail == null,
                            placeholder = { ThreadContentPlaceholder() },
                        ) {
                            val detail = readyDetail ?: return@SkeletonSwap
                            val committedTime =
                                remember(detail.committedDate) {
                                    formatActivityTime(detail.committedDate)
                                }
                            GlasmioListRow(
                                title = detail.author ?: strings.Workspaces.UnknownAuthor,
                                subtitle = committedTime,
                                leading = {
                                    UserAvatar(detail.avatarUrl, detail.author, size = 32.dp)
                                },
                                systemName = null,
                                showTopSeparator = false,
                            )
                            SelectionContainer {
                                Text(
                                    text = detail.message,
                                    modifier =
                                        Modifier.fillMaxWidth()
                                            .padding(horizontal = 16.dp, vertical = 12.dp),
                                    style = GlasmioTheme.textStyles.body,
                                    color = GlasmioTheme.colors.content,
                                )
                            }
                        }
                    }
                }
            }
            if (files != null) {
                pagingItems(files.slots, reading = true, contentType = "commit-file") { file ->
                    DiffFileCard(file, expansions, Modifier.fillMaxWidth())
                }
                commitPageStatus(files, strings, fullHeight = true)
            } else if (!state.failed) {
                readingItem(key = "commit-files-pending") { DiffFileCard(null, expansions) }
            }
        } else {
            item(key = "commit-information") {
                SkeletonSwap(
                    loading = readyDetail == null && !state.failed,
                    placeholder = {
                        ListSection(strings.Activity.Details) { OrganizationRowPlaceholder() }
                    },
                ) {
                    val detail = readyDetail ?: return@SkeletonSwap
                    ListSection(strings.Activity.Details) {
                        GlasmioListRow(
                            title = strings.WorkDetail.Author,
                            leading = {
                                AppIcon(
                                    Lucide.AtSign,
                                    contentDescription = null,
                                    tint = GlasmioTheme.colors.secondaryContent,
                                )
                            },
                            trailing = {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                                ) {
                                    UserAvatar(detail.avatarUrl, detail.author, size = 24.dp)
                                    Text(
                                        text = detail.author ?: strings.Workspaces.UnknownAuthor,
                                        style = GlasmioTheme.textStyles.body,
                                        color = GlasmioTheme.colors.secondaryContent,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                }
                            },
                            systemName = null,
                            showTopSeparator = false,
                        )
                        GlasmioListRow(
                            title = strings.Activity.CommitHash,
                            detail = detail.oid.take(7),
                            leading = {
                                AppIcon(
                                    Lucide.Copy,
                                    contentDescription = strings.Activity.CopyHash,
                                    tint = GlasmioTheme.colors.secondaryContent,
                                )
                            },
                            showDisclosure = false,
                            systemName = null,
                            enabled = host.navigationEnabled,
                            onClick = { copy(strings.Activity.CommitHash, detail.oid) },
                        )
                    }
                }
            }
            commitLinks(
                "parents",
                strings.Activity.Parents,
                parents,
                !state.failed,
                strings,
                host.navigationEnabled,
                open = open,
            )
            commitLinks(
                "pull-requests",
                strings.Activity.Related,
                pullRequests,
                !state.failed,
                strings,
                host.navigationEnabled,
                open = open,
            )
        }
    }
}

private fun LazyListScope.commitLinks(
    key: String,
    title: String,
    rows: CommitRows<RepositoryActivityEntry>?,
    waitingForRevision: Boolean,
    strings: AppStrings,
    enabled: Boolean,
    open: (String) -> Unit,
) {
    item(key = "$key-heading") { SectionHeader(title) }
    if (rows == null) {
        if (waitingForRevision)
            item(key = "$key-pending") {
                LoadingCard(
                    loading = true,
                    placeholder = {
                        if (key == "parents") WorkspaceCommitPlaceholder()
                        else OrganizationRowPlaceholder()
                    },
                ) {}
            }
        return
    }
    pagingItems(rows.slots, contentType = "commit-$key") { entry ->
        LoadingCard(
            loading = entry == null,
            placeholder = {
                if (key == "parents") WorkspaceCommitPlaceholder() else OrganizationRowPlaceholder()
            },
        ) {
            if (entry != null) {
                val value = entry
                if (key == "parents") {
                    val parentTime =
                        remember(value.timestamp) { value.timestamp?.let(::formatActivityTime) }
                    CommitSummary(
                        message = value.title,
                        author = value.login ?: strings.Workspaces.UnknownAuthor,
                        avatarUrl = value.avatarUrl,
                        time = parentTime,
                        onClick = value.url?.takeIf { enabled }?.let { url -> { open(url) } },
                    )
                } else {
                    GlasmioListRow(
                        title = value.subtitle ?: value.title,
                        leading = {
                            AppIcon(
                                GithubBrandIcon,
                                contentDescription = null,
                                tint = GlasmioTheme.colors.secondaryContent,
                            )
                        },
                        trailing = {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                Text(
                                    text = "#${value.number}",
                                    style = GlasmioTheme.textStyles.body,
                                    color = GlasmioTheme.colors.secondaryContent,
                                    maxLines = 1,
                                )
                                val statusIcon =
                                    when (value.state) {
                                        "MERGED" -> Lucide.GitMerge
                                        "CLOSED" -> Lucide.GitPullRequestClosed
                                        "DRAFT" -> Lucide.GitPullRequestDraft
                                        else -> Lucide.GitPullRequest
                                    }
                                val statusColor =
                                    when (value.state) {
                                        "MERGED" -> WorkColors.merged
                                        "CLOSED" -> WorkColors.closed
                                        "DRAFT" -> WorkColors.draft
                                        else -> WorkColors.open
                                    }
                                val statusDescription =
                                    when (value.state) {
                                        "MERGED" -> strings.Explore.Merged
                                        "CLOSED" -> strings.Explore.Closed
                                        "DRAFT" -> strings.Explore.Draft
                                        else -> strings.Explore.Open
                                    }
                                AppIcon(
                                    statusIcon,
                                    contentDescription = statusDescription,
                                    tint = statusColor,
                                    size = 18.dp,
                                )
                            }
                        },
                        systemName = null,
                        enabled = enabled,
                        showTopSeparator = false,
                        onClick = value.url?.let { url -> { open(url) } },
                    )
                }
            }
        }
    }
    commitPageStatus(rows, strings)
}

private enum class CommitSection {
    Files,
    Details,
}

private class CommitRows<T : Any>(
    val source: CommitSource<T>,
    val pages: LazyPagingItems<T>,
    val slots: PagingSlots<T>,
    val sync: RevalidationState,
)

@Composable
private fun <T : Any> CommitSource<T>.collectRows(id: (T) -> String): CommitRows<T> {
    val items = pages.collectAsLazyPagingItems()
    val sync by revalidation.collectAsStateWithLifecycle()
    val slots =
        rememberPagingSlots(
            items,
            key,
            autoRefresh = false,
            accessDenied =
                (sync as? RevalidationState.Failed)?.error?.invalidatesCachedContent() == true,
            revalidationFlow = revalidation,
            itemKey = id,
        )
    return remember(this, items, slots, sync) { CommitRows(this, items, slots, sync) }
}

private fun LazyListScope.commitPageStatus(
    rows: CommitRows<*>,
    strings: AppStrings,
    fullHeight: Boolean = false,
) {
    val loads = rows.pages.loadState
    val validationError = (rows.sync as? RevalidationState.Failed)?.error
    val coldFailure =
        rows.slots.accessDeniedError
            ?: (loads.refresh as? LoadState.Error)?.error
            ?: validationError?.takeIf { it.invalidatesCachedContent() }
    if (coldFailure != null && rows.slots.snapshot.isEmpty()) {
        val retry =
            when {
                coldFailure === validationError -> rows.source.retryRevalidation
                rows.slots.accessDeniedError != null -> rows.slots::refresh
                else -> rows.pages::retry
            }
        item(key = "${rows.source.key}:empty-error") {
            if (fullHeight) {
                ReadFailureState(
                    offline = coldFailure.isEmptyStateNetworkFailure(),
                    message = strings.Activity.LoadFailed,
                    retry = retry,
                    modifier = Modifier.fillParentMaxHeight(0.65f),
                )
            } else {
                ReadFailureRow(strings.Activity.LoadFailed, retry)
            }
        }
    } else {
        pagingRetryFooter(
            rows.slots,
            key = "${rows.source.key}:error",
            revalidation = rows.sync,
            onRetryRevalidation = rows.source.retryRevalidation,
        )
    }
}

val commitDetailFeatureModule = module {
    viewModel { (route: CommitDetailRoute, account: String) ->
        CommitDetailViewModel(get(), route, account)
    }
}
