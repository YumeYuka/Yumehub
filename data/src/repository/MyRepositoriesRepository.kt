package moe.yumeyuka.yumehub.data.repository

import java.util.Locale
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.add
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import moe.yumeyuka.yumehub.data.api.GitHubGraphQlApi
import moe.yumeyuka.yumehub.data.api.dto.RepositoryDto
import moe.yumeyuka.yumehub.data.cache.CacheRetention
import moe.yumeyuka.yumehub.data.cache.CacheTag
import moe.yumeyuka.yumehub.data.cache.CachedDataRepository
import moe.yumeyuka.yumehub.data.cache.DataDomain
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore

const val MyRepositoriesPageSize = 100
internal const val RepositoryPageLimit = 1000
private val repositoryTags = setOf(CacheTag(DataDomain.Repositories, "my-repositories"))

class MyRepositoriesRepository(
    private val api: GitHubGraphQlApi,
    private val cache: CachedDataRepository,
    private val tokens: TokenStore,
) {
    internal fun session(account: String) = GithubGraphQlSession(api, tokens, account)

    suspend fun pickerPage(account: String, after: String?): SearchSlice<RepositoryDto> {
        val page = page(session(account), account, type = "all", after = after)
        return SearchSlice(page.items, page.nextCursor)
    }

    internal suspend fun page(
        session: GithubGraphQlSession,
        account: String,
        type: String,
        after: String?,
    ): MyRepositoriesPage {
        session.ensureCurrent()
        return cache
            .resource(
                account,
                "my-repositories:raw:v2:type=$type:after=${after.orEmpty()}",
                MyRepositoriesPage.serializer(),
                maxAgeMillis = 0L,
                tags = repositoryTags,
            )
            .awaitWhileNeeded(force = true) {
                val connection = session.repositories(account, type, after, MyRepositoriesQuery)
                MyRepositoriesPage(
                    connection.graphNodes().map(::repositoryItem),
                    connection.graphCursor(after),
                )
            }
            .also { session.ensureCurrent() }
    }

    private fun languageResource(account: String) =
        cache.resource(
            account,
            "my-repositories:languages:v1",
            ListSerializer(String.serializer()),
            maxAgeMillis = 5 * 60_000L,
            tags = repositoryTags,
            retention = CacheRetention.Memory,
        )

    fun invalidateLanguages(account: String) = languageResource(account).invalidate()

    suspend fun languages(account: String): List<String> {
        val session = session(account)
        val resource = languageResource(account)
        return resource
            .awaitWhileNeeded(force = resource.state.value.error != null) {
                val languages = sortedSetOf(String.CASE_INSENSITIVE_ORDER)
                session.scan(account, "all", LanguageQuery) { node ->
                    node.language()?.let(languages::add)
                }
                languages.toList()
            }
            .also { session.ensureCurrent() }
    }

    private data class SortKey(val id: String, val name: String, val stars: Int)

    /** Only the active query holds this ordering. Never retain all repository DTOs to sort it. */
    internal suspend fun sortedIds(
        session: GithubGraphQlSession,
        account: String,
        type: String,
        sort: String,
        query: String,
        language: String?,
    ): List<String> {
        val hits = mutableListOf<SortKey>()
        val seen = mutableSetOf<String>()
        session.scan(account, type, IndexQuery) { node ->
            val name = node.graphRequiredText("nameWithOwner")
            if (!matchesRepository(name, node.language(), query, language)) return@scan
            val id = node.graphRequiredText("id")
            if (seen.add(id)) hits.add(SortKey(id, name, node.graphInt("stargazerCount")))
        }
        val names = compareBy<SortKey, String>(String.CASE_INSENSITIVE_ORDER) { it.name }
        hits.sortWith(
            if (sort == "stars") compareByDescending<SortKey> { it.stars }.then(names) else names,
        )
        currentCoroutineContext().ensureActive()
        session.ensureCurrent()
        return hits.map { it.id }
    }

    internal suspend fun byId(
        session: GithubGraphQlSession,
        ids: List<String>,
    ): List<RepositoryDto> {
        if (ids.isEmpty()) return emptyList()
        val variables = buildJsonObject { putJsonArray("ids") { ids.forEach { add(it) } } }
        val nodes = session.execute(NodesQuery, variables).graphNodes()
        val results = nodes.associate { node ->
            if (node.graphText("__typename") != "Repository") throw GithubPageException()
            val item = repositoryItem(node)
            checkNotNull(item.nodeId) to item
        }
        if (results.size != ids.size || nodes.size != ids.size) throw GithubPageException()
        return ids.map { results[it] ?: throw GithubPageException() }
    }

    private suspend inline fun GithubGraphQlSession.scan(
        account: String,
        type: String,
        query: String,
        consume: (JsonObject) -> Unit,
    ) {
        val seen = mutableSetOf<String>()
        var after: String? = null
        repeat(RepositoryPageLimit) {
            currentCoroutineContext().ensureActive()
            val connection = repositories(account, type, after, query)
            connection.graphNodes().forEach(consume)
            val next = connection.graphCursor(after) ?: return
            if (!seen.add(next)) throw GithubPageException()
            after = next
        }
        throw GithubPageException()
    }

    private suspend fun GithubGraphQlSession.repositories(
        account: String,
        type: String,
        after: String?,
        query: String,
    ): JsonObject {
        val variables = buildJsonObject {
            put("first", MyRepositoriesPageSize)
            if (after != null) put("after", after)
            putJsonArray("affiliations") {
                if (type != "member") add("OWNER")
                if (type != "owner") {
                    add("COLLABORATOR")
                    add("ORGANIZATION_MEMBER")
                }
            }
            if (type == "public" || type == "private") put("privacy", type.uppercase(Locale.ROOT))
        }
        val viewer = execute(query, variables).graphObject("viewer")
        if (!viewer.graphRequiredText("login").equals(account, true)) throw GithubPageException()
        return viewer.graphObject("repositories")
    }
}

internal fun matchesRepository(
    name: String?,
    primary: String?,
    query: String,
    language: String?,
): Boolean =
    (query.isBlank() || name.orEmpty().contains(query, ignoreCase = true)) &&
        (language == null || primary.equals(language, ignoreCase = true))

private fun JsonObject.language(): String? =
    when (val field = get("primaryLanguage")) {
        JsonNull -> null
        is JsonObject -> field.graphText("name")?.takeIf(String::isNotBlank)
        else -> throw GithubPageException()
    }

@Serializable
internal data class MyRepositoriesPage(val items: List<RepositoryDto>, val nextCursor: String?)

private fun repositoryQuery(operation: String, fields: String) =
    """
    query $operation(
        ${'$'}first: Int!, ${'$'}after: String, ${'$'}affiliations: [RepositoryAffiliation],
        ${'$'}privacy: RepositoryPrivacy
    ) {
        viewer {
            login
            repositories(first: ${'$'}first, after: ${'$'}after, affiliations: ${'$'}affiliations,
                privacy: ${'$'}privacy, orderBy: {field: UPDATED_AT, direction: DESC}) {
                pageInfo { hasNextPage endCursor }
                nodes { $fields }
            }
        }
    }
"""
        .trimIndent()

private val MyRepositoriesQuery = repositoryQuery("MyRepositories", RepoFields)
private val LanguageQuery = repositoryQuery("MyRepositoryLanguages", "primaryLanguage { name }")
private val IndexQuery =
    repositoryQuery("MyRepositoryIndex", "id nameWithOwner primaryLanguage { name } stargazerCount")
private const val NodesQuery =
    "query MyRepositoryNodes(\$ids: [ID!]!) { nodes(ids: \$ids) { __typename ... on Repository { $RepoFields } } }"
