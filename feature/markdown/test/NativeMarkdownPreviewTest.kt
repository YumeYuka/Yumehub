package moe.yumeyuka.yumehub.feature.markdown

import kotlinx.coroutines.runBlocking
import moe.yumeyuka.markdown.core.HtmlElement
import moe.yumeyuka.markdown.core.HtmlNode
import moe.yumeyuka.markdown.core.HtmlTask
import moe.yumeyuka.yumehub.ui.component.MarkdownContent
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class NativeMarkdownPreviewTest {
    @Test
    fun rendersDraftGfmWithLocalRepositoryAndViewerContext() = runBlocking {
        val repo = "https://github.com/acme/widget"
        val document =
            parseNativeMarkdownPreview(
                MarkdownContent(
                    text = "# Draft\n\n- [x] Review #19 with @Octocat",
                    repositoryRootUrl = repo,
                ),
                viewerLogin = "octocat",
            )

        assertNotNull(document.resolveAnchor("#draft"))
        val elements = document.children.flatMap(::elementsIn)
        assertEquals(
            listOf(HtmlTask(0, checked = true, disabled = true)),
            elements.mapNotNull { it.semantic.task },
        )
        val links = elements.filter { it.tag == "a" }
        assertEquals(
            listOf("$repo/issues/19", "https://github.com/Octocat"),
            links.map { it.attr("href") },
        )
        assertTrue(links.last().hasClass("user-mention-viewer"))
    }

    @Test
    fun displaysSuppliedSavedFileHtmlInTheSamePreviewViewport() = runBlocking {
        val document =
            parseNativeMarkdownPreview(
                MarkdownContent(
                    text = "# Draft",
                    html = "<h1 id='saved'>Saved file</h1>",
                ),
                viewerLogin = "octocat",
            )

        assertEquals("Saved file", document.plainText)
        assertNotNull(document.resolveAnchor("#saved"))
        assertNull(document.resolveAnchor("#draft"))
    }

    private fun elementsIn(node: HtmlNode): List<HtmlElement> =
        if (node is HtmlElement) listOf(node) + node.children.flatMap(::elementsIn) else emptyList()
}
