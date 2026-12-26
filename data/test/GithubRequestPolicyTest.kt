package moe.yumeyuka.yumehub.data.network

import java.io.IOException
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.first
import kotlinx.serialization.json.Json
import moe.yumeyuka.yumehub.data.api.dto.GraphQlRequest
import moe.yumeyuka.yumehub.data.auth.SessionFailures
import moe.yumeyuka.yumehub.data.repository.invalidatesCachedContent
import moe.yumeyuka.yumehub.data.storage.mmkv.MemoryStorage
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore
import okhttp3.*
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.Assert.*
import org.junit.Test

class GithubRequestPolicyTest {
    private var now = 0L
    private var wall = 1_000_000L
    private val policy = GithubRequestPolicy({ wall }, { now })
    private val tokens = TokenStore.forTesting(MemoryStorage(), "a" to "one", "b" to "two")
    private val failures = SessionFailures()
    private val sent = AtomicInteger()
    private var script: (Request) -> Response = { it.reply(200) }
    private val client =
        OkHttpClient.Builder()
            .addInterceptor(NetworkModule.githubInterceptor("test", tokens, failures, policy))
            .addInterceptor {
                sent.incrementAndGet()
                script(it.request())
            }
            .build()
    private val retrofit = NetworkModule.provideRetrofit(client, Json, tokens)
    private val graph = NetworkModule.provideGitHubGraphQlApi(retrofit, tokens, policy)
    private val query = GraphQlRequest("query Test { viewer { login } }")

    private fun Request.reply(
        status: Int,
        text: String = "{}",
        vararg extra: Pair<String, String>,
    ) =
        Response.Builder()
            .request(this)
            .message("test")
            .protocol(Protocol.HTTP_1_1)
            .code(status)
            .body(text.toResponseBody(NetworkModule.jsonMediaType))
            .apply { extra.forEach { (key, value) -> header(key, value) } }
            .build()

    private fun call(path: String = "user", token: String = "one") =
        retrofit
            .callFactory()
            .newCall(
                Request.Builder()
                    .url("https://api.github.com/$path")
                    .header("Authorization", "Bearer $token")
                    .build(),
            )

    private fun blocked(path: String = "user"): Long {
        val count = sent.get()
        val error = assertThrows(GithubBackoff::class.java) { call(path).execute().close() }
        assertEquals(count, sent.get())
        return error.retryAtMillis
    }

    @Test
    fun secondaryLimitRetainsBodyAndSuppressesAllBucketsWithOneProbe() {
        val text = """{"message":"You have exceeded a SECONDARY RATE LIMIT"}"""
        script = { it.reply(403, text) }
        call().execute().use {
            assertEquals(GithubFailure.RateLimited, it.httpException().githubFailure())
            assertEquals(text, it.body.string())
        }
        for (interval in listOf(60, 120, 240, 480, 900, 900)) {
            assertEquals(now + interval * 1000, blocked("search/issues"))
            now += interval * 1000
            call().execute().close()
        }
        now = blocked()
        val probe = GithubCall(0, QuotaBucket.Core)
        policy.admit(probe)
        blocked("search/issues")
        policy.finish(probe)
        script = { it.reply(200) }
        call().execute().close()
        script = { it.reply(429) }
        call().execute().close()
        assertEquals(now + 60_000, blocked())
    }

    @Test
    fun httpErrorsAndPrimaryResetUseTheCorrectBucketAndMonotonicClock() {
        for (status in listOf(401, 403, 404, 410, 408, 500, 503)) {
            script = { it.reply(status, "not-json") }
            call().execute().use {
                assertEquals(
                    status in listOf(401, 403, 404, 410),
                    it.httpException().invalidatesCachedContent(),
                )
            }
        }
        script = {
            it.reply(
                200,
                "{}",
                "X-RateLimit-Remaining" to "0",
                "Retry-After" to "10",
                "X-RateLimit-Reset" to "1020",
            )
        }
        call().execute().use { assertTrue(it.isSuccessful) }
        wall = 0
        assertEquals(20_000L, blocked())
        script = { it.reply(200) }
        call("search/issues").execute().close()
        now = 20_000
        wall = 2_000_000
        script = {
            it.reply(
                403,
                "{}",
                "X-RateLimit-Remaining" to "0",
                "X-RateLimit-Reset" to "1000",
                "Retry-After" to "9223372036854775807",
            )
        }
        call().execute().close()
        assertEquals(80_000L, blocked())
    }

    @Test
    fun graphQlErrorsAreCountedOnceAndLoginIsIndependent() = runBlocking {
        script = { it.reply(200, """{"data":{},"errors":[{"type":"RATE_LIMITED"}]}""") }
        assertEquals("RATE_LIMITED", graph.execute(query).errors.single().type)
        assertEquals(60_000L, blocked())
        val login = NetworkModule.provideGitHubGraphQlApi(retrofit, tokens, policy, login = true)
        script = {
            check(
                it.tag(GithubCall::class.java) == null &&
                    it.header("Authorization") == "Bearer login",
            )
            it.reply(200)
        }
        login.execute(query, mapOf("Authorization" to "Bearer login"))
        assertEquals(2, sent.get())
        now = 60_000L
        script = { it.reply(200, """{"errors":[{"message":"API rate limit exceeded"}]}""") }
        graph.execute(query)
        assertEquals(180_000L, blocked())
    }

    @Test
    fun aDelayedUnauthorizedResponseAndQueuedRequestsCannotClaimANewSession() = runBlocking {
        val queued = call()
        val headers = tokens.authorization("a", 0)
        val started = CountDownLatch(1)
        val release = CountDownLatch(1)
        script = {
            started.countDown()
            check(release.await(5, TimeUnit.SECONDS))
            it.reply(401, "{}", "X-RateLimit-Remaining" to "0")
        }
        val old = async(Dispatchers.IO) { call().execute().close() }
        check(started.await(5, TimeUnit.SECONDS))
        tokens.selectAccount("b")
        tokens.selectAccount("a")
        release.countDown()
        old.await()
        assertThrows(IOException::class.java) { queued.execute().close() }
        assertThrows(IOException::class.java) { call(token = "two").execute().close() }
        assertTrue(
            runCatching { graph.execute(query, headers) }.exceptionOrNull()
                is CancellationException,
        )
        assertEquals(1, sent.get())
        val signal = async(start = CoroutineStart.UNDISPATCHED) { failures.rejectedTokens.first() }
        assertFalse(signal.isCompleted)
        signal.cancelAndJoin()
        script = { it.reply(200) }
        call().execute().close()
        assertEquals(2, sent.get())
    }

    @Test
    fun pollingHeaderDoesNotGateManualReadsOrOtherEndpoints() = runBlocking {
        script = { it.reply(200, "{}", "X-Poll-Interval" to "90") }
        call().execute().close()
        withContext(automaticRead.asContextElement(true)) {
            assertEquals(90_000L, blocked())
            call("repos/a/b").execute().close()
        }
        call().execute().close()
        assertEquals(3, sent.get())
    }
}
