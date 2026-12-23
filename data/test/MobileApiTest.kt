package moe.yumeyuka.yumehub.data.repository

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.*
import moe.yumeyuka.yumehub.data.api.GitHubApi
import moe.yumeyuka.yumehub.data.network.NetworkModule
import moe.yumeyuka.yumehub.data.network.SingleSubmission
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import okio.Buffer
import org.junit.Assert.*
import org.junit.Test
import retrofit2.Retrofit
import retrofit2.converter.kotlinx.serialization.asConverterFactory

/** Exercise the production Retrofit signatures with in-memory responses only. */
class MobileApiTest {
    private val requests = mutableListOf<Request>()
    private val api =
        Retrofit.Builder()
            .baseUrl("https://example.invalid/")
            .client(
                OkHttpClient.Builder()
                    .addInterceptor { chain ->
                        val request = chain.request()
                        requests.add(request)
                        val path = request.url.encodedPath
                        val content =
                            when {
                                path.endsWith("/generate") || path == "/user/repos" ->
                                    """{"name":"demo","owner":{"login":"octo"}}"""
                                path.endsWith("/pending_deployments") -> "[]"
                                else -> "{}"
                            }
                        Response.Builder()
                            .request(request)
                            .protocol(Protocol.HTTP_1_1)
                            .message("Mock")
                            .code(if (request.method == "GET") 200 else 201)
                            .body(content.toResponseBody(NetworkModule.jsonMediaType))
                            .build()
                    }
                    .build(),
            )
            .addConverterFactory(Json.asConverterFactory(NetworkModule.jsonMediaType))
            .build()
            .create(GitHubApi::class.java)

    private fun Request.payload(): JsonObject {
        val buffer = Buffer()
        requireNotNull(body).writeTo(buffer)
        return Json.parseToJsonElement(buffer.readUtf8()).jsonObject
    }

    @Test
    fun templateAndPlainCreation() = runBlocking {
        val plain = NewRepository("demo", "", true, "", false, true, "Kotlin", "mit")
        val template = plain.copy(template = "other/project")
        assertEquals("demo", api.createRepository("fixture", plain.payload("octo")).name)
        assertEquals(
            "octo",
            api.fromTemplate("other", "project", "fixture", template.payload("octo")).owner?.login,
        )
        assertEquals(
            listOf("/user/repos", "/repos/other/project/generate"),
            requests.map { it.url.encodedPath },
        )
        assertEquals(plain.payload("octo"), requests.first().payload())
        assertEquals(template.payload("octo"), requests.last().payload())
        checkWrites()
    }

    @Test
    fun runCommandsUseDistinctEndpointsAndOnlyOneEnvironment() = runBlocking {
        val run = 7000000001L
        val env = PendingEnvironment(9000000002L, "test")
        api.cancelWorkflow("a", "b", run, "fixture")
        api.rerunWorkflow("a", "b", run, "fixture")
        api.rerunJob("a", "b", 8000000001L, "fixture")
        api.reviewDeployment("a", "b", run, "fixture", deploymentReview(env, false, "hold"))
        val prefix = "/repos/a/b/actions"
        assertEquals(
            listOf(
                "$prefix/runs/$run/cancel",
                "$prefix/runs/$run/rerun",
                "$prefix/jobs/8000000001/rerun",
                "$prefix/runs/$run/pending_deployments",
            ),
            requests.map { it.url.encodedPath },
        )
        val review = requests.last().payload()
        assertEquals("rejected", review.graphText("state"))
        assertEquals("hold", review.graphText("comment"))
        assertEquals(
            env.id,
            review.getValue("environment_ids").jsonArray.single().jsonPrimitive.long,
        )
        assertEquals("approved", deploymentReview(env, true, "ok").graphText("state"))
        checkWrites()
    }

    @Test
    fun contentsPathPreservesRefAndReservedCharacters() {
        val request =
            api.rawFile("a", "b", "dir/a%20b%23c.pdf", "refs/heads/feature/demo", "fixture")
                .request()
        assertEquals("/repos/a/b/contents/dir/a%20b%23c.pdf", request.url.encodedPath)
        assertEquals("refs/heads/feature/demo", request.url.queryParameter("ref"))
        assertEquals("application/vnd.github.raw+json", request.header("Accept"))
        assertNull(request.tag(SingleSubmission::class.java))
    }

    private fun checkWrites() {
        for (request in requests) {
            assertEquals("fixture", request.header("Authorization"))
            assertEquals("POST", request.method)
            assertSame(SingleSubmission, request.tag(SingleSubmission::class.java))
        }
    }
}
