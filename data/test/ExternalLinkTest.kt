package moe.yumeyuka.yumehub.data.browser

import org.junit.Assert.*
import org.junit.Test

class ExternalLinkTest {
    @Test
    fun acceptsWebLinksAndAndroidEncodedMailAddressesOnly() {
        assertEquals("example.org", externalLink("https://example.org/path?q=a%20b")?.host)
        assertEquals("mailto", externalLink("mailto:dev%40example.org")?.scheme)
        for (url in
            listOf(
                "file:///tmp/test",
                "intent://example.org/",
                "javascript:alert(0)",
                "content://provider/item",
                "https://github.com@elsewhere.example/page",
                "https://example.org\\@github.com",
                "mailto:user@example.org?subject=HI%0d%0aBcc:other@example.org",
            )) assertNull(url, externalLink(url))
    }
}
