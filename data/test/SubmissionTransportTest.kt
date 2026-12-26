package moe.yumeyuka.yumehub.data.network

import java.net.InetAddress
import java.net.ServerSocket
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.first
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import moe.yumeyuka.yumehub.data.api.dto.GraphQlRequest
import moe.yumeyuka.yumehub.data.auth.SessionFailures
import moe.yumeyuka.yumehub.data.cache.*
import moe.yumeyuka.yumehub.data.storage.mmkv.*
import okhttp3.*
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.Assert.*
import org.junit.Test

class SubmissionTransportTest {
    private val stores = ConcurrentHashMap<String, MemoryStorage>()
    private val provider = MMKVProvider.inMemory { stores.computeIfAbsent(it) { MemoryStorage() } }
    private val tokens = TokenStore.forTesting(MemoryStorage(), "a" to "one")

    private fun cache() = CachedDataRepository(tokens, provider, Json, testSnapshots(Json))

    private val policy = GithubRequestPolicy()
    private val key = MutationKey(MutationKind.COMMENT, "thread", String.serializer())
    private val client =
        OkHttpClient.Builder()
            .callTimeout(5, java.util.concurrent.TimeUnit.SECONDS)
            .addInterceptor(
                NetworkModule.githubInterceptor("test", tokens, SessionFailures(), policy),
            )

    @Test
    fun lostCommandReceiptIsNotReplayedOnRecovery() = runBlocking {
        withTimeout(15000) {
            ServerSocket(0, 1, InetAddress.getByName("127.0.0.1")).use { socket ->
                socket.soTimeout = 5000
                val received =
                    async(Dispatchers.IO) {
                        socket.accept().use { connection ->
                            connection.soTimeout = 5000
                            val input = connection.getInputStream().bufferedReader()
                            val headers = generateSequence {
                                input.readLine()
                            }
                                .takeWhile { it.isNotEmpty() }
                                .toList()
                            val size =
                                headers
                                    .single { it.startsWith("Content-Length:", true) }
                                    .substringAfter(':')
                                    .trim()
                                    .toInt()
                            repeat(size) { check(input.read() >= 0) }
                            headers.first()
                        }
                    }
                val sent = AtomicInteger()
                val http =
                    client
                        .addInterceptor { chain ->
                            sent.incrementAndGet()
                            val local =
                                chain
                                    .request()
                                    .newBuilder()
                                    .url("http://127.0.0.1:${socket.localPort}/graphql")
                                    .removeHeader("Authorization")
                                    .build()
                            chain.proceed(local)
                        }
                        .build()
                val graph =
                    NetworkModule.provideGitHubGraphQlApi(
                        NetworkModule.provideRetrofit(http, Json, tokens),
                        tokens,
                        policy,
                    )
                var draft = "text"
                cache().use { cache ->
                    val coord = cache.mutations("a")
                    val result =
                        coord
                            .submitCommand(
                                key,
                                emptySet(),
                                onConfirmed = { draft = "" },
                                send = {
                                    graph.execute(
                                        GraphQlRequest("mutation AddComment { addComment }"),
                                        policy = SingleSubmission,
                                    )
                                    "posted"
                                },
                                readBack = { null },
                            )!!
                            .await()
                    assertEquals(WritePhase.UNCERTAIN, result.phase)
                    assertEquals("POST /graphql HTTP/1.1", received.await())
                }
                cache().use { cache ->
                    val coord = cache.mutations("a")
                    coord.ready.first { it }
                    assertEquals(WritePhase.UNCERTAIN, coord.currentCommand(key).phase)
                    assertNull(
                        coord.submitCommand(
                            key,
                            emptySet(),
                            send = {
                                sent.incrementAndGet()
                                "posted"
                            },
                            readBack = { null },
                        ),
                    )
                    coord.reconcileCommand(key) { null }.join()
                    assertEquals(WritePhase.UNCERTAIN, coord.currentCommand(key).phase)
                }
                assertEquals("text", draft)
                assertEquals(1, sent.get())
            }
        }
    }

    @Test
    fun localBlockIsNotASubmissionButReadDenialAfterRestWriteIsUncertain() = runBlocking {
        val count = AtomicInteger()
        val http =
            client
                .addInterceptor { chain ->
                    val code =
                        when (count.incrementAndGet()) {
                            1 -> 204
                            2 -> 404
                            else -> 429
                        }
                    Response.Builder()
                        .request(chain.request())
                        .code(code)
                        .message("test")
                        .protocol(Protocol.HTTP_1_1)
                        .body("".toResponseBody())
                        .build()
                }
                .build()
        val retrofit = NetworkModule.provideRetrofit(http, Json, tokens)
        val api = NetworkModule.provideGitHubApi(retrofit)
        val graph = NetworkModule.provideGitHubGraphQlApi(retrofit, tokens, policy)
        cache().use { cache ->
            val coord = cache.mutations("a")
            val first =
                coord
                    .submitCommand(
                        key,
                        emptySet(),
                        send = {
                            api.cancelWorkflow("a", "r", 1, "Bearer one")
                            api.workflowJob("a", "r", 2, "Bearer one")
                            "done"
                        },
                        readBack = { null },
                    )!!
                    .await()
            assertEquals(WritePhase.UNCERTAIN, first.phase)
            runCatching { graph.execute(GraphQlRequest("query Viewer { viewer { login } }")) }
            val other = key.copy(target = "another")
            val blocked =
                coord
                    .submitCommand(
                        other,
                        emptySet(),
                        send = {
                            graph.execute(
                                GraphQlRequest("mutation AddComment { addComment }"),
                                policy = SingleSubmission,
                            )
                            "posted"
                        },
                        readBack = { error("Not sent; must not reconcile") },
                    )!!
                    .await()
            assertEquals(WritePhase.REJECTED, blocked.phase)
            assertEquals(MutationCoordinator.MutationNotSubmitted, blocked.message)
            assertEquals(3, count.get())
            assertEquals(listOf(key.target), cache.pendingMutations.markers("a").map { it.target })
        }
    }
}
