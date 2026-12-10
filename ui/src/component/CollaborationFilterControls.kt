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
        val normalizedQuery = query.trim()
        fun matches(text: String): Boolean =
            normalizedQuery.isEmpty() || text.contains(normalizedQuery, ignoreCase = true)

        fun group(key: String, title: String, choices: List<WorkListFilterChoice>) {
            if (choices.isEmpty()) return
            item(key = key, contentType = "filter_section") {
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

        val stateChoices = WorkListIssueTabs.mapNotNull { state ->
            val label = stateLabel(state, strings)
            if (!matches(label)) null
            else
                WorkListFilterChoice(label, draft.state == state) {
                    draft = draft.copy(state = state)
                }
        }
        val scopeChoices = scopes.mapNotNull { scope ->
            val label = scopeLabel(scope, strings)
            if (!matches(label)) null
            else
                WorkListFilterChoice(label, draft.scope == scope) {
                    draft =
                        draft.copy(
                            scope = scope,
                            unassignedOnly =
                                draft.unassignedOnly &&
                                    scope != CollaborationScopeFilter.AssignedToMe,
                        )
                }
        }
        val reviewChoices =
            if (kind == CollaborationKind.PullRequest) {
                CollaborationReviewFilter.entries.mapNotNull { review ->
                    val label = reviewLabel(review, strings)
                    if (!matches(label)) null
                    else
                        WorkListFilterChoice(label, draft.review == review) {
                            draft = draft.copy(review = review)
                        }
                }
            } else emptyList()
        val detailChoices =
            if (kind == null) {
                if (matches(strings.Unanswered)) {
                    listOf(
                        WorkListFilterChoice(strings.Unanswered, draft.unansweredOnly) {
                            draft = draft.copy(unansweredOnly = !draft.unansweredOnly)
                        },
                    )
                } else emptyList()
            } else {
                buildList {
                    if (kind == CollaborationKind.PullRequest && matches(strings.DraftOnly)) {
                        add(
                            WorkListFilterChoice(strings.DraftOnly, draft.draftOnly) {
                                draft = draft.copy(draftOnly = !draft.draftOnly)
                            },
                        )
                    }
                    if (matches(strings.NoLabels)) {
                        add(
                            WorkListFilterChoice(strings.NoLabels, draft.unlabeledOnly) {
                                draft =
                                    draft.copy(label = null, unlabeledOnly = !draft.unlabeledOnly)
                            },
                        )
                    }
                    if (matches(strings.NoAssignee)) {
                        add(
                            WorkListFilterChoice(strings.NoAssignee, draft.unassignedOnly) {
                                val scope =
                                    if (draft.scope == CollaborationScopeFilter.AssignedToMe) {
                                        CollaborationScopeFilter.All
                                    } else {
                                        draft.scope
                                    }
                                draft =
                                    draft.copy(
                                        scope = scope,
                                        unassignedOnly = !draft.unassignedOnly,
                                    )
                            },
                        )
                    }
                }
            }
        group("state", strings.State, stateChoices)
        group("scope", strings.Scope, scopeChoices)
        group("review", strings.ReviewStatus, reviewChoices)
        group("detail", strings.Filter, detailChoices)
        if (labels.isNotEmpty()) {
            val labelChoices = buildList {
                if (matches(strings.All)) {
                    add(
                        WorkListFilterChoice(
                            strings.All,
                            draft.label == null && !draft.unlabeledOnly,
                        ) {
                            draft = draft.copy(label = null, unlabeledOnly = false)
                        },
                    )
                }
                for (label in labels) {
                    val name = label.name
                    if (matches(name)) {
                        add(
                            WorkListFilterChoice(
                                name,
                                draft.label == name && !draft.unlabeledOnly,
                            ) {
                                draft = draft.copy(label = name, unlabeledOnly = false)
                            },
                        )
                    }
                }
            }
            group("labels", strings.Labels, labelChoices)
        }
        if (milestones.isNotEmpty()) {
            val milestoneChoices = buildList {
                if (matches(strings.All)) {
                    add(
                        WorkListFilterChoice(strings.All, draft.milestone == null) {
                            draft = draft.copy(milestone = null)
                        },
                    )
                }
                for (milestone in milestones) {
                    if (matches(milestone)) {
                        add(
                            WorkListFilterChoice(milestone, draft.milestone == milestone) {
                                draft = draft.copy(milestone = milestone)
                            },
                        )
                    }
                }
            }
            group("milestone", strings.Milestone, milestoneChoices)
        }
        if (issueTypes.isNotEmpty()) {
            val issueTypeChoices = buildList {
                if (matches(strings.All)) {
                    add(
                        WorkListFilterChoice(strings.All, draft.issueType == null) {
                            draft = draft.copy(issueType = null)
                        },
                    )
                }
                for (type in issueTypes) {
                    val name = type.name
                    if (matches(name)) {
                        add(
                            WorkListFilterChoice(name, draft.issueType == name) {
                                draft = draft.copy(issueType = name)
                            },
                        )
                    }
                }
            }
            group("issue_type", strings.IssueType, issueTypeChoices)
        }
        if (discussionCategories.isNotEmpty()) {
            val categoryChoices = buildList {
                if (matches(strings.All)) {
                    add(
                        WorkListFilterChoice(strings.All, draft.category == null) {
                            draft = draft.copy(category = null)
                        },
                    )
                }
                for (category in discussionCategories) {
                    if (matches(category)) {
                        add(
                            WorkListFilterChoice(category, draft.category == category) {
                                draft = draft.copy(category = category)
                            },
                        )
                    }
                }
            }
            group("category", strings.Category, categoryChoices)
        }
        val sortChoices =
            CollaborationSortOrder.entries.mapNotNull { sort ->
                val label = sortLabel(sort, strings)
                if (!matches(label)) null
                else
                    WorkListFilterChoice(label, draft.sort == sort) {
                        draft = draft.copy(sort = sort)
                    }
            }
        group("sort", strings.Sort, sortChoices)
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
