package moe.yumeyuka.yumehub.feature.markdown

import moe.yumeyuka.markdown.compose.nativeHtmlBlockSlices
import moe.yumeyuka.markdown.core.GithubHtmlParser
import moe.yumeyuka.markdown.core.sanitizeSvgDocument
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class MarkdownResourcesTest {
    @get:Rule val temp = TemporaryFolder()
    private val url = "https://example.org/image.svg?private=opaque"
    private val svg =
        requireNotNull(
            sanitizeSvgDocument(
                """<svg width="400" height="40"><script>remove()</script><text>hello</text></svg>""",
            ),
        )

    @Test
    fun diskRevalidatesIsolatesAndExpiresSanitizedImages() {
        var now = 10L
        val cache = MarkdownSvgDiskCache(temp.root, now = { now })
        cache.write("one-dark", url, svg, 200L)
        val file = temp.root.listFiles()!!.single()
        assertTrue(file.name.matches(Regex("[a-f0-9]{64}[.]svgc")))
        assertFalse(file.readText().contains("remove()"))
        assertFalse(file.readText().contains("opaque"))
        assertNull(cache.read("one-light", url))
        assertNull(cache.read("two-dark", url))
        assertEquals(svg, cache.read("one-dark", url))
        now += 201
        assertNull(cache.read("one-dark", url))
        assertFalse(file.exists())
    }

    @Test
    fun diskBudgetAndCorruptionAreCacheMisses() {
        val cache = MarkdownSvgDiskCache(temp.root, 74L + svg.markup.encodeToByteArray().size)
        cache.write("one", url, svg, 0L)
        assertTrue(temp.root.listFiles()!!.isEmpty())
        cache.write("one", url, svg, 50000L)
        val file = temp.root.listFiles()!!.single()
        file.setLastModified(1L)
        cache.write("two", url, svg, 50000L)
        assertFalse(file.exists())
        val second = temp.root.listFiles()!!.single()
        second.writeBytes(second.readBytes().apply { this[lastIndex] = 0 })
        assertNull(cache.read("two", url))
        assertFalse(second.exists())
        second.writeBytes(ByteArray(1_000_075))
        assertNull(cache.read("two", url))
        assertFalse(second.exists())
    }

    @Test
    fun viewportTracksVisibleBlocksEvenPastFirstThirtyTwo() {
        val slices =
            nativeHtmlBlockSlices(GithubHtmlParser.parse("<p>section</p>".repeat(60)), false)
        val viewport = MarkdownImageViewport()
        viewport.update(slices, 41, true)
        viewport.update(slices, 39, true)
        val window = viewport.window.value!!
        assertEquals(39, window.first)
        assertEquals(41, window.last)
        viewport.update(slices, 40, true)
        assertSame(window, viewport.window.value)
        viewport.update(slices, 39, false)
        viewport.update(slices, 41, false)
        assertEquals(40, viewport.window.value!!.first)
        viewport.update(slices, 40, false)
        assertNull(viewport.window.value)
    }
}
