package moe.yumeyuka.yumehub.data.repository

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import moe.yumeyuka.yumehub.core.model.ExploreCategory
import moe.yumeyuka.yumehub.data.auth.SessionFailures
import moe.yumeyuka.yumehub.data.network.GithubRequestPolicy
import moe.yumeyuka.yumehub.data.network.NetworkModule
import moe.yumeyuka.yumehub.data.storage.mmkv.MemoryStorage
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import okio.Buffer
import org.junit.Assert.*
import org.junit.Test

class GraphQlSearchRepositoryTest {
    private val tokens = TokenStore.forTesting(MemoryStorage(), "alice" to "a", "bob" to "b")
    private val operations = mutableListOf<Pair<String, String?>>()

    private fun repository(afterSend: () -> Unit = {}): GraphQlSearchRepository {
        val policy = GithubRequestPolicy()
        val client =
            OkHttpClient.Builder()
                .addInterceptor(
                    NetworkModule.githubInterceptor("test", tokens, SessionFailures(), policy),
                )
                .addInterceptor { chain ->
                    val request = chain.request()
                    val buffer = Buffer()
                    requireNotNull(request.body).writeTo(buffer)
                    val payload = Json.parseToJsonElement(buffer.readUtf8()).jsonObject
                    val operation = payload.getValue("operationName").jsonPrimitive.content
                    operations.add(operation to request.header("Authorization"))
                    afterSend()
                    Response.Builder()
                        .request(request)
                        .protocol(Protocol.HTTP_1_1)
                        .code(200)
                        .message("fixture")
                        .body(
                            """{"data":{"search":{"repositoryCount":0,"userCount":0,"pageInfo":{"hasNextPage":false},"nodes":[]},"codeSearch":{"pageInfo":{"hasNextPage":false},"nodes":[]}}}"""
                                .toResponseBody(NetworkModule.jsonMediaType),
                        )
                        .build()
                }
                .build()
        val retrofit = NetworkModule.provideRetrofit(client, Json, tokens)
        return GraphQlSearchRepository(
            NetworkModule.provideGitHubGraphQlApi(retrofit, tokens, policy),
            tokens,
        )
    }

    @Test
    fun allSearchKindsRejectInactiveAccountAndUseRequestedAccount() = runBlocking {
        val repository = repository()
        for (operation in searches(repository, "bob")) {
            assertTrue(runCatching { operation() }.exceptionOrNull() is CancellationException)
        }
        assertTrue(operations.isEmpty())

        for (operation in searches(repository, "ALICE")) operation()
        assertEquals(
            listOf("ExploreActors", "GlobalCodeSearch", "ExploreSearch").map { it to "Bearer a" },
            operations,
        )
    }

    @Test
    fun allSearchKindsDiscardRepliesFromPreviousSessionEvenWithSameToken() = runBlocking {
        val repository = repository {
            tokens.selectAccount("bob")
            tokens.selectAccount("alice")
        }
        for (operation in searches(repository, "alice")) {
            assertTrue(runCatching { operation() }.exceptionOrNull() is CancellationException)
        }
        assertEquals(3, operations.size)
    }

    private fun searches(
        repository: GraphQlSearchRepository,
        account: String,
    ): List<suspend () -> Any> =
        listOf(
            { repository.actors("query", false, null, account) },
            { repository.code("query", null, account) },
            { repository.page("query", ExploreCategory.Repositories, null, account) },
        )
}
