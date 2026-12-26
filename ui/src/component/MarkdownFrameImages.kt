package moe.yumeyuka.yumehub.ui.component

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.ColorFilter
import android.graphics.ImageDecoder
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.drawable.Animatable
import android.graphics.drawable.Drawable
import android.os.Handler
import android.os.Looper
import com.github.panpf.sketch.ComponentRegistry
import com.github.panpf.sketch.asImage
import com.github.panpf.sketch.decode.Decoder
import com.github.panpf.sketch.decode.ImageInfo
import com.github.panpf.sketch.fetch.FetchResult
import com.github.panpf.sketch.request.ImageData
import com.github.panpf.sketch.request.RequestContext
import com.github.panpf.sketch.source.ByteArrayDataSource
import com.github.panpf.sketch.util.Size
import com.github.penfeizhou.animation.apng.decode.APNGDecoder
import com.github.penfeizhou.animation.decode.Frame
import com.github.penfeizhou.animation.decode.FrameSeqDecoder
import com.github.penfeizhou.animation.gif.decode.GifDecoder
import com.github.penfeizhou.animation.io.ByteBufferReader
import com.github.penfeizhou.animation.loader.Loader
import com.github.penfeizhou.animation.webp.decode.WebPDecoder
import java.io.IOException
import java.nio.ByteBuffer
import okio.buffer

/** Local to the Markdown request; ordinary app images retain Sketch's usual decoders. */
fun ComponentRegistry.Builder.supportMarkdownFrameImages() {
    add(MarkdownFrameDecoder)
}

private data object MarkdownFrameDecoder : Decoder.Factory {
    override val key = "MarkdownFrameDecoder"
    override val sortWeight = 3

    override fun create(requestContext: RequestContext, fetchResult: FetchResult): Decoder? {
        val header = readMarkdownFrameHeader(fetchResult.headerBytes) ?: return null
        val (format, width, height) = header
        val source = fetchResult.dataSource
        // Normal PNGs never incur the full scan/copy. acTL must precede IDAT.
        if (
            format == MarkdownFrameFormat.PNG &&
                !source.openSource().buffer().use(::pngHasAnimation)
        )
            return null
        val bytes =
            if (source is ByteArrayDataSource) {
                source.data.takeIf { it.size <= MarkdownMaxEncodedAnimationBytes }
            } else {
                source.openSource().buffer().use {
                    if (it.request(MarkdownMaxEncodedAnimationBytes + 1L)) null
                    else it.readByteArray()
                }
            } ?: return null
        if (!header.accepts(bytes)) return null
        val options =
            BitmapFactory.Options().apply {
                inPreferredConfig = Bitmap.Config.ARGB_8888
                inMutable = true
            }
        val poster =
            (BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options) ?: platformPoster(bytes))
                ?.takeIf {
                    it.width == width && it.height == height && it.config == Bitmap.Config.ARGB_8888
                } ?: return null
        val info = ImageInfo(width, height, format.mime)
        return object : Decoder {
            override suspend fun getImageInfo() = info

            override suspend fun decode() =
                ImageData(
                    MarkdownFrameDrawable(format, bytes, poster).asImage(shareable = false),
                    info,
                    source.dataFrom,
                    requestContext.computeResize(Size(width, height)),
                    null,
                    null,
                )
        }
    }
}

private fun platformPoster(bytes: ByteArray): Bitmap? =
    try {
        ImageDecoder.decodeBitmap(ImageDecoder.createSource(bytes)) { decoder, _, _ ->
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            decoder.isMutableRequired = true
        }
    } catch (_: IOException) {
        null
    }

private fun <T : Frame<*, *>> T?.browserTiming(): T? = apply {
    if (this != null && frameDuration <= 10) frameDuration = 100
}

private class MarkdownFrameDrawable(
    private val format: MarkdownFrameFormat,
    private val bytes: ByteArray,
    private val frame: Bitmap,
) : Drawable(), Animatable, FrameSeqDecoder.RenderListener {
    private val paint = Paint(Paint.FILTER_BITMAP_FLAG)
    private val main = Handler(Looper.getMainLooper())
    private val redraw = Runnable { invalidateSelf() }
    private val frameLock = Any()
    private val playbackLock = Any()
    private var decoder: FrameSeqDecoder<*, *>? = null
    private var started = false
    @Volatile private var playing = false
    private var permanentlyStopped = false

    override fun start(): Unit =
        synchronized(playbackLock) {
            if (playing || permanentlyStopped) return
            playing = true
            val current = decoder
            if (current != null) {
                // The first render checks the latest flag. An earlier resume can skip a frame.
                if (current.isPaused && started) current.resume()
            } else {
                val loader = Loader { ByteBufferReader(ByteBuffer.wrap(bytes)) }
                val created =
                    when (format) {
                        MarkdownFrameFormat.PNG ->
                            object : APNGDecoder(loader, this) {
                                override fun getFrame(index: Int) =
                                    super.getFrame(index).browserTiming()
                            }
                        MarkdownFrameFormat.GIF ->
                            object : GifDecoder(loader, this) {
                                override fun getFrame(index: Int) =
                                    super.getFrame(index).browserTiming()
                            }
                        MarkdownFrameFormat.WEBP ->
                            object : WebPDecoder(loader, this) {
                                override fun getFrame(index: Int) =
                                    super.getFrame(index).browserTiming()
                            }
                    }
                decoder = created
                created.start()
            }
        }

    fun pause(): Unit =
        synchronized(playbackLock) {
            if (!playing) return
            playing = false
            decoder?.pause()
        }

    override fun stop(): Unit =
        synchronized(playbackLock) {
            playing = false
            permanentlyStopped = true
            decoder?.stop()
            decoder = null
            main.removeCallbacks(redraw)
        }

    override fun isRunning() = playing

    override fun onStart() {
        synchronized(playbackLock) {
            started = true
            // A hide/show can race the worker's initial decode before the first render callback.
            val current = decoder ?: return
            if (!playing) current.pause() else if (current.isPaused) current.resume()
        }
    }

    override fun onEnd(): Unit =
        synchronized(playbackLock) {
            playing = false
            permanentlyStopped = true
        }

    override fun onRender(buffer: ByteBuffer) {
        // The callback runs on the decoder worker. A pause during initialization is applied here
        // too, since the library's innerStart clears its pause flag.
        synchronized(playbackLock) {
            if (!playing) {
                decoder?.pause()
                return
            }
        }
        synchronized(frameLock) {
            buffer.rewind()
            if (buffer.remaining() >= frame.byteCount) frame.copyPixelsFromBuffer(buffer)
        }
        if (!main.hasCallbacks(redraw)) main.post(redraw)
    }

    override fun draw(canvas: Canvas) =
        synchronized(frameLock) {
            canvas.drawBitmap(frame, null, bounds, paint)
        }

    override fun getIntrinsicWidth() = frame.width

    override fun getIntrinsicHeight() = frame.height

    override fun setAlpha(alpha: Int) {
        paint.alpha = alpha
    }

    override fun setColorFilter(colorFilter: ColorFilter?) {
        paint.colorFilter = colorFilter
    }

    @Deprecated("Deprecated by Drawable") override fun getOpacity() = PixelFormat.TRANSLUCENT
}

/** Pause the sequence without resetting its frame index. Oversized GIF/WebP use the OS fallback. */
fun setMarkdownImagePlaying(drawable: Drawable, playing: Boolean) {
    when (drawable) {
        is MarkdownFrameDrawable -> if (playing) drawable.start() else drawable.pause()
        is Animatable -> if (playing) drawable.start() else drawable.stop()
    }
}

private fun pngHasAnimation(source: okio.BufferedSource): Boolean {
    source.skip(8)
    var end = 8L
    repeat(MarkdownMaxAnimationChunks) {
        if (!source.request(8)) return false
        val size = source.readInt()
        val type = source.readInt()
        end += size.toLong() + 12
        if (size < 0 || end > MarkdownMaxEncodedAnimationBytes) return false
        when (type) {
            0x6163544c -> return size == 8 // acTL
            0x49444154,
            0x49454e44 -> return false // IDAT, IEND
        }
        if (!source.request(size + 4L)) return false
        source.skip(size + 4L)
    }
    return false
}
