package moe.yumeyuka.yumehub.data.repository

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import moe.yumeyuka.yumehub.core.model.CollaborationKind
import moe.yumeyuka.yumehub.data.api.GitHubApi
import moe.yumeyuka.yumehub.data.api.GitHubGraphQlApi
import moe.yumeyuka.yumehub.data.api.dto.GraphQlRequest
import moe.yumeyuka.yumehub.data.api.dto.GraphQlResponse
import moe.yumeyuka.yumehub.data.cache.CachedDataRepository
import moe.yumeyuka.yumehub.data.cache.MutationKey
import moe.yumeyuka.yumehub.data.cache.MutationKind
import moe.yumeyuka.yumehub.data.cache.workListCacheTag
import moe.yumeyuka.yumehub.data.network.NetworkModule
import moe.yumeyuka.yumehub.data.network.SingleSubmission
import moe.yumeyuka.yumehub.data.storage.mmkv.MMKVProvider
import moe.yumeyuka.yumehub.data.storage.mmkv.MemoryStorage
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore
import moe.yumeyuka.yumehub.data.storage.mmkv.testSnapshots
import okhttp3.OkHttpClient
import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

class DetailRevalidationTest {
    @Test
    fun acceptedCommentsAndHeadChangesInvalidateOnlyTheirDependentPages() = runBlocking {
        withFixture(
            pullRequest(),
            pullRequest(comments = 3),
            pullRequest(comments = 3, head = "next"),
            pullRequest(comments = 3, head = "next"),
            pullRequest(comments = 3, head = "next", updatedAt = "later"),
        ) {
            val detail = work.detail(Account, Owner, Repo, CollaborationKind.PullRequest, 1)
            val keys =
                listOf(
                    Timeline,
                    detail.commitsPagingKey("old"),
                    detail.filesPagingKey("old"),
                    detail.checksPagingKey("old"),
                    detail.commitsPagingKey("next"),
                    detail.filesPagingKey("next"),
                    detail.checksPagingKey("next"),
                    "work-timeline-graphql.v1:PullRequest:$Owner/$Repo/2",
                )
            val versions = keys.map { paging.revisions(Account, it) }
            val start = versions.map { it.value }
            fun deltas() = versions.mapIndexed { index, version -> version.value - start[index] }

            val list =
                cache.resource(
                    Account,
                    "work-list",
                    String.serializer(),
                    tags = setOf(workListCacheTag(Owner, Repo)),
                )
            assertEquals("initial list", list.await { "initial list" })
            detail.refresh().join()
            assertEquals(2, detail.state.value.data?.commentsCount)
            assertEquals(List(8) { 0L }, deltas())
            assertEquals(
                "initial list",
                list.await { error("Initial detail invalidated the list") },
            )

            detail.refresh(force = true).join()
            assertEquals(3, detail.state.value.data?.commentsCount)
            assertEquals(listOf(1L, 0L, 0L, 0L, 0L, 0L, 0L, 0L), deltas())
            assertEquals("comments changed", list.await { "comments changed" })

            detail.refresh(force = true).join()
            assertEquals("next", detail.state.value.data?.head?.sha)
            assertEquals(listOf(1L, 1L, 1L, 1L, 0L, 0L, 0L, 0L), deltas())
            assertEquals("head changed", list.await { "head changed" })

            val accepted = detail.state.value.data
            detail.refresh(force = true).join()
            assertSame(accepted, detail.state.value.data)
            detail.refresh().join()
            assertEquals(4, api.calls.size)
            assertEquals(listOf(1L, 1L, 1L, 1L, 0L, 0L, 0L, 0L), deltas())
            assertEquals(
                "head changed",
                list.await { error("Identical detail invalidated the list") },
            )

            detail.refresh(force = true).join()
            assertEquals(listOf(2L, 1L, 1L, 1L, 0L, 0L, 0L, 0L), deltas())
            assertEquals("updated", list.await { "updated" })
            detail.refresh().join()
            assertEquals(5, api.calls.size)
        }
    }

    @Test
    fun incompleteLabelContinuationDoesNotPublishDetailOrInvalidateTimeline() = runBlocking {
        val nextLabels = """{"node":{"id":"pr","updatedAt":"different","labels":$LastLabels}}"""
        withFixture(pullRequest(), pullRequest(comments = 3, labels = MoreLabels), nextLabels) {
            val detail = work.detail(Account, Owner, Repo, CollaborationKind.PullRequest, 1)
            val timeline = paging.revisions(Account, Timeline)
            val version = timeline.value
            detail.refresh().join()
            val complete = requireNotNull(detail.state.value.data)
            assertEquals(listOf("complete"), complete.labels.map { it.name })

            detail.refresh(force = true).join()
            assertSame(complete, detail.state.value.data)
            assertTrue(detail.state.value.error is WorkDetailReviewChangedException)
            assertEquals(version, timeline.value)
            assertEquals(2, api.calls.count { it.query.contains("query WorkDetail(") })
            val continuation = api.calls.single { it.query.contains("query WorkLabels(") }
            assertEquals("\"next\"", continuation.variables["after"].toString())
        }
    }

    @Test
    fun forcedRefreshJoinsTheSameInFlightDetailRead() = runBlocking {
        withFixture(pullRequest()) {
            val detail = work.detail(Account, Owner, Repo, CollaborationKind.PullRequest, 1)
            val started = CompletableDeferred<Unit>()
            val release = CompletableDeferred<Unit>()
            api.beforeReply = {
                started.complete(Unit)
                release.await()
            }

            val automatic = detail.refresh()
            try {
                withTimeout(5_000L) { started.await() }
                val forced = detail.refresh(force = true)
                release.complete(Unit)
                forced.join()
                automatic.join()
                assertEquals("old", detail.state.value.data?.head?.sha)
                assertEquals(1, api.calls.size)
            } finally {
                release.complete(Unit)
            }
        }
    }

    @Test
    fun defaultBranchAndMetadataChangesRevalidateOnlyTheMatchingRepositoryContent() = runBlocking {
        withFixture(
            repository("main"),
            repository("main", stars = 2),
            repository("trunk", stars = 2),
            repository("trunk", stars = 2, updatedAt = "later"),
        ) {
            val detail = contents.details(Account, Owner, Repo)
            suspend fun fetch(force: Boolean = false) =
                detail.await(force) {
                    contents.loadDetails(Account, Owner, Repo)
                }
            val branches = contents.refs(Account, Owner, Repo)
            val unrelated = contents.refs(Account, Owner, "other")
            branches.await { listOf("main") }
            unrelated.await { listOf("other") }

            assertEquals("main", fetch().defaultBranch)
            assertEquals(2, fetch(force = true).stargazersCount)
            assertEquals(listOf("main"), branches.await { error("Star changed branch content") })
            assertEquals("trunk", fetch(force = true).defaultBranch)
            assertEquals(listOf("trunk"), branches.await { listOf("trunk") })
            assertEquals(
                listOf("other"),
                unrelated.await { error("Unrelated repository invalidated") },
            )
            assertEquals("trunk", fetch().defaultBranch)
            assertEquals(3, api.calls.size)
            assertEquals("later", fetch(force = true).updatedAt)
            assertEquals(listOf("trunk", "topic"), branches.await { listOf("trunk", "topic") })
        }
    }

    @Test
    fun descriptionEditRechecksPermissionEvenWithAFreshOverview() = runBlocking {
        val revoked =
            """{"repository":{"id":"repo-id","viewerPermission":"READ","isArchived":false}}"""
        withFixture(overview("ADMIN"), revoked) {
            val resource = overview.resource(Account, Owner, Repo)
            overview.refresh(Account, Owner, Repo).join()
            assertTrue(resource.cached?.canEditDescription == true)

            val failed = runCatching { overview.saveDescription(Account, Owner, Repo, "edited") }
            assertTrue(failed.isFailure)
            assertEquals(2, api.calls.size)
            assertTrue(api.calls[1].query.contains("query RepositoryDescriptionPreflight("))
        }
    }

    @Test
    fun delayedOverviewCannotReplaceANewerConfirmedMutationRead() = runBlocking {
        withFixture(overview("ADMIN")) {
            val coordinator = overview.mutations(Account)
            val star = MutationKey(MutationKind.STAR, "$Owner/$Repo", Boolean.serializer())
            val started = CompletableDeferred<Unit>()
            val release = CompletableDeferred<Unit>()
            api.beforeReply = {
                started.complete(Unit)
                release.await()
            }
            val refresh = overview.refresh(Account, Owner, Repo)
            try {
                withTimeout(5_000L) { started.await() }
                assertTrue(coordinator.publishConfirmed(star, coordinator.beginRead(star), true))
                release.complete(Unit)
                refresh.join()
                assertEquals(false, overview.resource(Account, Owner, Repo).cached?.starred)
                assertEquals(true, coordinator.current(star).confirmed)
            } finally {
                release.complete(Unit)
            }
        }
    }

    private suspend fun withFixture(vararg bodies: String, block: suspend Fixture.() -> Unit) {
        val json = Json { ignoreUnknownKeys = true }
        val tokens = TokenStore.forTesting(MemoryStorage(), Account to "token")
        val stores = MMKVProvider.inMemory { MemoryStorage() }
        val snapshots = testSnapshots(json)
        val api = ScriptedGraphQl(bodies.toList())
        val client =
            OkHttpClient.Builder().addInterceptor { error("Unexpected REST request") }.build()
        val rest =
            NetworkModule.provideGitHubApi(NetworkModule.provideRetrofit(client, json, tokens))
        CachedDataRepository(tokens, stores, json, snapshots, elapsedMillis = { 1L }).use { cache ->
            Fixture(cache, api, tokens, json, rest, PagingRepository(cache, snapshots)).block()
        }
    }

    private class Fixture(
        val cache: CachedDataRepository,
        val api: ScriptedGraphQl,
        tokens: TokenStore,
        json: Json,
        rest: GitHubApi,
        val paging: PagingRepository,
    ) {
        val work =
            WorkDetailRepository(
                api,
                cache,
                paging,
                GithubDiffRepository(api, tokens),
                tokens,
                rest,
            )
        val contents = RepositoryContentRepository(rest, cache, api, tokens)
        val overview =
            RepositoryOverviewRepository(
                api,
                cache,
                tokens,
                contents,
                HomeFavoritesRepository(api, json, cache, tokens),
            )
    }

    private class ScriptedGraphQl(bodies: List<String>) : GitHubGraphQlApi {
        private val replies = bodies.map { GraphQlResponse(data = Json.parseToJsonElement(it)) }
        val calls = mutableListOf<GraphQlRequest>()
        var beforeReply: suspend () -> Unit = {}

        override suspend fun execute(
            request: GraphQlRequest,
            headers: Map<String, String>,
            policy: SingleSubmission?,
        ): GraphQlResponse {
            val reply =
                synchronized(calls) {
                    val index = calls.size
                    calls.add(request)
                    replies.getOrNull(index)
                        ?: error("Unexpected GraphQL request: ${request.query}")
                }
            beforeReply()
            return reply
        }
    }

    private companion object {
        const val Account = "alice"
        const val Owner = "owner"
        const val Repo = "repo"
        const val Timeline = "work-timeline-graphql.v1:PullRequest:$Owner/$Repo/1"
        const val LastLabels =
            """{"pageInfo":{"hasNextPage":false},"nodes":[{"name":"complete","color":"cccccc"}]}"""
        const val MoreLabels =
            """{"pageInfo":{"hasNextPage":true,"endCursor":"next"},"nodes":[{"name":"partial","color":"000000"}]}"""

        fun pullRequest(
            comments: Int = 2,
            head: String = "old",
            updatedAt: String = "initial",
            labels: String = LastLabels,
        ) =
            """
            {"repository":{"viewerPermission":"WRITE","mergeCommitAllowed":true,"squashMergeAllowed":true,
            "rebaseMergeAllowed":true,"issueOrPullRequest":{"__typename":"PullRequest","number":1,"id":"pr",
            "title":"Example","body":"body","pullRequestState":"OPEN","url":"https://github.com/owner/repo/pull/1",
            "updatedAt":"$updatedAt","locked":false,"viewerCanUpdate":true,"viewerCanClose":true,
            "viewerCanReact":true,"reactionGroups":[],"labels":$labels,"isDraft":false,"merged":false,
            "headRefOid":"$head","commits":{"totalCount":1},"totalCommentsCount":$comments,"changedFiles":1,
            "additions":2,"deletions":1,"mergeable":"MERGEABLE","requiredStatusChecks":{"totalCount":0,"nodes":[]}}}}
        """
                .trimIndent()

        fun repository(branch: String, stars: Int = 1, updatedAt: String = "same") =
            """
            {"repository":{"id":"repo-id","name":"repo","owner":{"login":"owner"},"forkCount":0,
            "defaultBranchRef":{"name":"$branch"},"updatedAt":"$updatedAt","stargazerCount":$stars,
            "issues":{"totalCount":1}}}
        """
                .trimIndent()

        fun overview(permission: String) =
            """
            {"repository":{"id":"repo-id","viewerPermission":"$permission","viewerHasStarred":false,
            "viewerSubscription":"SUBSCRIBED","stargazerCount":0,"forkCount":0,"watchers":{"totalCount":0},
            "issues":{"totalCount":0},"pullRequests":{"totalCount":0},"discussions":{"totalCount":0},
            "releases":{"totalCount":0},"hasIssuesEnabled":true,"hasDiscussionsEnabled":true,"isArchived":false}}
        """
                .trimIndent()
    }
}
