package moe.yumeyuka.yumehub.feature.markdown

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.drawable.Animatable
import android.graphics.drawable.Drawable
import android.net.Uri
import android.util.Base64
import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.test.platform.app.InstrumentationRegistry
import com.github.panpf.sketch.DrawableImage
import com.github.panpf.sketch.Sketch
import com.github.panpf.sketch.request.ImageResult
import java.io.ByteArrayOutputStream
import java.io.DataOutputStream
import java.io.File
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import java.util.zip.CRC32
import java.util.zip.DeflaterOutputStream
import kotlinx.coroutines.runBlocking
import moe.yumeyuka.yumehub.ui.component.setMarkdownImagePlaying
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Rule
import org.junit.Test

class NativeMarkdownBitmapAnimationTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext

    @Test
    fun apngPausesWithoutResettingOrSharingItsClock() = assertFramePlayback(".png", animatedPng())

    @Test
    fun gifPausesWithoutResettingOrSharingItsClock() =
        assertFramePlayback(".gif", Base64.decode(GifFrames, Base64.DEFAULT))

    @Test
    fun webpPausesWithoutResettingOrSharingItsClock() =
        assertFramePlayback(".webp", Base64.decode(WebpFrames, Base64.DEFAULT))

    private fun assertFramePlayback(suffix: String, encoded: ByteArray) = runBlocking {
        val file = File.createTempFile("markdown-frames", suffix, context.cacheDir)
        try {
            file.writeBytes(encoded)
            val sketch = Sketch(context)
            val request =
                nativeMarkdownImageRequest(context, Uri.fromFile(file).toString(), "fixture")
            suspend fun load(): Drawable {
                val result = sketch.execute(request) as ImageResult.Success
                return (result.image as DrawableImage).drawable
            }
            // Prefetch or a second inline occurrence must never provide the same mutable drawable.
            val drawable = load()
            val other = load()
            assertNotSame(other, drawable)
            val pixels = LinkedBlockingQueue<Int>()
            val bitmap = Bitmap.createBitmap(2, 2, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            val animation = drawable as Animatable
            val callback =
                object : Drawable.Callback {
                    override fun invalidateDrawable(who: Drawable) {
                        who.draw(canvas)
                        pixels.offer(bitmap.getPixel(0, 0))
                        if (bitmap.getPixel(0, 0) == Color.GREEN)
                            setMarkdownImagePlaying(who, false)
                    }

                    override fun scheduleDrawable(who: Drawable, what: Runnable, `when`: Long) =
                        Unit

                    override fun unscheduleDrawable(who: Drawable, what: Runnable) = Unit
                }
            try {
                instrumentation.runOnMainSync {
                    drawable.setBounds(0, 0, 2, 2)
                    drawable.callback = callback
                    drawable.draw(canvas)
                    assertEquals(Color.RED, bitmap.getPixel(0, 0))
                    assertFalse(animation.isRunning)
                    setMarkdownImagePlaying(drawable, true)
                }
                assertEquals(Color.RED, pixels.poll(2, TimeUnit.SECONDS))
                assertEquals(Color.GREEN, pixels.poll(2, TimeUnit.SECONDS))
                assertNull(pixels.poll(750, TimeUnit.MILLISECONDS))
                instrumentation.runOnMainSync {
                    assertFalse(animation.isRunning)
                    assertFalse((other as Animatable).isRunning)
                    setMarkdownImagePlaying(drawable, true)
                }
                assertEquals(Color.BLUE, pixels.poll(2, TimeUnit.SECONDS))
            } finally {
                instrumentation.runOnMainSync {
                    drawable.callback = null
                    animation.stop()
                    (other as Animatable).stop()
                }
            }
        } finally {
            file.delete()
        }
    }

    @Test
    fun playbackFollowsClippedViewportViewerAndActualActivityLifecycle() {
        val file = File.createTempFile("markdown-viewport", ".png", context.cacheDir)
        try {
            file.writeBytes(animatedPng())
            val image = runBlocking {
                val request =
                    nativeMarkdownImageRequest(context, Uri.fromFile(file).toString(), "viewport")
                (Sketch(context).execute(request) as ImageResult.Success).image as DrawableImage
            }
            val animation = image.drawable as Animatable
            val offscreen = mutableStateOf(false)
            val placed = mutableStateOf(true)
            val open = mutableStateOf(false)
            val motionAllowed = mutableStateOf(true)
            compose.setContent {
                val resumed = rememberNativeMarkdownResumed()
                Layout(
                    modifier = Modifier.size(80.dp).clipToBounds(),
                    content = {
                        NativeMarkdownBitmapPresentation(
                            image,
                            IntSize(2, 2),
                            "animated fixture",
                            Modifier.offset(x = if (offscreen.value) 160.dp else 0.dp).size(40.dp),
                            ContentScale.Fit,
                            open.value,
                            { open.value = false },
                            { true },
                            active = { resumed && motionAllowed.value },
                        )
                    },
                ) { children, constraints ->
                    val imagePlaceable =
                        children.single().measure(constraints.copy(minWidth = 0, minHeight = 0))
                    layout(constraints.maxWidth, constraints.maxHeight) {
                        if (placed.value) imagePlaceable.place(0, 0)
                    }
                }
            }
            fun playing(expected: Boolean) {
                compose.waitForIdle()
                compose.waitUntil(5_000) { animation.isRunning == expected }
            }
            playing(true)
            compose.runOnIdle { offscreen.value = true }
            playing(false)
            compose.runOnIdle { open.value = true }
            playing(true)
            compose.runOnIdle { motionAllowed.value = false }
            playing(false)
            compose.runOnIdle { motionAllowed.value = true }
            playing(true)
            compose.activityRule.scenario.moveToState(Lifecycle.State.STARTED)
            playing(false)
            compose.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
            playing(true)
            compose.runOnIdle { open.value = false }
            playing(false)
            compose.runOnIdle { offscreen.value = false }
            playing(true)
            // Retain composition but unplace the child, as a precomposed lazy item can be.
            compose.runOnIdle { placed.value = false }
            playing(false)
            compose.runOnIdle { placed.value = true }
            playing(true)
        } finally {
            file.delete()
        }
    }

    @Test
    fun svgBodyDisguisedAsBitmapUsesSanitizedNativeMotion() = runBlocking {
        val file = File.createTempFile("markdown-disguised-svg", ".png", context.cacheDir)
        try {
            file.writeText(
                """
                <svg xmlns="http://www.w3.org/2000/svg" width="24" height="16">
                                  <rect width="4" height="4" fill="red"><animate attributeName="x" from="0" to="20" dur="1s" repeatCount="indefinite"/></rect>
                                </svg>
                """
                    .trimIndent(),
            )
            val result =
                Sketch(context)
                    .execute(
                        nativeMarkdownImageRequest(
                            context,
                            Uri.fromFile(file).toString(),
                            "fixture",
                        ),
                    ) as ImageResult.Success
            val svg = (result.image as MarkdownSvgSketchImage).source.document
            assertEquals(24, result.imageInfo.width)
            val motion = checkNotNull(svg.motion)
            assertEquals(1_000L, motion.durationMillis)
            assertEquals(20f / 24f, motion.dx, 0.0001f)
        } finally {
            file.delete()
        }
    }

    @Test
    fun failedResponsivePrimaryDoesNotPoisonOtherFallbacks() = runBlocking {
        val client =
            OkHttpClient.Builder()
                .addInterceptor { chain ->
                    val path = chain.request().url.encodedPath
                    val width = if (path == "/wide.svg") 64 else 12
                    Response.Builder()
                        .request(chain.request())
                        .protocol(Protocol.HTTP_1_1)
                        .code(if (path == "/primary") 404 else 200)
                        .message("fixture")
                        .body(
                            """<svg xmlns="http://www.w3.org/2000/svg" width="$width" height="8"><rect width="2" height="2"/></svg>"""
                                .toResponseBody("image/svg+xml".toMediaType()),
                        )
                        .build()
                }
                .build()
        val namespace = "fallback-" + System.nanoTime()
        suspend fun load(fallback: String?) =
            NativeMarkdownImageCoordinator.resolveRemoteSource(
                client,
                namespace,
                "https://fixture.invalid/primary",
                fallback,
            )
        val wide = load("https://fixture.invalid/wide.svg") as NativeMarkdownImageSource.Svg
        assertEquals(IntSize(64, 8), wide.image.intrinsicSize)
        assertSame(NativeMarkdownImageSource.Failed, load(null))
        val narrow = load("https://fixture.invalid/narrow.svg") as NativeMarkdownImageSource.Svg
        assertEquals(IntSize(12, 8), narrow.image.intrinsicSize)
    }

    @Test
    fun staticPrefetchSharesDecodedBitmapOnlyWithinTheSameResourceNamespace() = runBlocking {
        val file = File.createTempFile("markdown-static", ".png", context.cacheDir)
        try {
            file.writeBytes(
                Base64.decode(
                    "iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAYAAACp8Z5+AAAAFUlEQVR4nGP8z8DwnwEJMCFziBMAAIPRAgYEvCRHAAAAAElFTkSuQmCC",
                    Base64.DEFAULT,
                ),
            )
            val sketch = Sketch(context)
            val uri = Uri.fromFile(file).toString()
            suspend fun load(namespace: String) =
                (sketch.execute(
                        nativeMarkdownImageRequest(context, uri, namespace),
                    ) as ImageResult.Success)
                    .image
            val prefetched = load("first-account")
            assertSame(prefetched, load("first-account"))
            assertNotSame(prefetched, load("second-account"))
        } finally {
            file.delete()
        }
    }

    private fun animatedPng(): ByteArray {
        val bytes = ByteArrayOutputStream()
        val out = DataOutputStream(bytes)
        out.writeLong(0x89504e470d0a1a0aUL.toLong())
        fun chunk(type: String, content: DataOutputStream.() -> Unit) {
            val payload = ByteArrayOutputStream()
            DataOutputStream(payload).use(content)
            val body = payload.toByteArray()
            val label = type.toByteArray(Charsets.US_ASCII)
            out.writeInt(body.size)
            out.write(label)
            out.write(body)
            out.writeInt(
                CRC32()
                    .apply {
                        update(label)
                        update(body)
                    }
                    .value
                    .toInt(),
            )
        }
        chunk("IHDR") {
            writeInt(2)
            writeInt(2)
            write(byteArrayOf(8, 6, 0, 0, 0))
        }
        chunk("acTL") {
            writeInt(3)
            writeInt(0)
        }
        var sequence = 0
        for ((index, color) in listOf(Color.RED, Color.GREEN, Color.BLUE).withIndex()) {
            chunk("fcTL") {
                writeInt(sequence++)
                writeInt(2)
                writeInt(2)
                writeInt(0)
                writeInt(0)
                writeShort(1)
                writeShort(2)
                writeByte(0)
                writeByte(0)
            }
            val encoded = ByteArrayOutputStream()
            DeflaterOutputStream(encoded).use {
                repeat(2) { _ ->
                    it.write(0)
                    repeat(2) { _ ->
                        it.write(
                            byteArrayOf(
                                Color.red(color).toByte(),
                                Color.green(color).toByte(),
                                Color.blue(color).toByte(),
                                255.toByte(),
                            ),
                        )
                    }
                }
            }
            chunk(if (index == 0) "IDAT" else "fdAT") {
                if (index != 0) writeInt(sequence++)
                write(encoded.toByteArray())
            }
        }
        chunk("IEND") {}
        return bytes.toByteArray()
    }
}

// 4×4, opaque red/green/blue, 500 ms per frame; generated locally without external files.
private const val GifFrames =
    "R0lGODlhBAAEAIEAAP8AAAAAAAAAAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQAMgAAACwAAAAABAAEAAAICQABCBxIsCCAgAAh+QQBMgABACwAAAAABAAEAIEA/wAAAAAAAAAAAAAICQABCBxIsCCAgAAh+QQBMgABACwAAAAABAAEAIEAAP8AAAAAAAAAAAAICQABCBxIsCCAgAA7"
private const val WebpFrames =
    "UklGRrQAAABXRUJQVlA4WAoAAAACAAAAAwAAAwAAQU5JTQYAAAAAAAAAAABBTk1GKAAAAAAAAAAAAAMAAAMAAPQBAAJWUDhMDwAAAC8DwAAABxD9j/4HIqL/AQBBTk1GKAAAAAAAAAAAAAMAAAMAAPQBAABWUDhMDwAAAC8DwAAAB9D/iP4HIqL/AQBBTk1GKAAAAAAAAAAAAAMAAAMAAPQBAABWUDhMDwAAAC8DwAAABxDR//4HIqL/AQA="
