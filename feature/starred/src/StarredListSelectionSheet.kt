package moe.yumeyuka.yumehub.feature.starred

import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import io.github.neoruaa.glasmio.ui.GlasmioGroupedList
import io.github.neoruaa.glasmio.ui.GlasmioListRow
import io.github.yumeyucca.lucide.CirclePlus
import io.github.yumeyucca.lucide.ListCheck
import io.github.yumeyucca.lucide.Lucide
import moe.yumeyuka.yumehub.data.repository.UserRepositoryList
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.ui.component.AppIcon
import moe.yumeyuka.yumehub.ui.component.EmptyScene
import moe.yumeyuka.yumehub.ui.component.EmptyState
import moe.yumeyuka.yumehub.ui.component.FilterChoiceRow
import moe.yumeyuka.yumehub.ui.component.ReadFailureState
import moe.yumeyuka.yumehub.ui.component.SearchSelectionSheet

@Composable
internal fun StarredListSelectionSheet(
    visible: Boolean,
    lists: List<UserRepositoryList>,
    selectedListId: String?,
    loading: Boolean,
    failed: Boolean,
    query: String,
    onQueryChange: (String) -> Unit,
    onDismiss: () -> Unit,
    onRetry: () -> Unit,
    onSelectList: (UserRepositoryList?) -> Unit,
    onCreateList: () -> Unit,
) {
    val strings = LocalAppStrings.current
    val profile = strings.Profile
    var draftId by remember(visible) { mutableStateOf(selectedListId) }
    val filteredLists =
        remember(lists, query) {
            val trimmed = query.trim()
            if (trimmed.isEmpty()) lists
            else
                lists.filter {
                    it.name.contains(trimmed, ignoreCase = true) ||
                        it.description.orEmpty().contains(trimmed, ignoreCase = true)
                }
        }
    SearchSelectionSheet(
        visible = visible,
        title = profile.Lists,
        placeholder = profile.SearchLists,
        queryKey = query,
        onQueryChange = onQueryChange,
        onDismiss = onDismiss,
        confirmEnabled =
            draftId == selectedListId || draftId == null || lists.any { it.id == draftId },
        onConfirm = {
            if (draftId != selectedListId) onSelectList(lists.find { it.id == draftId })
            onDismiss()
        },
    ) { finish ->
        item {
            GlasmioGroupedList {
                FilterChoiceRow(
                    title = profile.Starred,
                    checked = draftId == null,
                    leading = {
                        AppIcon(Lucide.ListCheck, contentDescription = null, size = 20.dp)
                    },
                    onClick = { draftId = null },
                )
                GlasmioListRow(
                    title = profile.NewList,
                    leading = {
                        AppIcon(Lucide.CirclePlus, contentDescription = null, size = 20.dp)
                    },
                    showDisclosure = false,
                    showTopSeparator = false,
                    onClick = { finish(onCreateList) },
                )
            }
        }
        when {
            lists.isEmpty() && loading ->
                item {
                    GlasmioGroupedList(modifier = Modifier.padding(top = 12.dp)) {
                        GlasmioListRow(
                            title = profile.LoadingLists,
                            showDisclosure = false,
                            showTopSeparator = false,
                        )
                    }
                }
            lists.isEmpty() && failed ->
                item {
                    ReadFailureState(
                        offline = false,
                        message = profile.ListLoadFailed,
                        retry = onRetry,
                        modifier = Modifier.fillParentMaxHeight(0.65f),
                    )
                }
            lists.isEmpty() ->
                item {
                    GlasmioGroupedList(modifier = Modifier.padding(top = 12.dp)) {
                        GlasmioListRow(
                            title = profile.EmptyLists,
                            showDisclosure = false,
                            showTopSeparator = false,
                        )
                    }
                }
            filteredLists.isEmpty() ->
                item {
                    GlasmioGroupedList(modifier = Modifier.padding(top = 12.dp)) {
                        GlasmioListRow(
                            title = profile.NoMatchingLists,
                            showDisclosure = false,
                            showTopSeparator = false,
                        )
                    }
                }
            else ->
                item {
                    GlasmioGroupedList(modifier = Modifier.padding(top = 12.dp)) {
                        filteredLists.forEachIndexed { index, list ->
                            FilterChoiceRow(
                                title = list.name,
                                checked = draftId == list.id,
                                showTopSeparator = index > 0,
                                onClick = { draftId = list.id },
                            )
                        }
                    }
                }
        }
    }
}
