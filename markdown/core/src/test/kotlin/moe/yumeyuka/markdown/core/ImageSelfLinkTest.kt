package moe.yumeyuka.markdown.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class ImageSelfLinkTest {
    private val options =
        HtmlParseOptions(
            repositoryRootUrl = "https://github.com/owner/repo",
            readme = true,
            ref = "main",
        )

    private fun matches(href: String, src: String, attrs: String = ""): Boolean {
        val anchor =
            GithubHtmlParser.parse("""<a href="$href"><img src="$src" $attrs></a>""", options)
                .children
                .single() as HtmlElement
        val image = anchor.children.single() as HtmlElement
        return image.isImageSelfLink(requireNotNull(anchor.attr("href")))
    }

    @Test
    fun relativeReadmeImagesCanHaveDifferentLinkAndMediaBases() {
        assertTrue(matches("/previews/screenshot.png", "/previews/screenshot.png"))
        assertTrue(matches("docs/a.png", "docs/a.png"))
        assertFalse(matches("docs/intro", "docs/a.png"))
    }

    @Test
    fun expandedSitePathsDoNotRepeatTheRepositoryAndRef() {
        val urls = HtmlUrlResolver(options)
        val blob = "/skydoves/Pokedex/blob/main/previews/screenshot.png"
        val raw = "/skydoves/Pokedex/raw/main/previews/screenshot.png"
        assertEquals("https://github.com$raw", urls.media(raw, image = true))
        assertEquals("https://github.com$raw", urls.media(blob, image = true))
        assertTrue(matches(blob, raw))
        assertEquals(
            "https://github.com/user-attachments/assets/abc",
            urls.media("/user-attachments/assets/abc", image = true),
        )
        assertEquals(
            "https://raw.githubusercontent.com/owner/repo/main/previews/screenshot.png",
            urls.media("/previews/screenshot.png", image = true),
        )
    }

    @Test
    fun githubFileFormsReferToTheSameRefAndCaseSensitivePath() {
        val blob = "https://github.com/Owner/Repo/blob/main/docs/a%20b.png"
        val raw = "https://raw.githubusercontent.com/owner/repo/refs/heads/main/docs/a%20b.png"
        assertTrue(matches(blob, raw))
        assertTrue(
            matches(
                "$blob?raw=true",
                "https://media.githubusercontent.com/media/owner/repo/main/docs/a%20b.png",
            ),
        )
        assertTrue(matches(blob.replace("/blob/", "/raw/"), "$raw?token=example"))
        for (other in
            listOf(
                "#here",
                "$blob#readme",
                "$blob?view=other",
                blob.replace("Repo", "Other"),
                blob.replace("main", "dev"),
                blob.replace("docs", "Docs"),
                blob.replace("github.com", "github.com.example.org"),
                "https://github.com/owner/repo/actions",
            )) {
            assertFalse(matches(other, raw), other)
        }
    }

    @Test
    fun attachmentAndProxyLinksRequireAnExactMatch() {
        val attachment = "https://github.com/user-attachments/assets/abc"
        val camo = "https://camo.githubusercontent.com/hash/data"
        val origin = "https://example.org/banner.svg"
        assertTrue(matches(attachment, attachment))
        assertFalse(matches(attachment, "$attachment-other"))
        assertTrue(matches(camo, camo))
        assertTrue(matches(origin, camo, """data-canonical-src="$origin""""))
        assertFalse(matches("https://example.org/", camo, """data-canonical-src="$origin""""))
    }
}
