package moe.yumeyuka.yumehub.ui.component

import androidx.compose.ui.text.TextRange
import org.junit.Assert.*
import org.junit.Test

class CommentAssistTest {
    @Test
    fun recognizesCaretAndReplacesWholeLogin() {
        assertEquals(Mention(0, 1, ""), activeMention("@", TextRange(1)))
        assertEquals(Mention(3, 11, "oct"), activeMention("嗨， @octo-ui!", TextRange(7)))
        assertEquals(Mention(1, 5, "dev"), activeMention("(@dev)", TextRange(5)))
    }

    @Test
    fun ignoresEmailSelectionsAndOversizedUsernames() {
        assertNull(activeMention("test@example", TextRange(12)))
        assertNull(activeMention("@alice", TextRange(1, 4)))
        assertNull(activeMention("@alice ", TextRange(7)))
        assertNull(activeMention("@" + "a".repeat(40), TextRange(41)))
        assertNull(activeMention("@", TextRange(0)))
    }

    @Test
    fun scrollPositionAccountsForHeadersAndPagingBoundary() {
        assertEquals(10, threadAnchorIndex(16, 8, 2, false))
        assertEquals(10, threadAnchorIndex(17, 8, 2, true))
        assertNull(threadAnchorIndex(2, 8, 1, false))
        assertNull(threadAnchorIndex(8, 8, -1, false))
    }
}
