package moe.yumeyuka.yumehub.data.repository

import java.io.IOException
import java.util.Locale
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.nullable
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonObjectBuilder
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import moe.yumeyuka.yumehub.core.model.GithubWebHost
import moe.yumeyuka.yumehub.data.api.GitHubApi
import moe.yumeyuka.yumehub.data.api.GitHubGraphQlApi
import moe.yumeyuka.yumehub.data.api.dto.RepositoryDto
import moe.yumeyuka.yumehub.data.cache.CacheRetention
import moe.yumeyuka.yumehub.data.cache.CacheTag
import moe.yumeyuka.yumehub.data.cache.CachedDataRepository
import moe.yumeyuka.yumehub.data.cache.CachedResource
import moe.yumeyuka.yumehub.data.cache.repositoryCacheTag
import moe.yumeyuka.yumehub.data.cache.repositoryContentCacheTag
import moe.yumeyuka.yumehub.data.network.useStreamingBody
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore
import okhttp3.HttpUrl

/** 只缓存服务端内容；编辑会话与未提交的草稿始终由页面持有。 */
class RepositoryContentRepository(
    private val api: GitHubApi,
    private val cache: CachedDataRepository,
    private val graphQlApi: GitHubGraphQlApi,
    private val tokens: TokenStore,
) {
    suspend fun binaryPreview(
        account: String,
        owner: String,
        name: String,
        ref: String,
        path: String,
    ): ByteArray {
        require(isRepositoryContentPath(path) && ref.isNotBlank())
        val generation = tokens.sessionGeneration.value
        val encoded =
            HttpUrl.Builder()
                .scheme("https")
                .host(GithubWebHost)
                .apply { path.split('/').forEach { addPathSegment(it) } }
                .build()
                .encodedPath
                .removePrefix("/")
        val auth = tokens.authorization(account, generation).getValue("Authorization")
        val bytes =
            api.rawFile(owner, name, encoded, ref, auth).useStreamingBody { body ->
                val limit = 16L * 1024 * 1024
                if (body.contentLength() > limit || body.source().request(limit + 1))
                    throw PreviewTooLarge()
                body.source().readByteArray()
            }
        tokens.requireSession(account, generation)
        return bytes
    }

    fun details(account: String, owner: String, name: String): CachedResource<RepositoryDto> =
        resource(
                account,
                owner,
                name,
                "details-graphql",
                null,
                "",
                RepositoryDto.serializer(),
                tag = repositoryCacheTag(owner, name),
                retention = CacheRetention.Snapshot,
            )
            .onAccepted { previous, current ->
                if (
                    previous.updatedAt != current.updatedAt ||
                        previous.defaultBranch != current.defaultBranch
                ) {
                    cache.invalidateAndPersist(
                        account,
                        setOf(repositoryContentCacheTag(owner, name)),
                    )
                }
            }

    fun refs(account: String, owner: String, name: String): CachedResource<List<String>> =
        resource(account, owner, name, "refs", null, "", ListSerializer(String.serializer()))

    fun readme(
        account: String,
        owner: String,
        name: String,
        ref: String?,
    ): CachedResource<RepositoryTextContent> =
        resource(
            account,
            owner,
            name,
            "readme-graphql-v2",
            ref,
            "",
            RepositoryTextContent.serializer(),
        )

    fun preview(account: String, owner: String, name: String, ref: String, path: String) =
        resource(
            account,
            owner,
            name,
            "workspace-preview-v1",
            ref,
            path,
            WorkspaceFilePreview.serializer(),
        )

    fun file(
        account: String,
        owner: String,
        name: String,
        ref: String?,
        path: String,
    ): CachedResource<RepositoryTextContent> {
        require(isRepositoryContentPath(path))
        return resource(
            account,
            owner,
            name,
            "workspace-blob-v1",
            ref,
            path,
            RepositoryTextContent.serializer(),
        )
    }

    suspend fun loadDetails(account: String, owner: String, name: String): RepositoryDto = request {
        val node = queryRepository(account, owner, name, RepositoryDetailsQuery)
        val branch =
            when (val result = node["defaultBranchRef"]) {
                JsonNull -> null
                is JsonObject -> result.graphRequiredText("name")
                else -> throw GithubPageException()
            }
        repositoryItem(node)
            .copy(
                defaultBranch = branch,
                forksCount = node["forkCount"]?.jsonPrimitive?.intOrNull,
                openIssuesCount =
                    node.graphObject("issues")["totalCount"]?.jsonPrimitive?.intOrNull,
                updatedAt = node.graphRequiredText("updatedAt"),
            )
    }

    suspend fun loadReadme(
        account: String,
        owner: String,
        name: String,
        ref: String?,
    ): RepositoryTextContent = request {
        val branch = ref?.removePrefix("refs/heads/")
        val node =
            queryRepository(account, owner, name, RepositoryReadmeQuery) {
                if (branch != null) put("branchName", branch)
            }
        val resolvedRef =
            ref
                ?: node.graphNullableObject("defaultBranchRef")?.let {
                    "refs/heads/${it.graphRequiredText("name")}"
                }
        val readme = node["readme"]
        if (readme == JsonNull) {
            RepositoryTextContent(null, node.graphRequiredText("url"), readmeRef = resolvedRef)
        } else {
            val payload = readme as? JsonObject ?: throw GithubPageException()
            val path =
                payload.graphRequiredText("path").takeIf(::isRepositoryContentPath)
                    ?: throw GithubPageException()
            val html = payload.graphText("contentHTML") ?: throw GithubPageException()
            if (html.length > MaxReadmeHtmlLength) throw GithubPageException()
            val pageUrl =
                HttpUrl.Builder()
                    .scheme("https")
                    .host(GithubWebHost)
                    .addPathSegment(node.graphObject("owner").graphRequiredText("login"))
                    .addPathSegment(node.graphRequiredText("name"))
                    .addPathSegment("blob")
                    .addPathSegments(
                        when {
                            resolvedRef == null -> "HEAD"
                            resolvedRef.startsWith("refs/heads/") ->
                                resolvedRef.removePrefix("refs/heads/")
                            else -> resolvedRef.removePrefix("refs/tags/")
                        },
                    )
                    .addPathSegments(path)
                    .build()
                    .toString()
            RepositoryTextContent(null, pageUrl, path = path, html = html, readmeRef = resolvedRef)
        }
    }

    suspend fun loadLicensePath(owner: String, name: String): String = request {
        api.getRepositoryLicense(owner, name).path?.takeIf {
            it.isNotEmpty() && isRepositoryContentPath(it)
        } ?: throw SerializationException("Missing license file path")
    }

    private suspend fun queryRepository(
        account: String,
        owner: String,
        name: String,
        query: String,
        extra: JsonObjectBuilder.() -> Unit = {},
    ): JsonObject =
        GithubGraphQlSession(graphQlApi, tokens, account)
            .execute(
                query,
                buildJsonObject {
                    put("owner", owner)
                    put("name", name)
                    extra()
                },
            )
            .repositoryResource()

    /** 先废弃旧请求，再写入已确认提交成功的正文，避免旧读取覆盖新 SHA。 */
    fun fileSaved(
        account: String,
        owner: String,
        name: String,
        ref: String?,
        path: String,
        content: RepositoryTextContent,
    ) {
        require(isRepositoryContentPath(path))
        val file = file(account, owner, name, ref, path)
        file.update(content)
        if (ref != null) preview(account, owner, name, ref, path).invalidate()
        readme(account, owner, name, ref).invalidate()
        if (ref != null) readme(account, owner, name, null).invalidate()
        details(account, owner, name).invalidate()
    }

    private fun <T : Any> resource(
        account: String,
        owner: String,
        name: String,
        kind: String,
        ref: String?,
        path: String,
        serializer: KSerializer<T>,
        tag: CacheTag = repositoryContentCacheTag(owner, name),
        retention: CacheRetention = CacheRetention.InFlight,
    ): CachedResource<T> {
        require(account.isNotBlank())
        // 长度与分隔符由 JSON 编码，ref/path 大小写及 null/空串都保持独立。
        val key =
            Json.encodeToString(
                CacheKeySerializer,
                listOf(
                    // v2 为 RepositoryTextContent 增加 path，旧快照缺少该字段。
                    "repository-content-v2",
                    owner.lowercase(Locale.ROOT),
                    name.lowercase(Locale.ROOT),
                    kind,
                    ref,
                    path,
                ),
            )
        return cache.resource(
            account = account,
            key = key,
            serializer = serializer,
            tags = setOf(tag),
            retention = retention,
        )
    }

    private suspend fun <T : Any> request(block: suspend () -> T): T =
        withTimeoutOrNull(20_000L) { block() } ?: throw RepositoryContentTimeoutException()
}

@Serializable
data class RepositoryTextContent(
    val text: String?,
    val htmlUrl: String?,
    val sha: String? = null,
    val path: String? = null,
    val html: String? = null,
    val readmeRef: String? = null,
)

class RepositoryContentTimeoutException : IOException("Repository content request timed out")

class PreviewTooLarge : java.io.IOException()

private val binaryPreviewExtensions =
    setOf("pdf", "png", "jpg", "jpeg", "gif", "webp", "bmp", "avif")

fun hasBinaryPreview(name: String) =
    name.substringAfterLast('.', "").lowercase() in binaryPreviewExtensions

fun newWorkspacePath(directory: String, name: String): String? {
    if (hasBinaryPreview(name) || directory.split('/').any { it.equals(".git", true) }) return null
    if (
        name.isBlank() ||
            name.trim() != name ||
            name.encodeToByteArray().size > 255 ||
            name.equals(".git", true) ||
            name.any { it == '/' || it == '\\' || it.isISOControl() }
    )
        return null
    return (if (directory.isEmpty()) name else "$directory/$name").takeIf(::isRepositoryContentPath)
}

fun isRepositoryContentPath(path: String): Boolean =
    path.split('/').none { it.isEmpty() || it == "." || it == ".." }

private const val MaxReadmeHtmlLength = 4 * 1024 * 1024
private val CacheKeySerializer = ListSerializer(String.serializer().nullable)

private val RepositoryDetailsQuery =
    """
    query RepositoryQuery(${'$'}owner: String!, ${'$'}name: String!) {
        repository(owner: ${'$'}owner, name: ${'$'}name) {
            $RepoFields
            defaultBranchRef { name }
            forkCount updatedAt
            issues(first: 0, states: [OPEN]) { totalCount }
        }
    }
    """
        .trimIndent()

private val RepositoryReadmeQuery =
    """
    query RepositoryReadme(${'$'}owner: String!, ${'$'}name: String!, ${'$'}branchName: String) {
        repository(owner: ${'$'}owner, name: ${'$'}name) {
            url name owner { login }
            defaultBranchRef { name }
            readme(refName: ${'$'}branchName) { contentHTML path }
        }
    }
    """
        .trimIndent()
