package moe.yumeyuka.yumehub.feature.workspaces

import android.widget.Toast
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.neoruaa.glasmio.core.GlasmioTheme
import io.github.neoruaa.glasmio.ui.GlasmioGroupedList
import io.github.neoruaa.glasmio.ui.GlasmioListRow
import io.github.yumeyucca.lucide.ExternalLink
import io.github.yumeyucca.lucide.File
import io.github.yumeyucca.lucide.Folder
import io.github.yumeyucca.lucide.FolderGit
import io.github.yumeyucca.lucide.FolderGit2
import io.github.yumeyucca.lucide.Lucide
import io.github.yumeyucca.lucide.Plus
import java.time.Duration
import java.time.Instant
import moe.yumeyuka.yumehub.core.model.GithubWebOrigin
import moe.yumeyuka.yumehub.data.cache.DataDomain
import moe.yumeyuka.yumehub.data.repository.WorkspaceCommit
import moe.yumeyuka.yumehub.data.repository.WorkspaceEntry
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.locale.WorkspacesStrings
import moe.yumeyuka.yumehub.ui.component.AppIcon
import moe.yumeyuka.yumehub.ui.component.CommitSummary
import moe.yumeyuka.yumehub.ui.component.ReadFailureState
import moe.yumeyuka.yumehub.ui.component.ToolbarActions
import moe.yumeyuka.yumehub.ui.component.placeholders.CardSizeSpec
import moe.yumeyuka.yumehub.ui.component.placeholders.PlaceholderTokens
import moe.yumeyuka.yumehub.ui.component.placeholders.WorkspaceCommitPlaceholder
import moe.yumeyuka.yumehub.ui.component.placeholders.WorkspacePlaceholderRow
import moe.yumeyuka.yumehub.ui.component.skeleton.SkeletonSwap
import moe.yumeyuka.yumehub.ui.component.toolbarIcon
import moe.yumeyuka.yumehub.ui.navigation.AppBackHandler
import moe.yumeyuka.yumehub.ui.navigation.AppPage
import moe.yumeyuka.yumehub.ui.navigation.EditorSession
import moe.yumeyuka.yumehub.ui.navigation.LocalAppPageHost
import moe.yumeyuka.yumehub.ui.navigation.LocalAppPageState
import moe.yumeyuka.yumehub.ui.navigation.LocalCardMotionEnabled
import moe.yumeyuka.yumehub.ui.navigation.PageRefreshEffect
import moe.yumeyuka.yumehub.ui.platform.rememberExternalUriHandler
import org.koin.androidx.compose.koinViewModel
import org.koin.core.parameter.parametersOf

@Composable
fun WorkspacesPage(
    route: WorkspacesRoute,
    onOpenCommitHistory: (String) -> Unit,
    renderEditor: @Composable (EditorSession) -> Unit,
) {
    val locale = LocalAppStrings.current
    val strings = locale.Workspaces
    val viewModel: WorkspacesViewModel =
        koinViewModel(
            key = "workspaces-$route",
            parameters = { parametersOf(route) },
        )
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    PageRefreshEffect(
        viewModel,
        DataDomain.Content,
        refreshOnFirstActivation = false,
        onRefresh = viewModel::refresh,
    )
    val host = requireNotNull(LocalAppPageHost.current)
    val open = moe.yumeyuka.yumehub.ui.platform.rememberPageLinkHandler()
    val openExternal = rememberExternalUriHandler()
    val context = LocalContext.current
    val latestStrings by rememberUpdatedState(strings)
    val latestContext by rememberUpdatedState(context)
    var branchPickerVisible by rememberSaveable { mutableStateOf(false) }
    val currentRef = state.ref
    var creating by rememberSaveable(currentRef, state.path) { mutableStateOf(false) }
    val entries = state.entries as? WorkspacesLoad.Ready
    if (creating && entries != null && currentRef != null)
        NewFileSheet(state.path, currentRef, entries.value, { creating = false }) { name ->
            if (host.navigationEnabled) {
                creating = false
                viewModel.createFile(name)
            }
        }
    state.previewPath?.let { path ->
        if (currentRef != null)
            key(path, currentRef) {
                WorkspacePreview(
                    path,
                    if (state.directFile) host.onBack else viewModel::closePreview,
                ) {
                    viewModel.loadPreview(path, currentRef)
                }
            }
    }
    val refTracker = remember { RefEpochTracker(currentRef) }
    val branchEpoch = refTracker.epochFor(currentRef)

    LaunchedEffect(viewModel) {
        viewModel.events.collect { event ->
            when (event) {
                WorkspacesEvent.Saved ->
                    Toast.makeText(latestContext, latestStrings.Saved, Toast.LENGTH_SHORT).show()
            }
        }
    }
    // A linked file owns this route. Only files opened from a directory need a second entry.
    state.directEditor?.let { session ->
        renderEditor(session)
        return
    }
    val pendingEditor = state.pendingEditor
    LaunchedEffect(pendingEditor, host.navigationEnabled) {
        if (
            pendingEditor != null &&
                host.navigationEnabled &&
                viewModel.consumeEditor(pendingEditor)
        ) {
            host.onOpenEditor(pendingEditor)
        }
    }
    if (state.canNavigateUp) {
        AppBackHandler { if (host.navigationEnabled) viewModel.navigateUp() }
    }
    val pageState = LocalAppPageState.current
    val directoryScroll =
        if (pageState != null) {
            remember(pageState, currentRef, state.path) {
                pageState.listState("workspaces-tree:$currentRef:${state.path}")
            }
        } else key(currentRef, state.path) { rememberLazyListState() }
    AppPage(
        title = strings.Title,
        smallTitle = strings.Title,
        showTitle = false,
        onBack = { if (!viewModel.navigateUp()) host.onBack() },
        listState = directoryScroll,
        actions = {
            val failed =
                (route.gitObject != null || route.license) &&
                    (state.repository is WorkspacesLoad.Error ||
                        state.entries is WorkspacesLoad.Error)
            val canBrowse = host.navigationEnabled && state.ref != null
            ToolbarActions(
                if (!failed && entries != null && currentRef?.startsWith("refs/heads/") == true)
                    toolbarIcon(Lucide.Plus, strings.NewFile, canBrowse) { creating = true }
                else null,
                if (failed) null
                else
                    toolbarIcon(Lucide.FolderGit, strings.CommitHistory, canBrowse) {
                        if (host.navigationEnabled) state.ref?.let(onOpenCommitHistory)
                    },
                if (failed)
                    route.linkUrl?.let {
                        toolbarIcon(
                            Lucide.ExternalLink,
                            locale.Repository.OpenInBrowser,
                            host.navigationEnabled,
                        ) {
                            openExternal(it)
                        }
                    }
                else
                    toolbarIcon(Lucide.FolderGit2, strings.SwitchBranch, canBrowse) {
                        if (host.navigationEnabled) {
                            branchPickerVisible = true
                            viewModel.loadBranches()
                        }
                    },
            )
        },
        viewportContent = {
            WorkspacesScreen(
                state = state,
                strings = strings,
                enabled = host.navigationEnabled,
                branchEpoch = branchEpoch,
                directoryScroll = directoryScroll,
                onOpenCommitHistory = {
                    val commit = state.commit
                    if (host.navigationEnabled && commit is WorkspacesLoad.Ready)
                        commit.value?.oid?.let {
                            open("$GithubWebOrigin/${route.owner}/${route.name}/commit/$it")
                        }
                },
                onOpenDirectory = { if (host.navigationEnabled) viewModel.openDirectory(it) },
                onOpenFile = { path, name ->
                    if (host.navigationEnabled) viewModel.openFile(path, name)
                },
                onRetry = { if (host.navigationEnabled) viewModel.retry() },
            )
        },
    )
    WorkspaceBranchSheet(
        visible = branchPickerVisible,
        branches = viewModel.branches,
        selectedBranch = state.ref,
        onDismiss = { branchPickerVisible = false },
        onSelect = { branch ->
            if (host.navigationEnabled) viewModel.switchBranch(branch)
            branchPickerVisible = false
        },
    )
}

@Composable
private fun ColumnScope.WorkspacesScreen(
    state: WorkspacesUiState,
    strings: WorkspacesStrings,
    enabled: Boolean,
    branchEpoch: Int,
    directoryScroll: LazyListState,
    onOpenCommitHistory: () -> Unit,
    onOpenDirectory: (String) -> Unit,
    onOpenFile: (String, String) -> Unit,
    onRetry: () -> Unit,
) {
    // Keep the last visible height even when a directory fails and the card leaves composition.
    val frameHeight = remember { intArrayOf(0) }
    val failure =
        (state.repository as? WorkspacesLoad.Error) ?: (state.entries as? WorkspacesLoad.Error)
    val scrollingEnabled = LocalAppPageHost.current?.isCurrent != false
    if (failure != null) {
        ReadFailureState(
            offline = failure.networkFailure,
            message = failure.message,
            retry = onRetry.takeIf { enabled },
            modifier = Modifier.weight(1f),
        )
        return
    }
    Column(
        Modifier.layout { measurable, constraints ->
                // Leave a row for the tree; in very short windows share space with the header.
                val reserve =
                    minOf(
                        PlaceholderTokens.ListRowHeight.roundToPx(),
                        constraints.maxHeight / 2,
                    )
                val header =
                    measurable.measure(
                        constraints.copy(maxHeight = constraints.maxHeight - reserve),
                    )
                layout(header.width, header.height) { header.placeRelative(0, 0) }
            }
            .verticalScroll(rememberScrollState(), enabled = scrollingEnabled),
    ) {
        if (state.commit !is WorkspacesLoad.Error) {
            GlasmioGroupedList(modifier = Modifier.padding(bottom = 12.dp)) {
                key(branchEpoch, state.path) {
                    CommitBlock(
                        state = state,
                        strings = strings,
                        enabled = enabled,
                        onOpenHistory = onOpenCommitHistory,
                    )
                }
            }
        }
    }
    val density = LocalDensity.current
    val sizeAnimation =
        if (LocalCardMotionEnabled.current) Modifier.animateContentSize(CardSizeSpec) else Modifier
    GlasmioGroupedList(
        Modifier.weight(1f, fill = false).onSizeChanged { frameHeight[0] = it.height },
    ) {
        // Keep the animated viewport inside the rounded frame and across directory changes.
        Box(Modifier.fillMaxWidth().then(sizeAnimation)) {
            key(branchEpoch, state.path) {
                val heldHeight = remember { frameHeight[0] }
                val rowHeight = PlaceholderTokens.ListRowHeight
                val placeholderHeight =
                    if (heldHeight > 0) with(density) { heldHeight.toDp() } else rowHeight * 4
                SkeletonSwap(
                    loading = state.entries is WorkspacesLoad.Loading,
                    parentAnimatesHeight = true,
                    placeholder = {
                        Column(Modifier.height(placeholderHeight)) {
                            repeat(kotlin.math.ceil(placeholderHeight / rowHeight).toInt()) {
                                WorkspacePlaceholderRow(showTopSeparator = it > 0)
                            }
                        }
                    },
                ) {
                    val entries =
                        (state.entries as? WorkspacesLoad.Ready)?.value ?: return@SkeletonSwap
                    if (entries.isNotEmpty()) {
                        LazyColumn(state = directoryScroll, userScrollEnabled = scrollingEnabled) {
                            itemsIndexed(
                                entries,
                                key = { _, entry -> entry.path },
                                contentType = { _, entry ->
                                    if (entry.directory) "dir" else "file"
                                },
                            ) { index, entry ->
                                val rawUpdatedAt =
                                    if (entry.directory) null else state.updatedAt[entry.path]
                                val updatedAt =
                                    remember(rawUpdatedAt, strings) {
                                        workspaceRelativeTime(rawUpdatedAt, strings)
                                    }
                                WorkspaceRow(
                                    entry = entry,
                                    updatedAt = updatedAt,
                                    enabled = enabled && !entry.submodule,
                                    showTopSeparator = index > 0,
                                    onClick = {
                                        if (entry.directory) onOpenDirectory(entry.path)
                                        else onOpenFile(entry.path, entry.name)
                                    },
                                )
                            }
                        }
                    } else {
                        GlasmioListRow(
                            title = strings.Empty,
                            showDisclosure = false,
                            showTopSeparator = false,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun CommitBlock(
    state: WorkspacesUiState,
    strings: WorkspacesStrings,
    enabled: Boolean,
    onOpenHistory: () -> Unit,
) {
    val target =
        if (state.repository is WorkspacesLoad.Loading) WorkspacesLoad.Loading else state.commit
    SkeletonSwap(
        loading = target is WorkspacesLoad.Loading,
        placeholder = { WorkspaceCommitPlaceholder() },
    ) {
        when (target) {
            WorkspacesLoad.Loading,
            is WorkspacesLoad.Error -> Unit
            is WorkspacesLoad.Ready -> {
                WorkspaceCommitCard(
                    commit = target.value,
                    strings = strings,
                    onClick = onOpenHistory.takeIf { enabled && target.value?.oid != null },
                )
            }
        }
    }
}

@Composable
internal fun WorkspaceCommitCard(
    commit: WorkspaceCommit?,
    strings: WorkspacesStrings,
    onClick: (() -> Unit)? = null,
) {
    val author =
        commit?.authorLogin?.takeIf(String::isNotBlank)
            ?: commit?.authorName?.takeIf(String::isNotBlank)
            ?: strings.UnknownAuthor
    val committedDate = commit?.committedDate
    val time = remember(committedDate, strings) { workspaceRelativeTime(committedDate, strings) }
    CommitSummary(
        message = commit?.message?.takeIf(String::isNotBlank) ?: strings.NoCommit,
        author = author,
        avatarUrl = commit?.avatarUrl,
        time = time,
        onClick = onClick,
    )
}

@Composable
private fun WorkspaceRow(
    entry: WorkspaceEntry,
    updatedAt: String?,
    enabled: Boolean,
    showTopSeparator: Boolean,
    onClick: () -> Unit,
) {
    GlasmioListRow(
        title = entry.name,
        detail = updatedAt,
        systemName = null,
        leading = {
            AppIcon(
                if (entry.directory) Lucide.Folder else Lucide.File,
                contentDescription = null,
                size = 20.dp,
                tint = GlasmioTheme.colors.content,
            )
        },
        showTopSeparator = showTopSeparator,
        showDisclosure = false,
        enabled = enabled,
        onClick = if (enabled) onClick else null,
    )
}

private class RefEpochTracker(private var activeRef: String?) {
    private var epoch = 0

    fun epochFor(ref: String?): Int {
        if (ref != null && ref != activeRef) {
            if (activeRef != null) epoch++
            activeRef = ref
        }
        return epoch
    }
}

private fun workspaceRelativeTime(
    value: String?,
    strings: WorkspacesStrings,
    now: Instant = Instant.now(),
): String? {
    val instant = value?.let { runCatching { Instant.parse(it) }.getOrNull() } ?: return null
    val seconds = Duration.between(instant, now).seconds.coerceAtLeast(0)
    return when {
        seconds < 60 -> strings.JustNow
        seconds < 60 * 60 -> strings.MinutesAgo((seconds / 60).toInt())
        seconds < 24 * 60 * 60 -> strings.HoursAgo((seconds / 3600).toInt())
        seconds < 7 * 86_400 -> strings.DaysAgo((seconds / 86_400).toInt())
        seconds < 30 * 86_400 -> strings.WeeksAgo((seconds / (7 * 86_400)).toInt())
        seconds < 365 * 86_400 -> strings.MonthsAgo((seconds / (30 * 86_400)).toInt())
        else -> strings.YearsAgo((seconds / (365 * 86_400)).toInt())
    }
}
