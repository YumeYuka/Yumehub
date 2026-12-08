package moe.yumeyuka.yumehub.feature.markdown

import java.io.IOException
import kotlin.coroutines.resume
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import moe.yumeyuka.markdown.core.SanitizedSvgDocument
import moe.yumeyuka.markdown.core.SvgResponseKind
import moe.yumeyuka.markdown.core.classifySvgResponse
import moe.yumeyuka.markdown.core.sanitizeSvgDocument
import okhttp3.Call
import okhttp3.Callback
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response

internal sealed interface NativeMarkdownImageSource {
    data object Loading : NativeMarkdownImageSource

    data object Bitmap : NativeMarkdownImageSource

    data object Failed : NativeMarkdownImageSource

    data class Svg(val document: SanitizedSvgDocument) : NativeMarkdownImageSource
}

internal fun isKnownBitmapImageUrl(url: String): Boolean {
    val path = url.substringBefore('?').substringBefore('#')
    return BitmapPath.matches(path)
}

/** Skips the full download for bitmaps: GET is reserved for URLs that really carry SVG. */
internal suspend fun probeNativeMarkdownImageSource(
    client: OkHttpClient,
    url: String,
): NativeMarkdownImageSource {
    val path = url.substringBefore('?').substringBefore('#')
    if (SvgPath.matches(path)) {
        return loadNativeMarkdownImageSource(client, url)
    }
    if (BitmapPath.matches(path)) return NativeMarkdownImageSource.Bitmap
    val contentType = headContentType(client, url)
    if (contentType == null) {
        // 许多动态 SVG 接口不支持 HEAD 或返回 405，改为受限 GET 前缀探测。
        return loadNativeMarkdownImageSource(client, url)
    }
    val type = contentType.substringBefore(';').trim()
    return if (type.equals("image/svg+xml", true) || !type.startsWith("image/", true)) {
        loadNativeMarkdownImageSource(client, url)
    } else {
        NativeMarkdownImageSource.Bitmap
    }
}

private suspend fun headContentType(client: OkHttpClient, url: String): String? =
    suspendCancellableCoroutine { continuation ->
        val call =
            client
                .newBuilder()
                .followSslRedirects(false)
                .build()
                .newCall(
                    Request.Builder().url(url).head().build(),
                )
        continuation.invokeOnCancellation { call.cancel() }
        call.enqueue(
            object : Callback {
                override fun onFailure(call: Call, e: IOException) {
                    if (continuation.isActive) continuation.resume(null)
                }

                override fun onResponse(call: Call, response: Response) {
                    val contentType = response.use {
                        if (it.isSuccessful) it.header("Content-Type") else null
                    }
                    if (continuation.isActive) continuation.resume(contentType)
                }
            },
        )
    }

private val SvgPath = Regex(".*\\.svg", RegexOption.IGNORE_CASE)
private val BitmapPath =
    Regex(".*\\.(?:png|jpe?g|gif|webp|bmp|avif|ico|apng)", RegexOption.IGNORE_CASE)

/** The probe owns the same call/body that supplies an SVG; no second SVG request or URL cache. */
internal suspend fun loadNativeMarkdownImageSource(
    client: OkHttpClient,
    url: String,
): NativeMarkdownImageSource {
    val call =
        client
            .newBuilder()
            .followSslRedirects(false)
            .build()
            .newCall(
                Request.Builder().url(url).header("Accept", "image/svg+xml, image/*;q=0.8").build(),
            )
    return suspendCancellableCoroutine { continuation ->
        // This remains installed while onResponse reads the bounded body, not just until headers.
        continuation.invokeOnCancellation { call.cancel() }
        call.enqueue(
            object : Callback {
                override fun onFailure(call: Call, e: IOException) {
                    if (continuation.isActive) continuation.resume(NativeMarkdownImageSource.Failed)
                }

                override fun onResponse(call: Call, response: Response) {
                    val result =
                        try {
                            response.use {
                                if (
                                    !it.isSuccessful ||
                                        nativeMarkdownHttpsUri(it.request.url.toString()) == null
                                ) {
                                    return@use NativeMarkdownImageSource.Failed
                                }
                                val body = it.body
                                val source = body.source()
                                source.request(8192)
                                val prefix =
                                    source.buffer
                                        .snapshot(minOf(source.buffer.size, 8192).toInt())
                                        .utf8()
                                when (
                                    classifySvgResponse(
                                        true,
                                        it.header("Content-Type"),
                                        prefix,
                                        body.contentLength(),
                                    )
                                ) {
                                    SvgResponseKind.FAILURE -> NativeMarkdownImageSource.Failed
                                    SvgResponseKind.BITMAP -> NativeMarkdownImageSource.Bitmap
                                    SvgResponseKind.SVG -> {
                                        source.request(1_000_001)
                                        if (source.buffer.size > 1_000_000)
                                            return@use NativeMarkdownImageSource.Failed
                                        val markup =
                                            source.readString(
                                                body.contentType()?.charset(Charsets.UTF_8)
                                                    ?: Charsets.UTF_8,
                                            )
                                        sanitizeSvgDocument(markup)
                                            ?.let(NativeMarkdownImageSource::Svg)
                                            ?: NativeMarkdownImageSource.Failed
                                    }
                                }
                            }
                        } catch (cancelled: CancellationException) {
                            throw cancelled
                        } catch (_: IOException) {
                            NativeMarkdownImageSource.Failed
                        }
                    if (continuation.isActive) continuation.resume(result)
                }
            },
        )
    }
}

internal suspend fun parseNativeMarkdownSvg(source: String): NativeMarkdownImageSource =
    withContext(Dispatchers.Default) {
        sanitizeSvgDocument(source)?.let(NativeMarkdownImageSource::Svg)
            ?: NativeMarkdownImageSource.Failed
    }
