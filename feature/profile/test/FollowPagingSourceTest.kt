package moe.yumeyuka.yumehub.feature.profile

import androidx.paging.PagingSource
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import moe.yumeyuka.yumehub.data.api.GitHubGraphQlApi
import moe.yumeyuka.yumehub.data.api.dto.GraphQlRequest
import moe.yumeyuka.yumehub.data.api.dto.GraphQlResponse
import moe.yumeyuka.yumehub.data.network.SingleSubmission
import moe.yumeyuka.yumehub.data.repository.GithubPageException
import moe.yumeyuka.yumehub.data.storage.mmkv.KeyValueStorage
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore
import org.junit.Assert.*
import org.junit.Test

class FollowPagingSourceTest {
    private val tokens = TokenStore.forTesting(MemoryStorage(), "alice" to "fixture")
    private val refresh = PagingSource.LoadParams.Refresh<String>(null, FollowPageSize, false)

    private fun source(reply: (GraphQlRequest, Map<String, String>) -> String) =
        FollowPagingSource(
            object : GitHubGraphQlApi {
                override suspend fun execute(
                    request: GraphQlRequest,
                    headers: Map<String, String>,
                    policy: SingleSubmission?,
                ): GraphQlResponse = Json.decodeFromString(reply(request, headers))
            },
            "subject",
            true,
            tokens,
            "alice",
            tokens.sessionGeneration.value,
        )

    @Test
    fun partialPageStaysUsableButRepliesAndRetriesAfterLogoutAreRejected() = runBlocking {
        var sent = 0
        val source = source { _, headers ->
            assertEquals("Bearer fixture", headers["Authorization"])
            if (++sent == 2) tokens.clear()
            """{"data":{"user":{"following":{"nodes":[{"login":"octo"},null],"pageInfo":{"hasNextPage":true,"endCursor":"cursor"}}}},"errors":[{"message":"name unavailable","type":"FORBIDDEN","path":["user","following","nodes",0,"name"]}]}"""
        }
        val first = source.load(refresh) as PagingSource.LoadResult.Page<String, FollowUser>
        assertEquals(listOf("octo", null), first.data.map { it.login })
        assertEquals("cursor", first.nextKey)
        val append = PagingSource.LoadParams.Append("cursor", FollowPageSize, false)
        assertTrue(runCatching { source.load(append) }.exceptionOrNull() is CancellationException)
        assertTrue(runCatching { source.load(append) }.exceptionOrNull() is CancellationException)
        assertEquals(2, sent)
    }

    @Test
    fun missingRootKeepsGraphQlDenialAsCause() = runBlocking {
        val source = source { _, _ ->
            """{"data":{"user":null},"errors":[{"message":"Not found","type":"NOT_FOUND","path":["user"]}]}"""
        }
        val failed = source.load(refresh) as PagingSource.LoadResult.Error<String, FollowUser>
        val cause = failed.throwable.cause as GithubPageException
        assertEquals("NOT_FOUND", cause.errors.single().type)
    }

    private class MemoryStorage : KeyValueStorage {
        private val values = mutableMapOf<String, Any>()

        private fun put(key: String, value: Any) = values.put(key, value).let { true }

        override fun decodeString(key: String) = values[key] as? String

        override fun encode(key: String, value: String) = put(key, value)

        override fun decodeBool(key: String, defaultValue: Boolean) =
            values[key] as? Boolean ?: defaultValue

        override fun encode(key: String, value: Boolean) = put(key, value)

        override fun decodeInt(key: String, defaultValue: Int) = values[key] as? Int ?: defaultValue

        override fun encode(key: String, value: Int) = put(key, value)

        override fun decodeFloat(key: String, defaultValue: Float) =
            values[key] as? Float ?: defaultValue

        override fun encode(key: String, value: Float) = put(key, value)

        @Suppress("UNCHECKED_CAST")
        override fun decodeStringSet(key: String) = values[key] as? Set<String>

        override fun encode(key: String, value: Set<String>) = put(key, value)

        override fun removeValueForKey(key: String) {
            values.remove(key)
        }

        override fun removeValuesForKeys(keys: Array<String>) = keys.forEach(::removeValueForKey)

        override fun allKeys() = values.keys.toTypedArray()

        override fun getValueActualSize(key: String) = values[key]?.toString()?.length ?: 0

        override fun sync() = Unit
    }
}
