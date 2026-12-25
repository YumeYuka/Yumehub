package moe.yumeyuka.yumehub.data.repository

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.runBlocking
import moe.yumeyuka.yumehub.data.api.dto.CollaborationFilterOptions
import org.junit.Assert.assertSame
import org.junit.Test

class FilterOptionsCacheTest {
    private val cache = FilterOptionsCache()
    private val current = CollaborationFilterOptions(categories = listOf("General"))

    @Test
    fun remainingReaderTakesOverAfterOriginalScreenCloses() = runBlocking {
        val first =
            async(start = CoroutineStart.UNDISPATCHED) {
                cache.get("viewer", "owner", "repo", 1) { awaitCancellation() }
            }
        val second =
            async(start = CoroutineStart.UNDISPATCHED) {
                cache.get("Viewer", "Owner", "Repo", 1) { current }
            }
        val third =
            async(start = CoroutineStart.UNDISPATCHED) {
                cache.get("viewer", "owner", "repo", 1) { error("duplicate request") }
            }
        first.cancelAndJoin()
        assertSame(current, second.await())
        assertSame(current, third.await())
    }

    @Test
    fun invalidationCannotBeUndoneByOlderResponse() = runBlocking {
        val stale = CompletableDeferred<CollaborationFilterOptions>()
        val first =
            async(start = CoroutineStart.UNDISPATCHED) {
                cache.get("viewer", "owner", "repo", 1) { stale.await() }
            }
        cache.invalidate("Owner", "Repo")
        assertSame(current, cache.get("viewer", "owner", "repo", 1) { current })
        stale.complete(CollaborationFilterOptions())
        assertSame(current, first.await())
        assertSame(current, cache.get("viewer", "owner", "repo", 1) { error("cache miss") })
    }
}
