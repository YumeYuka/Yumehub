package moe.yumeyuka.yumehub.feature.repository

import android.net.Uri
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.text.selection.DisableSelection
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import io.github.neoruaa.glasmio.core.GlasmioTheme
import io.github.neoruaa.glasmio.ui.GlasmioGroupedList
import io.github.neoruaa.glasmio.ui.GlasmioListRow
import io.github.yumeyucca.lucide.BookOpen
import io.github.yumeyucca.lucide.Lucide
import moe.yumeyuka.yumehub.core.model.GithubWebHost
import moe.yumeyuka.yumehub.data.api.dto.RepositoryDto
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.locale.RepositoryStrings
import moe.yumeyuka.yumehub.ui.component.EntryIcon
import moe.yumeyuka.yumehub.ui.component.ListSection
import moe.yumeyuka.yumehub.ui.component.MarkdownBlockDocument
import moe.yumeyuka.yumehub.ui.component.ReadFailureState
import moe.yumeyuka.yumehub.ui.component.isEmptyStateNetworkFailure
import moe.yumeyuka.yumehub.ui.component.markdownReadingGroup
import moe.yumeyuka.yumehub.ui.component.placeholders.LoadingCard
import moe.yumeyuka.yumehub.ui.component.placeholders.LoadingContent
import moe.yumeyuka.yumehub.ui.component.placeholders.MarkdownPlaceholder
import moe.yumeyuka.yumehub.ui.component.placeholders.RepositoryEntryRowsPlaceholder
import moe.yumeyuka.yumehub.ui.component.placeholders.RepositoryHeaderPlaceholder
import moe.yumeyuka.yumehub.ui.platform.rememberExternalUriHandler

internal fun LazyListScope.RepositoryDetailScreen(
    strings: RepositoryStrings,
    state: RepositoryDetailUiState,
    readmeDocument: MarkdownBlockDocument?,
    onBrowseFiles: () -> Unit,
    onSwitchRef: (String) -> Unit,
    onLoadRefs: () -> Unit,
    onRetryRepository: () -> Unit,
    onRetryReadme: () -> Unit,
    // 只表示业务状态是否允许操作，栈顶归属在页面回调校验，不参与禁用配色。
    enabled: Boolean,
    onOpenIssues: (() -> Unit)? = null,
    onOpenPullRequests: (() -> Unit)? = null,
    onOpenSource: (path: String?) -> Unit = {},
    readmeAnchor: String? = null,
    overviewState: RepositoryOverviewState,
    onToggleStar: () -> Unit,
    onRepositoryExternal: (String) -> Unit,
    onOpenLicense: () -> Unit,
) {
    val loaded = state.repository
    if (loaded is RepositoryLoad.Error) {
        if ((state.readme as? RepositoryLoad.Ready)?.value?.html?.isNotBlank() == true) {
            item(key = "repository-retry") {
                RepositoryRetryRow(loaded.message, onRetryRepository)
            }
            repositoryReadmeItems(
                strings = strings,
                preview = state.readme,
                readmeDocument = readmeDocument,
                onOpenSource = onOpenSource,
                onRetry = onRetryReadme,
                overview = state.page == RepositoryDetailPage.Overview,
            )
            return
        }
        item(key = "repository-error") {
            ReadFailureState(
                offline = loaded.cause?.isEmptyStateNetworkFailure() == true,
                message = loaded.message,
                retry = onRetryRepository,
                modifier = Modifier.fillParentMaxHeight(),
            )
        }
        return
    }
    // 占位与正文共用同一批 item key：数据到达时由卡片内部交接，列表不重建。
    val repository = (loaded as? RepositoryLoad.Ready)?.value
    val currentRef = state.selectedRef ?: repository?.defaultBranch?.let { "refs/heads/$it" }
    if (state.page == RepositoryDetailPage.Readme) {
        item(key = "repository-ref") {
            ListSection(strings.Refs, Modifier.padding(bottom = 12.dp)) {
                RepositoryRefSelector(
                    state.refs,
                    currentRef.orEmpty(),
                    enabled,
                    onSwitchRef,
                    onLoadRefs,
                )
            }
        }
    }
    when (state.page) {
        RepositoryDetailPage.Overview ->
            repositoryOverview(
                strings,
                repository,
                state.readme,
                readmeDocument,
                onRetryReadme,
                overviewState,
                enabled,
                onToggleStar,
                onBrowseFiles,
                onOpenIssues,
                onOpenPullRequests,
                onRepositoryExternal,
                onOpenLicense,
                onOpenSource,
            )
        RepositoryDetailPage.Readme -> {
            repository?.let { repositoryLocation(strings, it, ref = currentRef) }
            val readme = state.readme
            if (readme is RepositoryLoad.Error) {
                item(key = "readme-offline") {
                    ReadFailureState(
                        offline = readme.cause?.isEmptyStateNetworkFailure() == true,
                        message = readme.message,
                        retry = onRetryReadme,
                        modifier = Modifier.fillParentMaxHeight(0.65f),
                    )
                }
                return
            }
            repositoryReadmeItems(
                strings = strings,
                preview = state.readme,
                readmeDocument = readmeDocument,
                onOpenSource = onOpenSource,
                onRetry = onRetryReadme,
                overview = false,
            )
        }
    }
}

private fun LazyListScope.repositoryOverview(
    strings: RepositoryStrings,
    repository: RepositoryDto?,
    readme: RepositoryLoad<RepositoryTextPreview>,
    readmeDocument: MarkdownBlockDocument?,
    onRetryReadme: () -> Unit,
    overview: RepositoryOverviewState,
    enabled: Boolean,
    onToggleStar: () -> Unit,
    onBrowseFiles: () -> Unit,
    onOpenIssues: (() -> Unit)?,
    onOpenPullRequests: (() -> Unit)?,
    onExternal: (String) -> Unit,
    onOpenLicense: () -> Unit,
    onOpenSource: (String?) -> Unit,
) {
    item(key = "repository-header") {
        LoadingContent(
            loading = repository == null,
            modifier = Modifier.padding(bottom = 12.dp),
            placeholder = { RepositoryHeaderPlaceholder() },
        ) {
            if (repository != null) {
                Column {
                    RepositoryHeaderCard(
                        repository,
                        overview,
                        enabled,
                        onToggleStar,
                        onFork = { onExternal("fork") },
                        onOpenLink = onExternal,
                    )
                }
            }
        }
    }
    item(key = "repository-entries") {
        LoadingCard(
            loading = repository == null,
            modifier = Modifier.padding(bottom = 12.dp),
            placeholder = { RepositoryEntryRowsPlaceholder() },
        ) {
            if (repository != null) {
                RepositoryEntryCard(
                    repository,
                    overview,
                    enabled,
                    onBrowseFiles,
                    onOpenIssues,
                    onOpenPullRequests,
                    onExternal,
                    onOpenLicense,
                )
            }
        }
    }
    repositoryReadmeItems(
        strings = strings,
        preview = readme,
        readmeDocument = readmeDocument,
        onOpenSource = onOpenSource,
        onRetry = onRetryReadme,
        overview = true,
    )
}

@Composable
private fun RepositoryOverviewReadmeHeader() {
    DisableSelection {
        val labelColor = GlasmioTheme.colors.secondaryContent
        GlasmioListRow(
            title = LocalAppStrings.current.Repository.ReadmeFileTitle,
            titleColor = labelColor,
            systemName = null,
            leading = { EntryIcon(Lucide.BookOpen, tint = labelColor) },
            showTopSeparator = false,
            showDisclosure = true,
        )
    }
}

private fun LazyListScope.repositoryLocation(
    strings: RepositoryStrings,
    repository: RepositoryDto,
    path: String? = null,
    ref: String? = null,
) {
    val name = repository.fullName ?: repository.name.orEmpty()
    val branch = ref?.let { repositoryRefLabel(it, strings) }
    val title = path?.ifEmpty { strings.RootDirectory } ?: name
    val subtitle =
        if (path == null) branch
        else
            listOfNotNull(name.takeIf(String::isNotBlank), branch)
                .joinToString(" · ")
                .takeIf(String::isNotEmpty)
    item(key = "repository-location") {
        GlasmioGroupedList(Modifier.padding(bottom = 12.dp)) {
            GlasmioListRow(title = title, subtitle = subtitle, systemName = null)
        }
    }
}

private fun LazyListScope.repositoryReadmeItems(
    strings: RepositoryStrings,
    preview: RepositoryLoad<RepositoryTextPreview>,
    readmeDocument: MarkdownBlockDocument?,
    onOpenSource: (String?) -> Unit,
    onRetry: () -> Unit,
    overview: Boolean = false,
) {
    val keyPrefix = if (overview) "repository-overview-readme" else "repository-text"
    if (preview is RepositoryLoad.Error) {
        if (overview) {
            item(key = "$keyPrefix:error") {
                GlasmioGroupedList {
                    GlasmioListRow(
                        title = preview.message,
                        detail = LocalAppStrings.current.Common.Retry,
                        systemName = null,
                        onClick = onRetry,
                    )
                }
            }
        }
        return
    }
    val document = (preview as? RepositoryLoad.Ready)?.value
    val html = document?.html?.takeIf(String::isNotBlank)
    if (preview is RepositoryLoad.Ready && html == null) {
        preview.refreshError?.let { error ->
            item(key = "$keyPrefix:refresh-error") {
                GlasmioGroupedList {
                    GlasmioListRow(
                        title = error,
                        detail = LocalAppStrings.current.Common.Retry,
                        systemName = null,
                        onClick = onRetry,
                    )
                }
            }
        }
        return
    }
    val path = document?.path?.takeIf(String::isNotBlank)
    markdownReadingGroup(
        keyPrefix = keyPrefix,
        document = readmeDocument,
        loading = preview is RepositoryLoad.Loading,
        bodyPadding = ReadmeBodyPadding,
        placeholder = { RepositoryReadmePlaceholder() },
        onHeaderClick = if (overview && path != null) ({ onOpenSource(path) }) else null,
        header = if (overview) ({ RepositoryOverviewReadmeHeader() }) else null,
        footer =
            if (!overview && document != null) {
                {
                    DisableSelection {
                        Column {
                            if (path != null)
                                GlasmioListRow(
                                    title = strings.ViewSource,
                                    systemName = null,
                                    onClick = { onOpenSource(path) },
                                )
                            RepositoryWebRow(document.htmlUrl)
                        }
                    }
                }
            } else null,
    )
    (preview as? RepositoryLoad.Ready)?.refreshError?.let { error ->
        item(key = "$keyPrefix:refresh-error") {
            GlasmioGroupedList(Modifier.padding(top = 12.dp)) {
                GlasmioListRow(
                    title = error,
                    detail = LocalAppStrings.current.Common.Retry,
                    systemName = null,
                    onClick = onRetry,
                )
            }
        }
    }
}

@Composable
internal fun RepositoryRetryRow(message: String, onRetry: () -> Unit) {
    GlasmioListRow(
        title = message,
        detail = LocalAppStrings.current.Common.Retry,
        systemName = null,
        onClick = onRetry,
    )
}

internal fun String.contentRoot(ref: String?): String? {
    val root = trimEnd('/')
    val branch = ref?.takeIf(String::isNotBlank) ?: return null
    val prefix = if (branch.startsWith("refs/heads/")) "refs/heads/" else "refs/tags/"
    val name = branch.removePrefix(prefix)
    return "$root/blob/${Uri.encode(name, "/")}/"
}

private val ReadmeBodyPadding =
    PaddingValues(start = 16.dp, top = 6.dp, end = 16.dp, bottom = 16.dp)

@Composable
private fun RepositoryReadmePlaceholder() {
    MarkdownPlaceholder(Modifier.padding(ReadmeBodyPadding), compact = true)
}

@Composable
private fun RepositoryWebRow(url: String?) {
    val strings = LocalAppStrings.current.Repository
    val uri = url?.let(Uri::parse) ?: return
    if (
        uri.scheme != "https" ||
            !uri.host.equals(GithubWebHost, ignoreCase = true) ||
            uri.userInfo != null ||
            (uri.port != -1 && uri.port != 443)
    )
        return
    val openExternal = rememberExternalUriHandler()
    GlasmioListRow(
        title = strings.ViewOnGitHub,
        systemName = null,
        onClick = { openExternal(uri.toString()) },
    )
}
