package moe.yumeyuka.yumehub.feature.releases

import android.widget.Toast
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.paging.compose.collectAsLazyPagingItems
import io.github.neoruaa.glasmio.core.GlasmioTheme
import io.github.neoruaa.glasmio.ui.GlasmioGroupedList
import io.github.neoruaa.glasmio.ui.GlasmioListRow
import io.github.yumeyucca.lucide.BookMarked
import io.github.yumeyucca.lucide.Lucide
import io.github.yumeyucca.lucide.RotateCcwClock
import io.github.yumeyucca.lucide.Tag
import kotlinx.coroutines.CancellationException
import moe.yumeyuka.yumehub.core.model.githubWebUri
import moe.yumeyuka.yumehub.data.download.DownloadStore
import moe.yumeyuka.yumehub.data.repository.GithubReleaseDetail
import moe.yumeyuka.yumehub.data.repository.RevalidationState
import moe.yumeyuka.yumehub.data.repository.invalidatesCachedContent
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.ui.component.AppIcon
import moe.yumeyuka.yumehub.ui.component.EmptyScene
import moe.yumeyuka.yumehub.ui.component.EmptyState
import moe.yumeyuka.yumehub.ui.component.LoadFailureToast
import moe.yumeyuka.yumehub.ui.component.ReactionBar
import moe.yumeyuka.yumehub.ui.component.ReadFailureRow
import moe.yumeyuka.yumehub.ui.component.ReadFailureState
import moe.yumeyuka.yumehub.ui.component.ToolbarActions
import moe.yumeyuka.yumehub.ui.component.UserAvatar
import moe.yumeyuka.yumehub.ui.component.formatActivityTime
import moe.yumeyuka.yumehub.ui.component.isEmptyStateNetworkFailure
import moe.yumeyuka.yumehub.ui.component.markdownReadingGroup
import moe.yumeyuka.yumehub.ui.component.placeholders.MarkdownPlaceholder
import moe.yumeyuka.yumehub.ui.component.placeholders.ReleaseMetadataPlaceholder
import moe.yumeyuka.yumehub.ui.component.rememberMarkdownBlockDocument
import moe.yumeyuka.yumehub.ui.component.rememberPagingSlots
import moe.yumeyuka.yumehub.ui.component.skeleton.SkeletonSwap
import moe.yumeyuka.yumehub.ui.component.toolbarIcon
import moe.yumeyuka.yumehub.ui.navigation.AppPage
import moe.yumeyuka.yumehub.ui.navigation.AppRoute
import moe.yumeyuka.yumehub.ui.navigation.LocalAppPageHost
import moe.yumeyuka.yumehub.ui.navigation.LocalAppPageState
import moe.yumeyuka.yumehub.ui.platform.rememberCopyText
import moe.yumeyuka.yumehub.ui.platform.rememberExternalUriHandler
import org.koin.androidx.compose.koinViewModel
import org.koin.compose.koinInject
import org.koin.core.parameter.parametersOf

data class ReleasesRoute(val owner: String, val name: String, val tag: String? = null) : AppRoute

@Composable
fun ReleasesPage(
    route: ReleasesRoute,
    account: String,
    onOpenRepository: () -> Unit,
    onOpenUser: (String, String?) -> Unit,
) {
    val viewModel: ReleasesViewModel =
        koinViewModel(
            key = "releases:$account:$route",
            parameters = { parametersOf(route, account) },
        )
    val state by viewModel.state.collectAsStateWithLifecycle()
    val host = requireNotNull(LocalAppPageHost.current)
    val strings = LocalAppStrings.current
    val downloads: DownloadStore = koinInject()
    val context = LocalContext.current
    val openExternal = rememberExternalUriHandler()
    val detail = state.result?.detail
    ReleaseReactionFailureToast(viewModel, strings.Activity.ActionFailed)
    var showTimeline by rememberSaveable { mutableStateOf(false) }
    ReleaseVersionSheet(
        visible = showTimeline && host.navigationEnabled,
        versions = viewModel.timeline,
        selectedId = detail?.version?.id ?: state.selectedVersion?.id,
        revalidation = viewModel.versionsRevalidation,
        onRetryRevalidation = viewModel::retryVersionsRevalidation,
        onDismiss = { showTimeline = false },
        onSelect = { selected ->
            showTimeline = false
            if (host.navigationEnabled) viewModel.select(selected)
        },
    )

    val version = detail?.version
    val assets =
        if (version == null) null
        else
            remember(version.id, viewModel) { viewModel.assets(version.id) }
                .collectAsLazyPagingItems()
    val assetsRevalidationFlow = version?.let {
        remember(it.id, viewModel) { viewModel.assetsRevalidation(it.id) }
    }
    val assetsRevalidation = assetsRevalidationFlow?.collectAsStateWithLifecycle()?.value
    val assetSlots =
        if (version != null && assets != null) {
            rememberPagingSlots(
                assets,
                "release-assets:${version.id}",
                autoRefresh = false,
                accessDenied =
                    (assetsRevalidation as? RevalidationState.Failed)
                        ?.error
                        ?.invalidatesCachedContent() == true,
                revalidationFlow = assetsRevalidationFlow,
            ) {
                it.id
            }
        } else null
    val title =
        version?.title ?: state.selectedVersion?.title ?: route.tag ?: strings.Repository.Releases
    val listState =
        LocalAppPageState.current?.listState(
            "release:${version?.id ?: state.selectedVersion?.id ?: route.tag.orEmpty()}",
        )
    val releaseHtml = detail?.html?.takeIf(String::isNotBlank)
    val releaseDocument =
        rememberMarkdownBlockDocument(
            text = "",
            enabled = releaseHtml != null,
            html = releaseHtml,
            nodeId = detail?.version?.id,
            pageUrl = detail?.url,
            repositoryRootUrl = detail?.repositoryUrl,
        )
    AppPage(
        title = title,
        smallTitle = strings.Repository.Releases,
        titleMaxLines = 4,
        listState = listState,
        itemSpacing = 0.dp,
        contentHeader = {
            if (detail != null || state.loading) {
                SkeletonSwap(
                    loading = detail == null,
                    placeholder = { ReleaseMetadataPlaceholder(Modifier.padding(bottom = 12.dp)) },
                ) {
                    detail?.let {
                        ReleaseMetadata(
                            it,
                            "${route.owner}/${route.name}",
                            host.navigationEnabled,
                            onOpenRepository,
                            onOpenUser,
                            Modifier.padding(bottom = 12.dp),
                        )
                    }
                }
            }
        },
        actions = {
            ToolbarActions(
                toolbarIcon(
                    Lucide.BookMarked,
                    strings.Release.ViewRepository,
                    host.navigationEnabled,
                    onClick = onOpenRepository,
                ),
                toolbarIcon(
                    Lucide.RotateCcwClock,
                    strings.Release.Timeline,
                    host.navigationEnabled,
                ) {
                    if (host.navigationEnabled) showTimeline = true
                },
            )
        },
    ) {
        if (state.failure != null)
            item(key = "release-detail-error") {
                if (detail == null) {
                    ReadFailureState(
                        offline = state.failure?.isEmptyStateNetworkFailure() == true,
                        message = strings.Release.LoadFailed,
                        retry = viewModel::retry,
                        modifier = Modifier.fillParentMaxHeight(),
                    )
                } else {
                    ReadFailureRow(strings.Release.LoadFailed, viewModel::retry)
                }
            }
        if (detail == null && state.result != null && state.failure == null)
            item(key = "release-empty") {
                EmptyState(
                    scene = EmptyScene.Inbox,
                    title = strings.Release.Empty,
                    modifier = Modifier.fillParentMaxHeight(),
                )
            }
        if (detail != null || state.loading) {
            markdownReadingGroup(
                keyPrefix = "release-body",
                document = releaseDocument,
                loading = detail == null,
                placeholder = { MarkdownPlaceholder(Modifier.padding(16.dp), compact = true) },
                emptyContent = {
                    Text(
                        text = strings.Release.NoNotes,
                        modifier = Modifier.padding(16.dp),
                        style = GlasmioTheme.textStyles.body,
                        color = GlasmioTheme.colors.secondaryContent,
                    )
                },
                footer =
                    if (detail != null && (detail.canReact || detail.reactions.isNotEmpty())) {
                        {
                            ReactionBar(
                                subjectKey = detail.version.id,
                                sourceReactions = detail.reactions,
                                canReact = detail.canReact,
                                enabled = host.navigationEnabled && !state.loading,
                                updates = viewModel.reactionUpdates,
                            ) { content, reacted ->
                                viewModel.toggleReaction(detail.version.id, content, reacted)
                            }
                        }
                    } else null,
            )
        }
        if (detail != null && assets != null && assetSlots != null) {
            releaseDownloads(
                detail,
                assets,
                assetSlots,
                revalidation = assetsRevalidation,
                onRetryRevalidation = { viewModel.retryAssetsRevalidation(detail.version.id) },
                onDownload = download@{ name, url, size, digest, sourceArchive ->
                        if (!host.navigationEnabled) return@download
                        val safeUrl = githubWebUri(url)?.toASCIIString()
                        try {
                            downloads.enqueueRelease(
                                account,
                                name,
                                requireNotNull(safeUrl),
                                size,
                                digest,
                                sourceArchive,
                            )
                        } catch (e: CancellationException) {
                            throw e
                        } catch (_: Exception) {
                            Toast.makeText(
                                    context,
                                    strings.Activity.DownloadFailed,
                                    Toast.LENGTH_LONG,
                                )
                                .show()
                            return@download
                        }
                    },
                onViewAttestation = { url ->
                    if (host.navigationEnabled) {
                        githubWebUri(url)?.toASCIIString()?.let(openExternal)
                    }
                },
            )
        }
    }
}

@Composable
private fun ReleaseReactionFailureToast(viewModel: ReleasesViewModel, message: String) {
    val failure by viewModel.reactionFailure.collectAsStateWithLifecycle()
    LoadFailureToast(failure, message)
}

@Composable
private fun ReleaseMetadata(
    detail: GithubReleaseDetail,
    repository: String,
    enabled: Boolean,
    onOpenRepository: () -> Unit,
    onOpenUser: (String, String?) -> Unit,
    modifier: Modifier,
) {
    val strings = LocalAppStrings.current
    val copy = rememberCopyText()
    val tag = detail.version.tag
    val author =
        detail.author?.takeIf { it.isNotBlank() && !it.endsWith("[bot]", ignoreCase = true) }
    GlasmioGroupedList(modifier = modifier) {
        GlasmioListRow(
            title = repository,
            leading = {
                AppIcon(Lucide.BookMarked, contentDescription = strings.Release.ViewRepository)
            },
            showTopSeparator = false,
            enabled = enabled,
            onClick = onOpenRepository,
        )
        GlasmioListRow(
            title = detail.author ?: strings.Workspaces.UnknownAuthor,
            subtitle = formatActivityTime(detail.version.date),
            leading = { UserAvatar(detail.authorAvatarUrl, detail.author, size = 32.dp) },
            enabled = enabled,
            onClick = author?.let { login -> { onOpenUser(login, detail.authorAvatarUrl) } },
        )
        if (tag.isNotBlank()) {
            GlasmioListRow(
                title = strings.Release.Tag,
                detail = tag,
                leading = {
                    AppIcon(
                        Lucide.Tag,
                        contentDescription = strings.Release.CopyTag,
                        tint = GlasmioTheme.colors.secondaryContent,
                    )
                },
                showDisclosure = false,
                enabled = enabled,
                onClick = { copy(strings.Release.CopyTag, tag) },
            )
        }
    }
}
