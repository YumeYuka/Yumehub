package moe.yumeyuka.yumehub.data.repository

import androidx.paging.PagingSource
import androidx.paging.PagingState
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import moe.yumeyuka.yumehub.data.api.dto.RepositoryDto
import moe.yumeyuka.yumehub.data.storage.mmkv.PagingSnapshotPage

class RepositoryPagingSource(
    private val repositories: MyRepositoriesRepository,
    private val account: String,
    private val pageSize: Int,
    private val snapshot: PagingSnapshot<RepositoryDto>? = null,
    private val type: String = "all",
    private val sort: String = "updated",
    private val query: String = "",
    private val language: String? = null,
) : PagingSource<Int, RepositoryDto>() {
    private data class Order(val ids: List<String>)

    private data class Span(val start: Int, val cursors: List<String>)

    private val session = repositories.session(account)
    private val usesLocalSort = sort == "stars" || sort == "full_name"
    private var order: Order? = null
    private val loads = Mutex()
    private val boundaries = mutableMapOf<Int, String?>(1 to null)
    private val rawPositions = mutableMapOf(1 to 0)
    private val cursorOwners = mutableMapOf<String, Int>()
    private val repositoryPages = mutableMapOf<String, Int>()
    private val validation =
        snapshot?.revalidateInBackground(
            this,
            readAnchor =
                if (usesLocalSort) null
                else
                    { previous ->
                        filteredPage(previous.page, previous.requestCursor)
                    },
        ) {
            if (usesLocalSort) sortedPage(1, null) else filteredPage(1, null)
        }

    override suspend fun load(params: LoadParams<Int>): LoadResult<Int, RepositoryDto> =
        loads.withLock {
            val key = params.key?.takeUnless { it == 1 }
            val page = key ?: 1
            try {
                session.ensureCurrent()
                if (page !in 1..RepositoryPageLimit) throw GithubPageException()
                val transferred = validation?.takeHandoff(key)
                val restored =
                    if (
                        params is LoadParams.Refresh &&
                            key == null &&
                            transferred == null &&
                            !usesLocalSort &&
                            query.isBlank() &&
                            language == null
                    )
                        snapshot?.initialPage(pageSize)
                    else null
                val loaded =
                    transferred
                        ?: restored?.let { PagingValidationPage(it) }
                        ?: pageRead {
                            if (usesLocalSort) sortedPage(page, if (page == 1) null else order)
                            else {
                                if (page !in boundaries) throw GithubPageException()
                                filteredPage(page, boundaries[page])
                            }
                        }
                currentCoroutineContext().ensureActive()
                session.ensureCurrent()
                val result = loaded.page
                if (usesLocalSort) order = loaded.continuation as Order
                else recordCursors(result, loaded.continuation as Span?, transferred != null)
                val unique =
                    synchronized(repositoryPages) {
                        val local = mutableSetOf<String>()
                        result.items.filter { item ->
                            val id = item.nodeId ?: throw GithubPageException()
                            local.add(id) && repositoryPages.getOrPut(id) { page } == page
                        }
                    }
                LoadResult.Page(
                    validation?.loaded(key, loaded, unique, restored == null && transferred == null)
                        ?: unique,
                    result.prevKey,
                    result.nextKey,
                )
            } catch (cancel: CancellationException) {
                throw cancel
            } catch (error: Exception) {
                currentCoroutineContext().ensureActive()
                if (validation != null) validation.loadFailed(error)
                else snapshot?.discardDenied(error)
                LoadResult.Error(error)
            }
        }

    private suspend fun sortedPage(
        page: Int,
        existing: Order?,
    ): PagingValidationPage<RepositoryDto> {
        if (page != 1 && existing == null) throw GithubPageException()
        val index =
            existing ?: Order(repositories.sortedIds(session, account, type, sort, query, language))
        val from = (page - 1) * pageSize
        val end = minOf(from + pageSize, index.ids.size)
        if (from > end || (page > 1 && from == end)) throw GithubPageException()
        val items =
            try {
                repositories.byId(session, index.ids.subList(from, end))
            } catch (error: GithubPageException) {
                // A removed or newly inaccessible node invalidates offsets, never fill from old
                // DTOs.
                if (existing != null) order = null
                throw error
            }
        return PagingValidationPage(
            PagingSnapshotPage(
                items,
                (page - 1).takeIf { page > 1 },
                (page + 1).takeIf { end < index.ids.size },
                pageSize,
                System.currentTimeMillis(),
                page = page,
                totalCount = index.ids.size,
            ),
            index,
        )
    }

    /** Empty filtered batches consume real upstream cursors, not local page numbers. */
    private suspend fun filteredPage(
        page: Int,
        after: String?,
    ): PagingValidationPage<RepositoryDto> {
        val start = synchronized(rawPositions) { rawPositions[page] ?: throw GithubPageException() }
        val traversed = linkedSetOf<String>()
        var cursor = after
        while (true) {
            currentCoroutineContext().ensureActive()
            val batch = repositories.page(session, account, type, cursor)
            val next = batch.nextCursor
            if (
                next != null &&
                    (!traversed.add(next) ||
                        start + traversed.size >= RepositoryPageLimit ||
                        synchronized(rawPositions) {
                            cursorOwners[next]?.let { it < page } == true
                        })
            )
                throw GithubPageException()
            val matches =
                synchronized(repositoryPages) {
                    batch.items.filter { item ->
                        matchesRepository(item.fullName, item.language, query, language) &&
                            (repositoryPages[item.nodeId] ?: page) >= page
                    }
                }
            if (matches.isNotEmpty() || next == null) {
                return PagingValidationPage(
                    PagingSnapshotPage(
                        matches,
                        (page - 1).takeIf { page > 1 },
                        next?.let { page + 1 },
                        pageSize,
                        System.currentTimeMillis(),
                        page = page,
                        requestCursor = after,
                        nextCursor = next,
                    ),
                    if (query.isNotBlank() || language != null || traversed.size > 1)
                        Span(start, traversed.toList())
                    else null,
                )
            }
            cursor = next
        }
    }

    private fun recordCursors(
        result: PagingSnapshotPage<RepositoryDto>,
        span: Span?,
        transferred: Boolean,
    ) {
        val page = result.page
        val next = result.nextCursor
        if (transferred) boundaries[page] = result.requestCursor
        if (
            boundaries[page] != result.requestCursor ||
                (next == null) != (result.nextKey == null) ||
                page + 1 in boundaries && boundaries[page + 1] != next
        )
            throw GithubPageException()
        synchronized(rawPositions) {
            val start = span?.start ?: rawPositions[page] ?: (page - 1)
            rawPositions[page] = start
            val cursors = span?.cursors ?: listOfNotNull(next)
            for (value in cursors) if (cursorOwners.getOrPut(value) { page } != page)
                throw GithubPageException()
            if (next != null) {
                boundaries[page + 1] = next
                rawPositions[page + 1] = start + cursors.size
            }
        }
    }

    override fun getRefreshKey(state: PagingState<Int, RepositoryDto>): Int? =
        validation?.refreshKey()
}
