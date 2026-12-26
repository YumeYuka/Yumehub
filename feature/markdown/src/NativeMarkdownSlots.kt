package moe.yumeyuka.yumehub.feature.markdown

import android.net.Uri
import android.view.View
import android.widget.VideoView
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.github.panpf.sketch.SingletonSketch
import com.github.panpf.sketch.request.ImageResult
import io.github.neoruaa.glasmio.core.GlasmioTheme
import io.github.neoruaa.glasmio.ui.GlasmioButton
import io.github.neoruaa.glasmio.ui.GlasmioIconButton
import io.github.neoruaa.glasmio.ui.GlasmioSlider
import io.github.yumeyucca.lucide.*
import java.util.Locale
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.withContext
import moe.yumeyuka.markdown.compose.NativeHtmlIconRequest
import moe.yumeyuka.markdown.compose.NativeHtmlImageRequest
import moe.yumeyuka.markdown.compose.NativeHtmlMediaRequest
import moe.yumeyuka.markdown.compose.NativeHtmlSlots
import moe.yumeyuka.markdown.compose.NativeSvgImage
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.ui.component.AppIcon
import moe.yumeyuka.yumehub.ui.component.LoadFailureToast
import okhttp3.OkHttpClient
import org.koin.compose.koinInject

@Composable
internal fun rememberNativeMarkdownSlots(
    isCurrentDocument: () -> Boolean,
    isInteractive: () -> Boolean,
    mediaActive: Boolean,
    resourceRevision: Any? = null,
    cacheNamespace: String? = null,
    viewport: MarkdownImageViewport? = null,
): NativeHtmlSlots {
    val currentDocument by rememberUpdatedState(isCurrentDocument)
    val interactive by rememberUpdatedState(isInteractive)
    val latestMediaActive by rememberUpdatedState(mediaActive)
    val bitmapMotionAllowed by rememberUpdatedState(rememberMarkdownBitmapMotionAllowed())
    val resourceNamespace =
        cacheNamespace ?: remember(resourceRevision) { UUID.randomUUID().toString() }
    return remember(resourceRevision, resourceNamespace, viewport) {
        NativeHtmlSlots(
            handlesImageGestures = true,
            image = { request, modifier ->
                NativeMarkdownImage(
                    request,
                    modifier,
                    resourceRevision,
                    resourceNamespace,
                    { latestMediaActive },
                    { bitmapMotionAllowed },
                ) {
                    currentDocument()
                }
            },
            media = { request, modifier ->
                key(resourceRevision, request.url) {
                    NativeMarkdownMedia(request, modifier, latestMediaActive) { currentDocument() }
                }
            },
            icon = { request, modifier -> NativeMarkdownIcon(request, modifier) },
            actionButton = { request, modifier ->
                GlasmioButton(
                    modifier = modifier,
                    enabled = request.enabled && currentDocument() && interactive(),
                    onClick = { if (currentDocument() && interactive()) request.onClick() },
                    sampleBackdrop = false,
                ) {
                    BasicText(request.label, style = GlasmioTheme.textStyles.footnote)
                }
            },
            onBlockVisibility = viewport?.let { it::update },
            peekImageIntrinsicSize = { url ->
                NativeMarkdownImageMetaCache.peekIntrinsicSize(resourceNamespace, url)
            },
        )
    }
}

@Composable
private fun NativeMarkdownIcon(request: NativeHtmlIconRequest, modifier: Modifier) {
    val icon =
        when (request.name.removePrefix("octicon-")) {
            "info",
            "note" -> Lucide.Info
            "light-bulb",
            "lightbulb",
            "tip" -> Lucide.Lightbulb
            "report",
            "important" -> Lucide.MessageSquareWarning
            "alert",
            "warning" -> Lucide.TriangleAlert
            "stop",
            "caution" -> Lucide.OctagonAlert
            "chevron-down",
            "expanded",
            "disclosure-expanded" -> Lucide.ChevronDown
            "chevron-right",
            "collapsed",
            "disclosure-collapsed" -> Lucide.ChevronRight
            "copy" -> Lucide.Copy
            "check" -> Lucide.Check
            "link",
            "link-external" -> Lucide.Link
            "issue-opened" -> Lucide.CircleDot
            "issue-closed" -> Lucide.CircleCheck
            "skip" -> Lucide.CircleSlash
            "git-pull-request" -> Lucide.GitPullRequest
            "git-pull-request-closed" -> Lucide.GitPullRequestClosed
            "git-pull-request-draft" -> Lucide.GitPullRequestDraft
            "git-merge" -> Lucide.GitMerge
            "git-branch" -> Lucide.GitBranch
            "git-commit" -> Lucide.GitCommitHorizontal
            "code" -> Lucide.Code
            "file" -> Lucide.File
            "repo" -> Lucide.BookOpen
            "lock" -> Lucide.Lock
            "unlock" -> Lucide.LockOpen
            "pencil" -> Lucide.Pencil
            "quote" -> Lucide.Quote
            "tag" -> Lucide.Tag
            "x" -> Lucide.X
            "eye" -> Lucide.Eye
            "eye-closed",
            "eye-off" -> Lucide.EyeOff
            "shield",
            "shield-check" -> Lucide.ShieldCheck
            "package" -> Lucide.Package
            "terminal" -> Lucide.Terminal
            "database" -> Lucide.Database
            "server" -> Lucide.Server
            "globe" -> Lucide.Globe
            "star" -> Lucide.Star
            "rocket" -> Lucide.Rocket
            "zap" -> Lucide.Zap
            "bug" -> Lucide.Bug
            "bell" -> Lucide.Bell
            "tools" -> Lucide.Wrench
            "verified" -> Lucide.BadgeCheck
            "tasklist" -> Lucide.ListChecks
            "history" -> Lucide.Clock
            else -> Lucide.Info
        }
    AppIcon(
        imageVector = icon,
        contentDescription = request.contentDescription,
        size = request.size,
        tint = request.tint,
        modifier = modifier,
    )
}

@Composable
private fun NativeMarkdownImage(
    request: NativeHtmlImageRequest,
    modifier: Modifier,
    resourceRevision: Any?,
    resourceNamespace: String? = null,
    mediaActive: () -> Boolean,
    bitmapMotionAllowed: () -> Boolean,
    isCurrentDocument: () -> Boolean,
) {
    key(
        resourceRevision,
        resourceNamespace,
        request.nodeKey,
        request.url,
        request.fallbackUrl,
        request.svg,
    ) {
        var open by remember { mutableStateOf(false) }
        val latestActive by rememberUpdatedState(mediaActive)
        NativeMarkdownImageContent(
            request,
            modifier.imageViewerGestures(
                LocalAppStrings.current.Markdown.ViewImage,
                request.onOpenLink,
            ) {
                if (isCurrentDocument() && latestActive()) open = true
            },
            resourceRevision,
            resourceNamespace,
            mediaActive,
            bitmapMotionAllowed,
            open,
            { open = false },
            isCurrentDocument,
        )
    }
}

@Composable
private fun NativeMarkdownImageContent(
    request: NativeHtmlImageRequest,
    modifier: Modifier,
    resourceRevision: Any?,
    resourceNamespace: String? = null,
    mediaActive: () -> Boolean,
    bitmapMotionAllowed: () -> Boolean,
    viewerOpen: Boolean,
    dismissViewer: () -> Unit,
    isCurrentDocument: () -> Boolean,
) {
    if (!isCurrentDocument()) return
    val context = LocalContext.current
    val strings = LocalAppStrings.current
    val imageNamespace =
        resourceNamespace ?: remember(resourceRevision) { UUID.randomUUID().toString() }
    val client: OkHttpClient = koinInject()
    val svgMarkup = request.svg?.takeIf(String::isNotBlank)
    val primaryUrl =
        remember(request.url) { request.url.takeIf { nativeMarkdownHttpsUri(it) != null } }
    val fallbackUrl =
        remember(request.fallbackUrl) {
            request.fallbackUrl?.takeIf { nativeMarkdownHttpsUri(it) != null }
        }
    val sourceCacheKey =
        remember(imageNamespace, request.url, svgMarkup) {
            if (svgMarkup == null)
                NativeMarkdownImageMetaCache.remoteSourceKey(imageNamespace, request.url)
            else null
        }
    val initialSource =
        remember(sourceCacheKey, primaryUrl, svgMarkup) {
            sourceCacheKey?.let(NativeMarkdownImageMetaCache::getSource)
                ?: if (svgMarkup == null && primaryUrl != null && isKnownBitmapImageUrl(primaryUrl))
                    NativeMarkdownImageSource.Bitmap
                else NativeMarkdownImageSource.Loading
        }
    val source by
        produceState<NativeMarkdownImageSource>(
            initialSource,
            sourceCacheKey,
            fallbackUrl,
        ) {
            if (initialSource !== NativeMarkdownImageSource.Loading) {
                value = initialSource
                return@produceState
            }
            val resolved =
                when {
                    svgMarkup != null ->
                        withContext(Dispatchers.Default) {
                            val inlineKey =
                                NativeMarkdownImageMetaCache.inlineSourceKey(
                                    imageNamespace,
                                    svgMarkup,
                                )
                            NativeMarkdownImageMetaCache.getSource(inlineKey)
                                ?: parseNativeMarkdownSvg(svgMarkup).also {
                                    NativeMarkdownImageMetaCache.putSource(inlineKey, it)
                                }
                        }
                    primaryUrl == null -> NativeMarkdownImageSource.Failed
                    else ->
                        NativeMarkdownImageCoordinator.resolveRemoteSource(
                            client,
                            imageNamespace,
                            primaryUrl,
                            fallbackUrl,
                            context.applicationContext,
                        )
                }
            value = resolved
        }
    when (val loaded = source) {
        is NativeMarkdownImageSource.Svg -> {
            NativeMarkdownSvgPresentation(
                loaded,
                request,
                modifier,
                mediaActive,
                viewerOpen,
                dismissViewer,
                isCurrentDocument,
            )
            return
        }
        NativeMarkdownImageSource.Loading -> {
            // 探测 SVG 期间保留布局占位，不让 Sketch 抢先重复下载或误报内联 SVG 失败。
            Box(modifier)
            return
        }
        NativeMarkdownImageSource.Failed -> {
            val current by rememberUpdatedState(isCurrentDocument)
            val latest by rememberUpdatedState(request)
            LaunchedEffect(request.url, imageNamespace) {
                if (current()) latest.onError?.invoke(strings.Markdown.ImageLoadFailed)
            }
            BasicText(
                request.alt ?: strings.Markdown.ImageLoadFailed,
                modifier,
                style = GlasmioTheme.textStyles.footnote,
            )
            return
        }
        NativeMarkdownImageSource.Bitmap -> Unit
    }
    val currentDocument by rememberUpdatedState(isCurrentDocument)
    val latestRequest by rememberUpdatedState(request)
    val contentScale =
        if (
            request.width?.let { it.isFinite() && it > 0f } == true &&
                request.height?.let { it.isFinite() && it > 0f } == true
        )
            ContentScale.FillBounds
        else ContentScale.Fit
    if (primaryUrl == null) {
        LaunchedEffect(request.url, resourceRevision) {
            if (currentDocument()) latestRequest.onError?.invoke(strings.Markdown.ImageLoadFailed)
        }
        BasicText(
            request.alt ?: strings.Markdown.ImageLoadFailed,
            modifier = modifier,
            style = GlasmioTheme.textStyles.footnote,
        )
        return
    }
    val initialUrl =
        remember(imageNamespace, primaryUrl, fallbackUrl) {
            NativeMarkdownImageMetaCache.getResolvedUrl(imageNamespace, primaryUrl)?.takeIf {
                it == primaryUrl || it == fallbackUrl
            } ?: primaryUrl
        }
    var currentUrl by
        remember(imageNamespace, primaryUrl, fallbackUrl) { mutableStateOf(initialUrl) }
    key(imageNamespace, currentUrl) {
        val url = currentUrl
        val result by
            produceState<ImageResult?>(null, context.applicationContext, resourceRevision) {
                val appContext = context.applicationContext
                value =
                    SingletonSketch.get(appContext)
                        .execute(
                            nativeMarkdownImageRequest(appContext, url, imageNamespace),
                        )
            }
        val success = result as? ImageResult.Success
        val failed = result as? ImageResult.Error
        val svg = (success?.image as? MarkdownSvgSketchImage)?.source
        LaunchedEffect(result) {
            if (!currentDocument()) return@LaunchedEffect
            if (success != null) {
                if (svg != null) {
                    NativeMarkdownImageMetaCache.putSource(
                        NativeMarkdownImageMetaCache.remoteSourceKey(imageNamespace, url),
                        svg,
                    )
                } else {
                    val size = IntSize(success.imageInfo.width, success.imageInfo.height)
                    NativeMarkdownImageMetaCache.putBitmapSize(imageNamespace, url, size)
                    latestRequest.onIntrinsicSize?.invoke(size.width, size.height)
                }
                NativeMarkdownImageMetaCache.putResolvedUrl(imageNamespace, primaryUrl, url)
            } else if (failed != null) {
                if (url == primaryUrl && fallbackUrl != null && fallbackUrl != primaryUrl) {
                    currentUrl = fallbackUrl
                } else {
                    latestRequest.onError?.invoke(strings.Markdown.ImageLoadFailed)
                }
            }
        }
        if (svg != null) {
            NativeMarkdownSvgPresentation(
                svg,
                request,
                modifier,
                mediaActive,
                viewerOpen,
                dismissViewer,
                isCurrentDocument,
            )
        } else {
            NativeMarkdownBitmapPresentation(
                success?.image,
                success?.imageInfo?.let { IntSize(it.width, it.height) },
                request.alt,
                modifier,
                contentScale,
                viewerOpen,
                dismissViewer,
                isCurrentDocument,
                active = { mediaActive() && bitmapMotionAllowed() },
            )
            if (failed != null && url == (fallbackUrl ?: primaryUrl) && currentDocument()) {
                LoadFailureToast(failed, strings.Markdown.ImageLoadFailed)
            }
        }
    }
}

@Composable
private fun NativeMarkdownSvgPresentation(
    source: NativeMarkdownImageSource.Svg,
    request: NativeHtmlImageRequest,
    modifier: Modifier,
    mediaActive: () -> Boolean,
    viewerOpen: Boolean,
    dismissViewer: () -> Unit,
    isCurrentDocument: () -> Boolean,
) {
    val failure = LocalAppStrings.current.Markdown.ImageLoadFailed
    val style = GlasmioTheme.textStyles.footnote
    NativeSvgImage(
        source.image,
        request,
        modifier,
        active = !viewerOpen && mediaActive(),
        isCurrentDocument = isCurrentDocument,
        failureText = failure,
        failureStyle = style,
    )
    if (viewerOpen) {
        MarkdownImageViewer(dismissViewer, isCurrentDocument) { target, report ->
            NativeSvgImage(
                source.image,
                request.copy(
                    width = null,
                    height = null,
                    inline = false,
                    onIntrinsicSize = report,
                    onError = null,
                ),
                target,
                active = mediaActive(),
                isCurrentDocument = isCurrentDocument,
                failureText = failure,
                failureStyle = style,
            )
        }
    }
}

/** 播放状态属于当前文档；隐藏、后台和账号失效均暂停，销毁时释放原生播放器。 */
@Composable
private fun NativeMarkdownMedia(
    request: NativeHtmlMediaRequest,
    modifier: Modifier,
    active: Boolean,
    isCurrentDocument: () -> Boolean,
) {
    val strings = LocalAppStrings.current
    val currentDocument by rememberUpdatedState(isCurrentDocument)
    val latestRequest by rememberUpdatedState(request)
    val url = request.url.takeIf { nativeMarkdownHttpsUri(it) != null }
    if (url == null) {
        LaunchedEffect(request.url) {
            if (currentDocument()) latestRequest.onError?.invoke(strings.Markdown.MediaLoadFailed)
        }
        if (active && currentDocument())
            LoadFailureToast(request.url, strings.Markdown.MediaLoadFailed)
        return
    }
    NativeMarkdownMediaPlayer(request, Uri.parse(url), modifier, active, isCurrentDocument)
}

/** URI 由宿主先验证；分离播放器，允许仪器测试用本地资源验证同一条原生播放链路。 */
@Composable
internal fun NativeMarkdownMediaPlayer(
    request: NativeHtmlMediaRequest,
    source: Uri,
    modifier: Modifier,
    active: Boolean,
    isCurrentDocument: () -> Boolean,
) {
    val strings = LocalAppStrings.current
    val currentDocument by rememberUpdatedState(isCurrentDocument)
    val latestRequest by rememberUpdatedState(request)
    val latestActive by rememberUpdatedState(active)
    var view by remember(request.url) { mutableStateOf<VideoView?>(null) }
    var prepared by remember(request.url) { mutableStateOf(false) }
    var playing by remember(request.url) { mutableStateOf(false) }
    var hasPlayed by remember(request.url) { mutableStateOf(false) }
    var failed by remember(request.url) { mutableStateOf(false) }
    var duration by remember(request.url) { mutableIntStateOf(0) }
    var position by remember(request.url) { mutableIntStateOf(0) }
    var ratio by remember(request.url) { mutableFloatStateOf(16f / 9f) }
    LaunchedEffect(active, view, prepared) {
        if (!active || !currentDocument()) {
            view?.pause()
            playing = false
        } else if (prepared && latestRequest.autoplay && latestRequest.muted && !playing) {
            view?.let { player ->
                hasPlayed = true
                player.start()
                playing = player.isPlaying
            }
        }
    }
    LaunchedEffect(playing, active, view) {
        while (isActive && playing && active && currentDocument()) {
            view?.let { player ->
                position = player.currentPosition.coerceAtLeast(0)
                duration = player.duration.coerceAtLeast(0)
                playing = player.isPlaying
            }
            delay(250)
        }
    }
    Column(modifier) {
        Box(
            if (request.audio) Modifier.fillMaxWidth().height(1.dp).clearAndSetSemantics {}
            else Modifier.fillMaxWidth().aspectRatio(ratio).heightIn(max = 600.dp),
        ) {
            key(source) {
                AndroidView(
                    modifier = Modifier.fillMaxSize(),
                    factory = { context ->
                        VideoView(context).also { candidate ->
                            candidate.importantForAccessibility =
                                View.IMPORTANT_FOR_ACCESSIBILITY_NO
                            candidate.setOnPreparedListener { media ->
                                if (view === candidate && currentDocument()) {
                                    prepared = true
                                    failed = false
                                    media.isLooping = latestRequest.loop
                                    val volume = if (latestRequest.muted) 0f else 1f
                                    media.setVolume(volume, volume)
                                    duration = media.duration.coerceAtLeast(0)
                                    if (media.videoWidth > 0 && media.videoHeight > 0) {
                                        ratio = media.videoWidth.toFloat() / media.videoHeight
                                    }
                                    if (!latestActive) candidate.pause()
                                    else if (latestRequest.autoplay && latestRequest.muted) {
                                        hasPlayed = true
                                        candidate.start()
                                        playing = candidate.isPlaying
                                    }
                                }
                            }
                            candidate.setOnCompletionListener {
                                if (view === candidate && currentDocument()) {
                                    playing = false
                                    position = duration
                                }
                            }
                            candidate.setOnErrorListener { _, _, _ ->
                                if (view === candidate && currentDocument()) {
                                    failed = true
                                    playing = false
                                    latestRequest.onError?.invoke(strings.Markdown.MediaLoadFailed)
                                }
                                true
                            }
                            view = candidate
                            candidate.setVideoURI(source)
                        }
                    },
                    update = { candidate -> if (!active || !currentDocument()) candidate.pause() },
                    onRelease = { candidate ->
                        if (view === candidate) view = null
                        candidate.stopPlayback()
                    },
                )
            }
            val posterUrl = request.posterUrl
            if (!request.audio && !hasPlayed && posterUrl != null) {
                val motionAllowed = rememberMarkdownBitmapMotionAllowed()
                NativeMarkdownImage(
                    request = NativeHtmlImageRequest(url = posterUrl),
                    modifier = Modifier.fillMaxSize(),
                    resourceRevision = request.url,
                    mediaActive = { active },
                    bitmapMotionAllowed = { motionAllowed },
                    isCurrentDocument = isCurrentDocument,
                )
            }
        }
        if (failed) {
            if (active && currentDocument())
                LoadFailureToast(request.url, strings.Markdown.MediaLoadFailed)
        } else if (request.controls) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                GlasmioIconButton(
                    enabled = active && prepared && currentDocument(),
                    onClick = {
                        val player = view
                        if (player != null && active && prepared && currentDocument()) {
                            if (playing) player.pause()
                            else {
                                hasPlayed = true
                                player.start()
                            }
                            playing = player.isPlaying
                        }
                    },
                    sampleBackdrop = false,
                ) {
                    AppIcon(
                        imageVector = if (playing) Lucide.Pause else Lucide.Play,
                        contentDescription =
                            if (playing) strings.Markdown.PauseMedia
                            else strings.Markdown.PlayMedia,
                    )
                }
                GlasmioSlider(
                    value = position.toFloat().coerceIn(0f, duration.coerceAtLeast(1).toFloat()),
                    onValueChange = { target ->
                        if (active && prepared && currentDocument()) {
                            position = target.toInt().coerceIn(0, duration)
                            view?.seekTo(position)
                        }
                    },
                    valueRange = 0f..duration.coerceAtLeast(1).toFloat(),
                    enabled = active && prepared && duration > 0 && currentDocument(),
                    modifier =
                        Modifier.weight(1f).semantics {
                            contentDescription = strings.Markdown.MediaProgress
                        },
                )
                BasicText(
                    text = nativeMediaTime(position) + " / " + nativeMediaTime(duration),
                    modifier = Modifier.padding(start = 8.dp),
                    style = GlasmioTheme.textStyles.caption1,
                )
            }
        }
    }
}

@Composable
internal fun rememberNativeMarkdownResumed(): Boolean {
    val owner = LocalLifecycleOwner.current
    var resumed by
        remember(owner) {
            mutableStateOf(owner.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED))
        }
    DisposableEffect(owner) {
        val observer = LifecycleEventObserver { _, _ ->
            resumed = owner.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)
        }
        owner.lifecycle.addObserver(observer)
        onDispose { owner.lifecycle.removeObserver(observer) }
    }
    return resumed
}

private fun nativeMediaTime(milliseconds: Int): String {
    val seconds = milliseconds.coerceAtLeast(0) / 1000
    return if (seconds >= 3600) {
        String.format(Locale.ROOT, "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    } else {
        String.format(Locale.ROOT, "%d:%02d", seconds / 60, seconds % 60)
    }
}
