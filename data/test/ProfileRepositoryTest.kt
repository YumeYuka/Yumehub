package moe.yumeyuka.yumehub.data.repository

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import moe.yumeyuka.yumehub.data.auth.SessionFailures
import moe.yumeyuka.yumehub.data.cache.CachedDataRepository
import moe.yumeyuka.yumehub.data.network.GithubFailure
import moe.yumeyuka.yumehub.data.network.GithubRequestPolicy
import moe.yumeyuka.yumehub.data.network.NetworkModule
import moe.yumeyuka.yumehub.data.network.githubFailure
import moe.yumeyuka.yumehub.data.storage.mmkv.MMKVProvider
import moe.yumeyuka.yumehub.data.storage.mmkv.MemoryStorage
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore
import moe.yumeyuka.yumehub.data.storage.mmkv.testSnapshots
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import okio.Buffer
import org.junit.Assert.*
import org.junit.Test
import retrofit2.HttpException

class ProfileRepositoryTest {
    @Test
    fun retriesOnlyReadmeFailuresThatMakeTheProfileUnusable() = runBlocking {
        val validationError =
            """{"errors":[{"path":["query UserProfile","user","profileReadme"],"message":"Field 'profileReadme' doesn't exist on type 'User'","extensions":{"code":"undefinedField"}}]}"""
        val fieldError =
            """{"data":{"user":null},"errors":[{"path":["user","profileReadme","contentHTML"],"type":"FORBIDDEN"}]}"""
        for (error in listOf(validationError, fieldError)) {
            withProfiles(Reply(error), Reply(User)) { repository, requests ->
                val profile = repository.loadUserForAccount("alice", "bob", nodeId = "user-1")
                assertEquals("bob", profile.login)
                assertFalse(profile.readmeResolved)
                assertEquals(2, requests.size)
                assertTrue(requests[0].contains("profileReadme"))
                assertFalse(requests[1].contains("profileReadme"))
            }
        }
    }

    @Test
    fun rootDenialAndNullUserDoNotRetryEvenWithAReadmeError() = runBlocking {
        val denied = """{"type":"NOT_FOUND","path":["user"]}"""
        val readme = """{"type":"FORBIDDEN","path":["user","profileReadme"]}"""
        withProfiles(Reply("""{"data":{"user":null},"errors":[$denied,$readme]}""")) {
            repository,
            requests ->
            val failure = runCatching {
                repository.loadUserForAccount("alice", "bob")
            }
                .exceptionOrNull()
            assertTrue(failure is ProfileUnavailableException)
            assertEquals(
                listOf("NOT_FOUND", "FORBIDDEN"),
                (failure?.cause as GithubPageException).errors.map { it.type },
            )
            assertEquals(1, requests.size)
        }
        withProfiles(Reply("""{"data":{"user":null}}""")) { repository, requests ->
            val failure = runCatching {
                repository.loadUserForAccount("alice", "bob")
            }
                .exceptionOrNull()
            assertTrue(failure is ProfileUnavailableException)
            assertEquals(1, requests.size)
        }
    }

    @Test
    fun rateLimitAndUnrelatedErrorsRetainTheirCausesAndDoNotRetry() = runBlocking {
        val cases =
            listOf(
                """{"type":"RATE_LIMITED","path":["user","profileReadme"]}""" to
                    GithubFailure.RateLimited,
                """{"type":"INTERNAL_SERVER_ERROR","path":["user","profileReadme"]}""" to
                    GithubFailure.Transient,
                """{"type":"FORBIDDEN","message":"You have exceeded a secondary rate limit"}""" to
                    GithubFailure.RateLimited,
                """{"type":"FORBIDDEN","path":["user","status"]}""" to GithubFailure.Invalid,
            )
        for ((error, classification) in cases) {
            withProfiles(Reply("""{"data":{"user":null},"errors":[$error]}""")) {
                repository,
                requests ->
                val failure = runCatching {
                    repository.loadUserForAccount("alice", "bob")
                }
                    .exceptionOrNull()
                assertTrue(failure is ProfileException)
                assertTrue(failure?.cause is GithubPageException)
                assertEquals(classification, failure?.githubFailure())
                assertEquals(1, requests.size)
            }
        }
        withProfiles(Reply("{}", code = 503)) { repository, requests ->
            val failure = runCatching {
                repository.loadUserForAccount("alice", "bob")
            }
                .exceptionOrNull()
            assertEquals(503, (failure as HttpException).code())
            assertEquals(1, requests.size)
        }
    }

    @Test
    fun retainsPartialProfileWithoutRefetchingOrClearingAnUnreadableDocument() = runBlocking {
        val partial =
            """{"data":{"user":{"__typename":"User","id":"user-1","login":"bob","showProfileReadme":true,"profileReadme":null}},"errors":[{"type":"FORBIDDEN","path":["user","profileReadme"]}]}"""
        withProfiles(Reply(partial)) { repository, requests ->
            val profile = repository.loadUserForAccount("alice", "bob")
            assertEquals("bob", profile.login)
            assertFalse(profile.readmeResolved)
            assertEquals(1, requests.size)
        }
    }

    @Test
    fun retainsPartialOrganizationWithoutAReadmeRequestAfterAnUpstreamError() = runBlocking {
        val partial =
            """{"data":{"user":{"__typename":"Organization","id":"org-1","login":"bob"}},"errors":[{"type":"INTERNAL_SERVER_ERROR","path":["user","repositories"]}]}"""
        withProfiles(Reply(partial)) { repository, requests ->
            val profile = repository.loadUserForAccount("alice", "bob")
            assertTrue(profile.isOrganization)
            assertFalse(profile.readmeResolved)
            assertEquals(1, requests.size)
        }
    }

    @Test
    fun doesNotDeliverOrRetryAResponseFromAnEarlierLoginOfTheSameAccount() = runBlocking {
        val readmeError =
            """{"data":{"user":null},"errors":[{"type":"FORBIDDEN","path":["user","profileReadme"]}]}"""
        withProfiles(Reply(readmeError, switchAccount = true), Reply(User)) { repository, requests
            ->
            val failure = runCatching {
                repository.loadUserForAccount("alice", "bob")
            }
                .exceptionOrNull()
            assertTrue(failure is CancellationException)
            assertEquals(1, requests.size)
        }
    }

    private suspend fun withProfiles(
        vararg replies: Reply,
        block: suspend (ProfileRepository, List<String>) -> Unit,
    ) {
        val json = Json { ignoreUnknownKeys = true }
        val tokens =
            TokenStore.forTesting(
                MemoryStorage(),
                "alice" to "alice-token",
                "other" to "other-token",
            )
        val stores = MMKVProvider.inMemory { MemoryStorage() }
        val policy = GithubRequestPolicy(wallMillis = { 10_000 }, elapsedMillis = { 1_000 })
        val requests = mutableListOf<String>()
        val client =
            OkHttpClient.Builder()
                .addInterceptor(
                    NetworkModule.githubInterceptor("test", tokens, SessionFailures(), policy),
                )
                .addInterceptor { chain ->
                    val request = chain.request()
                    val reply = replies.getOrNull(requests.size) ?: Reply("{}", code = 500)
                    val body = Buffer().also { request.body!!.writeTo(it) }.readUtf8()
                    requests +=
                        json
                            .parseToJsonElement(body)
                            .jsonObject
                            .getValue("query")
                            .jsonPrimitive
                            .content
                    if (reply.switchAccount) {
                        tokens.selectAccount("other")
                        tokens.selectAccount("alice")
                    }
                    Response.Builder()
                        .request(request)
                        .protocol(Protocol.HTTP_1_1)
                        .code(reply.code)
                        .message("Scripted")
                        .body(reply.json.toResponseBody(NetworkModule.jsonMediaType))
                        .build()
                }
                .build()
        val retrofit = NetworkModule.provideRetrofit(client, json, tokens)
        CachedDataRepository(tokens, stores, json, testSnapshots(json)).use { cache ->
            val repository =
                ProfileRepository(
                    NetworkModule.provideGitHubGraphQlApi(retrofit, tokens, policy),
                    cache,
                    tokens,
                    json,
                    NetworkModule.provideGitHubApi(retrofit),
                )
            block(repository, requests)
        }
    }

    private data class Reply(
        val json: String,
        val code: Int = 200,
        val switchAccount: Boolean = false,
    )

    private companion object {
        const val User = """{"data":{"user":{"__typename":"User","id":"user-1","login":"bob"}}}"""
    }
}
