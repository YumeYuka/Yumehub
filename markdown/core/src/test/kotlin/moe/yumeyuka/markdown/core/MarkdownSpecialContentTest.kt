package moe.yumeyuka.markdown.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

class MarkdownSpecialContentTest {
    @Test
    fun malformedMetadataOnlyAffectsTheDiagram() {
        val nested = "[".repeat(96) + "&quot;A-->B&quot;" + "]".repeat(96)
        val html =
            """<p>before</p><div data-type="mermaid" data-json="$nested"><pre>graph TD;A-->B</pre></div><p>after</p>"""
        val document = GithubHtmlParser.parse(html)
        assertEquals(
            "graph TD;A-->B",
            (document.children[1] as HtmlElement).semantic.mermaid?.source,
        )
        assertTrue(document.plainText.contains("before"))
        assertTrue(document.plainText.contains("after"))
        assertTrue(document.diagnostics.any { it.kind == HtmlDiagnosticKind.INVALID_METADATA })
    }

    @Test
    fun largeFragmentsPreserveBodyParsingAndCountNonElements() {
        val options = HtmlParseOptions(maxNodes = 8, maxDepth = 3)
        for (html in
            listOf("alpha".repeat(200), "<p><a id='a'>first</a></p><br>after<!--comment-->")) {
            assertEquals(GithubHtmlParser.parse(html), GithubHtmlParser.parse(html, options))
        }
        for (html in
            listOf("<br>".repeat(50), "<!--ignored-->".repeat(10), "<div>".repeat(4) + "deep")) {
            assertFailsWith<HtmlParseException> { GithubHtmlParser.parse(html, options) }
        }
    }
}
