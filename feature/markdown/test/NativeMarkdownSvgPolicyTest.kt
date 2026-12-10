package moe.yumeyuka.yumehub.feature.markdown

import org.jsoup.Jsoup
import org.junit.Assert.*
import org.junit.Test

class NativeMarkdownSvgPolicyTest {
    @Test fun densityAndCapApplyToBothAxesWithoutReplacingCssDimensions() {
        assertEquals(SvgPixelSize(301, 100), svgPixelSize(100.25f, 33.25f, 3f))
        assertEquals(SvgPixelSize(2048, 512), svgPixelSize(800f, 200f, 4f))
        assertEquals(SvgPixelSize(1, 1), svgPixelSize(0.1f, 0.2f, 1f))
        assertEquals(100, svgBoundarySize(100.25f))
        assertEquals(1, svgBoundarySize(0.2f))
    }

    @Test fun cacheSeparatesEqualLengthHashCollisionsAndActualPixelTargets() {
        val first = "<svg>Aa</svg>"
        val second = "<svg>BB</svg>"
        assertEquals(first.hashCode(), second.hashCode())
        val pixels = SvgPixelSize(200, 100)
        assertNotEquals(svgCacheKey(first, pixels), svgCacheKey(second, pixels))
        assertNotEquals(svgCacheKey(first, pixels), svgCacheKey(first, SvgPixelSize(201, 100)))
        // Capped render dimensions, not arbitrary density buckets, determine reuse.
        assertEquals(
            svgCacheKey(first, svgPixelSize(2048f, 1024f, 2f)),
            svgCacheKey(first, svgPixelSize(2048f, 1024f, 4f)),
        )
    }

    @Test fun browserViewportKeepsSourceCoordinatesAndOriginalAspectRatioPolicy() {
        val original = """<svg width="400" height="100" preserveAspectRatio="xMinYMax slice"><text x="300" y="70" font-size="40">HI</text></svg>"""
        val html = Jsoup.parse(svgViewportHtml(original, 400f, 100f))
        val viewport = html.body().children().single()
        assertEquals("0 0 400.0 100.0", viewport.attr("viewBox"))
        assertEquals("xMidYMid meet", viewport.attr("preserveAspectRatio"))
        val block = html.getElementById("yume-svg-viewport")!!
        assertTrue(block.attr("style").contains("width:400.0px"))
        assertTrue(block.attr("style").contains("height:100.0px"))
        val source = block.children().single()
        assertEquals("400", source.attr("width"))
        assertEquals("100", source.attr("height"))
        assertFalse(source.hasAttr("viewBox"))
        assertEquals("xMinYMax slice", source.attr("preserveAspectRatio"))
        assertEquals("300", source.selectFirst("text")!!.attr("x"))
        assertEquals("40", source.selectFirst("text")!!.attr("font-size"))
    }

    @Test fun browserViewportRestoresCssCombinatorsAndEmitsColorScheme() {
        val markup =
            """<svg viewBox="0 0 100 40"><style>g &gt; rect { animation: spin 1s infinite; }</style><g><rect width="10" height="10"/></g></svg>"""
        val html = svgViewportHtml(markup, 100f, 40f, dark = true)
        assertTrue(html, html.contains("""<meta name="color-scheme" content="dark">"""))
        assertTrue(html, html.contains("g > rect"))
        assertFalse(html, html.contains("g &gt; rect"))
    }

    @Test fun bitmapExtensionCheckExcludesDynamicSvgEndpoints() {
        assertTrue(isKnownBitmapImageUrl("https://example.com/banner.png?raw=true"))
        assertTrue(isKnownBitmapImageUrl("https://example.com/photo.WEBP#hash"))
        assertTrue(isKnownBitmapImageUrl("https://avatars.githubusercontent.com/u/12345?v=4"))
        assertTrue(isKnownBitmapImageUrl("https://user-images.githubusercontent.com/123/456"))
        assertFalse(isKnownBitmapImageUrl("https://example.com/anim.svg"))
        assertFalse(isKnownBitmapImageUrl("https://avatars.githubusercontent.com/u/12345.svg"))
        assertFalse(isKnownBitmapImageUrl("https://camo.githubusercontent.com/abc/68747470"))
        assertFalse(isKnownBitmapImageUrl("https://readme-typing-svg.demolab.com?lines=Hi"))
    }
}
