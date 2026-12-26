package moe.yumeyuka.yumehub.feature.markdown

import com.github.panpf.sketch.Image
import com.github.panpf.sketch.decode.Decoder
import com.github.panpf.sketch.decode.ImageInfo
import com.github.panpf.sketch.fetch.FetchResult
import com.github.panpf.sketch.request.ImageData
import com.github.panpf.sketch.request.RequestContext
import com.github.panpf.sketch.util.Size
import java.io.IOException
import java.util.WeakHashMap
import kotlin.coroutines.resume
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import moe.yumeyuka.markdown.compose.NativeSvgSource
import moe.yumeyuka.markdown.core.SanitizedSvgDocument
import moe.yumeyuka.markdown.core.SvgResponseKind
import moe.yumeyuka.markdown.core.classifySvgResponse
import moe.yumeyuka.markdown.core.sanitizeSvgDocument
import okhttp3.Call
import okhttp3.Callback
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okio.buffer

internal sealed interface NativeMarkdownImageSource {
    data object Loading : NativeMarkdownImageSource

    data object Bitmap : NativeMarkdownImageSource

    data object Failed : NativeMarkdownImageSource

    data class Svg(val document: SanitizedSvgDocument) : NativeMarkdownImageSource {
        val image = NativeSvgSource(document)
    }
}

internal fun isKnownBitmapImageUrl(url: String): Boolean {
    val uri = nativeMarkdownHttpsUri(url) ?: return false
    val name = uri.path.orEmpty().substringAfterLast('/')
    val extension = name.substringAfterLast('.', "").lowercase()
    return extension in BitmapExtensions ||
        (extension.isEmpty() && uri.host.lowercase() in KnownBitmapHosts)
}

/**
 * 已知位图地址直接交给 Sketch 单次下载；无后缀或 .svg 地址直接走单次受限 GET， 避免额外 HEAD 往返以及 S3 签名地址（如 user-attachments）对 HEAD
 * 返回 403/405。
 */
internal suspend fun probeNativeMarkdownImageSource(
    client: OkHttpClient,
    url: String,
    namespace: String,
    disk: MarkdownSvgDiskCache?,
): NativeMarkdownImageSource {
    if (isKnownBitmapImageUrl(url)) return NativeMarkdownImageSource.Bitmap
    disk?.read(namespace, url)?.let {
        return NativeMarkdownImageSource.Svg(it)
    }
    var ttlMillis = 0L
    val source = loadNativeMarkdownImageSource(client, url) { ttlMillis = it }
    currentCoroutineContext().ensureActive()
    if (source is NativeMarkdownImageSource.Svg && ttlMillis > 0L) {
        disk?.write(namespace, url, source.document, ttlMillis)
    }
    return source
}

private val BitmapExtensions =
    setOf("png", "jpg", "jpeg", "gif", "webp", "bmp", "avif", "ico", "apng")
private val KnownBitmapHosts =
    setOf(
        "avatars.githubusercontent.com",
        "user-images.githubusercontent.com",
        "private-user-images.githubusercontent.com",
    )

private val noSslRedirectClients = WeakHashMap<OkHttpClient, OkHttpClient>()

private fun noSslRedirectClient(base: OkHttpClient): OkHttpClient =
    synchronized(noSslRedirectClients) {
        noSslRedirectClients.getOrPut(base) {
            base.newBuilder().followSslRedirects(false).build()
        }
    }

private fun Response.svgTtlMillis(): Long {
    val policy = cacheControl
    if (policy.noStore || policy.noCache || priorResponse != null || header("Vary") == "*")
        return 0L
    val lifetime =
        if (policy.maxAgeSeconds >= 0) policy.maxAgeSeconds * 1000L
        else headers.getDate("Expires")?.let { it.time - System.currentTimeMillis() } ?: 300_000L
    val age = header("Age")?.toLongOrNull()?.coerceIn(0L, 3600L) ?: 0L
    return lifetime.coerceIn(0L, 3_600_000L) - age * 1000L
}

/** The probe owns the same call/body that supplies an SVG; no second SVG request or URL cache. */
internal suspend fun loadNativeMarkdownImageSource(
    client: OkHttpClient,
    url: String,
    allowDisk: (Long) -> Unit = {},
): NativeMarkdownImageSource {
    val call =
        noSslRedirectClient(client)
            .newCall(
                Request.Builder()
                    .url(url)
                    .header("Accept", "image/svg+xml, image/*;q=0.9, */*;q=0.8")
                    .build(),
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
                                        it.header("Content-Type") ?: body.contentType()?.toString(),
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
                                        allowDisk(it.svgTtlMillis())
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

/** Inspect Sketch's actual bytes too: an HTTPS path suffix is a routing hint, not a type. */
internal data object MarkdownSvgSketchDecoder : Decoder.Factory {
    override val key: String = "MarkdownSvgSketchDecoder"
    override val sortWeight: Int = 1

    override fun create(requestContext: RequestContext, fetchResult: FetchResult): Decoder? {
        val header = fetchResult.headerBytes
        // Only XML can take this route. Don't UTF-8 scan binary formats or trust their MIME label.
        val start =
            if (
                header.getOrNull(0) == 0xef.toByte() &&
                    header.getOrNull(1) == 0xbb.toByte() &&
                    header.getOrNull(2) == 0xbf.toByte()
            )
                3
            else 0
        val first = (start until header.size).firstOrNull { header[it] !in XmlWhitespace }
        if (first != null && header[first] != '<'.code.toByte()) return null
        if (header.isEmpty()) return null
        val data = fetchResult.dataSource
        val image =
            data.openSource().buffer().use { stream ->
                stream.request(8192)
                val prefix = stream.buffer.snapshot(minOf(stream.buffer.size, 8192L).toInt()).utf8()
                if (
                    classifySvgResponse(true, fetchResult.mimeType, prefix, -1) !=
                        SvgResponseKind.SVG
                ) {
                    return null
                }
                if (stream.request(1_000_001))
                    throw IOException("SVG exceeds the Markdown size limit")
                val document =
                    sanitizeSvgDocument(stream.readUtf8())
                        ?: throw IOException("Invalid Markdown SVG")
                MarkdownSvgSketchImage(NativeMarkdownImageSource.Svg(document))
            }
        val info = ImageInfo(image.width, image.height, "image/svg+xml")
        return object : Decoder {
            override suspend fun getImageInfo(): ImageInfo = info

            override suspend fun decode(): ImageData =
                ImageData(
                    image,
                    info,
                    data.dataFrom,
                    requestContext.computeResize(Size(info.width, info.height)),
                    null,
                    null,
                )
        }
    }
}

internal class MarkdownSvgSketchImage(val source: NativeMarkdownImageSource.Svg) : Image {
    override val width: Int
        get() = source.image.intrinsicSize?.width ?: 300

    override val height: Int
        get() = source.image.intrinsicSize?.height ?: 150

    override val byteCount: Long
        get() = source.document.markup.length * 2L

    // Only the SVG source cache accounts for timelines and poster markup.
    override val shareable: Boolean
        get() = false

    override fun checkValid(): Boolean = true

    // This is a per-request carrier, not a shareable decoded bitmap. Don't log the SVG body.
    override fun equals(other: Any?): Boolean = this === other

    override fun hashCode(): Int = System.identityHashCode(this)

    override fun toString(): String = "MarkdownSvgSketchImage(${width}x$height)"
}

private val XmlWhitespace = byteArrayOf(9, 10, 13, 32)

internal suspend fun parseNativeMarkdownSvg(source: String): NativeMarkdownImageSource =
    withContext(Dispatchers.Default) {
        sanitizeSvgDocument(source)?.let(NativeMarkdownImageSource::Svg)
            ?: NativeMarkdownImageSource.Failed
    }
