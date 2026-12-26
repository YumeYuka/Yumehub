package moe.yumeyuka.yumehub.data.repository

import androidx.paging.PagingSource.LoadParams
import androidx.paging.PagingSource.LoadResult
import java.net.SocketTimeoutException
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonObjectBuilder
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import moe.yumeyuka.yumehub.data.api.GitHubGraphQlApi
import moe.yumeyuka.yumehub.data.api.dto.GraphQlRequest
import moe.yumeyuka.yumehub.data.api.dto.GraphQlResponse
import moe.yumeyuka.yumehub.data.api.dto.RepositoryDto
import moe.yumeyuka.yumehub.data.cache.CachedDataRepository
import moe.yumeyuka.yumehub.data.network.SingleSubmission
import moe.yumeyuka.yumehub.data.storage.mmkv.MMKVProvider
import moe.yumeyuka.yumehub.data.storage.mmkv.MemoryStorage
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore
import moe.yumeyuka.yumehub.data.storage.mmkv.testSnapshots
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MyRepositoriesRepositoryTest {
    @Test
    fun defaultFirstPageDoesNotScanForLanguagesOrSorting() = test {
        val first = source().refresh().page()

        assertEquals(ids(1..100), first.ids())
        assertNull(first.prevKey)
        assertEquals(2, first.nextKey)
        assertEquals(listOf(ListQuery to null), api.trace())
        val request = api.calls.single()
        assertEquals(JsonPrimitive(100), request.variables["first"])
        assertEquals(AllAffiliations, request.affiliations)
        assertNull(request.variables["privacy"])
    }

    @Test
    fun homePickerSharesTheListReadButDoesNotKeepThePage() = test {
        val started = CompletableDeferred<Unit>()
        val release = CompletableDeferred<Unit>()
        api.respond = {
            started.complete(Unit)
            release.await()
            response(it)
        }
        coroutineScope {
            val first = async { source().refresh().page() }
            started.await()
            val picker =
                async(start = CoroutineStart.UNDISPATCHED) {
                    repositories.pickerPage(Account, null)
                }
            release.complete(Unit)
            assertEquals(first.await().data, picker.await().items)
        }
        assertEquals(listOf(ListQuery to null), api.trace())
        assertEquals("cursor-100", repositories.pickerPage(Account, null).nextCursor)
        assertEquals(2, api.calls.size)
    }

    @Test
    fun cursorBudgetNeverTruncatesAnUnfinishedGlobalSort() = test {
        var batches = 0
        api.respond = { call ->
            val cursor = "pending-${++batches}"
            response(
                call.copy(variables = buildJsonObject { text("after", "cursor-300") }),
                nextCursor = cursor,
            )
        }
        assertTrue(source(sort = "stars").refresh().failure() is GithubPageException)
        assertEquals(1000, batches)
        assertTrue(api.calls.all { it.operation == IndexQuery })
    }

    @Test
    fun languagesAreLoadedOnDemandAndSharedForFiveMinutes() = test {
        source().refresh().page()
        assertEquals(listOf(ListQuery to null), api.trace())

        val expected = listOf("assembly", "Kotlin", "Rust")
        assertEquals(expected, repositories.languages(Account))
        val initialTrace = listOf(ListQuery to null) + scan(LanguageQuery)
        assertEquals(initialTrace, api.trace())
        api.calls
            .filter { it.operation == LanguageQuery }
            .forEach {
                assertEquals(AllAffiliations, it.affiliations)
                assertEquals(JsonPrimitive(100), it.variables["first"])
                assertNull(it.variables["privacy"])
            }

        clock.addAndGet(299_999L)
        assertEquals(expected, repositories.languages(Account))
        assertEquals(initialTrace, api.trace())
        clock.incrementAndGet()
        assertEquals(expected, repositories.languages(Account))
        assertEquals(initialTrace + scan(LanguageQuery), api.trace())

        repositories.invalidateLanguages(Account)
        assertEquals(expected, repositories.languages(Account))
        assertEquals(initialTrace + scan(LanguageQuery) + scan(LanguageQuery), api.trace())
    }

    @Test
    fun closingTheOnlyLanguageConsumerCancelsTheScanAndReopeningStartsFromTheBeginning() = test {
        val started = CompletableDeferred<Unit>()
        val stopped = CompletableDeferred<Unit>()
        val blockOnce = AtomicBoolean(true)
        api.respond = { call ->
            if (
                call.operation == LanguageQuery &&
                    call.after == "cursor-100" &&
                    blockOnce.getAndSet(false)
            ) {
                started.complete(Unit)
                try {
                    awaitCancellation()
                } finally {
                    stopped.complete(Unit)
                }
            }
            response(call)
        }

        coroutineScope {
            val panel = launch { repositories.languages(Account) }
            withTimeout(5_000L) { started.await() }
            panel.cancelAndJoin()
            withTimeout(5_000L) { stopped.await() }
        }
        val cancelledTrace = scan(LanguageQuery).take(2)
        assertEquals(cancelledTrace, api.trace())
        assertEquals(listOf("assembly", "Kotlin", "Rust"), repositories.languages(Account))
        assertEquals(cancelledTrace + scan(LanguageQuery), api.trace())
    }

    @Test
    fun aLanguageCursorCycleDoesNotPublishPartialOptionsAndTheNextOpenRetries() = test {
        api.respond = { call ->
            response(
                call,
                nextCursor =
                    if (call.after == "cursor-200") "cursor-100" else nextCursor(call.after),
            )
        }
        val failedScan = scan(LanguageQuery).take(3)
        assertTrue(
            runCatching { repositories.languages(Account) }.exceptionOrNull()
                is GithubPageException,
        )
        assertEquals(failedScan, api.trace())

        api.respond = { response(it) }
        assertEquals(listOf("assembly", "Kotlin", "Rust"), repositories.languages(Account))
        assertEquals(failedScan + scan(LanguageQuery), api.trace())
    }

    @Test
    fun updatedFiltersYieldSparseBatchesWithoutWaitingForMoreAndKeepTheRealCursor() = test {
        api.respond = { call ->
            // A repository may move while paging. The already-delivered node must not reappear.
            val duplicate =
                when (call.after) {
                    "cursor-100" ->
                        mapOf(101 to rows[6]) // Only a repeat, so this batch is still empty.
                    "cursor-200" ->
                        mapOf(201 to rows[6]) // Do not show the repeat alongside a new match.
                    else -> emptyMap()
                }
            response(call, replacements = duplicate)
        }
        val source = source(type = "private", query = "aLiCe/mAtCh-", language = "kOtLiN")

        val first = source.refresh().page()
        assertEquals(ids(listOf(7)), first.ids())
        assertEquals(listOf(ListQuery to null), api.trace())
        val second = source.append(checkNotNull(first.nextKey)).page()
        assertEquals(ids(listOf(205)), second.ids())
        assertEquals(scan(ListQuery).take(3), api.trace())
        val last = source.append(checkNotNull(second.nextKey)).page()
        assertEquals(ids(listOf(301)), last.ids())
        assertNull(last.nextKey)
        assertEquals(scan(ListQuery), api.trace())
        api.calls.forEach {
            assertEquals(AllAffiliations, it.affiliations)
            assertEquals(JsonPrimitive("PRIVATE"), it.variables["privacy"])
        }
    }

    @Test
    fun starsOrdersAcrossAllBatchesUsesCaseInsensitiveNameForTiesAndHydratesOnlyTheRequestedPage() =
        test {
            val source = source(pageSize = 2, sort = "stars", query = "MaTcH-", language = "KOTLIN")

            val first = source.refresh(2).page()
            assertEquals(ids(listOf(301, 205)), first.ids())
            assertEquals(listOf(99, 31), first.data.map { it.stargazersCount })
            assertEquals(
                listOf("alice/match-beta", "alice/MATCH-alpha"),
                first.data.map { it.fullName },
            )
            assertEquals(scan(IndexQuery) + (NodesQuery to null), api.trace())
            assertEquals(first.ids().toSet(), api.calls.last().ids.toSet())
            val last = source.append(checkNotNull(first.nextKey), 2).page()
            assertEquals(ids(listOf(7)), last.ids())
            assertNull(last.nextKey)
            assertEquals(
                scan(IndexQuery) + listOf(NodesQuery to null, NodesQuery to null),
                api.trace(),
            )
            assertEquals(last.ids(), api.calls.last().ids)
        }

    @Test
    fun fullNameOrdersAll301RowsAcrossPageBoundariesWithoutRescanningTheIndex() = test {
        val source = source(sort = "full_name")
        val expected =
            rows.sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { "alice/${it.name}" })
        val first = source.refresh().page()
        assertEquals(expected.take(100).map { it.id }, first.ids())
        assertEquals(scan(IndexQuery), api.trace().filter { it.first != NodesQuery })
        assertEquals(
            first.ids().toSet(),
            api.calls.filter { it.operation == NodesQuery }.flatMap { it.ids }.toSet(),
        )

        val loaded = first.data.toMutableList()
        var key = first.nextKey
        repeat(3) {
            val page = source.append(checkNotNull(key)).page()
            loaded += page.data
            key = page.nextKey
        }
        assertNull(key)
        assertEquals(expected.map { it.id }, loaded.map { it.nodeId })
        assertEquals(scan(IndexQuery), api.trace().filter { it.first != NodesQuery })
        assertEquals(
            expected.map { it.id }.sorted(),
            api.calls.filter { it.operation == NodesQuery }.flatMap { it.ids }.sorted(),
        )
    }

    @Test
    fun aNonAdjacentCursorCycleFailsFilteredAndSortedLoadsWithoutHydratingAPartialIndex() = test {
        api.respond = { call ->
            response(
                call,
                nextCursor =
                    if (call.after == "cursor-200") "cursor-100" else nextCursor(call.after),
            )
        }
        assertTrue(source(query = "no such repository").refresh().failure() is GithubPageException)
        assertEquals(scan(ListQuery).take(3), api.trace())
        assertTrue(source(sort = "stars").refresh().failure() is GithubPageException)
        assertEquals(scan(ListQuery).take(3) + scan(IndexQuery).take(3), api.trace())
    }

    @Test
    fun aMissingSortedNodeFailsThePageAndAReplacementSourceBuildsAFreshIndex() = test {
        api.respond = { call -> response(call, missingId = nodeId(7)) }
        val original = source(pageSize = 2, sort = "stars", query = "match-", language = "Kotlin")
        val first = original.refresh(2).page()
        assertEquals(ids(listOf(301, 205)), first.ids())
        assertTrue(original.append(checkNotNull(first.nextKey), 2).failure() is GithubPageException)
        val firstTrace = scan(IndexQuery) + listOf(NodesQuery to null, NodesQuery to null)
        assertEquals(firstTrace, api.trace())

        api.respond = { call -> response(call, replacements = mapOf(7 to Row(7))) }
        val replacement =
            source(pageSize = 2, sort = "stars", query = "match-", language = "Kotlin")
                .refresh(2)
                .page()
        assertEquals(first.ids(), replacement.ids())
        assertNull(replacement.nextKey)
        assertEquals(firstTrace + scan(IndexQuery) + (NodesQuery to null), api.trace())
    }

    @Test
    fun aDifferentViewerFailsTheLoadInsteadOfPublishingTheWrongAccountsRows() = test {
        api.respond = { call -> response(call, viewer = OtherAccount) }

        assertTrue(source().refresh().failure() is GithubPageException)
        assertEquals(listOf(ListQuery to null), api.trace())
        assertEquals("Bearer alice-token", api.calls.single().authorization)
    }

    @Test
    fun switchingAccountsPreventsAnExistingSourceFromUsingTheNewToken() = test {
        val oldSource = source()
        val first = oldSource.refresh().page()
        tokens.selectAccount(OtherAccount)
        api.respond = { response(it, viewer = OtherAccount) }

        val obsolete = runCatching { oldSource.append(checkNotNull(first.nextKey)) }
        assertTrue(obsolete.exceptionOrNull() is CancellationException)
        assertEquals(listOf(ListQuery to null), api.trace())

        assertEquals(ids(1..100), source(account = OtherAccount).refresh().page().ids())
        assertEquals(
            listOf("Bearer alice-token", "Bearer bob-token"),
            api.calls.map { it.authorization },
        )
    }

    @Test
    fun aTimeoutDuringIndexScanFailsTheLoadAndRetryDoesNotReuseAPartialIndex() = test {
        val timeout = SocketTimeoutException("scripted index timeout")
        val failOnce = AtomicBoolean(true)
        api.respond = { call ->
            if (
                call.operation == IndexQuery &&
                    call.after == "cursor-200" &&
                    failOnce.getAndSet(false)
            ) {
                throw timeout
            }
            response(call)
        }
        val source = source(pageSize = 2, sort = "stars", query = "match-", language = "Kotlin")
        val failure = source.refresh(2).failure()
        assertTrue(failure is SocketTimeoutException)
        assertEquals(timeout.message, failure.message)
        val timedOutTrace = scan(IndexQuery).take(3)
        assertEquals(timedOutTrace, api.trace())
        assertEquals(ids(listOf(301, 205)), source.refresh(2).page().ids())
        assertEquals(timedOutTrace + scan(IndexQuery) + (NodesQuery to null), api.trace())
    }

    private fun test(block: suspend Fixture.() -> Unit) = runBlocking {
        val json = Json { ignoreUnknownKeys = true }
        val tokens =
            TokenStore.forTesting(
                MemoryStorage(),
                Account to "alice-token",
                OtherAccount to "bob-token",
            )
        val stores = MMKVProvider.inMemory { MemoryStorage() }
        val clock = AtomicLong(1L)
        val snapshots = testSnapshots(json)
        CachedDataRepository(tokens, stores, json, snapshots, elapsedMillis = clock::get).use {
            cache ->
            Fixture(tokens, cache, clock).block()
        }
    }

    private class Fixture(
        val tokens: TokenStore,
        cache: CachedDataRepository,
        val clock: AtomicLong,
    ) {
        val rows =
            (1..301).map { n ->
                when (n) {
                    7 -> Row(n, "match-Zebra", "Kotlin", 31)
                    11 -> Row(n, "match-rust", "Rust", 77)
                    14 -> Row(n, "other", "Kotlin", 55)
                    33 -> Row(n, language = " ")
                    205 -> Row(n, "MATCH-alpha", "Kotlin", 31)
                    285 -> Row(n, language = "assembly")
                    301 -> Row(n, "match-beta", "Kotlin", 99)
                    else -> Row(n)
                }
            }
        private val byId = rows.associateBy(Row::id)
        val api = ScriptedGraphQl { response(it) }
        val repositories = MyRepositoriesRepository(api, cache, tokens)

        fun source(
            account: String = Account,
            pageSize: Int = 100,
            type: String = "all",
            sort: String = "updated",
            query: String = "",
            language: String? = null,
        ) =
            RepositoryPagingSource(
                repositories,
                account,
                pageSize,
                type = type,
                sort = sort,
                query = query,
                language = language,
            )

        fun response(
            call: Call,
            viewer: String = Account,
            nextCursor: String? = nextCursor(call.after),
            replacements: Map<Int, Row> = emptyMap(),
            missingId: String? = null,
        ): GraphQlResponse =
            GraphQlResponse(
                data =
                    buildJsonObject {
                        if (call.operation == NodesQuery) {
                            // Return reversed results to ensure the consumer restores the sorted ID
                            // order.
                            put(
                                "nodes",
                                JsonArray(
                                    call.ids.asReversed().map { id ->
                                        if (id == missingId) JsonNull
                                        else byId.getValue(id).repositoryNode()
                                    },
                                ),
                            )
                        } else {
                            val start = call.after?.removePrefix("cursor-")?.toInt() ?: 0
                            val batch =
                                rows.subList(start, minOf(start + 100, rows.size)).map {
                                    replacements[it.number] ?: it
                                }
                            val nodes = batch.map { row ->
                                when (call.operation) {
                                    ListQuery -> row.repositoryNode()
                                    LanguageQuery ->
                                        buildJsonObject {
                                            put("primaryLanguage", row.primaryLanguage())
                                        }
                                    IndexQuery ->
                                        buildJsonObject {
                                            text("id", row.id)
                                            text("nameWithOwner", "alice/${row.name}")
                                            put("primaryLanguage", row.primaryLanguage())
                                            put("stargazerCount", JsonPrimitive(row.stars))
                                        }
                                    else ->
                                        throw AssertionError(
                                            "Unexpected operation ${call.operation}",
                                        )
                                }
                            }
                            put(
                                "viewer",
                                buildJsonObject {
                                    text("login", viewer)
                                    put(
                                        "repositories",
                                        buildJsonObject {
                                            put("nodes", JsonArray(nodes))
                                            put(
                                                "pageInfo",
                                                buildJsonObject {
                                                    put(
                                                        "hasNextPage",
                                                        JsonPrimitive(nextCursor != null),
                                                    )
                                                    text("endCursor", nextCursor)
                                                },
                                            )
                                        },
                                    )
                                },
                            )
                        }
                    },
            )
    }

    private data class Row(
        val number: Int,
        val name: String = "repo-${number.toString().padStart(3, '0')}",
        val language: String? = null,
        val stars: Int = 0,
    ) {
        val id: String
            get() = nodeId(number)

        fun primaryLanguage() = language?.let { buildJsonObject { text("name", it) } } ?: JsonNull

        fun repositoryNode() = buildJsonObject {
            text("__typename", "Repository")
            text("id", id)
            put("databaseId", JsonPrimitive(number))
            text("name", name)
            text("url", "https://github.com/alice/$name")
            put(
                "owner",
                buildJsonObject {
                    text("__typename", "User")
                    text("login", "alice")
                },
            )
            put("primaryLanguage", primaryLanguage())
            put("stargazerCount", JsonPrimitive(stars))
        }
    }

    private data class Call(
        val operation: String,
        val variables: JsonObject,
        val authorization: String?,
    ) {
        val after: String?
            get() = (variables["after"] as? JsonPrimitive)?.takeUnless { it == JsonNull }?.content

        val ids: List<String>
            get() = (variables.getValue("ids") as JsonArray).map { (it as JsonPrimitive).content }

        val affiliations: List<String>
            get() =
                (variables.getValue("affiliations") as JsonArray).map {
                    (it as JsonPrimitive).content
                }
    }

    private class ScriptedGraphQl(var respond: suspend (Call) -> GraphQlResponse) :
        GitHubGraphQlApi {
        private val recorded = mutableListOf<Call>()
        val calls: List<Call>
            get() = synchronized(recorded) { recorded.toList() }

        fun trace() = calls.map { it.operation to it.after }

        override suspend fun execute(
            request: GraphQlRequest,
            headers: Map<String, String>,
            policy: SingleSubmission?,
        ): GraphQlResponse {
            val operation =
                QueryName.find(request.query)?.groupValues?.get(1)
                    ?: throw AssertionError("Missing query name: ${request.query}")
            val call = Call(operation, request.variables, headers["Authorization"])
            synchronized(recorded) { recorded.add(call) }
            return respond(call)
        }
    }

    private companion object {
        const val Account = "alice"
        const val OtherAccount = "bob"
        const val ListQuery = "MyRepositories"
        const val LanguageQuery = "MyRepositoryLanguages"
        const val IndexQuery = "MyRepositoryIndex"
        const val NodesQuery = "MyRepositoryNodes"
        val QueryName = Regex("\\bquery\\s+(\\w+)")
        val AllAffiliations = listOf("OWNER", "COLLABORATOR", "ORGANIZATION_MEMBER")
        val Cursors = listOf(null, "cursor-100", "cursor-200", "cursor-300")

        fun nextCursor(after: String?): String? = Cursors.getOrNull(Cursors.indexOf(after) + 1)

        fun scan(operation: String) = Cursors.map { operation to it }

        fun nodeId(number: Int) = "repository-$number"

        fun ids(numbers: Iterable<Int>) = numbers.map(::nodeId)

        fun JsonObjectBuilder.text(key: String, value: String?) =
            put(key, value?.let(::JsonPrimitive) ?: JsonNull)

        suspend fun RepositoryPagingSource.refresh(
            size: Int = 100,
        ): LoadResult<Int, RepositoryDto> =
            load(LoadParams.Refresh(key = null, loadSize = size, placeholdersEnabled = false))

        suspend fun RepositoryPagingSource.append(
            key: Int,
            size: Int = 100,
        ): LoadResult<Int, RepositoryDto> =
            load(LoadParams.Append(key = key, loadSize = size, placeholdersEnabled = false))

        fun LoadResult<Int, RepositoryDto>.page(): LoadResult.Page<Int, RepositoryDto> =
            when (this) {
                is LoadResult.Page -> this
                is LoadResult.Error -> throw AssertionError("Expected a page", throwable)
                is LoadResult.Invalid -> throw AssertionError("Expected a page, got $this")
            }

        fun LoadResult<Int, RepositoryDto>.failure(): Throwable =
            (this as? LoadResult.Error)?.throwable
                ?: throw AssertionError("Expected a load error, got $this")

        fun LoadResult.Page<Int, RepositoryDto>.ids() = data.map { checkNotNull(it.nodeId) }
    }
}
