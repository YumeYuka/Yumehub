package moe.yumeyuka.yumehub.feature.explore

import androidx.paging.PagingData
import androidx.paging.PagingSource
import androidx.paging.PagingState
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import moe.yumeyuka.yumehub.data.api.dto.FeedEventDto
import moe.yumeyuka.yumehub.data.cache.CacheTag
import moe.yumeyuka.yumehub.data.cache.DataDomain
import moe.yumeyuka.yumehub.data.repository.DashboardFeedPage
import moe.yumeyuka.yumehub.data.repository.DashboardFeedRepository
import moe.yumeyuka.yumehub.data.repository.PagingContext
import moe.yumeyuka.yumehub.data.repository.PagingRepository
import moe.yumeyuka.yumehub.data.repository.PagingSnapshot
import moe.yumeyuka.yumehub.data.repository.defaultPagingConfig
import moe.yumeyuka.yumehub.data.storage.mmkv.PagingSnapshotPage

internal fun feedPagingKey(filters: Set<FeedFilter>, sort: FeedSort): String =
    "dashboard-feed:v5:${sort.name}:${filters.toSet().map { it.name }.sorted().joinToString(",")}:size=25"

internal fun feedPager(
    api: DashboardFeedRepository,
    login: String,
    filters: Set<FeedFilter>,
    sort: FeedSort,
    repository: PagingRepository,
): Flow<PagingData<FeedEventDto>> {
    val selected = filters.toSet()
    val key = feedPagingKey(selected, sort)
    val feedTags =
        setOf(CacheTag(DataDomain.Relationships, null), CacheTag(DataDomain.Repositories, null))
    return repository.pages(login, key, defaultPagingConfig(FeedPageSize), feedTags) { context ->
        FeedPagingSource(
            api,
            login,
            sort,
            repository.snapshot(login, key, FeedEventDto.serializer(), context, feedTags),
            context,
        )
    }
}

private class FeedPagingSource(
    private val api: DashboardFeedRepository,
    private val login: String,
    private val sort: FeedSort,
    private val snapshot: PagingSnapshot<FeedEventDto>,
    private val context: PagingContext,
) : PagingSource<Int, FeedEventDto>() {
    private val loads = Mutex()
    private val seen = mutableMapOf<String, Int>()
    private val cursors = mutableMapOf<Int, String?>(1 to null)

    override suspend fun load(params: LoadParams<Int>): LoadResult<Int, FeedEventDto> =
        loads.withLock {
            loadPage(params)
        }

    private suspend fun loadPage(params: LoadParams<Int>): LoadResult<Int, FeedEventDto> {
        return try {
            val initial =
                if (params is LoadParams.Refresh) snapshot.initialPage(FeedPageSize)?.forRestore()
                else null
            val result =
                if (initial != null) {
                    if (!initial.isFresh()) {
                        // 校验首屏不能改写当前列表正用于追加的游标。
                        snapshot.revalidateInBackground(this, initial) {
                            loadFirst(force = true, cursors = mutableMapOf(1 to null))
                        }
                    }
                    initial
                } else {
                    moe.yumeyuka.yumehub.data.repository.pageRead {
                        loadNetwork(
                            params.key,
                            force = params !is LoadParams.Refresh || context.forceRefresh,
                        )
                    }
                }
            currentCoroutineContext().ensureActive()
            context.ensureCurrent()
            if (initial != null) {
                cursors.putAll(initial.pageCursors)
                cursors[initial.page] = initial.requestCursor
                initial.nextCursor?.let { cursors[initial.page + 1] = it }
            }
            val local = HashSet<String>(result.items.size)
            val items =
                result.items.filter {
                    local.add(it.id) && seen.getOrPut(it.id) { result.page } == result.page
                }
            LoadResult.Page(items, result.prevKey, result.nextKey)
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            currentCoroutineContext().ensureActive()
            snapshot.discardDenied(error)
            LoadResult.Error(error)
        }
    }

    private suspend fun loadNetwork(key: Int?, force: Boolean): PagingSnapshotPage<FeedEventDto> {
        if (key == null) {
            return loadFirst(force, cursors).also { snapshot.saveInBackground(it) }
        }
        return if (sort == FeedSort.Oldest) loadReverse(key, force, cursors)
        else loadForward(key, force, cursors)
    }

    private fun PagingSnapshotPage<FeedEventDto>.forRestore(): PagingSnapshotPage<FeedEventDto> {
        if (sort != FeedSort.Oldest || nextKey == null) return this
        // Older snapshots kept only the tail's cursor. Don't rebuild its predecessors from a
        // different server generation while the cached rows are visible.
        val complete =
            pageCursors.size == page &&
                pageCursors.containsKey(1) &&
                pageCursors[1] == null &&
                (2..page).all { !pageCursors[it].isNullOrBlank() } &&
                pageCursors[page] == requestCursor &&
                nextKey == page - 1
        return if (complete) this
        else
            copy(
                nextKey = null,
                nextCursor = null,
                boundaryInvalid = true,
                pageCursors = emptyMap(),
            )
    }

    private suspend fun loadFirst(
        force: Boolean,
        cursors: MutableMap<Int, String?>,
    ): PagingSnapshotPage<FeedEventDto> {
        if (sort != FeedSort.Oldest) return loadForward(null, force, cursors)
        val result = loadReverseTail(requestPage(1, force, cursors), force, cursors)
        return if (result.nextKey == null) result
        else result.copy(pageCursors = cursors.filterKeys { it <= result.page })
    }

    private suspend fun loadForward(
        key: Int?,
        force: Boolean,
        cursors: MutableMap<Int, String?>,
    ): PagingSnapshotPage<FeedEventDto> {
        val page = key ?: 1
        val response = requestPage(page, force, cursors)
        return response.copy(
            items = response.filtered(ascending = false),
            prevKey = if (key != null) (page - 1).takeIf { it >= 1 } else null,
        )
    }

    private suspend fun loadReverse(
        key: Int,
        force: Boolean,
        cursors: MutableMap<Int, String?>,
    ): PagingSnapshotPage<FeedEventDto> {
        var currentPage = key
        while (true) {
            val response = requestPage(currentPage, force, cursors, captureNext = false)
            val items = response.filtered(ascending = true)
            val next = (currentPage - 1).takeIf { it >= 1 }
            if (items.isNotEmpty() || next == null) {
                return response.copy(items = items, prevKey = null, nextKey = next)
            }
            currentPage = next
        }
    }

    /** 官方连接没有末页游标，沿真实 next 游标到末页后，以已记录的页边界反向追加。 */
    private suspend fun loadReverseTail(
        first: PagingSnapshotPage<FeedEventDto>,
        force: Boolean,
        cursors: MutableMap<Int, String?>,
    ): PagingSnapshotPage<FeedEventDto> {
        var response = first
        while (true) {
            val next = response.nextKey ?: break
            check(next > response.page) { "GitHub 返回了循环分页链接" }
            response = requestPage(next, force, cursors)
        }
        val oldest =
            response.copy(
                items = response.filtered(true),
                prevKey = null,
                nextKey = (response.page - 1).takeIf { it >= 1 },
            )
        val next = oldest.nextKey
        return if (oldest.items.isNotEmpty() || next == null) oldest
        else loadReverse(next, force, cursors)
    }

    private suspend fun requestPage(
        page: Int,
        force: Boolean,
        cursors: MutableMap<Int, String?>,
        captureNext: Boolean = true,
    ): PagingSnapshotPage<FeedEventDto> {
        check(cursors.containsKey(page)) { "Dashboard feed cursor was missing" }
        val after = cursors[page]
        val result =
            context.await(
                key = "official-page:$page:after:$after:size:$FeedPageSize",
                serializer = DashboardFeedPage.serializer(),
                force = force,
            ) {
                api.page(login, after)
            }
        val next = result.nextCursor
        if (next != null && captureNext) {
            check(cursors.none { (index, cursor) -> index <= page && cursor == next }) {
                "GitHub returned a repeated feed cursor"
            }
            cursors[page + 1] = next
        }
        return PagingSnapshotPage(
            items = result.items,
            prevKey = (page - 1).takeIf { it >= 1 },
            nextKey = if (next != null) page + 1 else null,
            pageSize = FeedPageSize,
            updatedAt = System.currentTimeMillis(),
            page = page,
            requestCursor = after,
            nextCursor = next,
        )
    }

    private fun PagingSnapshotPage<FeedEventDto>.filtered(ascending: Boolean): List<FeedEventDto> =
        if (ascending) items.sortedBy { it.createdAt.orEmpty() }
        else items.sortedByDescending { it.createdAt.orEmpty() }

    override fun getRefreshKey(state: PagingState<Int, FeedEventDto>): Int? = null
}

private const val FeedPageSize = 25
