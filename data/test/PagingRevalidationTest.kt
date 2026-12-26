package moe.yumeyuka.yumehub.data.repository

import androidx.paging.PagingSource
import androidx.paging.PagingState
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import moe.yumeyuka.yumehub.data.api.dto.GraphQlError
import moe.yumeyuka.yumehub.data.cache.CacheRetention
import moe.yumeyuka.yumehub.data.cache.CacheTag
import moe.yumeyuka.yumehub.data.cache.CachedDataRepository
import moe.yumeyuka.yumehub.data.cache.DataDomain
import moe.yumeyuka.yumehub.data.cache.diskValue
import moe.yumeyuka.yumehub.data.storage.mmkv.MMKVProvider
import moe.yumeyuka.yumehub.data.storage.mmkv.MemoryStorage
import moe.yumeyuka.yumehub.data.storage.mmkv.PagingSnapshotPage
import moe.yumeyuka.yumehub.data.storage.mmkv.PagingSnapshotStore
import moe.yumeyuka.yumehub.data.storage.mmkv.SnapshotStore
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore
import moe.yumeyuka.yumehub.data.storage.mmkv.testSnapshots
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import retrofit2.HttpException
import retrofit2.Response

class PagingRevalidationTest {
    @get:Rule val directory = TemporaryFolder()

    @Test
    fun sameFirstPageChecksTheActualAnchorAndHandsItsNewBoundaryToTheNextSource() = test {
        val subscription = subscribe()
        val source = sources.receive()
        assertTrue(requestPagingCheck(state)) // The source is registered before its first load.
        val head = source.refresh()
        val second = source.append(2)
        val suffix = source.append(3)
        assertEquals(1, head.data.size)
        assertEquals(2, second.data.size)
        assertEquals(listOf(Row("old-suffix")), suffix.data)

        updatePagingAnchor(state, 1) // load size is 4; index 1 actually belongs to page 2.
        time.set(60_000L)
        script = { cursor ->
            if (cursor == "two") GithubGraphQlPage(listOf(Row("anchor", "new")), "replacement")
            else baseline(cursor)
        }
        assertTrue(requestPagingCheck(state))
        val next = sources.receive()
        val anchored = next.refresh(next.getRefreshKey(emptyPagingState()))
        assertEquals(listOf(Row("anchor", "new")), anchored.data)
        val predecessor = next.prepend(checkNotNull(anchored.prevKey))
        assertEquals(head.data, predecessor.data)
        assertEquals(listOf("head", "two", "three", "head", "two"), requests.toList())
        assertEquals(listOf(Row("new-suffix")), next.append(checkNotNull(anchored.nextKey)).data)
        assertEquals("replacement", requests.last())
        subscription.cancelAndJoin()
    }

    @Test
    fun sameContentAndConcurrentForcedCheckDoNotReplaceOrReadTwice() = test {
        val subscription = subscribe()
        val source = sources.receive()
        source.refresh()
        wall.addAndGet(-3_600_000L)
        assertTrue(requestPagingCheck(state))
        assertEquals(RevalidationState.Idle, state.value)
        time.set(60_000L)
        val started = CompletableDeferred<Unit>()
        val release = CompletableDeferred<Unit>()
        script = { cursor ->
            started.complete(Unit)
            release.await()
            baseline(cursor)
        }
        assertTrue(requestPagingCheck(state))
        started.await()
        assertTrue(requestPagingCheck(state, force = true))
        assertEquals(RevalidationState.Checking, state.value)
        release.complete(Unit)
        state.first { it == RevalidationState.Idle }
        assertFalse(source.invalid)
        assertTrue(requestPagingCheck(state))
        assertEquals(listOf("head", "head"), requests.toList())
        subscription.cancelAndJoin()
    }

    @Test
    fun detachedSubscriberCancelsAndReattachingRestartsOnlyWhenDue() = test {
        var subscription = subscribe()
        val source = sources.receive()
        source.refresh()
        time.set(60_000L)
        val started = CompletableDeferred<Unit>()
        val cancelled = CompletableDeferred<Unit>()
        script = {
            started.complete(Unit)
            try {
                awaitCancellation()
            } finally {
                cancelled.complete(Unit)
            }
        }
        assertTrue(requestPagingCheck(state))
        started.await()
        subscription.cancelAndJoin()
        cancelled.await()
        assertFalse(requestPagingCheck(state))
        assertEquals(listOf("head", "head"), requests.toList())

        script = { cursor -> baseline(cursor) }
        subscription = subscribe()
        val replacement = sources.receive()
        assertNotSame(source, replacement)
        assertEquals(baseline(null).items, replacement.refresh().data)
        state.first { it == RevalidationState.Idle }
        assertEquals(listOf("head", "head", "head"), requests.toList())
        subscription.cancelAndJoin()
    }

    @Test
    fun transientCooldownKeepsRowsAndDenialRecoveryRequiresTheDeniedAnchor() = test {
        val subscription = subscribe()
        val source = sources.receive()
        source.refresh()
        val second = source.append(2)
        updatePagingAnchor(state, 1, second.data.first())
        time.set(60_000L)
        script = { throw http(503) }
        assertTrue(requestPagingCheck(state))
        state.first { it is RevalidationState.Failed }
        assertFalse(source.invalid)
        time.set(61_999L)
        assertTrue(requestPagingCheck(state))
        assertEquals(listOf("head", "two", "head"), requests.toList())

        time.set(62_000L)
        script = { cursor -> if (cursor == "two") throw http(404) else baseline(cursor) }
        assertTrue(requestPagingCheck(state))
        state.first { it is RevalidationState.Failed && it.error.invalidatesCachedContent() }
        assertFalse(source.invalid)

        val retryAnchor = CompletableDeferred<Unit>()
        script = { cursor ->
            if (cursor == "two") {
                retryAnchor.complete(Unit)
                throw http(503)
            }
            baseline(cursor)
        }
        paging.retryRevalidation(Account, Key)
        retryAnchor.await()
        // A successful head check cannot resurrect a page whose own access check failed.
        assertTrue((state.value as RevalidationState.Failed).error.invalidatesCachedContent())
        assertFalse(source.invalid)
        assertEquals(listOf("head", "two", "head", "head", "two", "head", "two"), requests.toList())
        subscription.cancelAndJoin()
    }

    @Test
    fun invalidAnchorCursorReusesCheckedHeadInsteadOfMixingChains() = test {
        val subscription = subscribe()
        val source = sources.receive()
        val originalHead = source.refresh()
        val second = source.append(2)
        updatePagingAnchor(state, 1, second.data.first())
        time.set(60_000L)
        script = { cursor ->
            if (cursor == "two")
                throw GithubPageException(
                    errors = listOf(GraphQlError(message = "The provided cursor is invalid")),
                )
            baseline(cursor)
        }
        assertTrue(requestPagingCheck(state))
        val replacement = sources.receive()
        assertNull(replacement.getRefreshKey(emptyPagingState()))
        assertEquals(originalHead.data, replacement.refresh().data)
        assertEquals(listOf("head", "two", "head", "two"), requests.toList())
        subscription.cancelAndJoin()
    }

    @Test
    fun aRecentlySavedDiskFrameRendersButStillRequiresAnInitialCheck() = test {
        seedSnapshot()
        val started = CompletableDeferred<Unit>()
        val release = CompletableDeferred<Unit>()
        script = {
            started.complete(Unit)
            release.await()
            GithubGraphQlPage(listOf(Row("updated")), null)
        }
        val subscription = subscribe(retention = CacheRetention.Snapshot)
        val original = sources.receive()
        assertEquals(listOf(Row("disk")), original.refresh().data)
        started.await()
        assertTrue(requestPagingCheck(state))
        release.complete(Unit)
        val checked = sources.receive()
        assertEquals(listOf(Row("updated")), checked.refresh().data)
        assertEquals(listOf("head"), requests.toList())
        subscription.cancelAndJoin()
    }

    @Test
    fun invalidationCannotHandOffAnOldLateRead() = test {
        val subscription = subscribe()
        val source = sources.receive()
        source.refresh()
        time.set(60_000L)
        val started = CompletableDeferred<Unit>()
        val release = CompletableDeferred<Unit>()
        val returned = CompletableDeferred<Unit>()
        script = {
            started.complete(Unit)
            withContext(NonCancellable) {
                release.await()
                returned.complete(Unit)
            }
            GithubGraphQlPage(listOf(Row("obsolete")), null)
        }
        assertTrue(requestPagingCheck(state))
        started.await()
        paging.invalidate(Account, Key)
        val next = sources.receive()
        release.complete(Unit)
        returned.await()
        script = { GithubGraphQlPage(listOf(Row("confirmed")), null) }
        assertEquals(listOf(Row("confirmed")), next.refresh().data)
        assertEquals(listOf("head", "head", "head"), requests.toList())
        subscription.cancelAndJoin()
    }

    @Test
    fun heldFlowsKeepTheirStateAcrossIdleEvictionAndTrim() = test {
        val heldRevision = paging.revisions(Account, "held-revision")
        val subscription = subscribe()
        val source = sources.receive()
        source.refresh()
        repeat(1_100) { paging.revalidation(Account, "search:$it") }
        assertEquals(32, paging.idleStateCount(Account))
        trimMemory()
        assertEquals(0, paging.idleStateCount(Account))
        assertSame(state, paging.revalidation(Account, Key))
        assertTrue(requestPagingCheck(state))
        assertSame(heldRevision, paging.revisions(Account, "held-revision"))
        paging.invalidate(Account, "held-revision")
        assertEquals(1L, heldRevision.value)
        subscription.cancelAndJoin()
        assertFalse(requestPagingCheck(state))
    }

    @Test
    fun onlySnapshotFirstPageWritesAndUnchangedCheckKeepsItsBody() = test {
        val search = subscribe(key = "search:needle")
        val searchSource = sources.receive()
        searchSource.refresh()
        searchSource.append(2)
        awaitWrites()
        assertEquals(0, bodyCount())
        search.cancelAndJoin()

        val subscription = subscribe(retention = CacheRetention.Snapshot)
        val source = sources.receive()
        val first = source.refresh()
        awaitWrites()
        val original = checkNotNull(persisted())
        source.append(2)
        awaitWrites()
        assertArrayEquals(original.payload, checkNotNull(persisted()).payload)
        assertEquals(1, bodyCount())

        val checkedAt = wall.addAndGet(60_000L)
        assertTrue(requestPagingCheck(state, force = true))
        state.first { it == RevalidationState.Idle }
        awaitWrites()
        val checked = checkNotNull(persisted())
        assertArrayEquals(original.payload, checked.payload)
        assertEquals(original.updatedAt, checked.updatedAt)
        assertEquals(checkedAt, checked.checkedAt)
        assertEquals(baseline(null).items, first.data)
        subscription.cancelAndJoin()

        trimMemory()
        val started = CompletableDeferred<Unit>()
        script = {
            started.complete(Unit)
            awaitCancellation()
        }
        val restored = subscribe(retention = CacheRetention.Snapshot)
        assertEquals(first.data, sources.receive().refresh().data)
        started.await()
        restored.cancelAndJoin()
    }

    @Test
    fun trimClearsIdleMemoryFrameEvenWhileTheCallerHoldsItsRows() = test {
        var subscription = subscribe(retention = CacheRetention.Memory)
        val first = sources.receive().refresh()
        awaitWrites()
        assertEquals(1, recentFrames())
        subscription.cancelAndJoin()

        script = { GithubGraphQlPage(listOf(Row("new")), null) }
        subscription = subscribe(retention = CacheRetention.Memory)
        assertEquals(first.data, sources.receive().refresh().data)
        assertEquals(listOf("head"), requests.toList())
        subscription.cancelAndJoin()

        trimMemory()
        assertEquals(0, recentFrames())
        subscription = subscribe(retention = CacheRetention.Memory)
        assertEquals(listOf(Row("new")), sources.receive().refresh().data)
        assertEquals(listOf(Row("first")), first.data)
        assertEquals(listOf("head", "head"), requests.toList())
        assertEquals(0, bodyCount())
        subscription.cancelAndJoin()
    }

    @Test
    fun oldDiskRevisionCannotReviveOnPermissionFailure() = test {
        seedSnapshot()
        advanceDiskRevision()
        assertNotNull(persisted()) // 即使正文仍在，失效屏障也必须阻止恢复。
        script = { throw http(403) }
        val subscription = subscribe(retention = CacheRetention.Snapshot)
        val source = sources.receive()
        val result = source.load(PagingSource.LoadParams.Refresh(null, 4, false))
        assertTrue(
            result is PagingSource.LoadResult.Error && result.throwable.invalidatesCachedContent(),
        )
        assertEquals(listOf("head"), requests.toList())
        assertNull(persisted())
        subscription.cancelAndJoin()
    }

    @Test
    fun queuedFrameCannotCommitAfterItsSourceIsInvalidated() = test {
        val writerStarted = CompletableDeferred<Unit>()
        val releaseWriter = CompletableDeferred<Unit>()
        val writer = holdWriter(writerStarted, releaseWriter)
        writerStarted.await()
        val subscription = subscribe(retention = CacheRetention.Snapshot)
        val first = sources.receive().refresh()
        try {
            invalidateInMemory()
        } finally {
            releaseWriter.complete(Unit)
        }
        writer.join()
        awaitWrites()
        assertNull(persisted())
        assertEquals(listOf(Row("first")), first.data)
        subscription.cancelAndJoin()
    }

    @Serializable private data class Row(val id: String, val body: String = id)

    private class Fixture(val scope: CoroutineScope, private val directory: File) : AutoCloseable {
        val time = AtomicLong()
        val wall = AtomicLong(System.currentTimeMillis())
        val requests = ConcurrentLinkedQueue<String>()
        val sources = Channel<GithubGraphQlPagingSource<Row>>(Channel.UNLIMITED)
        private val tokens = TokenStore.forTesting(MemoryStorage(), Account to "fixture")
        private val memory = ConcurrentHashMap<String, MemoryStorage>()
        private val stores = MMKVProvider.inMemory {
            memory.computeIfAbsent(it) { MemoryStorage() }
        }
        private val snapshots = testSnapshots(Json, directory)
        private val cache =
            CachedDataRepository(
                tokens,
                stores,
                Json,
                snapshots,
                elapsedMillis = time::get,
                wallMillis = wall::get,
            )
        val paging = PagingRepository(cache, snapshots)
        val state = paging.revalidation(Account, Key)
        @Volatile var script: suspend (String?) -> GithubGraphQlPage<Row> = { baseline(it) }

        private fun pages(key: String, retention: CacheRetention) =
            paging.pages(Account, key, defaultPagingConfig(4), retention = retention) { context ->
                GithubGraphQlPagingSource(
                        pageSize = 4,
                        identity = Row::id,
                        mapItem = { it },
                        loader = {
                            { cursor ->
                                requests.add(cursor ?: "head")
                                script(cursor)
                            }
                        },
                        context = context,
                        snapshot = paging.snapshot(Account, key, Row.serializer(), context),
                    )
                    .also { check(sources.trySend(it).isSuccess) }
            }

        suspend fun seedSnapshot() {
            val session = cache.sessionId(Account)
            val key = PagingSnapshotStore.key(session, Key, 4, Row.serializer())
            val tags = listOf(CacheTag(DataDomain.Paging, Key).diskValue())
            val page = PagingSnapshotPage(listOf(Row("disk")), null, null, 4, wall.get())
            val payload = checkNotNull(snapshots.encode(Row.serializer(), page))
            assertTrue(
                snapshots.disk.save(
                    session,
                    key,
                    "page",
                    payload,
                    page.updatedAt,
                    page.updatedAt,
                    cache.invalidationStore.revision(Account, tags),
                    null,
                    tags,
                ) {
                    true
                },
            )
        }

        suspend fun persisted(): SnapshotStore.Response? {
            val session = cache.sessionId(Account)
            return snapshots.disk.load(
                session,
                PagingSnapshotStore.key(session, Key, 4, Row.serializer()),
            ) {
                true
            }
        }

        suspend fun advanceDiskRevision() =
            cache.prepareInvalidation(Account, setOf(CacheTag(DataDomain.Paging, Key)))

        fun invalidateInMemory() =
            cache.invalidate(Account, setOf(CacheTag(DataDomain.Paging, Key)))

        fun holdWriter(started: CompletableDeferred<Unit>, release: CompletableDeferred<Unit>) =
            scope.launch {
                cache.writeQueue.run {
                    started.complete(Unit)
                    release.await()
                }
            }

        fun trimMemory() = cache.trimMemory()

        fun recentFrames() = cache.recentCount

        fun bodyCount() = directory.listFiles().orEmpty().count { it.name.startsWith("body-") }

        suspend fun awaitWrites() = cache.writeQueue.awaitIdle()

        fun subscribe(key: String = Key, retention: CacheRetention = CacheRetention.InFlight) =
            scope.launch {
                pages(key, retention).collect()
            }

        override fun close() = cache.close()
    }

    private fun test(body: suspend Fixture.() -> Unit) = runBlocking {
        withTimeout(5_000L) { Fixture(this, directory.newFolder()).use { it.body() } }
    }

    private suspend fun GithubGraphQlPagingSource<Row>.refresh(key: Int? = null) =
        load(PagingSource.LoadParams.Refresh(key, 4, false)).requirePage()

    private suspend fun GithubGraphQlPagingSource<Row>.append(key: Int) =
        load(PagingSource.LoadParams.Append(key, 4, false)).requirePage()

    private suspend fun GithubGraphQlPagingSource<Row>.prepend(key: Int) =
        load(PagingSource.LoadParams.Prepend(key, 4, false)).requirePage()

    private fun PagingSource.LoadResult<Int, Row>.requirePage():
        PagingSource.LoadResult.Page<Int, Row> =
        this as? PagingSource.LoadResult.Page ?: error("Page load returned $this")

    private fun emptyPagingState() =
        PagingState<Int, Row>(emptyList(), null, defaultPagingConfig(4), 0)

    private companion object {
        const val Account = "octo"
        const val Key = "paging-test"

        fun baseline(cursor: String?): GithubGraphQlPage<Row> =
            when (cursor) {
                null -> GithubGraphQlPage(listOf(Row("first")), "two")
                "two" -> GithubGraphQlPage(listOf(Row("anchor"), Row("extra")), "three")
                "three" -> GithubGraphQlPage(listOf(Row("old-suffix")), null)
                "replacement" -> GithubGraphQlPage(listOf(Row("new-suffix")), null)
                else -> error("Unexpected cursor: $cursor")
            }

        fun http(code: Int) = HttpException(Response.error<Any>(code, "fixture".toResponseBody()))
    }
}
