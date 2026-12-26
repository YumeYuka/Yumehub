package moe.yumeyuka.yumehub.data.cache

import java.io.IOException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.first
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import moe.yumeyuka.yumehub.data.storage.mmkv.*
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.Assert.*
import org.junit.Test
import retrofit2.HttpException
import retrofit2.Response

class CachedResourceTest {
    private val stores = ConcurrentHashMap<String, MemoryStorage>()
    private val provider = MMKVProvider.inMemory { name ->
        stores.computeIfAbsent(name) { MemoryStorage() }
    }
    private val tokens = TokenStore.forTesting(MemoryStorage(), "alice" to "fixture")
    private var elapsed = 0L
    private var wall = 1_000_000L
    @get:org.junit.Rule val directory = org.junit.rules.TemporaryFolder()

    private fun open() =
        CachedDataRepository(
            tokens,
            provider,
            Json,
            testSnapshots(Json, directory.root),
            { elapsed },
            { wall },
        )

    private fun CachedDataRepository.item() =
        resource(
            "alice",
            "item",
            String.serializer(),
            tags = setOf(CacheTag(DataDomain.Profile)),
            retention = CacheRetention.Snapshot,
        )

    private fun test(block: suspend CoroutineScope.(CachedResource<String>) -> Unit) = runBlocking {
        withTimeout(10000) { open().use { block(it.item()) } }
    }

    @Test
    fun observersAndForceJoinOneRequestAndAnEqualReplyPreservesTheBody() = test { item ->
        val started = CompletableDeferred<Unit>()
        val release = CompletableDeferred<Unit>()
        val count = AtomicInteger()
        val observers =
            List(20) {
                async(start = CoroutineStart.UNDISPATCHED) {
                    item
                        .observe {
                            count.incrementAndGet()
                            started.complete(Unit)
                            release.await()
                            RemoteFetch.Fresh("confirmed")
                        }
                        .first { it.data != null }
                }
            }
        started.await()
        val forced =
            async(start = CoroutineStart.UNDISPATCHED) { item.await(true) { error("duplicate") } }
        release.complete(Unit)
        observers.awaitAll().forEach { assertEquals("confirmed", it.data) }
        assertEquals(1, count.get())
        val body = forced.await()
        val timestamp = item.state.value.updatedAt
        elapsed += 59_999
        wall -= 600_000
        assertSame(body, item.await { error("wall clock rollback") })
        elapsed++
        assertSame(body, item.await { String(body.toCharArray()) })
        assertEquals(timestamp, item.state.value.updatedAt)
        assertSame(body, item.fresh())
    }

    @Test
    fun matching304RenewsOnlyValidationAndPatchClearsTheValidatorWithoutRenewing() = test { item ->
        suspend fun read(fetch: (String?) -> RemoteFetch<String>): CachedDataState<String> =
            item
                .observe { fetch(it) }
                .first { !it.refreshing && (it.data != null || it.error != null) }
        val initial = read { RemoteFetch.Fresh("v1", "tag") }
        elapsed += 60_000
        wall += 60_000
        val checked = read {
            assertEquals("tag", it)
            RemoteFetch.NotModified
        }
        assertEquals(initial.updatedAt, checked.updatedAt)
        elapsed += 59_999
        item.update("patch")
        assertEquals("patch", item.fresh())
        elapsed++
        val patched = read {
            assertNull(it)
            RemoteFetch.NotModified
        }
        assertEquals("patch", patched.data)
        assertTrue(patched.error is IllegalStateException)
        assertNull(item.fresh())
        assertEquals("v2", item.await(true) { "v2" })
    }

    @Test
    fun diskIsReadableImmediatelyButCannotSatisfyTheFirstRemoteRead() = runBlocking {
        open().use { cache ->
            val item = cache.item()
            item.await { "previous" }
            cache.writeQueue.awaitIdle()
        }
        open().use { cache ->
            val item = cache.item()
            assertEquals("previous", item.restore())
            assertNull(item.fresh())
            assertEquals("external", item.await { "external" })
        }
    }

    @Test
    fun temporaryFailuresAreSuppressedButExplicitRetryAndInvalidationCanProceed() = test { item ->
        val calls = AtomicInteger()
        item.await { "old" }
        elapsed = 60_000
        for (seconds in listOf(2, 4, 8, 16, 32, 60, 60)) {
            val failure = HttpException(Response.error<Any>(503, "busy".toResponseBody()))
            suspend fun attempt() = runCatching {
                item.await {
                    calls.incrementAndGet()
                    throw failure
                }
            }
                .exceptionOrNull()
            val prior = calls.get()
            assertSame(failure, attempt())
            elapsed += seconds * 1000L - 1
            assertSame(failure, attempt())
            assertEquals(prior + 1, calls.get())
            assertEquals("old", item.cached)
            assertSame(failure, item.state.value.error)
            elapsed++
        }
        runCatching { item.await { throw IOException() } }
        assertEquals("retry", item.await(true) { "retry" })
        runCatching { item.await(true) { throw IOException() } }
        item.invalidate()
        assertEquals("invalidate", item.await { "invalidate" })
        val denied = HttpException(Response.error<Any>(404, "gone".toResponseBody()))
        runCatching { item.await(true) { throw denied } }
        assertNull(item.cached)
        assertSame(denied, item.state.value.error)
    }

    @Test
    fun onlyCommittedRemoteChangesCanPropagate() = test { item ->
        val changes = mutableListOf<Pair<String, String>>()
        item.onAccepted { old, next -> changes.add(old to next) }
        item.await { "one" }
        val started = CompletableDeferred<Unit>()
        val release = CompletableDeferred<Unit>()
        val delayed =
            item.refreshConfirmed(true) {
                started.complete(Unit)
                withContext(NonCancellable) { release.await() }
                RemoteFetch.Fresh("late") { fail("late projection") }
            }
        started.await()
        item.update("write")
        release.complete(Unit)
        delayed.join()
        assertEquals("write", item.cached)
        item.await(true) { "write" }
        item.await(true) { "external" }
        assertEquals(listOf("write" to "external"), changes)
    }
}
