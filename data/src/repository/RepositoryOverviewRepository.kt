package moe.yumeyuka.yumehub.data.repository

import java.util.Locale
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import moe.yumeyuka.yumehub.data.api.GitHubGraphQlApi
import moe.yumeyuka.yumehub.data.api.dto.GraphQlRequest
import moe.yumeyuka.yumehub.data.api.dto.RepositoryDto
import moe.yumeyuka.yumehub.data.api.dto.RepositoryOwnerDto
import moe.yumeyuka.yumehub.data.cache.CacheRetention
import moe.yumeyuka.yumehub.data.cache.CacheTag
import moe.yumeyuka.yumehub.data.cache.CachedDataRepository
import moe.yumeyuka.yumehub.data.cache.DataDomain
import moe.yumeyuka.yumehub.data.cache.MutationCoordinator
import moe.yumeyuka.yumehub.data.cache.MutationKey
import moe.yumeyuka.yumehub.data.cache.MutationKind
import moe.yumeyuka.yumehub.data.cache.MutationRejectedException
import moe.yumeyuka.yumehub.data.cache.RemoteFetch
import moe.yumeyuka.yumehub.data.cache.relationshipCacheTag
import moe.yumeyuka.yumehub.data.cache.repositoryCacheTag
import moe.yumeyuka.yumehub.data.network.SingleSubmission
import moe.yumeyuka.yumehub.data.network.githubPreflight
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore

@Serializable
data class ForkParent(
    val url: String,
    val login: String,
    val avatarUrl: String?,
    val ownerType: String?,
)

data class DashboardPinsSnapshot(
    val ids: List<String>,
    val repositories: List<RepositoryDto>,
)

@Serializable data class RepoSubscriptionPayload(val value: String, val types: List<String>)

@Serializable
data class RepositoryOverview(
    val id: String,
    val starred: Boolean,
    val subscription: String?,
    val permission: String?,
    val stars: Int,
    val forks: Int,
    val watchers: Int,
    val issues: Int,
    val pullRequests: Int,
    val discussions: Int,
    val releases: Int,
    val hasProjects: Boolean,
    val hasWorkflows: Boolean,
    val hasContributors: Boolean,
    val issuesEnabled: Boolean,
    val discussionsEnabled: Boolean,
    val archived: Boolean,
    val license: String?,
    /** 仓库设置里的网站地址；未填写时为 null。 */
    val homepage: String? = null,
    val forkParent: ForkParent? = null,
    val subscriptionTypes: Set<String> = emptySet(),
) {
    val canEditDescription: Boolean
        get() = permission == "ADMIN" && !archived
}

internal fun CachedDataRepository.overviewResource(account: String, owner: String, name: String) =
    resource(
        account,
        "repository-home-v4:${owner.lowercase(Locale.ROOT)}/${name.lowercase(Locale.ROOT)}",
        RepositoryOverview.serializer(),
        tags = setOf(repositoryCacheTag(owner, name)),
        retention = CacheRetention.Snapshot,
    )

internal fun CachedDataRepository.starredState(account: String, slug: String) =
    resource(
        account,
        "starred-state:${slug.lowercase(Locale.ROOT)}",
        Boolean.serializer(),
        tags = setOf(relationshipCacheTag(slug)),
        retention = CacheRetention.Memory,
    )

/** 仓库首页的关系、统计与管理操作；正文、目录仍由 RepositoryContentRepository 提供。 */
class RepositoryOverviewRepository(
    private val api: GitHubGraphQlApi,
    private val cache: CachedDataRepository,
    private val tokens: TokenStore,
    private val contents: RepositoryContentRepository,
    private val favorites: HomeFavoritesRepository,
) {
    private val pinsMutex = Mutex()
    val account: String
        get() = tokens.accountLogin.value

    fun resource(account: String, owner: String, name: String) =
        cache.overviewResource(account, owner, name)

    fun refresh(account: String, owner: String, name: String, force: Boolean = false): Job =
        resource(account, owner, name).refreshConfirmed(force) {
            val coordinator = mutations(account)
            val slug = "${owner.lowercase(Locale.ROOT)}/${name.lowercase(Locale.ROOT)}"
            val starKey = MutationKey(MutationKind.STAR, slug, Boolean.serializer())
            val subscriptionKey =
                MutationKey(
                    MutationKind.REPO_SUBSCRIPTION,
                    slug,
                    RepoSubscriptionPayload.serializer(),
                )
            val starStamp = coordinator.beginRead(starKey)
            val subscriptionStamp = coordinator.beginRead(subscriptionKey)
            val overview = load(account, owner, name)
            RemoteFetch.Fresh(overview) {
                coordinator.publishConfirmed(starKey, starStamp, overview.starred)
                overview.subscription?.let {
                    coordinator.publishConfirmed(
                        subscriptionKey,
                        subscriptionStamp,
                        RepoSubscriptionPayload(it, overview.subscriptionTypes.sorted()),
                    )
                }
            }
        }

    suspend fun load(account: String, owner: String, name: String): RepositoryOverview {
        val session = session(account)
        val data =
            execute(
                session,
                RepositoryHomeQuery,
                buildJsonObject {
                    put("owner", owner)
                    put("name", name)
                },
            )
        return parseRepositoryOverview(data.overviewRepository()).also {
            checkSession(session)
        }
    }

    /** 页面绑定时提前取得会话级写协调器；未取得前只暂停依赖它的写控件。 */
    fun mutations(account: String): MutationCoordinator = cache.mutations(account)

    fun trackStar(account: String, owner: String, name: String) =
        cache
            .starredRows(account)
            .track("$owner/$name", contents.details(account, owner, name).cached)

    suspend fun setStarred(
        account: String,
        owner: String,
        name: String,
        selected: Boolean,
    ): RepositoryOverview {
        val session = session(account)
        val resource = resource(account, owner, name)
        val state = githubPreflight { resource.cached ?: throw RepositoryOverviewException() }
        val field = if (selected) "addStar" else "removeStar"
        val data =
            execute(
                session,
                "mutation RepositoryStar(${'$'}id: ID!) { $field(input: {starrableId: ${'$'}id}) { starrable { id viewerHasStarred ... on Repository { stargazerCount } } } }",
                buildJsonObject { put("id", state.id) },
                true,
            )
        val result = data.requiredObject(field).requiredObject("starrable")
        if (result.requiredText("id") != state.id) throw RepositoryOverviewException()
        val actual = result.requiredBoolean("viewerHasStarred")
        val updated =
            (resource.cached ?: state).copy(
                starred = actual,
                stars = result.requiredInt("stargazerCount"),
            )
        synchronized(tokens.responseCacheSession.lock) {
            checkSession(session)
            resource.update(updated)
            cache.starredState(account, "$owner/$name").update(actual)
        }
        return updated
    }

    suspend fun setSubscription(
        account: String,
        owner: String,
        name: String,
        value: String,
        types: Set<String> = emptySet(),
    ): RepositoryOverview {
        githubPreflight {
            require(value in setOf("UNSUBSCRIBED", "SUBSCRIBED", "IGNORED", "CUSTOM"))
            require(
                types.all {
                    it in setOf("DISCUSSION", "ISSUE", "PULL_REQUEST", "RELEASE", "SECURITY_ALERT")
                },
            )
            require(value == "CUSTOM" || types.isEmpty())
            require(value != "CUSTOM" || types.isNotEmpty())
        }
        val session = session(account)
        val resource = resource(account, owner, name)
        val state = githubPreflight { resource.cached ?: throw RepositoryOverviewException() }
        val data =
            execute(
                session,
                RepositorySubscriptionMutation,
                buildJsonObject {
                    put("id", state.id)
                    put("state", value)
                    if (value == "CUSTOM")
                        put("types", JsonArray(types.sorted().map(::JsonPrimitive)))
                },
                true,
            )
        val result = data.requiredObject("updateSubscription").requiredObject("subscribable")
        if (result.requiredText("id") != state.id) throw RepositoryOverviewException()
        val actual = result.requiredText("viewerSubscription")
        if (actual == "CUSTOM" && result["viewerSubscriptionTypes"] !is JsonArray)
            throw RepositoryOverviewException()
        val updated =
            (resource.cached ?: state).copy(
                subscription = actual,
                subscriptionTypes = result.subscriptionTypes(),
            )
        synchronized(tokens.responseCacheSession.lock) {
            checkSession(session)
            resource.update(updated)
            cache.invalidateAndPersist(account, setOf(CacheTag(DataDomain.Work, null)))
            cache.changes(account).publish(DataDomain.Work, DataDomain.Notifications)
        }
        return updated
    }

    suspend fun readDescription(account: String, owner: String, name: String): String {
        val session = session(account)
        val node =
            execute(
                    session,
                    "query RepositoryDescriptionRead(\$owner: String!, \$name: String!) { repository(owner: \$owner, name: \$name) { description } }",
                    buildJsonObject {
                        put("owner", owner)
                        put("name", name)
                    },
                )
                .overviewRepository()
        return node.confirmedDescription().also { checkSession(session) }
    }

    suspend fun saveDescription(
        account: String,
        owner: String,
        name: String,
        description: String,
    ): String {
        val session = session(account)
        val resource = resource(account, owner, name)
        val id = githubPreflight {
            val expectedId = resource.cached?.id ?: throw RepositoryOverviewException()
            val current =
                execute(
                        session,
                        """
                        query RepositoryDescriptionPreflight(${'$'}owner: String!, ${'$'}name: String!) {
                            repository(owner: ${'$'}owner, name: ${'$'}name) {
                                id viewerPermission isArchived
                            }
                        }
                        """
                            .trimIndent(),
                        buildJsonObject {
                            put("owner", owner)
                            put("name", name)
                        },
                    )
                    .overviewRepository()
            check(
                current.requiredText("id") == expectedId &&
                    current.text("viewerPermission") == "ADMIN" &&
                    !current.requiredBoolean("isArchived"),
            )
            expectedId
        }
        val details = contents.details(account, owner, name)
        val data =
            execute(
                session,
                "mutation RepositoryDescription(${'$'}id: ID!, ${'$'}description: String!) { updateRepository(input: {repositoryId: ${'$'}id, description: ${'$'}description}) { repository { id description } } }",
                buildJsonObject {
                    put("id", id)
                    put("description", description)
                },
                true,
            )
        val result = data.requiredObject("updateRepository").requiredObject("repository")
        if (result.requiredText("id") != id) throw RepositoryOverviewException()
        val actual = result.confirmedDescription()
        synchronized(tokens.responseCacheSession.lock) {
            checkSession(session)
            details.cached?.let { details.update(it.copy(description = actual)) }
                ?: details.invalidate()
            cache.invalidateAndPersist(account, setOf(repositoryCacheTag(owner, name)))
            cache.changes(account).publish(DataDomain.Repositories)
        }
        return actual
    }

    suspend fun dashboardFavoriteIds(account: String): List<String> = readPins(session(account)).ids

    suspend fun dashboardPins(account: String): DashboardPinsSnapshot {
        val pins = readPins(session(account))
        return DashboardPinsSnapshot(pins.ids, pins.repositories)
    }

    suspend fun setPinned(
        account: String,
        repository: RepositoryDto,
        id: String,
        selected: Boolean,
    ): List<String> =
        updateDashboardFavorites(account, listOf(repository.copy(nodeId = id))) { current ->
            updatedDashboardPins(current, id, selected)
        }

    suspend fun saveDashboardFavorites(
        account: String,
        original: List<String>,
        selected: List<RepositoryDto>,
    ): List<String> {
        val selectedIds = selected.mapNotNull { it.nodeId }
        if (selectedIds.size != selected.size || selectedIds.distinct().size != selectedIds.size) {
            throw MutationRejectedException("Invalid dashboard pins")
        }
        return updateDashboardFavorites(account, selected) { current ->
            mergeDashboardFavorites(current, original, selectedIds)
        }
    }

    private suspend fun updateDashboardFavorites(
        account: String,
        metadata: List<RepositoryDto>,
        update: (List<String>) -> List<String>,
    ): List<String> {
        val session = session(account)
        val favoritesResource = favorites.resource(account)
        return pinsMutex.withLock {
            // 每次保存基于最新完整集合，保留其他仓库、节点类型和原顺序。
            val current = githubPreflight { readPins(session) }
            val ids =
                try {
                    update(current.ids)
                } catch (error: RepositoryFavoritesLimitException) {
                    throw MutationRejectedException(cause = error)
                }
            val confirmed =
                if (ids == current.ids) current
                else {
                    val data =
                        execute(
                            session,
                            "mutation RepositoryPin(${'$'}ids: [ID!]!) { updateUserDashboardPins(input: {itemIds: ${'$'}ids}) { user { login $PinsFields } } }",
                            buildJsonObject { put("ids", JsonArray(ids.map(::JsonPrimitive))) },
                            true,
                        )
                    parsePins(
                        data.requiredObject("updateUserDashboardPins").requiredObject("user"),
                        account,
                    )
                }
            val metadataById = metadata.associateBy { it.nodeId }
            synchronized(tokens.responseCacheSession.lock) {
                checkSession(session)
                favoritesResource.update(
                    confirmed.repositories.map { repository ->
                        val extra = metadataById[repository.nodeId]
                        if (extra == null) repository
                        else
                            repository.copy(
                                description = extra.description,
                                language = extra.language,
                            )
                    },
                )
                cache.changes(account).publish(DataDomain.Repositories)
            }
            confirmed.ids
        }
    }

    private suspend fun readPins(session: Session): Pins =
        parsePins(
                execute(session, "query RepositoryPins { viewer { login $PinsFields } }")
                    .requiredObject("viewer"),
                session.account,
            )
            .also { checkSession(session) }

    private fun session(account: String): Session =
        synchronized(tokens.responseCacheSession.lock) {
            if (account.isBlank() || !tokens.accountLogin.value.equals(account, true))
                throw CancellationException("Repository account changed")
            Session(account, tokens.responseCacheSession.generation).also { checkSession(it) }
        }

    private fun checkSession(session: Session) =
        tokens.requireSession(session.account, session.generation)

    private suspend fun execute(
        session: Session,
        query: String,
        variables: JsonObject = JsonObject(emptyMap()),
        write: Boolean = false,
    ): JsonObject {
        currentCoroutineContext().ensureActive()
        checkSession(session)
        val response =
            api.execute(
                GraphQlRequest(query, variables),
                headers = tokens.authorization(session.account, session.generation),
                policy = if (write) SingleSubmission else null,
            )
        currentCoroutineContext().ensureActive()
        checkSession(session)
        if (write) response.checkWriteErrors()
        else if (response.errors.isNotEmpty())
            throw RepositoryOverviewException(cause = GithubPageException(errors = response.errors))
        return response.data as? JsonObject ?: throw RepositoryOverviewException()
    }

    private data class Session(val account: String, val generation: Long)

    private data class Pins(val ids: List<String>, val repositories: List<RepositoryDto>)

    private fun parsePins(viewer: JsonObject, account: String): Pins {
        checkViewer(viewer, account)
        val connection = viewer.requiredObject("dashboardPinnedItems")
        if (connection.nextCursor() != null) throw RepositoryOverviewException()
        val nodes = connection.requiredNodes()
        val ids = nodes.map { it.requiredText("id") }
        if (ids.distinct().size != ids.size) throw RepositoryOverviewException()
        val repositories =
            buildList(nodes.size) {
                for (node in nodes) {
                    if (node.requiredText("__typename") != "Repository") continue
                    val owner = node.requiredObject("owner")
                    val ownerLogin = owner.requiredText("login")
                    val repoName = node.requiredText("name")
                    add(
                        RepositoryDto(
                            nodeId = node.requiredText("id"),
                            id = node["databaseId"]?.jsonPrimitive?.contentOrNull?.toLongOrNull(),
                            name = repoName,
                            fullName = "$ownerLogin/$repoName",
                            htmlUrl = node.requiredText("url"),
                            owner =
                                RepositoryOwnerDto(
                                    owner.text("__typename"),
                                    ownerLogin,
                                    owner.text("avatarUrl"),
                                ),
                        ),
                    )
                }
            }
        return Pins(ids, repositories)
    }
}

fun mergeDashboardFavorites(
    current: List<String>,
    original: List<String>,
    selected: List<String>,
): List<String> {
    val originalSet = original.toSet()
    val selectedSet = selected.toSet()
    val removed = originalSet - selectedSet
    val added = selected.filterNot { it in originalSet }
    val merged =
        added.fold(current.filterNot { it in removed }) { ids, id ->
            updatedDashboardPins(ids, id, selected = true)
        }
    if (selected == original.filterNot { it in removed } + added) return merged
    // 只交换草稿中仓库所占的位置，保留其他类型、并发新增和并发移除的项目。
    val mergedSet = merged.toSet()
    val order = selected.filter { it in mergedSet }.iterator()
    return merged.map { if (it in selectedSet) order.next() else it }
}

fun updatedDashboardPins(
    current: List<String>,
    id: String,
    selected: Boolean,
): List<String> {
    require(id.isNotBlank() && current.size <= 25 && current.distinct().size == current.size)
    if (!selected) return current.filterNot { it == id }
    if (id in current) return current
    if (current.size == 25) throw RepositoryFavoritesLimitException()
    return current + id
}

internal fun parseRepositoryOverview(node: JsonObject): RepositoryOverview =
    RepositoryOverview(
        id = node.requiredText("id"),
        starred = node.requiredBoolean("viewerHasStarred"),
        subscription = node.text("viewerSubscription"),
        subscriptionTypes = node.subscriptionTypes(),
        permission = node.text("viewerPermission"),
        stars = node.requiredInt("stargazerCount"),
        forks = node.requiredInt("forkCount"),
        watchers = node.requiredObject("watchers").requiredInt("totalCount"),
        issues = node.requiredObject("issues").requiredInt("totalCount"),
        pullRequests = node.requiredObject("pullRequests").requiredInt("totalCount"),
        discussions = node.requiredObject("discussions").requiredInt("totalCount"),
        releases = node.requiredObject("releases").requiredInt("totalCount"),
        hasProjects = node.hasEntry("projectsV2", "url"),
        hasWorkflows = node.hasEntry("workflows", "id"),
        hasContributors = node.hasEntry("contributors", "id"),
        issuesEnabled = node.requiredBoolean("hasIssuesEnabled"),
        discussionsEnabled = node.requiredBoolean("hasDiscussionsEnabled"),
        archived = node.requiredBoolean("isArchived"),
        // 官方仓库 fragment 同样使用 homepageUrl（仓库 Settings 里的 Website）。
        homepage = node.text("homepageUrl")?.takeIf(String::isNotBlank),
        forkParent =
            (node["parent"] as? JsonObject)?.let { parent ->
                val owner = parent.requiredObject("owner")
                ForkParent(
                    url = parent.requiredText("url"),
                    login = owner.requiredText("login"),
                    avatarUrl = owner.text("avatarUrl"),
                    ownerType = owner.text("__typename"),
                )
            },
        license =
            (node["licenseInfo"] as? JsonObject)?.let {
                it.text("spdxId")?.takeUnless { id -> id == "NOASSERTION" } ?: it.text("name")
            },
    )

class RepositoryOverviewException(cause: Throwable? = null) :
    Exception("Repository operation failed", cause)

private fun JsonObject.overviewRepository(): JsonObject =
    if (this["repository"] == JsonNull) throw RepositoryOverviewException(RepositoryAccessLost())
    else requiredObject("repository")

class RepositoryFavoritesLimitException : Exception("Dashboard pins limit reached")

private fun JsonObject.confirmedDescription(): String =
    when (val value = get("description")) {
        JsonNull -> ""
        is JsonPrimitive ->
            value.takeIf { it.isString }?.content ?: throw RepositoryOverviewException()
        else -> throw RepositoryOverviewException()
    }

private fun JsonObject.text(key: String) = (this[key] as? JsonPrimitive)?.contentOrNull

private fun JsonObject.hasEntry(connection: String, field: String): Boolean {
    val nodes = (this[connection] as? JsonObject)?.get("nodes") as? JsonArray
    return nodes?.any { (it as? JsonObject)?.text(field)?.isNotBlank() == true } == true
}

private fun JsonObject.requiredText(key: String) =
    text(key)?.takeIf(String::isNotBlank) ?: throw RepositoryOverviewException()

private fun JsonObject.requiredObject(key: String) =
    this[key] as? JsonObject ?: throw RepositoryOverviewException()

private fun JsonObject.requiredInt(key: String) =
    (this[key] as? JsonPrimitive)?.intOrNull?.takeIf { it >= 0 }
        ?: throw RepositoryOverviewException()

private fun JsonObject.requiredBoolean(key: String) =
    (this[key] as? JsonPrimitive)?.booleanOrNull ?: throw RepositoryOverviewException()

private fun JsonObject.subscriptionTypes(): Set<String> =
    when (val types = this["viewerSubscriptionTypes"]) {
        null,
        JsonNull -> emptySet()
        is JsonArray ->
            types
                .map {
                    (it as? JsonPrimitive)
                        ?.takeIf { value -> value.isString }
                        ?.contentOrNull
                        ?.takeIf(String::isNotBlank) ?: throw RepositoryOverviewException()
                }
                .toSet()
        else -> throw RepositoryOverviewException()
    }

private fun JsonObject.requiredNodes() =
    (this["nodes"] as? JsonArray)?.map { it as? JsonObject ?: throw RepositoryOverviewException() }
        ?: throw RepositoryOverviewException()

private fun JsonObject.nextCursor(): String? {
    val page = requiredObject("pageInfo")
    return if (page.requiredBoolean("hasNextPage")) page.requiredText("endCursor") else null
}

private fun checkViewer(viewer: JsonObject, account: String) {
    if (!viewer.requiredText("login").equals(account, true)) throw RepositoryOverviewException()
}

private const val RepositoryHomeQuery =
    """
query RepositoryHome(${'$'}owner: String!, ${'$'}name: String!) {
  repository(owner: ${'$'}owner, name: ${'$'}name) {
    id viewerHasStarred viewerSubscription viewerSubscriptionTypes viewerPermission stargazerCount forkCount
    homepageUrl parent { url owner { __typename login avatarUrl } }
    hasIssuesEnabled hasDiscussionsEnabled isArchived
    watchers { totalCount } issues(states: OPEN) { totalCount }
    pullRequests(states: OPEN) { totalCount } discussions { totalCount } releases { totalCount }
    projectsV2(first: 1, orderBy: {field: RELEVANCE, direction: DESC}) { nodes { url } }
    workflows(first: 1, orderBy: {field: NAME, direction: ASC}) { nodes { id } }
    contributors(first: 1) { nodes { id } }
    licenseInfo { spdxId name }
  }
}
"""
private const val RepositorySubscriptionMutation =
    """
mutation UpdateSubscription(${'$'}id: ID!, ${'$'}state: SubscriptionState!, ${'$'}types: [CustomSubscriptionType!]) {
  updateSubscription(input: {subscribableId: ${'$'}id, state: ${'$'}state, types: ${'$'}types}) {
    subscribable {
      id viewerSubscription
      ... on Repository { viewerSubscriptionTypes }
    }
  }
}
"""
private const val PinsFields =
    """
dashboardPinnedItems(first: 25) {
  nodes { __typename ... on Node { id } ... on Repository { name databaseId url owner { __typename login avatarUrl } } }
  pageInfo { hasNextPage endCursor }
}
"""
