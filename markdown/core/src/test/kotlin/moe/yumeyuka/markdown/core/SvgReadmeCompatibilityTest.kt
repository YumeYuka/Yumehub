package moe.yumeyuka.markdown.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

class SvgReadmeCompatibilityTest {
    @Test
    fun badgeKeepsLocalPaintServersAndRejectsRemoteReuse() {
        val svg =
            assertNotNull(
                sanitizeSvgDocument(
                    """<svg width="128" height="24">
            <defs><linearGradient id="shine"><stop offset="0" stop-color="white" stop-opacity=".35"/></linearGradient>
            <rect id="base" width="128" height="24"/><clipPath id="clip"><use href="#base"/></clipPath>
            <mask id="mask"><use href="#base" fill="white"/></mask></defs>
            <use href="#base" fill="url(#shine)" clip-path="url(#clip)" mask="url(#mask)"/>
            <use href="https://untrusted.invalid/image.svg#ext"/><text font-family="missing, sans-serif">Build</text></svg>""",
                ),
            )
        assertEquals(128f to 24f, resolveSvgIntrinsicDimensions(svg))
        for (ref in
            listOf("#base", "#shine", "#clip", "#mask", "stop-opacity", "sans-serif")) assertTrue(
            ref in svg.rasterMarkup,
            ref,
        )
        assertFalse("untrusted.invalid" in svg.markup)
    }

    @Test
    fun mixedCssAndSmilKeepNativePosterAndTimeline() {
        val doc =
            assertNotNull(
                sanitizeSvgDocument(
                    """<svg viewBox="0 0 400 100"><style>.line {stroke-dashoffset:400;animation:draw 4s linear forwards} @keyframes draw{to{stroke-dashoffset:0}}</style>
          <path class="line" d="M0 50H400" stroke="red"/><g><animateTransform attributeName="transform" type="translate" from="0 0" to="50 0" dur="2s"/><circle cx="5" cy="5" r="4"/></g></svg>""",
                ),
            )
        val track = assertNotNull(doc.timeline)
        assertTrue(track.markupAt(100) != track.markupAt(1200))
        assertFalse("<animateTransform" in doc.rasterMarkup)
        assertTrue("<circle" in doc.rasterMarkup)
    }

    @Test
    fun oversizedViewportAndThemeOnlyHtmlRemainBoundedAndSafe() {
        val doc =
            assertNotNull(
                sanitizeSvgDocument(
                    """<svg width="100000" height="25000"><style>@media (prefers-color-scheme: dark) { .label { color: white } }</style>
        <foreignObject width="800" height="100"><h1 class="label">Contributions</h1><script>bad()</script><iframe src="https://untrusted.invalid"/></foreignObject></svg>""",
                ),
            )
        assertTrue("Contributions" in doc.rasterMarkup)
        assertFalse("bad()" in doc.markup)
        assertFalse("untrusted.invalid" in doc.markup)
        assertFalse("<foreignObject" in doc.rasterMarkup)
        assertEquals(100000f to 25000f, resolveSvgIntrinsicDimensions(doc))
    }
}
