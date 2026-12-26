package moe.yumeyuka.yumehub.ui.component

import java.util.Base64
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MarkdownFrameFormatTest {
    @Test
    fun acceptsCompleteAnimationsButNotTruncatedOrStaticFiles() {
        for ((base64, format) in
            listOf(
                Apng to MarkdownFrameFormat.PNG,
                Gif to MarkdownFrameFormat.GIF,
                Webp to MarkdownFrameFormat.WEBP,
            )) {
            val bytes = decode(base64)
            val header = checkNotNull(readMarkdownFrameHeader(bytes))
            assertEquals(MarkdownFrameHeader(format, 4, 4), header)
            assertTrue("complete $format", header.accepts(bytes))
            for (length in 0 until bytes.size) {
                assertFalse("truncated $format at $length", header.accepts(bytes.copyOf(length)))
            }
        }
        val staticPng = decode(StillPng)
        assertFalse(checkNotNull(readMarkdownFrameHeader(staticPng)).accepts(staticPng))
    }

    @Test
    fun rejectsInvalidFrameChunksAndOutOfCanvasFrames() {
        val png = decode(Apng)
        val pngHeader = checkNotNull(readMarkdownFrameHeader(png))
        val frame = png.offsetOf("fcTL") + 4
        val frameDataLength = png.offsetOf("fdAT") - 4
        assertFalse(pngHeader.accepts(png.copyOf().apply { this[frame + 15] = 1 }))
        assertFalse(pngHeader.accepts(png.copyOf().apply { this[frameDataLength] = 0x7f }))

        val gif = decode(Gif)
        val gifHeader = checkNotNull(readMarkdownFrameHeader(gif))
        val imageDescriptor = gif.indexOf(0x2c)
        assertFalse(gifHeader.accepts(gif.copyOf().apply { this[imageDescriptor + 5] = 5 }))

        val webp = decode(Webp)
        val webpHeader = checkNotNull(readMarkdownFrameHeader(webp))
        val payload = webp.offsetOf("VP8L")
        assertFalse(webpHeader.accepts(webp.copyOf().apply { this[payload + 4] = 0x7f }))
    }

    @Test
    fun rejectsCanvasAndEncodedSizeBeyondFrameBudget() {
        val png = decode(Apng)
        val header = checkNotNull(readMarkdownFrameHeader(png))
        assertNull(readMarkdownFrameHeader(png.copyOf().apply { this[17] = 1 }))
        assertFalse(header.accepts(png.copyOf(MarkdownMaxEncodedAnimationBytes + 1)))
    }

    private fun decode(value: String): ByteArray = Base64.getDecoder().decode(value)

    private fun ByteArray.offsetOf(label: String): Int =
        (0..size - label.length).first { offset ->
            label.indices.all { this[offset + it] == label[it].code.toByte() }
        }
}

// Tiny, locally generated, three-color frame sequences; the PNG poster uses the same first image.
private const val Apng =
    "iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAYAAACp8Z5+AAAACGFjVEwAAAADAAAAAM7tusAAAAAaZmNUTAAAAAAAAAAEAAAABAAAAAAAAAAAAAEAAgAAWWFSWQAAABVJREFUeJxj/M/A8J8BCTAhc4gTAACD0QIGBLwkRwAAABpmY1RMAAAAAQAAAAQAAAAEAAAAAAAAAAAAAQACAADCEriNAAAAGWZkQVQAAAACeJxjZPjP8J8BCTAhc4gTAACC0gIGSlxWuQAAABpmY1RMAAAAAwAAAAQAAAAEAAAAAAAAAAAAAQACAAAvhGtkAAAAGWZkQVQAAAAEeJxjZGD4/58BCTAhc4gTAACB0wIGOH6q4AAAAABJRU5ErkJggg=="
private const val StillPng =
    "iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAYAAACp8Z5+AAAAFUlEQVR4nGP8z8DwnwEJMCFziBMAAIPRAgYEvCRHAAAAAElFTkSuQmCC"
private const val Gif =
    "R0lGODlhBAAEAIEAAP8AAAAAAAAAAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQAMgAAACwAAAAABAAEAAAICQABCBxIsCCAgAAh+QQBMgABACwAAAAABAAEAIEA/wAAAAAAAAAAAAAICQABCBxIsCCAgAAh+QQBMgABACwAAAAABAAEAIEAAP8AAAAAAAAAAAAICQABCBxIsCCAgAA7"
private const val Webp =
    "UklGRrQAAABXRUJQVlA4WAoAAAACAAAAAwAAAwAAQU5JTQYAAAAAAAAAAABBTk1GKAAAAAAAAAAAAAMAAAMAAPQBAAJWUDhMDwAAAC8DwAAABxD9j/4HIqL/AQBBTk1GKAAAAAAAAAAAAAMAAAMAAPQBAABWUDhMDwAAAC8DwAAAB9D/iP4HIqL/AQBBTk1GKAAAAAAAAAAAAAMAAAMAAPQBAABWUDhMDwAAAC8DwAAABxDR//4HIqL/AQA="
