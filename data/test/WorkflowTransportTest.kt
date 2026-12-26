package moe.yumeyuka.yumehub.data.repository

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import moe.yumeyuka.yumehub.data.auth.SessionFailures
import moe.yumeyuka.yumehub.data.cache.RemoteFetch
import moe.yumeyuka.yumehub.data.network.GithubBackoff
import moe.yumeyuka.yumehub.data.network.GithubCall
import moe.yumeyuka.yumehub.data.network.GithubRequestPolicy
import moe.yumeyuka.yumehub.data.network.NetworkModule
import moe.yumeyuka.yumehub.data.network.QuotaBucket
import moe.yumeyuka.yumehub.data.storage.mmkv.MemoryStorage
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.Assert.*
import org.junit.Test
import retrofit2.HttpException

class WorkflowTransportTest {
    private val tokens = TokenStore.forTesting(MemoryStorage(), "alice" to "a", "bob" to "b")
    private val requests = mutableListOf<Request>()
    private val policy = GithubRequestPolicy(wallMillis = { 0L }, elapsedMillis = { 0L })

    private fun client(vararg replies: Reply): OkHttpClient =
        OkHttpClient.Builder()
            .followRedirects(false)
            .addInterceptor(
                NetworkModule.githubInterceptor("test", tokens, SessionFailures(), policy),
            )
            .addInterceptor { chain ->
                val request = chain.request()
                val reply = replies[requests.size]
                requests.add(request)
                Response.Builder()
                    .request(request)
                    .protocol(Protocol.HTTP_1_1)
                    .code(reply.code)
                    .message("fixture")
                    .body(reply.body.toResponseBody(NetworkModule.jsonMediaType))
                    .apply { reply.location?.let { header("Location", it) } }
                    .build()
            }
            .build()

    @Test
    fun artifactValidatorReturnsNotModifiedAndDenialRetainsHttpStatus() = runBlocking {
        val client = client(Reply(304), Reply(404))
        val cached = listWorkflowArtifacts(client, tokens, "alice", "octo", "demo", 7, 1, "tag")
        assertSame(RemoteFetch.NotModified, cached)
        assertEquals("tag", requests.single().header("If-None-Match"))
        assertApiRequest(requests.single())

        val denied =
            runCatching {
                listWorkflowArtifacts(client, tokens, "alice", "octo", "demo", 7, 2)
            }
                .exceptionOrNull() as GithubPageException
        assertEquals(404, (denied.cause as HttpException).code())
        assertTrue(denied.invalidatesCachedContent())
    }

    @Test
    fun secondaryRateLimitRetainsArtifactsAndBlocksNextNativeCall() = runBlocking {
        val client =
            client(Reply(403, """{"message":"You have exceeded a secondary rate limit."}"""))
        suspend fun artifacts() =
            listWorkflowArtifacts(client, tokens, "alice", "octo", "demo", 7, 1)

        val limited = runCatching { artifacts() }.exceptionOrNull() as GithubPageException
        assertEquals(403, (limited.cause as HttpException).code())
        assertFalse(limited.invalidatesCachedContent())
        assertTrue(runCatching { artifacts() }.exceptionOrNull() is GithubBackoff)
        assertEquals(1, requests.size)
    }

    @Test
    fun artifactDownloadReturnsRedirectAndKeepsExpiryError() = runBlocking {
        val location = "https://logs.blob.core.windows.net/file"
        val client = client(Reply(302, location = location), Reply(410))
        assertEquals(location, workflowArtifactDownload(client, tokens, "alice", "octo", "demo", 8))
        assertApiRequest(requests.single())
        val expired = runCatching {
            workflowArtifactDownload(client, tokens, "alice", "octo", "demo", 9)
        }
            .exceptionOrNull()
        assertTrue(expired is WorkflowArtifactExpired)
        assertEquals(listOf("api.github.com", "api.github.com"), requests.map { it.url.host })
    }

    @Test
    fun logStorageRedirectDoesNotReceiveApiSessionAndOldRunCannotSend() = runBlocking {
        val location = "https://logs.blob.core.windows.net/file"
        val client = client(Reply(302, location = location), Reply(200, "job log\n"))
        val api =
            NetworkModule.provideGitHubApi(NetworkModule.provideRetrofit(client, Json, tokens))
        val run = WorkflowOperations(api, client, tokens, "alice", "octo", "demo", 7)
        assertEquals(listOf("job log", ""), run.logs(8).lines)
        val (apiRequest, download) = requests
        assertEquals("/repos/octo/demo/actions/jobs/8/logs", apiRequest.url.encodedPath)
        assertApiRequest(apiRequest)
        assertEquals(location, download.url.toString())
        assertNull(download.header("Authorization"))
        assertNull(download.tag(GithubCall::class.java))

        tokens.selectAccount("bob")
        tokens.selectAccount("alice")
        assertTrue(runCatching { run.logs(8) }.exceptionOrNull() is CancellationException)
        assertEquals(2, requests.size)
    }

    private fun assertApiRequest(request: Request) {
        assertEquals("Bearer a", request.header("Authorization"))
        val call = requireNotNull(request.tag(GithubCall::class.java))
        assertEquals(QuotaBucket.Core, call.bucket)
        assertEquals(tokens.sessionGeneration.value, call.generation)
    }

    private data class Reply(val code: Int, val body: String = "", val location: String? = null)
}
