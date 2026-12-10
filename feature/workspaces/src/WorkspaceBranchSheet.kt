package moe.yumeyuka.yumehub.feature.workspaces

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.ui.component.ChoiceSheet

@Composable
internal fun WorkspaceBranchSheet(
    visible: Boolean,
    branches: WorkspaceBranches,
    selectedBranch: String?,
    onDismiss: () -> Unit,
    onSelect: (String) -> Unit,
) {
    val state by branches.uiState.collectAsStateWithLifecycle()
    val strings = LocalAppStrings.current.Workspaces
    ChoiceSheet(
        visible,
        strings.Branches,
        strings.BranchSearchPlaceholder,
        (state.branches as? WorkspacesLoad.Ready)?.value.orEmpty(),
        state.query,
        selectedBranch,
        state.branches is WorkspacesLoad.Loading,
        state.hasMore,
        (state.branches as? WorkspacesLoad.Error)?.message ?: state.loadMoreError,
        if (state.query.isEmpty()) strings.NoBranches else strings.NoMatchingBranches,
        onDismiss,
        branches::retry,
        branches::loadMore,
        branches::search,
        onSelect,
        label = { it.removePrefix("refs/heads/") },
    )
}
