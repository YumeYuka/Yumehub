package moe.yumeyuka.yumehub.data.markdown

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import moe.yumeyuka.yumehub.data.auth.SessionFailures
import moe.yumeyuka.yumehub.data.network.GithubRequestPolicy
import moe.yumeyuka.yumehub.data.network.NetworkModule
import moe.yumeyuka.yumehub.data.storage.mmkv.MemoryStorage
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import okio.Buffer
import org.junit.Assert.assertEquals
import org.junit.Test

class GithubMarkdownRepositoryTest {
    @Test
    fun publishedCommentWithoutNodeKeepsPostAndDoesNotReuseParentHtml() = runBlocking {
        val tokens = TokenStore.forTesting(MemoryStorage(), "octo" to "fixture")
        val policy = GithubRequestPolicy()
        val requests = mutableListOf<Request>()
        val client =
            OkHttpClient.Builder()
                .addInterceptor(
                    NetworkModule.githubInterceptor("test", tokens, SessionFailures(), policy),
                )
                .addInterceptor { chain ->
                    val request = chain.request()
                    requests.add(request)
                    val body =
                        when (request.url.encodedPath) {
                            "/graphql" ->
                                """{"data":{"repository":{"work":{"bodyHtml":"<p>Parent</p>"}}}}"""
                            "/markdown" -> "<p>Comment</p>"
                            else -> error("Unexpected request: ${request.url}")
                        }
                    Response.Builder()
                        .request(request)
                        .protocol(Protocol.HTTP_1_1)
                        .code(200)
                        .message("OK")
                        .body(body.toResponseBody(NetworkModule.jsonMediaType))
                        .build()
                }
                .build()
        val retrofit = NetworkModule.provideRetrofit(client, Json, tokens)
        val repository =
            GithubMarkdownRepository(
                NetworkModule.provideGitHubApi(retrofit),
                NetworkModule.provideGitHubGraphQlApi(retrofit, tokens, policy),
                tokens,
            )
        val parent = "https://github.com/acme/widget/issues/19"
        repeat(2) {
            assertEquals("<p>Parent</p>", repository.render("Comment", pageUrl = parent))
            assertEquals(
                "<p>Comment</p>",
                repository.render("Comment", pageUrl = parent, renderTextOnly = true),
            )
        }

        assertEquals(listOf("/graphql", "/markdown"), requests.map { it.url.encodedPath })
        val post = requests.last()
        assertEquals("POST", post.method)
        val payload = Buffer().also { requireNotNull(post.body).writeTo(it) }.readUtf8()
        val fields = Json.parseToJsonElement(payload).jsonObject
        assertEquals("Comment", fields.getValue("text").jsonPrimitive.content)
        assertEquals("acme/widget", fields.getValue("context").jsonPrimitive.content)
    }
}
