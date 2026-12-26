package moe.yumeyuka.yumehub.data.repository

import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonPrimitive
import moe.yumeyuka.yumehub.data.api.GitHubGraphQlApi
import moe.yumeyuka.yumehub.data.api.dto.GraphQlRequest
import moe.yumeyuka.yumehub.data.api.dto.GraphQlResponse
import moe.yumeyuka.yumehub.data.cache.CachedDataRepository
import moe.yumeyuka.yumehub.data.network.SingleSubmission
import moe.yumeyuka.yumehub.data.storage.mmkv.MMKVProvider
import moe.yumeyuka.yumehub.data.storage.mmkv.MemoryStorage
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore
import moe.yumeyuka.yumehub.data.storage.mmkv.testSnapshots
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class NotificationRetentionTest {
    @get:Rule val directory = TemporaryFolder()

    private val stores = ConcurrentHashMap<String, MemoryStorage>()
    private val provider = MMKVProvider.inMemory { stores.computeIfAbsent(it) { MemoryStorage() } }
    private val tokens = TokenStore.forTesting(MemoryStorage(), "alice" to "fixture")

    private fun open() =
        CachedDataRepository(tokens, provider, Json, testSnapshots(Json, directory.root))

    @Test
    fun restoresOnlyDefaultFirstWindowWithItsOriginalContinuation() = runBlocking {
        withTimeout(10_000L) {
            val cursors = mutableListOf<String?>()
            val graphQl =
                object : GitHubGraphQlApi {
                    override suspend fun execute(
                        request: GraphQlRequest,
                        headers: Map<String, String>,
                        policy: SingleSubmission?,
                    ): GraphQlResponse {
                        val cursor = request.variables["after"]?.jsonPrimitive?.content
                        cursors.add(cursor)
                        return when (cursor) {
                            null -> page("first", "first-cursor")
                            "first-cursor" -> page("second", "second-cursor")
                            else -> error("Unexpected continuation: $cursor")
                        }
                    }
                }
            val defaultQuery = NotificationsQuery()
            val filtered =
                listOf(
                    NotificationsQuery(includeRead = true),
                    NotificationsQuery(done = true),
                    NotificationsQuery(repository = "alice/first"),
                )
            open().use { cache ->
                val repository = NotificationsRepository(cache, tokens, graphQl)
                val defaultResource = repository.resource("alice", defaultQuery)
                val active =
                    repository.loadPages("alice", defaultQuery, fromPage = 1, throughPage = 2)
                cache.writeQueue.awaitIdle()
                assertEquals(
                    listOf("first", "second"),
                    defaultResource.cached?.notifications?.map { it.id },
                )
                assertEquals(listOf("first-cursor", "second-cursor"), active.cursorHistory)

                repository.loadPages("alice", defaultQuery, fromPage = 2, replace = true)
                assertEquals(listOf("second"), defaultResource.cached?.notifications?.map { it.id })
                val filteredResources = filtered.map { query ->
                    repository.resource("alice", query)
                }
                filtered.forEach { repository.loadPages("alice", it, fromPage = 1) }
                cache.writeQueue.awaitIdle()
                assertEquals(
                    listOf(1, 1, 1),
                    filteredResources.map { it.cached?.notifications?.size },
                )
            }

            open().use { cache ->
                val repository = NotificationsRepository(cache, tokens, graphQl)
                val defaultResource = repository.resource("alice", defaultQuery)
                val restored = requireNotNull(defaultResource.restore())
                assertEquals(listOf("first"), restored.notifications.map { it.id })
                assertEquals(listOf("alice/first"), restored.repositories)
                assertEquals(1, restored.loadedThroughPage)
                assertEquals(listOf(1), restored.pageItemCounts)
                assertEquals("first-cursor", restored.nextCursor)
                assertEquals(listOf("first-cursor"), restored.cursorHistory)
                filtered.forEach { assertNull(repository.resource("alice", it).restore()) }

                cursors.clear()
                val extended = repository.loadPages("alice", defaultQuery, fromPage = 2)
                assertEquals(listOf("first-cursor"), cursors)
                assertEquals(listOf("first", "second"), extended.notifications.map { it.id })
            }
        }
    }

    @Test
    fun uncertainBoundariesDoNotProduceAFirstWindow() {
        val empty = NotificationsSnapshot(loadedThroughPage = 1, pageItemCounts = listOf(0))
        assertEquals(empty, empty.firstWindow())
        assertNull(empty.copy(pagingPaused = true).firstWindow())
        assertNull(empty.copy(loadedFromPage = 2, loadedThroughPage = 2).firstWindow())
        assertNull(empty.copy(loadedThroughPage = 2, cursorHistory = listOf("next")).firstWindow())
    }

    private fun page(name: String, next: String): GraphQlResponse =
        GraphQlResponse(
            Json.parseToJsonElement(
                """{"viewer":{"notificationThreads":{
                "pageInfo":{"hasNextPage":true,"endCursor":"$next"},
                "nodes":[{"id":"$name","isUnread":true,"title":"$name","lastUpdatedAt":"2026-12-23",
                "subject":{"repository":{"name":"$name","owner":{"login":"alice"}}}}]
            }}}""",
            ),
        )
}
