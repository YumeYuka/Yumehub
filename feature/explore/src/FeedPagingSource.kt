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
import moe.yumeyuka.yumehub.data.cache.CacheRetention
import moe.yumeyuka.yumehub.data.cache.CacheTag
import moe.yumeyuka.yumehub.data.cache.DataDomain
import moe.yumeyuka.yumehub.data.repository.DashboardFeedPage
import moe.yumeyuka.yumehub.data.repository.DashboardFeedRepository
import moe.yumeyuka.yumehub.data.repository.PagingContext
import moe.yumeyuka.yumehub.data.repository.PagingRepository
import moe.yumeyuka.yumehub.data.repository.PagingSnapshot
import moe.yumeyuka.yumehub.data.repository.PagingValidationPage
import moe.yumeyuka.yumehub.data.repository.defaultPagingConfig
import moe.yumeyuka.yumehub.data.repository.pageRead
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
    val retention =
        if (sort == FeedSort.Newest && selected == DefaultFeedFilters) CacheRetention.Snapshot
        else CacheRetention.InFlight
    return repository.pages(login, key, defaultPagingConfig(FeedPageSize), feedTags, retention) {
        context ->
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
    private val validation =
        checkNotNull(
            snapshot.revalidateInBackground(
                this,
                readAnchor =
                    if (sort == FeedSort.Oldest) null
                    else
                        { previous ->
                            PagingValidationPage(
                                loadForward(
                                    previous.page,
                                    force = true,
                                    cursors = mutableMapOf(previous.page to previous.requestCursor),
                                ),
                            )
                        },
            ) {
                PagingValidationPage(loadFirst(force = true, cursors = mutableMapOf(1 to null)))
            },
        )

    override suspend fun load(params: LoadParams<Int>): LoadResult<Int, FeedEventDto> =
        loads.withLock {
            loadPage(params)
        }

    private suspend fun loadPage(params: LoadParams<Int>): LoadResult<Int, FeedEventDto> {
        return try {
            val key = params.key?.takeUnless { it == 1 && sort != FeedSort.Oldest }
            val transferred = validation.takeHandoff(key)
            val initial =
                if (params is LoadParams.Refresh && key == null && transferred == null)
                    snapshot.initialPage(FeedPageSize)
                else null
            val result =
                transferred?.page
                    ?: initial
                    ?: pageRead {
                        loadNetwork(key, force = true)
                    }
            currentCoroutineContext().ensureActive()
            context.ensureCurrent()
            if (initial != null || transferred != null) {
                cursors.putAll(result.pageCursors)
                cursors[result.page] = result.requestCursor
                result.nextCursor?.let { cursors[result.page + 1] = it }
            }
            val local = HashSet<String>(result.items.size)
            val items =
                result.items.filter {
                    local.add(it.id) && seen.getOrPut(it.id) { result.page } == result.page
                }
            LoadResult.Page(
                validation.loaded(
                    key,
                    transferred ?: PagingValidationPage(result),
                    items,
                    checked = initial == null && transferred == null,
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

    private suspend fun loadNetwork(key: Int?, force: Boolean): PagingSnapshotPage<FeedEventDto> {
        if (key == null) {
            return loadFirst(force, cursors)
        }
        return if (sort == FeedSort.Oldest) loadReverse(key, force, cursors)
        else loadForward(key, force, cursors)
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
        check(page + 1 !in cursors || cursors[page + 1] == next) {
            "GitHub changed a feed page boundary"
        }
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

    override fun getRefreshKey(state: PagingState<Int, FeedEventDto>): Int? =
        validation.refreshKey()
}

private const val FeedPageSize = 25
// 与探索设置的默认活动组一致；任意其他组合只保留在途读取。
private val DefaultFeedFilters =
    setOf(
        FeedFilter.Announcements,
        FeedFilter.Releases,
        FeedFilter.Stars,
        FeedFilter.Repositories,
        FeedFilter.Follows,
    )
