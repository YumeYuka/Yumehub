package moe.yumeyuka.yumehub.data.repository

import androidx.paging.PagingData
import androidx.paging.PagingSource
import androidx.paging.PagingState
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.KSerializer
import kotlinx.serialization.json.*
import moe.yumeyuka.yumehub.data.api.GitHubGraphQlApi
import moe.yumeyuka.yumehub.data.api.dto.GraphQlError
import moe.yumeyuka.yumehub.data.api.dto.GraphQlRequest
import moe.yumeyuka.yumehub.data.api.dto.GraphQlResponse
import moe.yumeyuka.yumehub.data.cache.CacheRetention
import moe.yumeyuka.yumehub.data.cache.CacheTag
import moe.yumeyuka.yumehub.data.network.GithubFailure
import moe.yumeyuka.yumehub.data.network.SingleSubmission
import moe.yumeyuka.yumehub.data.network.githubFailure
import moe.yumeyuka.yumehub.data.network.githubPreflight
import moe.yumeyuka.yumehub.data.storage.mmkv.PagingSnapshotPage
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore
import retrofit2.HttpException

enum class GraphQlRequestStage {
    PREPARE,
    SEND,
    RESPONSE,
}

data class GithubGraphQlPage<T>(val items: List<T>, val nextCursor: String?)

/** 每份数据源绑定一次会话；失效后不允许用新账号的令牌继续旧页面请求。 */
internal class GithubGraphQlSession(
    private val api: GitHubGraphQlApi,
    private val tokens: TokenStore,
    private val account: String,
) {
    private val generation =
        synchronized(tokens.responseCacheSession.lock) { tokens.responseCacheSession.generation }

    init {
        ensureCurrent()
    }

    fun ensureCurrent() =
        synchronized(tokens.responseCacheSession.lock) {
            if (
                account.isBlank() ||
                    tokens.accessToken.value.isBlank() ||
                    !tokens.accountLogin.value.equals(account, true) ||
                    generation != tokens.responseCacheSession.generation
            )
                throw CancellationException("GraphQL account changed")
        }

    suspend fun execute(
        query: String,
        variables: JsonObject,
        write: Boolean = false,
        features: String? = null,
    ): JsonObject =
        if (write) request(query, variables, true, features)
        else githubPreflight { request(query, variables, false, features) }

    private suspend fun request(
        query: String,
        variables: JsonObject,
        write: Boolean,
        features: String?,
    ): JsonObject {
        currentCoroutineContext().ensureActive()
        ensureCurrent()
        val response =
            try {
                api.execute(
                    GraphQlRequest(query, variables),
                    headers =
                        tokens.authorization(
                            account,
                            generation,
                            features?.let { mapOf("GraphQL-Features" to it) } ?: emptyMap(),
                        ),
                    policy = if (write) SingleSubmission else null,
                )
            } catch (error: CancellationException) {
                throw error
            } catch (error: HttpException) {
                if (write) {
                    val definite = error.code() in DefiniteHttpRejectionCodes
                    throw GithubPageException(
                        message = error.message(),
                        stage = GraphQlRequestStage.SEND,
                        definiteRejection = definite,
                        cause = error,
                    )
                }
                // A failed read, including read-back after a write, is not proof of a rejected
                // mutation.
                if (moe.yumeyuka.yumehub.data.cache.ConfirmedWrites.current.get() == null)
                    throw error
                throw GithubPageException(
                    message = error.message(),
                    stage = GraphQlRequestStage.RESPONSE,
                    cause = error,
                )
            }
        currentCoroutineContext().ensureActive()
        ensureCurrent()
        if (response.errors.isNotEmpty()) {
            val message =
                response.errors
                    .mapNotNull { it.message?.takeIf(String::isNotBlank) }
                    .distinct()
                    .joinToString("; ")
                    .takeIf(String::isNotBlank)
            val definite = write && response.definitelyRejected()
            throw GithubPageException(
                message = message,
                stage = GraphQlRequestStage.RESPONSE,
                errors = response.errors,
                definiteRejection = definite,
            )
        }
        return response.data as? JsonObject
            ?: throw GithubPageException(stage = GraphQlRequestStage.RESPONSE)
    }

    private companion object {
        val DefiniteHttpRejectionCodes = setOf(400, 401, 403, 404, 409, 422)
    }
}

internal val GraphQlError.failureType: String?
    get() =
        type
            ?: extensions?.graphText("type")
            ?: extensions?.graphText("code")
            ?: extensions?.graphText("classification")

private val rejectionTypes =
    setOf(
        "FORBIDDEN",
        "UNPROCESSABLE",
        "BAD_USER_INPUT",
        "NOT_FOUND",
        "UNAUTHORIZED",
        "UNAUTHENTICATED",
        "INSUFFICIENT_SCOPES",
        "VALIDATION_ERROR",
        "CONFLICT",
    )

internal fun GraphQlResponse.definitelyRejected(): Boolean {
    if (
        errors.isEmpty() ||
            !(data == null ||
                data == JsonNull ||
                (data is JsonObject && data.values.all { it == JsonNull }))
    )
        return false
    return errors.all { it.failureType in rejectionTypes }
}

internal fun GraphQlResponse.checkWriteErrors() {
    if (errors.isNotEmpty())
        throw GithubPageException(errors = errors, definiteRejection = definitelyRejected())
}

/** 页码仅作本地索引，网络翻页只使用真实 cursor；同一 Source 的加载串行化。 */
fun <T : Any> githubGraphQlPager(
    account: String,
    key: String,
    paging: PagingRepository,
    identity: (T) -> String,
    config: androidx.paging.PagingConfig = defaultPagingConfig(),
    serializer: KSerializer<T>? = null,
    mapItem: (T) -> T? = { it },
    tags: Set<CacheTag> = emptySet(),
    retention: CacheRetention = CacheRetention.InFlight,
    loader: () -> suspend (String?) -> GithubGraphQlPage<T>,
): Flow<PagingData<T>> {
    require(retention == CacheRetention.InFlight || serializer != null)
    return paging.pages(account, key, config, tags, retention) { context ->
        val snapshot =
            if (retention == CacheRetention.InFlight) null
            else paging.snapshot(account, key, checkNotNull(serializer), context, tags)
        GithubGraphQlPagingSource(
            config.pageSize,
            identity,
            mapItem,
            loader,
            context,
            snapshot,
        )
    }
}

internal class GithubGraphQlPagingSource<T : Any>(
    private val pageSize: Int,
    private val identity: (T) -> String,
    private val mapItem: (T) -> T?,
    private val loader: () -> suspend (String?) -> GithubGraphQlPage<T>,
    private val context: PagingContext,
    private val snapshot: PagingSnapshot<T>?,
) : PagingSource<Int, T>() {
    private val mutex = Mutex()
    private val cursors = mutableMapOf<Int, String?>(1 to null)
    private val cursorPages = mutableMapOf<String, Int>()
    private val seen = mutableMapOf<String, Int>()
    private val request by lazy(LazyThreadSafetyMode.NONE) { context.commit(loader) }
    private val validation =
        PagingRevalidator(
            context,
            this,
            snapshot,
            readAnchor = { previous ->
                PagingValidationPage(
                    readPage(previous.page, previous.requestCursor, context.commit(loader)),
                )
            },
        ) {
            PagingValidationPage(readPage(1, null, context.commit(loader)))
        }

    override suspend fun load(params: LoadParams<Int>): LoadResult<Int, T> = mutex.withLock {
        try {
            context.ensureCurrent()
            val key = params.key?.takeUnless { it == 1 }
            val page = key ?: 1
            val handedOff = validation.takeHandoff(key)
            val restored =
                if (params is LoadParams.Refresh && key == null && handedOff == null)
                    snapshot?.initialPage(pageSize)
                else null
            val result =
                handedOff?.page
                    ?: restored
                    ?: pageRead {
                        if (page !in cursors || page !in 1..1000) throw GithubPageException()
                        readPage(page, cursors[page], request)
                    }
            currentCoroutineContext().ensureActive()
            context.ensureCurrent()
            val next = result.nextCursor
            if (next != null && cursorPages[next]?.let { it != page + 1 } == true)
                throw GithubPageException()
            if (page + 1 in cursors && cursors[page + 1] != next) throw GithubPageException()
            cursors[page] = result.requestCursor
            result.requestCursor?.let { cursorPages[it] = page }
            if (next != null) {
                cursors[page + 1] = next
                cursorPages[next] = page + 1
            }
            val local = mutableSetOf<String>()
            val items =
                result.items.mapNotNull {
                    val id = identity(it).takeIf(String::isNotBlank) ?: throw GithubPageException()
                    if (local.add(id) && seen.getOrPut(id) { page } == page) mapItem(it) else null
                }
            LoadResult.Page(
                validation.loaded(
                    key,
                    handedOff ?: PagingValidationPage(result),
                    items,
                    checked = restored == null && handedOff == null,
                ),
                result.prevKey,
                result.nextKey,
            )
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            currentCoroutineContext().ensureActive()
            validation.loadFailed(error)
            LoadResult.Error(error)
        }
    }

    private suspend fun requestPage(
        after: String?,
        load: suspend (String?) -> GithubGraphQlPage<T>,
    ): GithubGraphQlPage<T> {
        context.ensureCurrent()
        return load(after).also { result ->
            currentCoroutineContext().ensureActive()
            context.ensureCurrent()
            if (
                result.nextCursor != null &&
                    (result.nextCursor.isBlank() || result.nextCursor == after)
            )
                throw GithubPageException()
            if (result.items.any { identity(it).isBlank() }) throw GithubPageException()
        }
    }

    private suspend fun readPage(
        page: Int,
        after: String?,
        load: suspend (String?) -> GithubGraphQlPage<T>,
    ): PagingSnapshotPage<T> {
        val result = requestPage(after, load)
        if (page == 1000 && result.nextCursor != null) throw GithubPageException()
        return PagingSnapshotPage(
            items = result.items,
            prevKey = (page - 1).takeIf { it > 0 },
            nextKey = result.nextCursor?.let { page + 1 },
            pageSize = pageSize,
            updatedAt = System.currentTimeMillis(),
            page = page,
            requestCursor = after,
            nextCursor = result.nextCursor,
        )
    }

    override fun getRefreshKey(state: PagingState<Int, T>): Int? = validation.refreshKey()
}

class GithubPageException(
    message: String? = null,
    val stage: GraphQlRequestStage = GraphQlRequestStage.RESPONSE,
    val errors: List<GraphQlError> = emptyList(),
    val definiteRejection: Boolean = false,
    cause: Throwable? = null,
) : Exception(message, cause)

internal fun Throwable.isInvalidCursor(): Boolean =
    githubFailure() == GithubFailure.Invalid &&
        cursorErrors().any { error ->
            error.failureType == "INVALID_CURSOR" ||
                error.message.orEmpty().let { message ->
                    message.contains("cursor", ignoreCase = true) &&
                        (message.contains("invalid", ignoreCase = true) ||
                            message.contains("does not exist", ignoreCase = true))
                }
        }

private fun Throwable.cursorErrors(): List<GraphQlError> =
    when (this) {
        is GithubPageException -> errors
        is DashboardFeedException -> errors
        else -> cause?.takeUnless { it === this }?.cursorErrors().orEmpty()
    }

/**
 * A denied read invalidates its cached representation. Network and rate-limit failures retain it.
 */
fun Throwable.invalidatesCachedContent(): Boolean = githubFailure() == GithubFailure.Denied

internal class RepositoryAccessLost : Exception()

// GitHub 可在没有 errors 的情况下返回 null。缺字段或类型异常不应清掉仍可用的快照。
internal fun JsonObject.repositoryResource(key: String = "repository"): JsonObject =
    graphNullableObject(key) ?: throw RepositoryAccessLost()

internal fun JsonObject.graphNullableObject(key: String): JsonObject? =
    if (get(key) == JsonNull) null else graphObject(key)

internal fun JsonObject.graphInt(key: String): Int =
    (get(key) as? JsonPrimitive)?.intOrNull ?: throw GithubPageException()

internal fun JsonObject.graphBoolean(key: String): Boolean =
    (get(key) as? JsonPrimitive)?.booleanOrNull ?: throw GithubPageException()

internal fun JsonObject.graphObject(key: String): JsonObject =
    get(key) as? JsonObject ?: throw GithubPageException()

internal fun JsonObject.graphText(key: String): String? =
    (get(key) as? JsonPrimitive)?.contentOrNull

internal fun JsonObject.graphRequiredText(key: String): String =
    graphText(key)?.takeIf(String::isNotBlank) ?: throw GithubPageException()

internal fun JsonObject.graphNodes(): List<JsonObject> =
    (get("nodes") as? JsonArray ?: throw GithubPageException()).map {
        it as? JsonObject ?: throw GithubPageException()
    }

internal fun JsonObject.graphCursor(after: String?): String? {
    val info = graphObject("pageInfo")
    val more = info.graphBoolean("hasNextPage")
    return if (more)
        info.graphRequiredText("endCursor").also { if (it == after) throw GithubPageException() }
    else null
}
