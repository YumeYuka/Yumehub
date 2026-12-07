package moe.yumeyuka.yumehub.feature.workdetail

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.text.selection.DisableSelection
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import io.github.neoruaa.glasmio.core.GlasmioTheme
import io.github.neoruaa.glasmio.ui.GlasmioListRow
import moe.yumeyuka.yumehub.core.model.CollaborationKind
import moe.yumeyuka.yumehub.data.repository.RepositoryActivityEntry
import moe.yumeyuka.yumehub.data.repository.ThreadWindowState
import moe.yumeyuka.yumehub.data.repository.WorkTimelineEntry
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.ui.component.EmptyScene
import moe.yumeyuka.yumehub.ui.component.EmptyState
import moe.yumeyuka.yumehub.ui.component.ListSection
import moe.yumeyuka.yumehub.ui.component.MarkdownBody
import moe.yumeyuka.yumehub.ui.component.MutationRecoveryRow
import moe.yumeyuka.yumehub.ui.component.OfflineEmptyState
import moe.yumeyuka.yumehub.ui.component.ReadingGroup
import moe.yumeyuka.yumehub.ui.component.SectionHeader
import moe.yumeyuka.yumehub.ui.component.ThreadContentPlaceholder
import moe.yumeyuka.yumehub.ui.component.isEmptyStateNetworkFailure
import moe.yumeyuka.yumehub.ui.component.placeholders.LoadingContent
import moe.yumeyuka.yumehub.ui.component.threadGroupedItems
import moe.yumeyuka.yumehub.ui.navigation.LocalAppPageHost
import moe.yumeyuka.yumehub.ui.navigation.readingItem

internal fun LazyListScope.CollaborationDetailScreen(
    state: CollaborationDetailUiState,
    timeline: ThreadWindowState<WorkTimelineEntry>,
    activityGroups: List<List<WorkTimelineEntry>>,
    viewModel: CollaborationDetailViewModel,
    onOpenFiles: () -> Unit,
    onOpenCommits: () -> Unit,
    onOpenCommitGroup: (List<RepositoryActivityEntry>) -> Unit,
    onOpenCommit: (String) -> Unit,
    onStatus: (WorkStatusPanel) -> Unit,
) {
    val entry = state.item
    if (entry == null && state.error != null) {
        item(key = "work-detail-error") {
            if (state.coldFailure?.isEmptyStateNetworkFailure() == true) {
                OfflineEmptyState(Modifier.fillParentMaxHeight())
            } else {
                EmptyState(
                    scene = EmptyScene.Inbox,
                    title = state.error,
                    modifier = Modifier.fillParentMaxHeight(),
                )
            }
        }
        return
    }
    if (state.submitting)
        item(key = "collaboration-submission-progress") {
            GlasmioListRow(title = LocalAppStrings.current.Common.MutationPending)
        }
    if (state.uncertainOperations.isNotEmpty()) {
        item(key = "collaboration-submission-recovery") {
            val strings = LocalAppStrings.current
            ListSection(strings.WorkDetail.RecoveryTitle) {
                GlasmioListRow(
                    title = strings.WorkDetail.SubmissionUncertain,
                    subtitle = strings.WorkDetail.RecoveryMessage,
                    systemName = null,
                )
                GlasmioListRow(
                    title = strings.Common.MutationReconcile,
                    systemName = null,
                    onClick = viewModel::refresh,
                )
                state.uncertainOperations.forEach { op ->
                    MutationRecoveryRow(
                        op.operationId,
                        viewModel.operationLabel(op),
                        viewModel::acknowledgeOperation,
                    )
                }
            }
        }
    }

    readingItem(key = "collaboration-detail-description") {
        ReadingGroup(
            documentKey =
                entry?.bodyHtml?.takeIf(String::isNotBlank)
                    ?: entry?.body?.takeIf(String::isNotBlank),
        ) {
            LoadingContent(
                loading = entry == null,
                placeholder = { ThreadContentPlaceholder() },
            ) {
                if (entry != null) WorkDescriptionContent(entry, state, viewModel)
            }
        }
    }
    if (viewModel.kind == CollaborationKind.PullRequest) {
        item(key = "collaboration-discussion-summary") {
            val host = requireNotNull(LocalAppPageHost.current)
            WorkDiscussionSummary(
                item = entry,
                enabled = host.navigationEnabled,
                onStatus = onStatus,
                onOpenFiles = { if (host.navigationEnabled) onOpenFiles() },
                onOpenCommits = { if (host.navigationEnabled) onOpenCommits() },
            )
        }
    }
    item(key = "collaboration-activity-heading") {
        SectionHeader(LocalAppStrings.current.WorkDetail.Activity)
    }
    threadGroupedItems(
        state = timeline,
        groups = activityGroups,
        key = { it.first().key },
        load = { viewModel.timeline.load(it) },
        placeholder = { WorkTimelinePlaceholder() },
    ) { group ->
        val host = requireNotNull(LocalAppPageHost.current)
        WorkActivityCard(
            group,
            state,
            viewModel,
            onOpenCommitGroup = onOpenCommitGroup,
            onOpenCommit = { oid ->
                if (host.navigationEnabled) onOpenCommit(oid)
            },
        )
    }
}

@Composable
internal fun CollaborationText(
    body: String?,
    empty: String,
    pageUrl: String?,
    html: String? = null,
    nodeId: String? = null,
    inCommentCard: Boolean = false,
) {
    val theme = GlasmioTheme
    val modifier =
        Modifier.fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = if (inCommentCard) 6.dp else 10.dp)
    if (body.isNullOrBlank() && html.isNullOrBlank()) {
        DisableSelection {
            Text(
                text = empty,
                modifier = modifier,
                style = theme.textStyles.body,
                color = theme.colors.content,
            )
        }
    } else {
        MarkdownBody(
            body.orEmpty(),
            modifier,
            pageUrl = pageUrl,
            html = html,
            nodeId = nodeId,
            // 无节点的正文按原文走官方 POST，避免把评论 URL 解析成工作项正文。
            preview = nodeId == null && html == null,
            transparentBackground = inCommentCard,
        )
    }
}
