package moe.yumeyuka.yumehub.data.repository

import java.util.Locale
import java.util.WeakHashMap
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import moe.yumeyuka.yumehub.core.model.CollaborationKind
import moe.yumeyuka.yumehub.core.model.GithubWebHost
import moe.yumeyuka.yumehub.core.model.WorkTarget
import moe.yumeyuka.yumehub.data.api.GitHubGraphQlApi
import moe.yumeyuka.yumehub.data.api.dto.NotificationDto
import moe.yumeyuka.yumehub.data.api.dto.NotificationPreviewDto
import moe.yumeyuka.yumehub.data.cache.CacheRetention
import moe.yumeyuka.yumehub.data.cache.CacheTag
import moe.yumeyuka.yumehub.data.cache.CachedDataRepository
import moe.yumeyuka.yumehub.data.cache.CachedResource
import moe.yumeyuka.yumehub.data.cache.DataDomain
import moe.yumeyuka.yumehub.data.cache.MutationCoordinator
import moe.yumeyuka.yumehub.data.cache.MutationRejectedException
import moe.yumeyuka.yumehub.data.network.githubPreflight
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

@Serializable data class NotificationThreadState(val unread: Boolean, val done: Boolean)

data class NotificationsQuery(
    val includeRead: Boolean = false,
    val done: Boolean = false,
    val repository: String? = null,
)

enum class NotificationThreadAction(internal val operation: String, internal val field: String) {
    MarkRead("MarkNotificationAsRead", "markNotificationAsRead"),
    MarkUnread("MarkNotificationAsUnread", "markNotificationAsUnread"),
    MarkDone("MarkNotificationAsDone", "markNotificationAsDone"),
    MarkUndone("MarkNotificationAsUndone", "markNotificationAsUndone");

    fun project(base: NotificationThreadState): NotificationThreadState =
        when (this) {
            MarkRead -> base.copy(unread = false)
            MarkUnread -> base.copy(unread = true)
            MarkDone -> base.copy(done = true)
            MarkUndone -> base.copy(done = false)
        }
}

/** 页码只用于本地窗口；网络请求使用其对应的服务端游标。 */
@Serializable
data class NotificationsSnapshot(
    val notifications: List<NotificationDto> = emptyList(),
    val repositories: List<String> = emptyList(),
    val loadedFromPage: Int = 1,
    val loadedThroughPage: Int = 0,
    val nextCursor: String? = null,
    val cursorHistory: List<String> = emptyList(),
    val pagingPaused: Boolean = false,
    val pageItemCounts: List<Int> = emptyList(),
)

class NotificationsRepository(
    private val cache: CachedDataRepository,
    private val tokenStore: TokenStore,
    private val graphQlApi: GitHubGraphQlApi,
) {
    val account: String
        get() = tokenStore.accountLogin.value

    fun changes(account: String) = cache.changes(account)

    fun mutations(account: String): MutationCoordinator = cache.mutations(account)

    fun confirmedPreview(
        account: String,
        notification: NotificationDto,
        preview: NotificationPreviewDto,
    ): NotificationPreviewDto =
        if (notification.workTarget()?.let { cache.changes(account).isMerged(it) } == true) {
            preview.copy(merged = true, state = "MERGED", draft = false)
        } else preview

    fun resource(
        account: String,
        query: NotificationsQuery,
    ): CachedResource<NotificationsSnapshot> =
        withResource(account, query) { _, resource, _ -> resource }

    private inline fun <T> withResource(
        account: String,
        query: NotificationsQuery,
        use: (Runtime, CachedResource<NotificationsSnapshot>, Runtime.Slot) -> T,
    ): T =
        synchronized(tokenStore.responseCacheSession.lock) {
            val runtime = runtime(account)
            val normalized = query.normalized()
            val snapshot = !query.includeRead && !query.done && query.repository == null
            val resource =
                cache.resource(
                    account,
                    key = normalized.cacheKey(),
                    serializer = NotificationsSnapshot.serializer(),
                    tags = setOf(CacheTag(DataDomain.Notifications, normalized.repository)),
                    retention = if (snapshot) CacheRetention.Snapshot else CacheRetention.InFlight,
                    snapshotValue = if (snapshot) NotificationsSnapshot::firstWindow else null,
                )
            use(runtime, resource, runtime.slot(resource, normalized))
        }

    fun refresh(account: String, query: NotificationsQuery, force: Boolean = false): Job =
        withResource(account, query) { runtime, resource, slot ->
            runtime.refresh(slot) {
                slot.mutex.withLock {
                    resource
                        .refresh(force) {
                            val cached = resource.state.value
                            val window = cached.data.refreshWindow(cached.invalidated)
                            loadWindow(
                                account,
                                query,
                                window.fromPage,
                                window.throughPage,
                                window.previous,
                            )
                        }
                        .join()
                }
            }
        }

    suspend fun loadPages(
        account: String,
        query: NotificationsQuery,
        fromPage: Int,
        throughPage: Int = fromPage,
        replace: Boolean = false,
    ): NotificationsSnapshot {
        require(fromPage > 0 && throughPage >= fromPage && throughPage - fromPage < 10)
        // 不同翻页操作不能合并成同一个 key 下的另一种请求；等待者销毁不取消仓库操作。
        return withResource(account, query) { runtime, resource, slot ->
                runtime.scope.async {
                    slot.mutex.withLock {
                        resource.await(force = true) {
                            val previous =
                                resource.cached?.takeIf {
                                    !it.pagingPaused && !resource.state.value.invalidated
                                }
                            val next = previous?.loadedThroughPage?.plus(1)
                            val rolling =
                                replace &&
                                    previous != null &&
                                    next == throughPage &&
                                    fromPage in
                                        (previous.loadedFromPage + 1)..previous.loadedThroughPage &&
                                    previous.canReuseWindow()
                            val page =
                                loadWindow(
                                    account,
                                    query,
                                    if (rolling) throughPage else fromPage,
                                    throughPage,
                                    previous,
                                )
                            if (rolling) {
                                return@await previous.appendWindow(page, fromPage)
                            }
                            if (replace || fromPage == 1 || previous == null) {
                                page
                            } else if (next == fromPage && previous.canReuseWindow()) {
                                previous.appendWindow(page, previous.loadedFromPage)
                            } else {
                                page.copy(
                                    notifications =
                                        (previous.notifications + page.notifications)
                                            .distinctRecords(),
                                    repositories =
                                        (previous.repositories + page.repositories)
                                            .distinctRepositories(),
                                    loadedFromPage = previous.loadedFromPage,
                                    pageItemCounts = emptyList(),
                                )
                            }
                        }
                    }
                }
            }
            .await()
    }

    /** Only positive membership in a server-filtered connection proves DONE versus inbox. */
    suspend fun readThreadState(account: String, threadId: String): NotificationThreadState {
        val session = session(account)
        return withTimeoutOrNull(30_000L) {
            for (done in listOf(false, true)) {
                var after: String? = null
                val seen = mutableSetOf<String>()
                for (page in 1..10) {
                    val statuses = if (done) "DONE" else "READ, UNREAD"
                    val connection =
                        session
                            .execute(
                                "query ThreadStates(\u0024after: String) { viewer { notificationThreads(first: 100, after: \u0024after, filterBy: {statuses: [$statuses]}) { nodes { id isUnread } pageInfo { hasNextPage endCursor } } } }",
                                buildJsonObject { after?.let { put("after", it) } },
                            )
                            .graphObject("viewer")
                            .graphObject("notificationThreads")
                    connection
                        .graphNodes()
                        .firstOrNull { it.graphRequiredText("id") == threadId }
                        ?.let {
                            return@withTimeoutOrNull NotificationThreadState(
                                it.graphRequiredText("isUnread").toBooleanStrict(),
                                done,
                            )
                        }
                    after = connection.graphCursor(after) ?: break
                    if (!seen.add(after)) throw GithubPageException()
                }
            }
            null
        } ?: throw WorkNotificationUnavailableException()
    }

    /** 仅发送服务端写请求；仅在确认成功后再更新已确认快照与失效筛选。 */
    suspend fun sendThreadAction(
        account: String,
        threadId: String,
        action: NotificationThreadAction,
    ) {
        githubPreflight { require(threadId.isNotBlank()) }
        val session = session(account)
        val affectedRuntime = runtime(account)
        val field = action.field
        val result =
            affectedRuntime.submissions.withPermit {
                session
                    .execute(
                        "mutation ${action.operation}(${'$'}id: ID!) { $field(input: {id: ${'$'}id}) { success } }",
                        buildJsonObject { put("id", threadId) },
                        write = true,
                    )
                    .graphObject(field)
            }
        when (result["success"]) {
            JsonPrimitive(false) ->
                throw MutationRejectedException("Notification action rejected by GitHub")
            JsonPrimitive(true) -> Unit
            else -> throw GithubPageException()
        }
        currentCoroutineContext().ensureActive()
        synchronized(tokenStore.responseCacheSession.lock) {
            session.ensureCurrent()
            updateThreads(threadId, action, affectedRuntime)
        }
    }

    private fun NotificationDto.workTarget(): WorkTarget? {
        val subject = subject ?: return null
        val kind =
            when (subject.type) {
                "Issue" -> CollaborationKind.Issue
                "PullRequest" -> CollaborationKind.PullRequest
                else -> return null
            }
        val url = subject.url?.toHttpUrlOrNull() ?: return null
        val segments = url.pathSegments
        val route = if (kind == CollaborationKind.Issue) "issues" else "pull"
        if (
            !url.isHttps ||
                url.host != GithubWebHost ||
                url.port != 443 ||
                url.encodedUsername.isNotEmpty() ||
                url.encodedPassword.isNotEmpty() ||
                segments.size != 4 ||
                segments[2] != route
        )
            return null
        if (!validRepository("${segments[0]}/${segments[1]}")) return null
        val number = segments[3].toIntOrNull()?.takeIf { it > 0 } ?: return null
        return WorkTarget(segments[0], segments[1], number, kind).normalized()
    }

    private fun WorkTarget.normalized() =
        copy(
            owner = owner.lowercase(Locale.ROOT),
            repository = repository.lowercase(Locale.ROOT),
        )

    private suspend fun loadWindow(
        account: String,
        query: NotificationsQuery,
        fromPage: Int,
        throughPage: Int,
        previous: NotificationsSnapshot? = null,
    ): NotificationsSnapshot {
        require(
            throughPage <= MaxNotificationPages &&
                (query.repository == null || validRepository(query.repository)),
        )
        val session = session(account)
        val history = previous?.cursorHistory.orEmpty().take(fromPage - 1).toMutableList()
        val seen = history.toMutableSet()
        var after = history.lastOrNull()
        val records = mutableListOf<NotificationDto>()
        val recordIds = mutableSetOf<Any>()
        val counts = mutableListOf<Int>()
        var overlaps = false
        var firstPage = fromPage
        var lastPage = firstPage
        for (page in (history.size + 1)..throughPage) {
            val result = loadNotificationPage(session, query, after)
            if (page >= fromPage || result.nextCursor == null) {
                firstPage = minOf(firstPage, page)
                val start = records.size
                result.items.filterTo(records) { recordIds.add(it.recordKey()) }
                val count = records.size - start
                overlaps = overlaps || count != result.items.size
                counts.add(count)
            }
            lastPage = page
            after = result.nextCursor ?: break
            if (!seen.add(after) || page == MaxNotificationPages) throw GithubPageException()
            history.add(after)
        }
        return NotificationsSnapshot(
            notifications = records,
            repositories = records.repositoryNames(),
            loadedFromPage = firstPage,
            loadedThroughPage = lastPage,
            nextCursor = history.getOrNull(lastPage - 1),
            cursorHistory = history,
            // 去重后无法还原重复项原属哪一页，窗口换页时必须回退到服务端重读。
            pageItemCounts = if (overlaps) emptyList() else counts,
        )
    }

    private fun updateThreads(
        threadId: String,
        action: NotificationThreadAction,
        runtime: Runtime,
    ) {
        val slots = runtime.slots
        synchronized(slots) {
            val affectedRepositories = HashSet<String>()
            for (resource in slots.keys) {
                val notifications = resource.cached?.notifications ?: continue
                for (notification in notifications) {
                    if (notification.id == threadId) {
                        val fullName = notification.repository?.fullName
                        if (fullName != null && validRepository(fullName)) {
                            affectedRepositories.add(fullName.lowercase(Locale.ROOT))
                        }
                    }
                }
            }
            for ((resource, slot) in slots) {
                val query = slot.query
                if (query.repository != null && query.repository !in affectedRepositories) {
                    continue
                }
                resource.cached?.let { snapshot ->
                    val records =
                        snapshot.notifications.mapNotNull { notification ->
                            if (notification.id != threadId) notification
                            else
                                when (action) {
                                    NotificationThreadAction.MarkDone ->
                                        notification.takeIf { query.done }
                                    NotificationThreadAction.MarkUndone ->
                                        notification.takeIf {
                                            !query.done && (query.includeRead || it.unread)
                                        }
                                    NotificationThreadAction.MarkRead ->
                                        notification
                                            .takeIf { query.includeRead }
                                            ?.copy(unread = false)
                                    NotificationThreadAction.MarkUnread ->
                                        notification.copy(unread = true)
                                }
                        }
                    resource.update(snapshot.copy(notifications = records, pagingPaused = true))
                }
                val refresh = slot.refresh
                slot.refresh = null
                refresh?.cancel()
            }
        }
    }

    private fun session(account: String) = GithubGraphQlSession(graphQlApi, tokenStore, account)

    private fun NotificationsQuery.normalized(): NotificationsQuery =
        copy(repository = repository?.lowercase(Locale.ROOT))

    private fun NotificationsQuery.cacheKey(): String =
        "notifications.v2:$includeRead:$done:${repository?.let { "repo:$it" }.orEmpty()}"

    private fun runtime(account: String): Runtime =
        cache.sessionResource(account, "notifications-registry-v1") { Runtime(it) }

    private class Runtime(val scope: CoroutineScope) {
        val submissions = Semaphore(3)
        // 窗口由正在使用的资源持有；查询和互斥槽跟随该资源回收。
        val slots = WeakHashMap<CachedResource<NotificationsSnapshot>, Slot>()

        class Slot(val query: NotificationsQuery) {
            val mutex = Mutex()
            var refresh: Job? = null
        }

        fun slot(resource: CachedResource<NotificationsSnapshot>, query: NotificationsQuery): Slot =
            synchronized(slots) { slots.getOrPut(resource) { Slot(query) } }

        fun refresh(slot: Slot, load: suspend () -> Unit): Job {
            val job =
                synchronized(slots) {
                    slot.refresh?.takeUnless { it.isCompleted }
                        ?: scope
                            .launch(start = CoroutineStart.LAZY) { load() }
                            .also { next ->
                                slot.refresh = next
                                next.invokeOnCompletion {
                                    synchronized(slots) {
                                        if (slot.refresh === next) slot.refresh = null
                                    }
                                }
                            }
                }
            job.start()
            return job
        }
    }

    private companion object {
        const val MaxNotificationPages = 1000
    }
}

private val RepositorySegment = Regex("[A-Za-z0-9_.-]+")

private fun validRepository(fullName: String): Boolean {
    val segments = fullName.split('/')
    return segments.size == 2 &&
        segments.all { it != "." && it != ".." && RepositorySegment.matches(it) }
}

private fun NotificationDto.recordKey(): Any = id?.takeIf(String::isNotBlank) ?: this

private fun List<NotificationDto>.distinctRecords() = distinctBy { it.recordKey() }

private fun List<String>.distinctRepositories() = distinctBy {
    it.lowercase(Locale.ROOT)
}
    .sortedWith(String.CASE_INSENSITIVE_ORDER)

internal data class NotificationRefreshWindow(
    val fromPage: Int,
    val throughPage: Int,
    val previous: NotificationsSnapshot?,
)

internal fun NotificationsSnapshot?.refreshWindow(invalidated: Boolean): NotificationRefreshWindow {
    val from = this?.loadedFromPage ?: 1
    val through = this?.loadedThroughPage?.coerceAtLeast(from) ?: from
    val prefix = this?.takeIf { !it.pagingPaused && !invalidated }
    return NotificationRefreshWindow(from, through, prefix)
}

/** 持久快照只保留默认查询完整的第一页，以及继续读取第二页所需的游标。 */
internal fun NotificationsSnapshot.firstWindow(): NotificationsSnapshot? {
    if (pagingPaused || loadedFromPage != 1 || loadedThroughPage < 1 || !hasPageBoundaries())
        return null
    val cursor = cursorHistory.firstOrNull()
    if (loadedThroughPage == 1) {
        // 末页没有后继游标；仍保留这一完整页（即使为空）。
        return takeIf { nextCursor == cursor && cursorHistory.size <= 1 }
    }
    if (cursor.isNullOrBlank()) return null
    val firstCount = pageItemCounts.first()
    val records = notifications.take(firstCount)
    return NotificationsSnapshot(
        notifications = records,
        repositories = records.repositoryNames(),
        loadedThroughPage = 1,
        nextCursor = cursor,
        cursorHistory = listOf(cursor),
        pageItemCounts = listOf(firstCount),
    )
}

internal fun NotificationsSnapshot.canReuseWindow(): Boolean =
    !pagingPaused &&
        loadedFromPage in 1..loadedThroughPage &&
        nextCursor != null &&
        cursorHistory.getOrNull(loadedThroughPage - 1) == nextCursor &&
        hasPageBoundaries()

private fun NotificationsSnapshot.hasPageBoundaries(): Boolean =
    pageItemCounts.size == loadedThroughPage - loadedFromPage + 1 &&
        pageItemCounts.all { it >= 0 } &&
        pageItemCounts.sumOf { it.toLong() } == notifications.size.toLong()

/** 保留窗口内已有页，只从服务端追加下一页，滚动窗口按已记录的边界丢弃旧页。 */
internal fun NotificationsSnapshot.appendWindow(
    appended: NotificationsSnapshot,
    firstPage: Int,
): NotificationsSnapshot {
    val dropped = firstPage - loadedFromPage
    val records = notifications.drop(pageItemCounts.take(dropped).sum()).toMutableList()
    val counts = pageItemCounts.drop(dropped).toMutableList()
    val seen = records.mapTo(mutableSetOf()) { it.recordKey() }
    var reusable = appended.pageItemCounts.isNotEmpty()
    var offset = 0
    for (count in appended.pageItemCounts.ifEmpty { listOf(appended.notifications.size) }) {
        val start = records.size
        appended.notifications.subList(offset, offset + count).filterTo(records) {
            seen.add(it.recordKey())
        }
        val added = records.size - start
        reusable = reusable && added == count
        counts.add(added)
        offset += count
    }
    return appended.copy(
        notifications = records,
        repositories = records.repositoryNames(),
        loadedFromPage = firstPage,
        pageItemCounts = if (reusable) counts else emptyList(),
    )
}

private fun List<NotificationDto>.repositoryNames(): List<String> = mapNotNull {
    it.repository?.fullName
}
    .filter(::validRepository)
    .distinctRepositories()

class WorkNotificationUnavailableException : Exception()
