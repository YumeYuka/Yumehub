package moe.yumeyuka.yumehub.data.repository

import androidx.paging.PagingSource
import java.lang.ref.Reference
import java.lang.ref.WeakReference
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import kotlinx.serialization.KSerializer
import moe.yumeyuka.yumehub.data.cache.CacheRetention
import moe.yumeyuka.yumehub.data.cache.CacheTag
import moe.yumeyuka.yumehub.data.cache.CachedDataRepository
import moe.yumeyuka.yumehub.data.cache.GithubMetrics
import moe.yumeyuka.yumehub.data.cache.diskValue
import moe.yumeyuka.yumehub.data.storage.mmkv.PagingSnapshotPage
import moe.yumeyuka.yumehub.data.storage.mmkv.PagingSnapshotStore

/**
 * 分页列表的首屏快照配置。
 *
 * [account] 用于把缓存隔离到当前账号；[key] 区分同一账号下的筛选或仓库；[serializer] 描述原始 DTO，界面模型不进缓存。
 */
class PagingSnapshot<T : Any>(
    val store: PagingSnapshotStore,
    val account: String,
    val key: String,
    val serializer: KSerializer<T>,
    internal val context: PagingContext? = null,
    val tags: Set<CacheTag> = emptySet(),
) {
    private data class Binding(
        val session: String,
        val key: String,
        val revision: Long,
        val tags: List<String>,
    )

    private var binding: Binding? = null

    internal suspend fun prepare(pageSize: Int) {
        val bound = context ?: return
        if (bound.retention == CacheRetention.InFlight || binding != null) return
        bound.ensureCurrent()
        val id = bound.sessionId()
        val labels = (bound.snapshotTags + tags).map { it.diskValue() }.distinct().sorted()
        val revision = currentRevision(bound.cache, labels) ?: return
        bound.commit {
            binding =
                Binding(
                    id,
                    PagingSnapshotStore.key(id, key, pageSize, serializer),
                    revision,
                    labels,
                )
        }
    }

    suspend fun initialPage(pageSize: Int): PagingSnapshotPage<T>? {
        val bound = context ?: return null
        prepare(pageSize)
        val saved = binding ?: return null
        val state = bound.state
        val sequence = state.sequence
        val trimVersion = bound.cache.locked { bound.cache.trimVersion }
        state
            .frame<T>(saved.revision)
            ?.takeIf {
                it.pageSize == pageSize && it.isFirstPage()
            }
            ?.let { page ->
                val current = currentRevision(bound.cache, saved.tags)
                return bound.commit {
                    if (sequence != state.sequence || current != saved.revision) return@commit null
                    if (bound.cache.trimVersion == trimVersion) {
                        state
                            .frameSize(page)
                            .takeIf { it > 0 }
                            ?.let { bound.cache.rememberFrame(saved.key, page, it) }
                    }
                    page
                }
            }
        if (
            bound.retention != CacheRetention.Snapshot ||
                !state.canRestore(saved.revision) ||
                !bound.persistenceEnabled()
        )
            return null
        val loaded =
            try {
                withContext(Dispatchers.IO) {
                    store
                        .load(saved.session, saved.key, serializer, saved.revision, saved.tags) {
                            bound.persistenceEnabled() &&
                                state.sequence == sequence &&
                                !state.denied
                        }
                        ?.takeIf {
                            bound.cache.invalidationStore.revision(account, saved.tags) ==
                                saved.revision
                        }
                }
            } catch (error: CancellationException) {
                throw error
            } catch (_: Exception) {
                null
            } ?: return null
        if (loaded.page.pageSize != pageSize || !loaded.page.isFirstPage()) return null
        return bound.commit {
            if (state.sequence != sequence || state.denied || !bound.persistenceEnabled()) {
                return@commit null
            }
            state.checkedAt = null
            val accepted = state.remember(loaded.page, saved.revision, loaded.bytes.toLong())
            state.markStored(loaded.page, saved.revision, accepted)
            if (bound.cache.trimVersion == trimVersion) {
                bound.cache.rememberFrame(saved.key, loaded.page, loaded.bytes.toLong())
            }
            loaded.page
        }
    }

    private suspend fun currentRevision(
        cache: CachedDataRepository,
        diskTags: List<String>,
    ): Long? =
        try {
            cache.invalidationStore.revision(account, diskTags)
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            // 没有可靠的失效版本时，正常读仍可继续，但不给快照准入。
            null
        }

    /** 首屏已可显示时，磁盘快照在同一分页代际后台写入。 */
    fun saveInBackground(page: PagingSnapshotPage<T>) {
        val bound = context ?: return
        val saved = binding ?: return
        if (!page.isFirstPage()) return
        val write =
            bound.commit {
                val sequence = bound.state.remember(page, saved.revision)
                if (bound.retention == CacheRetention.Memory) {
                    val bytes = bound.state.frameSize(page)
                    if (bytes > 0) {
                        bound.cache.rememberFrame(saved.key, page, bytes)
                        return@commit null
                    }
                }
                PageWrite(
                    WeakReference(store),
                    WeakReference(bound.cache),
                    WeakReference(bound.state),
                    WeakReference(page),
                    serializer,
                    account,
                    bound.sessionGeneration,
                    saved,
                    sequence,
                    page.updatedAt,
                    bound.cache.wallMillis(),
                    bound.cache.trimVersion,
                    bound.retention,
                )
            } ?: return
        bound.cache.writeQueue.snapshot(saved.key, write::prepare)
    }

    /** Registers a reusable independent loader, even when the first page is already fresh. */
    fun revalidateInBackground(
        source: PagingSource<*, *>,
        readAnchor: (suspend (PagingSnapshotPage<T>) -> PagingValidationPage<T>)? = null,
        refresh: suspend () -> PagingValidationPage<T>,
    ): PagingRevalidator<T>? = context?.let {
        PagingRevalidator(it, source, this, readAnchor, refresh)
    }

    suspend fun discardDenied(error: Throwable) {
        if (!error.invalidatesCachedContent()) return
        currentCoroutineContext().ensureActive()
        prepareDenial()?.invoke()
    }

    internal fun prepareDenial(): (suspend () -> Unit)? {
        val bound = context ?: return null
        val state = bound.state
        val saved = binding
        bound.commit {
            state.forget()
            if (saved != null) bound.cache.forgetFrame(saved.key)
        }
        if (saved == null || bound.retention != CacheRetention.Snapshot) return null
        val cacheRef = WeakReference(bound.cache)
        val generation = bound.sessionGeneration
        val login = account
        return {
            // 即使当前页面已离开，也必须处理已经确认的权限拒绝。
            try {
                withContext(NonCancellable) {
                    val cache = cacheRef.get() ?: return@withContext
                    cache.discardSnapshot(login, saved.session, saved.key, saved.tags) {
                        cacheRef.get()?.let { it.locked { it.isCurrent(login, generation) } } ==
                            true
                    }
                }
            } finally {
                // 持久屏障返回前，弱索引不能丢失内存中的失权标记。
                Reference.reachabilityFence(state)
            }
        }
    }

    // 排队期间只持有版本和弱引用；编码结果最多包含一页正文，而非 Pager 或游标链。
    private class PageWrite<T : Any>(
        private val storeRef: WeakReference<PagingSnapshotStore>,
        private val cacheRef: WeakReference<CachedDataRepository>,
        private val stateRef: WeakReference<PagingKeyState>,
        private val pageRef: WeakReference<PagingSnapshotPage<T>>,
        private val serializer: KSerializer<T>,
        private val account: String,
        private val generation: Long,
        private val saved: Binding,
        private val sequence: Long,
        private val updatedAt: Long,
        private val checkedAt: Long,
        private val trimVersion: Long,
        private val retention: CacheRetention,
    ) {
        suspend fun prepare(): (suspend () -> Unit)? {
            val cache = cacheRef.get() ?: return null
            val state = stateRef.get() ?: return null
            val page = pageRef.get() ?: return null
            val store = storeRef.get() ?: return null
            if (!valid(cache, state)) return null
            val touch = retention == CacheRetention.Snapshot && state.isStored(page, saved.revision)
            val payload = if (touch) null else store.encode(serializer, page)
            return { commit(payload, touch) }
        }

        private fun valid(cache: CachedDataRepository, state: PagingKeyState): Boolean =
            cache.locked {
                state.sequence == sequence && !state.denied && cache.isCurrent(account, generation)
            }

        private suspend fun commit(payload: ByteArray?, touch: Boolean) {
            val cache = cacheRef.get() ?: return
            val store = storeRef.get() ?: return
            val state = stateRef.get() ?: return
            if (
                !valid(cache, state) ||
                    cache.invalidationStore.revision(account, saved.tags) != saved.revision
            )
                return
            if (payload != null)
                cache.locked {
                    if (
                        valid(cache, state) &&
                            cache.trimVersion == trimVersion &&
                            state.entry?.get()?.isReusable == true
                    ) {
                        pageRef.get()?.let { page ->
                            val bytes = payload.size.toLong()
                            state.measure(page, sequence, bytes)
                            cache.rememberFrame(saved.key, page, bytes)
                        }
                    }
                }
            if (
                retention != CacheRetention.Snapshot ||
                    !cache.persistenceEnabled(account, generation)
            )
                return
            val valid = { valid(cache, state) && cache.persistenceEnabled(account, generation) }
            val written =
                when {
                    touch ->
                        store.disk.touch(
                            saved.session,
                            saved.key,
                            checkedAt,
                            saved.revision,
                            null,
                            valid,
                        )
                    payload != null ->
                        store.disk.save(
                            saved.session,
                            saved.key,
                            "page",
                            payload,
                            updatedAt,
                            checkedAt,
                            saved.revision,
                            null,
                            saved.tags,
                            valid,
                        )
                    else -> {
                        GithubMetrics.rejected()
                        false
                    }
                }
            if (written) pageRef.get()?.let { state.markStored(it, saved.revision, sequence) }
            else if (valid())
                cache.discardSnapshotNow(account, saved.session, saved.key, saved.tags, valid)
        }
    }
}

/** 只保存正向的首屏和它自己的下一页边界，不保存反向遍历的游标链。 */
private fun PagingSnapshotPage<*>.isFirstPage(): Boolean =
    page == 1 &&
        prevKey == null &&
        requestCursor == null &&
        pageCursors.isEmpty() &&
        (if (nextCursor == null) nextKey == null else nextKey == 2 && nextCursor.isNotBlank())

/** A confirmed page and, for expensive queries, its source-local continuation. */
data class PagingValidationPage<T : Any>(
    val page: PagingSnapshotPage<T>,
    val continuation: Any? = null,
    internal val checkedAt: Long? = null,
) {
    internal fun withPredecessor(key: Int?) = copy(page = page.copy(prevKey = key))
}

/**
 * Connects a source to its entry. Validation loaders must not mutate the source's active cursor
 * chain. A checked replacement and its remaining cursor boundary are consumed by the next source.
 */
@Suppress("UNCHECKED_CAST")
class PagingRevalidator<T : Any>
internal constructor(
    private val context: PagingContext,
    private val source: PagingSource<*, *>,
    private val snapshot: PagingSnapshot<T>? = null,
    readAnchor: (suspend (PagingSnapshotPage<T>) -> PagingValidationPage<T>)? = null,
    readFirst: suspend () -> PagingValidationPage<T>,
) {
    init {
        val readDeep: (suspend (PagingSnapshotPage<*>) -> PagingValidationPage<*>)? =
            if (readAnchor == null) null else { page -> readAnchor(page as PagingSnapshotPage<T>) }
        context.registerValidation(
            source,
            readFirst,
            readDeep,
            save = { snapshot?.saveInBackground(it as PagingSnapshotPage<T>) },
            discardDenied = {
                if (snapshot != null) snapshot.prepareDenial()
                else {
                    context.state.forget()
                    null
                }
            },
        )
    }

    fun refreshKey(): Int? = context.handoffKey()

    suspend fun takeHandoff(key: Int?): PagingValidationPage<T>? {
        val page = context.takeHandoff(key) as? PagingValidationPage<T> ?: return null
        snapshot?.prepare(page.page.pageSize)
        return page
    }

    suspend fun loadFailed(error: Throwable) = context.loadFailed(source, error)

    fun <V : Any> loaded(
        key: Int?,
        frame: PagingValidationPage<T>,
        items: List<V>,
        checked: Boolean,
        publish: (() -> Unit)? = null,
    ): List<V> {
        val presented = PresentedPage(key, frame, items, frame.page.nextKey)
        context.loaded(source, presented, checked, publish)
        return presented
    }
}

// Paging owns the presented list. Keep only a weak index into it so dropped pages can be reclaimed.
internal class PresentedPage<T : Any>(
    val key: Int?,
    val frame: PagingValidationPage<*>,
    val items: List<T>,
    val nextKey: Int?,
) : AbstractList<T>() {
    var checkedAt: Long? = null

    override val size
        get() = items.size

    override fun get(index: Int): T = items[index]
}

internal fun PagingSnapshotPage<*>.changedTo(other: PagingSnapshotPage<*>): Boolean =
    items != other.items ||
        nextKey != other.nextKey ||
        pageSize != other.pageSize ||
        page != other.page ||
        totalCount != other.totalCount ||
        requestCursor != other.requestCursor ||
        nextCursor != other.nextCursor ||
        pageCursors != other.pageCursors
