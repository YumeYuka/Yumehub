package moe.yumeyuka.yumehub.feature.markdown

import android.content.Context
import android.graphics.Bitmap
import android.util.LruCache
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.foundation.Image
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.viewinterop.AndroidView
import com.hashsequence.coilresvg.SvgRenderer
import io.github.neoruaa.glasmio.core.GlasmioTheme
import java.io.ByteArrayInputStream
import java.nio.ByteBuffer
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import moe.yumeyuka.markdown.compose.NativeHtmlImageRequest
import moe.yumeyuka.markdown.core.SanitizedSvgDocument
import moe.yumeyuka.markdown.core.resolveSvgIntrinsicDimensions
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.ui.component.RetainVisibleMarkdownCard

internal object SvgBitmapCache {
    private val bitmaps =
        object : LruCache<String, ImageBitmap>(12 * 1024 * 1024) {
            override fun sizeOf(key: String, value: ImageBitmap): Int =
                value.width * value.height * 4
        }

    fun get(key: String): ImageBitmap? = bitmaps.get(key)

    fun render(markup: String, pixels: SvgPixelSize): ImageBitmap? =
        try {
            SvgRenderer.fromData(markup.toByteArray(Charsets.UTF_8)).use { renderer ->
                // render(w,h) scales the parsed tree to exactly these pixels, not by a density
                // factor.
                // resvg loads Android's /system/fonts itself and returns premultiplied RGBA bytes.
                val result = renderer.render(pixels.width.toUInt(), pixels.height.toUInt())
                Bitmap.createBitmap(pixels.width, pixels.height, Bitmap.Config.ARGB_8888)
                    .apply {
                        copyPixelsFromBuffer(ByteBuffer.wrap(result.pixels))
                    }
                    .asImageBitmap()
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            null
        }

    fun put(key: String, bitmap: ImageBitmap) {
        bitmaps.put(key, bitmap)
    }
}

private sealed interface SvgRenderState {
    data object Loading : SvgRenderState

    data object Failed : SvgRenderState

    data class Ready(val bitmap: ImageBitmap) : SvgRenderState
}

@Composable
internal fun NativeMarkdownSvgImage(
    request: NativeHtmlImageRequest,
    modifier: Modifier,
    document: SanitizedSvgDocument,
    isCurrentDocument: () -> Boolean,
) {
    if (!isCurrentDocument()) return
    val strings = LocalAppStrings.current
    val currentDocument by rememberUpdatedState(isCurrentDocument)
    val latestRequest by rememberUpdatedState(request)
    val dimensions =
        remember(document, request.width, request.height) {
            resolveSvgIntrinsicDimensions(document)
                ?: run {
                    val width = request.width?.takeIf { it.isFinite() && it > 0f }
                    val height = request.height?.takeIf { it.isFinite() && it > 0f }
                    when {
                        width != null && height != null -> width to height
                        width != null -> width to width
                        height != null -> height to height
                        else -> null
                    }
                }
        }
    if (dimensions == null) {
        LaunchedEffect(document) {
            if (currentDocument()) latestRequest.onError?.invoke(strings.Markdown.ImageLoadFailed)
        }
        SvgFallbackText(request, modifier, strings.Markdown.ImageLoadFailed)
        return
    }
    var intrinsicReported by remember(document) { mutableStateOf(false) }
    var useBrowserFallback by remember(document) { mutableStateOf(false) }
    if (document.requiresBrowser || useBrowserFallback) {
        var browserFailed by remember(document) { mutableStateOf(false) }
        if (browserFailed) {
            LaunchedEffect(document) {
                if (currentDocument())
                    latestRequest.onError?.invoke(strings.Markdown.ImageLoadFailed)
            }
            SvgFallbackText(request, modifier, strings.Markdown.ImageLoadFailed)
            return
        }
        LaunchedEffect(document) {
            if (currentDocument() && !intrinsicReported) {
                intrinsicReported = true
                latestRequest.onIntrinsicSize?.invoke(
                    svgBoundarySize(dimensions.first),
                    svgBoundarySize(dimensions.second),
                )
            }
        }
        val isDark = GlasmioTheme.colors.isDark
        key(document, isDark) {
            NativeMarkdownAnimatedSvg(
                document = document,
                cssWidth = dimensions.first,
                cssHeight = dimensions.second,
                dark = isDark,
                modifier = modifier,
            ) {
                browserFailed = true
            }
        }
        return
    }
    val density = LocalDensity.current.density
    val pixels =
        remember(dimensions, density) { svgPixelSize(dimensions.first, dimensions.second, density) }
    val contentHash = remember(document) { svgContentHash(document.markup) }
    val cacheKey = remember(contentHash, pixels) { svgCacheKeyFromHash(contentHash, pixels) }
    // A new pixel target must not briefly expose the previous document's bitmap or failure.
    key(cacheKey) {
        val initialRender =
            remember(cacheKey) {
                SvgBitmapCache.get(cacheKey)?.let(SvgRenderState::Ready) ?: SvgRenderState.Loading
            }
        val rendered by
            produceState<SvgRenderState>(initialRender, cacheKey) {
                if (initialRender is SvgRenderState.Ready) {
                    value = initialRender
                    return@produceState
                }
                val bitmap =
                    SvgBitmapCache.get(cacheKey)
                        ?: withContext(Dispatchers.Default) {
                            SvgBitmapCache.render(document.markup, pixels)?.also {
                                SvgBitmapCache.put(cacheKey, it)
                            }
                        }
                value = bitmap?.let(SvgRenderState::Ready) ?: SvgRenderState.Failed
            }
        LaunchedEffect(rendered) {
            if (!currentDocument()) return@LaunchedEffect
            when (rendered) {
                is SvgRenderState.Ready ->
                    if (!intrinsicReported) {
                        intrinsicReported = true
                        latestRequest.onIntrinsicSize?.invoke(
                            svgBoundarySize(dimensions.first),
                            svgBoundarySize(dimensions.second),
                        )
                    }
                SvgRenderState.Failed -> useBrowserFallback = true
                SvgRenderState.Loading -> Unit
            }
        }
        when (val image = rendered) {
            is SvgRenderState.Ready ->
                Image(image.bitmap, request.alt, modifier, contentScale = ContentScale.Fit)
            SvgRenderState.Failed -> Unit
            SvgRenderState.Loading -> Unit
        }
    }
}

@Composable
private fun SvgFallbackText(request: NativeHtmlImageRequest, modifier: Modifier, failure: String) {
    BasicText(request.alt ?: failure, modifier, style = GlasmioTheme.textStyles.footnote)
}

/** 仅展示动态 SVG，不截获触摸，确保页面滚动、横滑和外层链接点击正常透传。 */
private class NonInteractiveSvgWebView(context: Context) : WebView(context) {
    override fun onInterceptTouchEvent(ev: MotionEvent?): Boolean = false

    override fun onTouchEvent(event: MotionEvent?): Boolean = false
}

/** Only browser-required SVG enters this isolated, non-interactive view. */
@Composable
private fun NativeMarkdownAnimatedSvg(
    document: SanitizedSvgDocument,
    cssWidth: Float,
    cssHeight: Float,
    dark: Boolean,
    modifier: Modifier,
    onError: () -> Unit,
) {
    // 固定当前 LazyColumn 条目，滑出视口时不摘除或销毁 WebView，滑回时无缝继续播放且不白屏。
    RetainVisibleMarkdownCard(visibleAndReady = true)
    val html =
        remember(document, cssWidth, cssHeight, dark) {
            svgViewportHtml(document.markup, cssWidth, cssHeight, dark)
        }
    val latestError by rememberUpdatedState(onError)
    AndroidView(
        factory = { context ->
            NonInteractiveSvgWebView(context).apply {
                layoutParams =
                    ViewGroup.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT,
                        ViewGroup.LayoutParams.MATCH_PARENT,
                    )
                // 使用独立硬件离屏纹理层，既保持 Chromium GPU 动效正常渲染，又避免原始
                // WebViewFunctor 与页面玻璃背景采样（LayerBackdrop / RenderEffect）冲突闪烁。
                setLayerType(View.LAYER_TYPE_HARDWARE, null)
                setBackgroundColor(android.graphics.Color.TRANSPARENT)
                settings.apply {
                    javaScriptEnabled = false
                    javaScriptCanOpenWindowsAutomatically = false
                    blockNetworkLoads = true
                    allowFileAccess = false
                    allowContentAccess = false
                    domStorageEnabled = false
                    setSupportMultipleWindows(false)
                    setSupportZoom(false)
                    builtInZoomControls = false
                    displayZoomControls = false
                    textZoom = 100
                    minimumFontSize = 1
                    minimumLogicalFontSize = 1
                    layoutAlgorithm = android.webkit.WebSettings.LayoutAlgorithm.NORMAL
                    useWideViewPort = false
                    loadWithOverviewMode = false
                    mixedContentMode = android.webkit.WebSettings.MIXED_CONTENT_NEVER_ALLOW
                }
                webViewClient =
                    object : WebViewClient() {
                        override fun shouldOverrideUrlLoading(
                            view: WebView?,
                            request: WebResourceRequest?,
                        ): Boolean = true

                        @Deprecated("Legacy WebView callback")
                        override fun shouldOverrideUrlLoading(
                            view: WebView?,
                            url: String?,
                        ): Boolean = true

                        override fun onReceivedError(
                            view: WebView?,
                            request: WebResourceRequest,
                            error: WebResourceError?,
                        ) {
                            if (request.isForMainFrame) latestError()
                        }

                        override fun shouldInterceptRequest(
                            view: WebView?,
                            request: WebResourceRequest,
                        ): WebResourceResponse? {
                            // The document itself must load; data fonts and images are the
                            // only surviving subresources. Never navigate SVG links.
                            if (request.isForMainFrame) return null
                            if (request.url.scheme == "data") return null
                            return WebResourceResponse(
                                "text/plain",
                                "utf-8",
                                ByteArrayInputStream(byteArrayOf()),
                            )
                        }
                    }
                isVerticalScrollBarEnabled = false
                isHorizontalScrollBarEnabled = false
                overScrollMode = View.OVER_SCROLL_NEVER
                isFocusable = false
                isFocusableInTouchMode = false
                isClickable = false
                isLongClickable = false
                isScrollContainer = false
                isNestedScrollingEnabled = false
                // Exactly one initial load; AndroidView.update must not rewind animation.
                loadDataWithBaseURL(null, html, "text/html", "utf-8", null)
            }
        },
        modifier = modifier,
        onRelease = { web ->
            web.stopLoading()
            web.destroy()
        },
    )
}
