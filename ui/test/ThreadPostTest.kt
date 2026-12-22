package moe.yumeyuka.yumehub.ui.component

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ThreadPostTest {
    @Test
    fun virtualizesLongSourceAndDenseHtmlWithoutTreatingShortRepliesAsDocuments() {
        assertFalse(shouldVirtualizeThreadPost(null, null))
        assertFalse(shouldVirtualizeThreadPost("Hi", "<p>Hi</p>"))
        assertTrue(shouldVirtualizeThreadPost("a".repeat(4096), null))
        assertTrue(shouldVirtualizeThreadPost("a\n".repeat(32), null))
        assertTrue(shouldVirtualizeThreadPost(null, "<p>one</p>".repeat(32)))
    }
}
