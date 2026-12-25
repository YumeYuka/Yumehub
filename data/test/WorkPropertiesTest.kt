package moe.yumeyuka.yumehub.data.repository

import moe.yumeyuka.yumehub.data.api.dto.CollaborationItemDto
import org.junit.Assert.*
import org.junit.Test

class WorkPropertiesTest {
    @Test
    fun onlyCurrentDetailsReplaceListStateAndItsReason() {
        val issue =
            CollaborationItemDto(
                1,
                "Issue",
                "closed",
                nodeId = "i",
                updatedAt = "2026-01-01",
                stateReason = "NOT_PLANNED",
            )
        val changed = issue.copy(updatedAt = "2026-01-02", stateReason = null)
        assertNull(WorkRowProjection(confirmed = changed).apply(issue).stateReason)
        val older = WorkRowProjection(confirmed = issue, title = "New title")
        assertSame(changed, WorkRowProjection(confirmed = issue).apply(changed))
        assertEquals(changed.copy(title = "New title"), older.apply(changed))
        val pull = CollaborationItemDto(2, "PR", "open", nodeId = "p", draft = true)
        assertFalse(WorkRowProjection(confirmed = pull.copy(draft = false)).apply(pull).draft)
        assertSame(pull, WorkRowProjection(confirmed = changed).apply(pull))
    }
}
