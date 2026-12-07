package moe.yumeyuka.yumehub.ui.component

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import io.github.yumeyucca.lucide.ListFilter
import io.github.yumeyucca.lucide.Lucide
import io.github.yumeyucca.lucide.Search
import moe.yumeyuka.yumehub.core.model.CollaborationKind
import moe.yumeyuka.yumehub.core.model.CollaborationListFilter
import moe.yumeyuka.yumehub.core.model.CollaborationReviewFilter
import moe.yumeyuka.yumehub.core.model.CollaborationScopeFilter
import moe.yumeyuka.yumehub.core.model.CollaborationSortOrder
import moe.yumeyuka.yumehub.core.model.CollaborationStateFilter
import moe.yumeyuka.yumehub.data.api.dto.CollaborationLabelDto
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.locale.WorkListStrings

private val WorkListIssueTabs =
    listOf(
        CollaborationStateFilter.All,
        CollaborationStateFilter.Open,
        CollaborationStateFilter.Closed,
    )

@Composable
internal fun WorkListActions(
    enabled: Boolean,
    onSearch: () -> Unit,
    onShowFilterSheet: () -> Unit,
) {
    val common = LocalAppStrings.current.Common
    val strings = LocalAppStrings.current.WorkList
    ToolbarActions(
        toolbarIcon(
            Lucide.Search,
            common.Search,
            enabled = enabled,
            key = "search",
            onClick = onSearch,
        ),
        toolbarIcon(
            Lucide.ListFilter,
            strings.SortAndFilter,
            enabled = enabled,
            key = "filter",
            onClick = onShowFilterSheet,
        ),
    )
}

private data class WorkListFilterChoice(
    val title: String,
    val selected: Boolean,
    val onClick: () -> Unit,
)

@Composable
internal fun WorkListFilterSheet(
    visible: Boolean,
    kind: CollaborationKind?,
    filter: CollaborationListFilter,
    scopes: List<CollaborationScopeFilter>,
    labels: List<CollaborationLabelDto>,
    milestones: List<String>,
    issueTypes: List<CollaborationLabelDto>,
    discussionCategories: List<String>,
    enabled: Boolean,
    onDismiss: () -> Unit,
    onApply: (CollaborationListFilter) -> Unit,
) {
    val strings = LocalAppStrings.current.WorkList
    val common = LocalAppStrings.current.Common
    var query by remember(visible) { mutableStateOf("") }
    var draft by remember(visible) { mutableStateOf(filter) }
    val normalizedQuery = query.trim()
    val matches: (String) -> Boolean = {
        normalizedQuery.isEmpty() || it.contains(normalizedQuery, ignoreCase = true)
    }
    val stateChoices =
        WorkListIssueTabs.filter { matches(stateLabel(it, strings)) }
            .map { state ->
                WorkListFilterChoice(stateLabel(state, strings), draft.state == state) {
                    draft = draft.copy(state = state)
                }
            }
    val reviewChoices =
        if (kind == CollaborationKind.PullRequest) {
            CollaborationReviewFilter.entries
                .map { review ->
                    WorkListFilterChoice(reviewLabel(review, strings), draft.review == review) {
                        draft = draft.copy(review = review)
                    }
                }
                .filter { matches(it.title) }
        } else emptyList()
    val scopeChoices =
        scopes
            .filter { matches(scopeLabel(it, strings)) }
            .map { scope ->
                WorkListFilterChoice(scopeLabel(scope, strings), draft.scope == scope) {
                    draft =
                        draft.copy(
                            scope = scope,
                            unassignedOnly =
                                draft.unassignedOnly &&
                                    scope != CollaborationScopeFilter.AssignedToMe,
                        )
                }
            }
    val detailChoices =
        if (kind == null) {
            listOf(
                    WorkListFilterChoice(strings.Unanswered, draft.unansweredOnly) {
                        draft = draft.copy(unansweredOnly = !draft.unansweredOnly)
                    },
                )
                .filter { matches(it.title) }
        } else
            listOfNotNull(
                    if (kind == CollaborationKind.PullRequest) {
                        WorkListFilterChoice(strings.DraftOnly, draft.draftOnly) {
                            draft = draft.copy(draftOnly = !draft.draftOnly)
                        }
                    } else null,
                    WorkListFilterChoice(strings.NoLabels, draft.unlabeledOnly) {
                        draft = draft.copy(label = null, unlabeledOnly = !draft.unlabeledOnly)
                    },
                    WorkListFilterChoice(strings.NoAssignee, draft.unassignedOnly) {
                        val scope =
                            if (draft.scope == CollaborationScopeFilter.AssignedToMe) {
                                CollaborationScopeFilter.All
                            } else {
                                draft.scope
                            }
                        draft = draft.copy(scope = scope, unassignedOnly = !draft.unassignedOnly)
                    },
                )
                .filter { matches(it.title) }
    val sortChoices =
        CollaborationSortOrder.entries
            .filter { matches(sortLabel(it, strings)) }
            .map { sort ->
                WorkListFilterChoice(sortLabel(sort, strings), draft.sort == sort) {
                    draft = draft.copy(sort = sort)
                }
            }
    val labelChoices =
        (listOf(null) + labels.map { it.name })
            .filter { matches(it ?: strings.All) }
            .map { label ->
                WorkListFilterChoice(
                    label ?: strings.All,
                    draft.label == label && !draft.unlabeledOnly,
                ) {
                    draft = draft.copy(label = label, unlabeledOnly = false)
                }
            }
    val milestoneChoices =
        (listOf(null) + milestones)
            .filter { matches(it ?: strings.All) }
            .map { milestone ->
                WorkListFilterChoice(
                    milestone ?: strings.All,
                    draft.milestone == milestone,
                ) {
                    draft = draft.copy(milestone = milestone)
                }
            }
    val issueTypeChoices =
        (listOf(null) + issueTypes.map { it.name })
            .filter { matches(it ?: strings.All) }
            .map { type ->
                WorkListFilterChoice(type ?: strings.All, draft.issueType == type) {
                    draft = draft.copy(issueType = type)
                }
            }
    SearchSelectionSheet(
        visible = visible,
        title = strings.SortAndFilter,
        placeholder = common.Search,
        queryKey = query,
        onQueryChange = { query = it },
        onDismiss = onDismiss,
        onConfirm = { onApply(draft) },
        enabled = enabled,
    ) { _ ->
        fun group(title: String, choices: List<WorkListFilterChoice>) {
            if (choices.isEmpty()) return
            item {
                ListSection(title) {
                    choices.forEach { choice ->
                        FilterChoiceRow(
                            choice.title,
                            choice.selected,
                            enabled = enabled,
                            onClick = choice.onClick,
                        )
                    }
                }
            }
        }
        group(strings.State, stateChoices)
        group(strings.Scope, scopeChoices)
        group(strings.ReviewStatus, reviewChoices)
        group(strings.Filter, detailChoices)
        if (labels.isNotEmpty()) group(strings.Labels, labelChoices)
        if (milestones.isNotEmpty()) group(strings.Milestone, milestoneChoices)
        if (issueTypes.isNotEmpty()) group(strings.IssueType, issueTypeChoices)
        if (discussionCategories.isNotEmpty()) {
            group(
                strings.Category,
                (listOf(null) + discussionCategories)
                    .map { category ->
                        WorkListFilterChoice(category ?: strings.All, draft.category == category) {
                            draft = draft.copy(category = category)
                        }
                    }
                    .filter { matches(it.title) },
            )
        }
        group(strings.Sort, sortChoices)
    }
}

private fun stateLabel(state: CollaborationStateFilter, strings: WorkListStrings) =
    when (state) {
        CollaborationStateFilter.Open -> strings.Open
        CollaborationStateFilter.Closed -> strings.Closed
        CollaborationStateFilter.All -> strings.All
    }

private fun scopeLabel(scope: CollaborationScopeFilter, strings: WorkListStrings) =
    when (scope) {
        CollaborationScopeFilter.All -> strings.All
        CollaborationScopeFilter.CreatedByMe -> strings.CreatedByMe
        CollaborationScopeFilter.AssignedToMe -> strings.AssignedToMe
        CollaborationScopeFilter.ReviewRequested -> strings.ReviewRequested
        CollaborationScopeFilter.Commented -> strings.Commented
        CollaborationScopeFilter.Mentioned -> strings.Mentioned
        CollaborationScopeFilter.Involved -> strings.Involved
    }

private fun sortLabel(sort: CollaborationSortOrder, strings: WorkListStrings) =
    when (sort) {
        CollaborationSortOrder.Updated -> strings.Updated
        CollaborationSortOrder.Created -> strings.Created
        CollaborationSortOrder.Comments -> strings.Comments
    }

private fun reviewLabel(review: CollaborationReviewFilter, strings: WorkListStrings) =
    when (review) {
        CollaborationReviewFilter.Any -> strings.All
        CollaborationReviewFilter.NoReviews -> strings.NoReviews
        CollaborationReviewFilter.Required -> strings.ReviewRequired
        CollaborationReviewFilter.Approved -> strings.Approved
        CollaborationReviewFilter.ChangesRequested -> strings.ChangesRequested
        CollaborationReviewFilter.ReviewedByMe -> strings.ReviewedByMe
        CollaborationReviewFilter.NotReviewedByMe -> strings.NotReviewedByMe
        CollaborationReviewFilter.AwaitingMyTeamReview -> strings.AwaitingMyTeamReview
        CollaborationReviewFilter.AwaitingMyReview -> strings.AwaitingMyReview
    }
