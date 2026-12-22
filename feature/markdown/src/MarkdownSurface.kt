package moe.yumeyuka.yumehub.feature.markdown

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import io.github.neoruaa.glasmio.core.GlasmioTheme
import moe.yumeyuka.yumehub.data.markdown.GithubMarkdownRepository
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.ui.component.EmptyScene
import moe.yumeyuka.yumehub.ui.component.EmptyState
import moe.yumeyuka.yumehub.ui.component.MarkdownActions
import moe.yumeyuka.yumehub.ui.component.MarkdownContent
import moe.yumeyuka.yumehub.ui.component.OfflineEmptyState
import moe.yumeyuka.yumehub.ui.component.RetainVisibleMarkdownCard
import moe.yumeyuka.yumehub.ui.component.placeholders.LoadingOverlay
import moe.yumeyuka.yumehub.ui.component.placeholders.MarkdownPlaceholder
import moe.yumeyuka.yumehub.ui.navigation.LocalAppPageHost
import moe.yumeyuka.yumehub.ui.navigation.LocalRouteEntryReady

/**
 * One document slot for body cards, READMEs and retained editor previews, independent of backend.
 */
@Composable
internal fun MarkdownSurface(
    content: MarkdownContent,
    modifier: Modifier,
    actions: MarkdownActions,
    repository: GithubMarkdownRepository,
    isCurrentAccount: () -> Boolean,
    visible: Boolean = true,
    viewport: Boolean = false,
    contentPadding: PaddingValues = PaddingValues(),
) {
    val page = LocalAppPageHost.current
    val active = page?.isCurrent != false
    val routeReady = LocalRouteEntryReady.current
    // A hidden editor preview keeps its parsed document, but does not follow edits or fetch a
    // draft.
    var lastVisible by remember { mutableStateOf(content) }
    if (visible && content != lastVisible) SideEffect { lastVisible = content }
    val request = if (visible) content else lastVisible
    val state =
        rememberNativeMarkdownDocument(
            request,
            repository,
            isCurrentAccount,
            requestEnabled = routeReady && visible && active,
            virtualized = viewport,
        )
    val strings = LocalAppStrings.current
    val density = LocalDensity.current
    val configuration = LocalConfiguration.current
    val direction = LocalLayoutDirection.current
    val font = GlasmioTheme.typography.bodyLarge
    val background =
        if (viewport && !content.transparentBackground) GlasmioTheme.colors.elevatedBackground
        else Color.Transparent
    var inViewport by remember { mutableStateOf(false) }
    val frameModifier =
        modifier
            .then(if (viewport) Modifier.background(background) else Modifier)
            .then(if (visible && active) Modifier else Modifier.clearAndSetSemantics {})
            .onGloballyPositioned { inViewport = !it.boundsInWindow().isEmpty }
    BoxWithConstraints(frameModifier, propagateMinConstraints = true) {
        val width = constraints.maxWidth
        val dark = GlasmioTheme.colors.isDark
        val localeTag = configuration.locales.toLanguageTags()
        val hasTaskAction = actions.onTaskChanged != null
        val hasCommitAction = actions.onCommitSuggestion != null
        val layout =
            remember(
                localeTag,
                density,
                direction,
                font,
                width,
                dark,
                request.compactBodyTypography,
                hasTaskAction,
                hasCommitAction,
            ) {
                MarkdownSurfaceLayoutKey(
                    localeTag = localeTag,
                    density = density,
                    direction = direction,
                    font = font,
                    width = width,
                    dark = dark,
                    compactBodyTypography = request.compactBodyTypography,
                    hasTaskAction = hasTaskAction,
                    hasCommitAction = hasCommitAction,
                )
            }
        var rendererReady by remember(state.revision, layout) { mutableStateOf(false) }
        var renderFailed by remember(state.revision, layout) { mutableStateOf(false) }
        val document = state.document
        val geometry = document?.geometry?.takeUnless { viewport || renderFailed }
        val reserved = remember(geometry, layout) { geometry?.heightFor(width, layout) ?: 0 }
        val style =
            if (routeReady || rendererReady || reserved > 0)
                rememberNativeMarkdownStyles(
                    request.transparentBackground,
                    state.revision,
                    request.compactBodyTypography,
                )
            else null
        val restored = reserved > 0 && style?.styles != null
        val drawable = rendererReady || restored
        val failure =
            when {
                renderFailed ||
                    style?.failed == true ||
                    state.failure == NativeMarkdownFailure.PARSE -> strings.Markdown.RenderingFailed
                state.failure == NativeMarkdownFailure.NETWORK -> strings.Repository.NetworkFailed
                state.failure == NativeMarkdownFailure.FETCH ->
                    if (viewport) strings.Markdown.PreviewLoadFailed
                    else strings.Markdown.LoadFailed
                else -> null
            }
        val bodyVisible = visible && active && inViewport && drawable && failure == null
        if (!viewport) RetainVisibleMarkdownCard(bodyVisible)
        LoadingOverlay(
            loading = !drawable && failure == null,
            documentKey = state.revision,
            layoutWidth = width,
            layoutKey = layout,
            reservedHeight = if (failure == null) reserved else 0,
            geometry = geometry.takeIf { failure == null },
            modifier = if (viewport) Modifier.fillMaxSize() else Modifier.fillMaxWidth(),
            visible = visible && inViewport,
            animateReveal = true,
            onPresented = if (failure == null) actions.onReady else null,
            placeholder = {
                if (viewport) MarkdownPlaceholder(Modifier.padding(contentPadding).padding(16.dp))
                else MarkdownPlaceholder(compact = true)
            },
        ) {
            if (!routeReady && !drawable && failure == null) return@LoadingOverlay
            if (failure != null) {
                if (viewport && document == null) {
                    if (state.failure == NativeMarkdownFailure.NETWORK) {
                        OfflineEmptyState(
                            modifier = Modifier.fillMaxSize().padding(contentPadding),
                        )
                    } else {
                        EmptyState(
                            scene = EmptyScene.Inbox,
                            title = failure,
                            modifier = Modifier.fillMaxSize().padding(contentPadding),
                        )
                    }
                }
            } else if (document != null && style?.styles != null) {
                val ready: (NativeMarkdownRevision) -> Unit = { revision ->
                    if (isCurrentAccount() && revision === state.revision) rendererReady = true
                }
                val failed: (NativeMarkdownRevision) -> Unit = { revision ->
                    if (isCurrentAccount() && revision === state.revision) renderFailed = true
                }
                NativeMarkdownBoundContent(
                    state = state,
                    document = document,
                    style = style.styles,
                    modifier = if (viewport) Modifier.fillMaxSize() else Modifier.fillMaxWidth(),
                    actions = actions,
                    isCurrentAccount = isCurrentAccount,
                    visible = bodyVisible,
                    viewport = viewport,
                    contentPadding = contentPadding,
                    scrollToAnchor = request.scrollToAnchor,
                    onReady = ready,
                    onRenderFailure = failed,
                )
            }
        }
    }
}

private data class MarkdownSurfaceLayoutKey(
    val localeTag: String,
    val density: Density,
    val direction: LayoutDirection,
    val font: TextStyle,
    val width: Int,
    val dark: Boolean,
    val compactBodyTypography: Boolean,
    val hasTaskAction: Boolean,
    val hasCommitAction: Boolean,
)
