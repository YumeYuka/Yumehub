package moe.yumeyuka.yumehub.feature.repository

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import io.github.neoruaa.glasmio.ui.GlasmioGroupedList
import io.github.neoruaa.glasmio.ui.GlasmioIconButton
import io.github.neoruaa.glasmio.ui.GlasmioListRow
import io.github.neoruaa.glasmio.ui.GlasmioTextField
import io.github.neoruaa.glasmio.ui.GlasmioTopBar
import io.github.yumeyucca.lucide.GitBranch
import io.github.yumeyucca.lucide.Lucide
import io.github.yumeyucca.lucide.X
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.locale.RepositoryStrings
import moe.yumeyuka.yumehub.ui.component.AppBottomSheet
import moe.yumeyuka.yumehub.ui.component.AppIcon
import moe.yumeyuka.yumehub.ui.component.EmptyScene
import moe.yumeyuka.yumehub.ui.component.EmptyState
import moe.yumeyuka.yumehub.ui.component.ReadFailureState
import moe.yumeyuka.yumehub.ui.component.SelectionList
import moe.yumeyuka.yumehub.ui.component.placeholders.LoadingContent
import moe.yumeyuka.yumehub.ui.component.placeholders.TitleRowPlaceholder

internal fun repositoryRefLabel(ref: String, strings: RepositoryStrings): String =
    when {
        ref.startsWith("refs/heads/") -> strings.BranchLabel(ref.removePrefix("refs/heads/"))
        ref.startsWith("refs/tags/") -> strings.TagLabel(ref.removePrefix("refs/tags/"))
        else -> ref
    }

@Composable
internal fun RepositoryRefSelector(
    refs: RepositoryLoad<List<String>>,
    selected: String,
    enabled: Boolean,
    onSelected: (String) -> Unit,
    onRetry: () -> Unit,
) {
    RepositoryRefField(
        label = LocalAppStrings.current.Repository.Refs,
        value = selected,
        refs = refs,
        enabled = enabled,
        onUpdate = onSelected,
        onLoadRefs = onRetry,
    )
}

@Composable
private fun RepositoryRefField(
    label: String,
    value: String,
    refs: RepositoryLoad<List<String>>,
    enabled: Boolean,
    onUpdate: (String) -> Unit,
    onLoadRefs: () -> Unit,
) {
    val strings = LocalAppStrings.current.Repository
    val common = LocalAppStrings.current.Common
    var choosing by remember { mutableStateOf(false) }
    var query by remember { mutableStateOf("") }
    val choices =
        remember(refs, query, choosing) {
            if (!choosing) emptyList()
            else {
                val trimmed = query.trim()
                val all = (refs as? RepositoryLoad.Ready)?.value.orEmpty()
                if (trimmed.isEmpty()) all
                else all.filter { it.contains(trimmed, ignoreCase = true) }
            }
        }
    val refreshError = (refs as? RepositoryLoad.Ready)?.refreshError
    GlasmioListRow(
        title = label,
        subtitle =
            value.takeIf(String::isNotBlank)?.let { repositoryRefLabel(it, strings) }
                ?: strings.ChooseRef,
        systemName = null,
        leading = { AppIcon(Lucide.GitBranch, contentDescription = null, size = 20.dp) },
        onClick =
            if (enabled)
                ({
                    query = ""
                    onLoadRefs()
                    choosing = true
                })
            else null,
    )
    AppBottomSheet(
        visible = choosing && enabled,
        onDismissRequest = { choosing = false },
        title = label,
        topBar = {
            GlasmioTopBar(
                title = label,
                actions = {
                    GlasmioIconButton(onClick = { choosing = false }) {
                        AppIcon(Lucide.X, contentDescription = common.Close)
                    }
                },
            )
        },
        fitContent = true,
    ) {
        Column(
            Modifier.fillMaxWidth().padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            GlasmioTextField(
                value = query,
                onValueChange = { query = it },
                placeholder = strings.RefFilterPlaceholder,
                modifier = Modifier.fillMaxWidth(),
            )
            LoadingContent(
                loading = refs is RepositoryLoad.Loading,
                placeholder = { GlasmioGroupedList { repeat(3) { TitleRowPlaceholder(it > 0) } } },
            ) {
                when {
                    refs is RepositoryLoad.Error ->
                        ReadFailureState(
                            offline = false,
                            message = refs.message,
                            retry = onLoadRefs,
                            modifier = Modifier.fillMaxWidth(),
                        )
                    refs is RepositoryLoad.Ready && choices.isEmpty() ->
                        EmptyState(
                            scene = if (query.isBlank()) EmptyScene.Inbox else EmptyScene.Search,
                            title =
                                if (query.isBlank()) strings.RefsEmpty else strings.NoMatchingRefs,
                            modifier = Modifier.fillMaxWidth(),
                        )
                    refs is RepositoryLoad.Ready ->
                        SelectionList(
                            values = choices,
                            selectedValue = value,
                            label = { repositoryRefLabel(it, strings) },
                            onSelected = {
                                onUpdate(it)
                                choosing = false
                            },
                            modifier = Modifier.fillMaxWidth().heightIn(max = 320.dp),
                        )
                    else -> Unit
                }
            }
            if (choices.isNotEmpty() && refreshError != null)
                GlasmioGroupedList { RepositoryRetryRow(refreshError, onLoadRefs) }
        }
    }
}
