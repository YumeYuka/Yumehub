package moe.yumeyuka.yumehub.feature.markdown

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.layout.layout
import io.github.neoruaa.glasmio.core.GlasmioTheme
import kotlin.math.roundToInt
import moe.yumeyuka.markdown.compose.NativeHtmlBlockItem
import moe.yumeyuka.markdown.compose.NativeHtmlBlocksState
import moe.yumeyuka.markdown.compose.rememberNativeHtmlBlocksState
import moe.yumeyuka.yumehub.data.markdown.GithubMarkdownRepository
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.ui.component.LocalMarkdownSelectionHosted
import moe.yumeyuka.yumehub.ui.component.MarkdownActions
import moe.yumeyuka.yumehub.ui.component.MarkdownBlockDocument
import moe.yumeyuka.yumehub.ui.component.MarkdownContent
import moe.yumeyuka.yumehub.ui.navigation.LocalAppPageHost
import moe.yumeyuka.yumehub.ui.navigation.LocalCardMotionEnabled
import moe.yumeyuka.yumehub.ui.navigation.LocalRouteEntryReady
import org.koin.compose.koinInject

private val RevealEasing = CubicBezierEasing(0f, 0f, 0.58f, 1f)

private class MarkdownRevealTracker {
    var sawPending = false
}

private class NativeMarkdownReveal(animating: Boolean) {
    val active = mutableStateOf(animating)
    val progress = mutableFloatStateOf(if (animating) 0f else 1f)
}

private fun Modifier.revealHeight(progress: () -> Float): Modifier =
    clipToBounds().layout { measurable, constraints ->
        val placeable = measurable.measure(constraints)
        val height = (placeable.height * progress().coerceIn(0f, 1f)).roundToInt()
        layout(placeable.width, height) { placeable.placeRelative(0, 0) }
    }

@Composable
internal fun rememberNativeMarkdownBlockDocument(
    content: MarkdownContent,
    actions: MarkdownActions,
    onJumpToAnchor: ((String) -> Unit)? = null,
): MarkdownBlockDocument {
    val repository: GithubMarkdownRepository = koinInject()
    val session = rememberMarkdownSession(repository)
    val dark = GlasmioTheme.colors.isDark
    return key(
        repository,
        session.revision,
        content.nodeId,
        content.pageUrl,
        content.repositoryRootUrl,
        content.ref,
        content.readme,
        content.preview,
        dark,
        actions.onTaskChanged != null,
        actions.onCommitSuggestion != null,
    ) {
        rememberScopedNativeMarkdownBlockDocument(
            content = content,
            actions = actions,
            repository = repository,
            isCurrentAccount = session.isCurrent,
            onJumpToAnchor = onJumpToAnchor,
        )
    }
}

@Composable
private fun rememberScopedNativeMarkdownBlockDocument(
    content: MarkdownContent,
    actions: MarkdownActions,
    repository: GithubMarkdownRepository,
    isCurrentAccount: () -> Boolean,
    onJumpToAnchor: ((String) -> Unit)?,
): MarkdownBlockDocument {
    val page = LocalAppPageHost.current
    val active = page?.isCurrent != false
    val routeReady = LocalRouteEntryReady.current
    val strings = LocalAppStrings.current
    val state =
        rememberNativeMarkdownDocument(
            content = content,
            repository = repository,
            isCurrentAccount = isCurrentAccount,
            requestEnabled = routeReady && active,
            virtualized = true,
        )
    val document = state.document
    val style =
        if (routeReady || document != null) {
            rememberNativeMarkdownStyles(
                content.transparentBackground,
                state.revision,
                content.compactBodyTypography,
            )
        } else null
    var renderFailed by remember(state.revision) { mutableStateOf(false) }
    val failureMessage =
        when {
            renderFailed || style?.failed == true || state.failure == NativeMarkdownFailure.PARSE ->
                strings.Markdown.RenderingFailed
            state.failure == NativeMarkdownFailure.NETWORK -> strings.Repository.NetworkFailed
            state.failure == NativeMarkdownFailure.FETCH -> strings.Markdown.LoadFailed
            else -> null
        }
    val latestJump by rememberUpdatedState(onJumpToAnchor)
    val latestOnReady by rememberUpdatedState(actions.onReady)
    val resolvedStyles = style?.styles
    val jumpToAnchor: (String) -> Unit = remember { { anchor -> latestJump?.invoke(anchor) } }
    val blocksState: NativeHtmlBlocksState? =
        if (document != null && resolvedStyles != null && failureMessage == null) {
            val binding =
                rememberNativeMarkdownBinding(
                    state = state,
                    document = document,
                    actions = actions,
                    isCurrentAccount = isCurrentAccount,
                    visible = active,
                    scrollToAnchor = content.scrollToAnchor,
                    onReady = { latestOnReady?.invoke() },
                    onRenderFailure = { revision ->
                        if (isCurrentAccount() && revision === state.revision) renderFailed = true
                    },
                )
            val slots =
                rememberNativeMarkdownSlots(
                    isCurrentDocument = binding.ownsDocument,
                    isInteractive = binding.allowsInteraction,
                    mediaActive = binding.allowsInteraction() && state.mediaActive,
                    resourceRevision = document.revision,
                    cacheNamespace = document.cacheNamespace,
                    viewport = document.viewport,
                )
            val anchoredActions =
                remember(binding.actions, document.request.pageUrl) {
                    binding.actions.copy(
                        onOpenLink = { href ->
                            val local = nativeMarkdownLocalAnchor(href, document.request.pageUrl)
                            if (local != null && latestJump != null) {
                                latestJump?.invoke(local)
                            } else {
                                binding.actions.onOpenLink(href)
                            }
                        },
                    )
                }
            rememberNativeHtmlBlocksState(
                content = document.content,
                style = resolvedStyles,
                actions = anchoredActions,
                slots = slots,
                onOpenAnchor = jumpToAnchor,
                documentRevision = document.revision,
            )
        } else null

    val isReady = blocksState != null && failureMessage == null
    val isLoading = !isReady && failureMessage == null
    val revealTracker = remember(state.revision) { MarkdownRevealTracker() }
    if (isLoading) revealTracker.sawPending = true
    val animateReveal = LocalCardMotionEnabled.current
    val reveal =
        remember(state.revision, blocksState, animateReveal) {
            if (blocksState != null && revealTracker.sawPending && animateReveal)
                NativeMarkdownReveal(animating = true)
            else null
        }
    LaunchedEffect(reveal) {
        val current = reveal ?: return@LaunchedEffect
        val animation = Animatable(0f)
        animation.animateTo(1f, tween(durationMillis = 280, easing = RevealEasing)) {
            current.progress.floatValue = value
        }
        current.progress.floatValue = 1f
        current.active.value = false
    }
    LaunchedEffect(state.revision, isReady) {
        if (isReady && isCurrentAccount()) latestOnReady?.invoke()
    }
    return remember(state.revision, blocksState, isReady, isLoading, failureMessage, reveal) {
        NativeMarkdownBlockDocumentImpl(
            blocksState = blocksState,
            document = document,
            isCurrent = isCurrentAccount,
            ready = isReady,
            loading = isLoading,
            documentKey = state.revision,
            failureMessage = failureMessage,
            reveal = reveal,
        )
    }
}

private class NativeMarkdownBlockDocumentImpl(
    private val blocksState: NativeHtmlBlocksState?,
    private val document: NativeMarkdownDocument?,
    private val isCurrent: () -> Boolean,
    override val ready: Boolean,
    override val loading: Boolean,
    override val documentKey: Any?,
    private val failureMessage: String?,
    private val reveal: NativeMarkdownReveal?,
) : MarkdownBlockDocument {
    override val blockCount: Int = blocksState?.slices?.size ?: 0

    override val revealActive: State<Boolean>? = reveal?.active

    override val revealProgress: State<Float>? = reveal?.progress

    @Composable
    override fun ReadingTools(listState: LazyListState, startIndex: Int, anchor: String?) {
        if (blocksState != null && document != null) {
            MarkdownReadingTools(
                blocksState,
                document.request,
                listState,
                startIndex,
                anchor,
                isCurrent,
            )
        }
    }

    override fun blockKey(index: Int): Any =
        blocksState?.slices?.getOrNull(index)?.key ?: "empty:$index"

    override fun blockContentType(index: Int): Any =
        blocksState?.contentType(index) ?: "markdown-empty"

    override fun anchorBlockIndex(anchor: String): Int? = blocksState?.resolveAnchorIndex(anchor)

    override fun expandAncestorsForAnchor(anchor: String) {
        blocksState?.expandAncestorsForAnchor(anchor)
    }

    @Composable
    override fun Block(index: Int, modifier: Modifier) {
        val state = blocksState ?: return
        val progress = revealProgress
        val revealing = revealActive?.value == true && progress != null
        NativeHtmlBlockItem(
            state = state,
            index = index,
            modifier = if (revealing) modifier.revealHeight { progress.value } else modifier,
            hostedSelection = LocalMarkdownSelectionHosted.current,
        )
    }

    @Composable
    override fun Fallback(modifier: Modifier) {
        val message = failureMessage ?: return
        BasicText(
            text = message,
            modifier = modifier.fillMaxWidth(),
            style =
                GlasmioTheme.textStyles.footnote.copy(color = GlasmioTheme.colors.secondaryContent),
        )
    }
}
