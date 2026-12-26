package moe.yumeyuka.yumehub.data.cache

import java.io.IOException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.*
import kotlinx.coroutines.channels.Channel
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import moe.yumeyuka.yumehub.data.auth.SessionFailures
import moe.yumeyuka.yumehub.data.markdown.MarkdownHtmlCache
import moe.yumeyuka.yumehub.data.markdown.MarkdownHtmlKey
import moe.yumeyuka.yumehub.data.network.GithubRequestPolicy
import moe.yumeyuka.yumehub.data.network.NetworkModule
import moe.yumeyuka.yumehub.data.storage.mmkv.*
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import retrofit2.HttpException
import retrofit2.Response

class CacheRetentionTest {
    @get:Rule val folder = TemporaryFolder()
    private val stores = ConcurrentHashMap<String, MemoryStorage>()
    private val provider = MMKVProvider.inMemory { stores.computeIfAbsent(it) { MemoryStorage() } }
    private val tokens =
        TokenStore.forTesting(MemoryStorage(), "alice" to "first", "bob" to "second")
    private var now = 0L
    private val tag = CacheTag(DataDomain.Repositories, "repo")

    private fun open(snapshots: PagingSnapshotStore = testSnapshots(Json, folder.root)) =
        CachedDataRepository(tokens, provider, Json, snapshots, { now }, { 100_000L + now })

    private fun CachedDataRepository.snapshot(account: String = "alice") =
        resource(
            account,
            "details",
            String.serializer(),
            tags = setOf(tag),
            retention = CacheRetention.Snapshot,
        )

    @Test
    fun arbitrarySearchAndDeepRequestsNeverEnterEitherBudget() = runBlocking {
        open().use { cache ->
            repeat(1_024) { n ->
                val result =
                    cache.resource("alice", "search-$n", String.serializer()).awaitWhileNeeded(
                        true,
                    ) {
                        "hit-$n"
                    }
                assertEquals("hit-$n", result)
            }
            cache.writeQueue.awaitIdle()
            assertEquals(0, cache.recentCount)
            assertEquals(0L, cache.recentSize)
            assertTrue(folder.root.walk().none { it.isFile })
        }
    }

    @Test
    fun boundedMeasuredEntriesAndTrimNeverSplitAHeldFlow() = runBlocking {
        open().use { cache ->
            fun item(n: Int) =
                cache.resource(
                    "alice",
                    "card-$n",
                    String.serializer(),
                    retention = CacheRetention.Memory,
                )
            val held = item(0).state
            repeat(64) { n ->
                item(n).await { "body-$n" }
                cache.writeQueue.awaitIdle()
            }
            assertEquals(48, cache.recentCount)
            assertSame(held, item(0).state)
            val body = "m".repeat(900 * 1024)
            repeat(12) { n ->
                item(100 + n).await { body }
                cache.writeQueue.awaitIdle()
                assertTrue(cache.recentSize <= 8L * 1024 * 1024)
            }
            assertEquals(9, cache.recentCount)
            assertTrue(folder.root.walk().none { it.isFile })
            cache.trimMemory()
            assertEquals(0, cache.recentCount)
            assertSame(held, item(0).state)
            assertEquals("body-0", held.value.data)
        }
    }

    @Test
    fun projectedSnapshotsCannotRetainADeepListOrExposeItsSuffixOnRestart() = runBlocking {
        fun CachedDataRepository.projected() =
            resource(
                "alice",
                "window",
                String.serializer(),
                retention = CacheRetention.Snapshot,
                snapshotValue = { it.substringBefore('|') },
            )
        open().use { cache ->
            val window = cache.projected()
            assertEquals("first|deep", window.await { "first|deep" })
            cache.writeQueue.awaitIdle()
            assertEquals(0, cache.recentCount)
            assertEquals("first|deep", window.cached)
        }
        open().use { cache -> assertEquals("first", cache.projected().restore()) }
    }

    @Test
    fun revisionIsNotAClockAndAnObsoleteOrOversizedReplacementCannotRevive() = runBlocking {
        open().use { cache ->
            cache.snapshot().await { "initial" }
            cache.writeQueue.awaitIdle()
            cache.persistInvalidation("alice", setOf(tag))
        }
        now = -60_000
        open().use { cache ->
            val item = cache.snapshot()
            assertNull(item.restore())
            assertEquals("new", item.await { "new" })
            cache.writeQueue.awaitIdle()
        }
        open().use { cache ->
            val item = cache.snapshot()
            assertEquals("new", item.restore())
            val large = "x".repeat(1024 * 1024)
            assertSame(large, item.await { large })
            cache.writeQueue.awaitIdle()
            assertEquals(0, cache.recentCount)
        }
        open().use { cache -> assertNull(cache.snapshot().restore()) }
    }

    @Test
    fun failedRemovalForcesADurableBarrierAndDoubleFailureDisablesRestoration() = runBlocking {
        var diskFull = false
        val broken =
            SnapshotStore(folder.root, Json) { _, _ ->
                if (diskFull) throw IOException("disk full")
            }
        var marksFull = false
        stores["cache-invalidation-v1"] =
            object : MemoryStorage() {
                override fun encode(key: String, value: String) =
                    !marksFull && super.encode(key, value)
            }
        val denied = HttpException(Response.error<Any>(403, "denied".toResponseBody()))
        for (both in listOf(false, true)) {
            open(PagingSnapshotStore(broken, Json)).use { cache ->
                val item = cache.snapshot()
                assertNull(item.restore())
                item.await { "private" }
                cache.writeQueue.awaitIdle()
                diskFull = true
                marksFull = both
                assertSame(
                    denied,
                    runCatching { item.await(true) { throw denied } }.exceptionOrNull(),
                )
                assertNull(item.cached)
                assertEquals(!both, cache.persistenceEnabled("alice", cache.sessionGeneration()))
                diskFull = false
            }
            if (!both) {
                open().use { cache ->
                    assertTrue(
                        cache.invalidationStore.revision("alice", listOf(tag.diskValue())) > 0L,
                    )
                    assertNull(cache.snapshot().restore())
                }
            }
        }
    }

    @Test
    fun aDeniedReadRemovesTheOldFrameAcrossRestartButATransientErrorDoesNot() = runBlocking {
        open().use { cache ->
            cache.snapshot().await { "old" }
            cache.writeQueue.awaitIdle()
        }
        for (status in listOf(503, 403)) {
            open().use { cache ->
                val item = cache.snapshot()
                assertEquals("old", item.restore())
                val error = HttpException(Response.error<Any>(status, "failure".toResponseBody()))
                assertSame(error, runCatching { item.await { throw error } }.exceptionOrNull())
                assertEquals(if (status == 503) "old" else null, item.cached)
            }
        }
        open().use { cache -> assertNull(cache.snapshot().restore()) }
    }

    @Test
    fun switchingAwayAndBackCannotRestoreAnOldSessionsSnapshotOrLateResponse() = runBlocking {
        open().use { cache ->
            val previous = cache.snapshot()
            previous.await { "first" }
            cache.writeQueue.awaitIdle()
            val ready = CompletableDeferred<Unit>()
            val finish = CompletableDeferred<Unit>()
            val job =
                previous.refresh(true) {
                    ready.complete(Unit)
                    withContext(NonCancellable) { finish.await() }
                    "late"
                }
            ready.await()
            tokens.selectAccount("bob")
            assertNull(previous.cached)
            assertNull(cache.snapshot("bob").restore())
            tokens.selectAccount("alice")
            finish.complete(Unit)
            job.join()
            cache.writeQueue.awaitIdle()
            assertNull(cache.snapshot().restore())
        }
    }

    @Test
    fun twoEncodersAndSixteenQueuedKeysDoNotDelayCriticalBarriers() = runBlocking {
        withTimeout(5_000) {
            open().use { cache ->
                val queue = cache.writeQueue
                val started = Channel<Unit>(2)
                val release = CompletableDeferred<Unit>()
                repeat(2) { n ->
                    queue.snapshot("active-$n") {
                        started.send(Unit)
                        release.await()
                        null
                    }
                }
                repeat(2) { started.receive() }
                val latest = AtomicInteger(-1)
                val committed = AtomicInteger()
                repeat(1000) { n ->
                    queue.snapshot("key-$n") {
                        suspend {
                            committed.incrementAndGet()
                            if (n == 999) latest.set(n)
                        }
                    }
                }
                queue.snapshot("key-999") { suspend { latest.set(1000) } }
                assertEquals(16, queue.queuedCount)
                cache.persistInvalidation("alice", setOf(tag))
                assertTrue(cache.invalidationStore.revision("alice", listOf(tag.diskValue())) > 0)
                release.complete(Unit)
                queue.awaitIdle()
                assertEquals(1000, latest.get())
                assertEquals(15, committed.get())
            }
        }
    }

    @Test
    fun markdownHasItsOwnCountAndByteLimitsAndCanBeTrimmedWithoutChangingSession() {
        val html = MarkdownHtmlCache("alice", "a", 1L) { 0L }
        fun key(n: Int) = MarkdownHtmlKey(0, "version-$n", null, null, null, false, null, false)
        repeat(9) { html.put(key(it), "doc-$it") }
        assertNull(html.get(key(0)))
        assertEquals("doc-1", html.get(key(1)))
        val large = "x".repeat(4 * 1024 * 1024)
        html.put(key(10), large)
        assertNull(html.get(key(1)))
        assertSame(large, html.get(key(10)))
        html.clear()
        assertNull(html.get(key(10)))
        assertTrue(html.put(key(11), "new"))
    }

    @Test
    fun identicalDemandTraceComparesActualCallsAndTimeToExternalChange() = runBlocking {
        suspend fun trace(force: Boolean): Pair<Int, Long> {
            now = 0L
            val sent = AtomicInteger()
            val policy = GithubRequestPolicy({ 100_000L + now }, { now })
            val client =
                OkHttpClient.Builder()
                    .addInterceptor(
                        NetworkModule.githubInterceptor("test", tokens, SessionFailures(), policy),
                    )
                    .addInterceptor { chain ->
                        sent.incrementAndGet()
                        okhttp3.Response.Builder()
                            .request(chain.request())
                            .protocol(Protocol.HTTP_1_1)
                            .code(200)
                            .message("OK")
                            .body((if (now < 15_000) "old" else "changed").toResponseBody())
                            .build()
                    }
                    .build()
            val wire = NetworkModule.provideRetrofit(client, Json, tokens).callFactory()
            val request = Request.Builder().url("https://api.github.com/user").build()
            var delay = -1L
            open().use { cache ->
                val item = cache.resource("alice", "active", String.serializer())
                for (tick in 0..6) {
                    now = tick * 10_000L
                    val value =
                        item.await(force) {
                            wire.newCall(request).execute().use { it.body.string() }
                        }
                    if (value == "changed" && delay < 0L) delay = now - 15_000L
                }
            }
            return sent.get() to delay
        }
        assertEquals(7 to 5_000L, trace(force = true))
        assertEquals(2 to 45_000L, trace(force = false))
    }
}
