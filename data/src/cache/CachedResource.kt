package moe.yumeyuka.yumehub.data.cache

import java.lang.ref.Reference
import java.lang.ref.WeakReference
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalForInheritanceCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.asContextElement
import kotlinx.coroutines.async
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.FlowCollector
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.withContext
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.KSerializer
import kotlinx.serialization.json.decodeFromStream
import moe.yumeyuka.yumehub.data.network.GithubFailure
import moe.yumeyuka.yumehub.data.network.automaticRead
import moe.yumeyuka.yumehub.data.network.githubFailure
import moe.yumeyuka.yumehub.data.storage.mmkv.SnapshotStore

/** 远端查询的一次结果。GraphQL 返回正文；REST 携带 ETag，未变时返回 [NotModified]。 */
sealed interface RemoteFetch<out T> {
    /** 服务端返回完整正文；[validator] 为其 ETag，没有时为 null。 */
    data class Fresh<out T>(
        val value: T,
        val validator: String? = null,
        val onCommit: (() -> Unit)? = null,
    ) : RemoteFetch<T>

    /** 服务端以 304 确认 ETag 未变，本地正文即当前内容。 */
    data object NotModified : RemoteFetch<Nothing>
}

/** 不持有页面 scope；请求归仓库所有，调用方取消 await 不会取消共享请求。 例外：经 [observe] 加入的请求会随最后一个观察者离开而取消，前提是没有其他调用方加入。 */
class CachedResource<T : Any>
internal constructor(
    private val repository: CachedDataRepository,
    private val account: String,
    private val key: String,
    internal val serializer: KSerializer<T>,
    internal var maxAgeMillis: Long,
    internal val generation: Long,
    tags: Set<CacheTag>,
    internal val retention: CacheRetention,
    private val snapshotValue: ((T) -> T?)?,
) {
    internal var tags: Set<CacheTag> = tags
    private val mutableState = MutableStateFlow(CachedDataState<T>())
    // 单独持有 flow 的 UI 也必须保活同一资源，不能在 LRU 淘汰后出现第二个状态源。
    val state: StateFlow<CachedDataState<T>> = ResourceStateFlow(this, mutableState)
    val cached: T?
        get() = state.value.data

    private var request: Deferred<T>? = null
    // 在途请求是否只由观察者发起；只有这种请求会随最后一个观察者离开而取消。
    private var requestObserved = false
    private var observers = 0
    private var forceRequested = false
    private var automaticRequest = false
    private var revision = 0L
    private var writeSequence = 0L
    private var bodyVersion = 0L
    private var diskBodyVersion = -1L
    private var diskRevision = -1L
    private var measuredBody = -1L
    private var measuredBytes = 0L
    private var bodyUpdatedAt = 0L
    private var hydrated = false
    private val cooldown = ReadCooldown()
    private var checkedElapsed: Long? = null
    private var accepted: ((T, T) -> Unit)? = null
    // Only the wall-clock value is persisted; it never establishes freshness after restart.
    private var checkedAt = 0L
    // 与当前正文对应的服务端 ETag。本地 update 写入的正文不是服务端表示，因此清空。
    private var validator: String? = null

    internal fun onAccepted(callback: (previous: T, current: T) -> Unit): CachedResource<T> =
        apply {
            repository.locked { accepted = callback }
        }

    internal fun fresh(): T? = repository.locked { freshValue(false) }

    fun refreshConfirmed(force: Boolean = false, loader: suspend () -> RemoteFetch.Fresh<T>): Job =
        start(force, observed = false) { loader() }

    internal suspend fun awaitConfirmed(
        force: Boolean = false,
        loader: suspend () -> RemoteFetch.Fresh<T>,
    ): T = start(force, observed = false) { loader() }.await()

    fun refresh(force: Boolean = false, loader: suspend () -> T): Job =
        start(force, observed = false) { RemoteFetch.Fresh(loader()) }

    suspend fun await(force: Boolean = false, loader: suspend () -> T): T =
        start(force, observed = false) { RemoteFetch.Fresh(loader()) }.await()

    /** A paging read can share the request, but does not keep it alive after leaving. */
    internal suspend fun awaitWhileNeeded(force: Boolean, loader: suspend () -> T): T {
        repository.locked { observers++ }
        try {
            return start(force, observed = true) { RemoteFetch.Fresh(loader()) }.await()
        } finally {
            repository.locked {
                observers--
                if (observers == 0 && requestObserved) cancelRequest()
            }
        }
    }

    /**
     * 绑定收集者生命周期的查询：收集开始即走缓存优先，只有数据变化才发出新状态。 最后一个收集者离开时，若在途请求只由观察者发起则取消它，关闭页面后不再等待网络；
     * 已被仓库或其他调用方加入的请求继续完成并写入缓存。
     */
    fun observe(
        fetch: suspend (validator: String?) -> RemoteFetch<T>,
    ): Flow<CachedDataState<T>> = flow {
        repository.locked { observers++ }
        try {
            // 新鲜缓存重复订阅不发网络；过期、无缓存或被失效的资源才校验。
            start(force = false, observed = true, fetch = fetch)
            emitAll(state)
        } finally {
            repository.locked {
                observers--
                if (observers == 0 && requestObserved) cancelRequest()
            }
        }
    }

    /** 只恢复当前会话的本地快照，不发请求，也不发布加载占位状态。 */
    suspend fun restore(): T? =
        withContext(Dispatchers.IO) {
            val version = repository.locked {
                if (!isCurrent()) throw expiredSession()
                revision
            }
            val session = repository.sessionId(account, generation)
            hydrate(session, version)
            repository.locked {
                checkCurrent(version)
                mutableState.value.data
            }
        }

    fun update(value: T) {
        repository.locked {
            if (!isCurrent()) return@locked
            revision++
            cancelRequest()
            hydrated = true
            cooldown.reset()
            if (value != mutableState.value.data) {
                bodyUpdatedAt = repository.wallMillis().coerceAtLeast(1L)
                bodyVersion++
            }
            // 本地写入的正文不是服务端返回的表示，旧 ETag 不能再用于条件请求。
            validator = null
            mutableState.value =
                CachedDataState(
                    data = value,
                    updatedAt = bodyUpdatedAt,
                    invalidated = mutableState.value.invalidated,
                )
            val version = revision
            persistInBackground(version)
        }
    }

    /** 保留当前内容，同时使正在执行的旧请求失效，下一次 refresh/await/observe 必须重新校验。 */
    fun invalidate() {
        repository.locked {
            if (!isCurrent()) return@locked
            revision++
            cancelRequest()
            cooldown.reset()
            checkedElapsed = null
            checkedAt = 0L
            mutableState.value =
                mutableState.value.copy(loading = false, error = null, invalidated = true)
            // 不能把失效前的正文按新的持久版本重写；只有后续确认读取才能跨过屏障。
            diskRevision = -1L
        }
    }

    private fun start(
        force: Boolean,
        observed: Boolean,
        fetch: suspend (String?) -> RemoteFetch<T>,
    ): Deferred<T> = repository.locked {
        if (!isCurrent()) {
            return@locked CompletableDeferred<T>().also { it.cancel(expiredSession()) }
        }
        request
            ?.takeIf { !it.isCompleted }
            ?.let {
                GithubMetrics.merged()
                // hydration 尚未完成时也能升级为强刷；非观察者加入后，离开的观察者不再取消它。
                if (force) {
                    forceRequested = true
                    if (automaticRead.get() != true) automaticRequest = false
                }
                if (!observed) requestObserved = false
                return@locked it
            }
        val previousError = mutableState.value.error
        if (
            !force &&
                previousError != null &&
                (!cooldown.ready(repository.elapsedMillis()) ||
                    previousError.githubFailure() == GithubFailure.Invalid)
        ) {
            return@locked CompletableDeferred<T>().also { it.completeExceptionally(previousError) }
        }
        val needsReload = force || mutableState.value.error != null
        freshValue(needsReload)?.let {
            return@locked CompletableDeferred(it)
        }
        val version = revision
        forceRequested = needsReload
        automaticRequest = !force || automaticRead.get() == true
        requestObserved = observed
        val next = repository.scope.async(start = CoroutineStart.LAZY) { load(version, fetch) }
        setRequest(next)
        mutableState.value = mutableState.value.copy(error = null)
        next.invokeOnCompletion {
            repository.locked {
                if (request === next) {
                    setRequest(null)
                    requestObserved = false
                    mutableState.value = mutableState.value.copy(loading = false)
                }
            }
        }
        next.start()
        next
    }

    private suspend fun load(version: Long, fetch: suspend (String?) -> RemoteFetch<T>): T {
        try {
            val session = repository.sessionId(account, generation)
            hydrate(session, version)
            val fresh = repository.locked {
                checkCurrent(version)
                freshValue(forceRequested)?.also {
                    // hydration 命中缓存后这次读取已结束，稍后到达的强刷应创建真正的网络请求。
                    setRequest(null)
                    mutableState.value = mutableState.value.copy(loading = false)
                }
            }
            if (fresh != null) return fresh
            val barrier = snapshotRevision(version)
            val (etag, automatic) =
                repository.locked {
                    checkCurrent(version)
                    // 只有无数据时才显示首屏 loading；已有数据继续作为内容显示。
                    mutableState.value =
                        mutableState.value.copy(
                            loading = mutableState.value.data == null,
                            error = null,
                        )
                    // ETag 只对应已持久化的同一份正文；没有正文时不发条件请求。
                    validator.takeIf { mutableState.value.data != null } to automaticRequest
                }
            return when (
                val fetched =
                    withContext(automaticRead.asContextElement(automatic)) {
                        moe.yumeyuka.yumehub.data.repository.pageRead { fetch(etag) }
                    }
            ) {
                is RemoteFetch.Fresh -> {
                    currentCoroutineContext().ensureActive()
                    accept(version, fetched, barrier)
                }
                RemoteFetch.NotModified -> {
                    currentCoroutineContext().ensureActive()
                    checkNotNull(etag) { "Unexpected 304 without a matching validator" }
                    confirm(version, barrier)
                }
            }
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            val sequence = repository.locked {
                if (!isCurrent(version)) return@locked null
                val failure = error.githubFailure()
                if (failure == GithubFailure.Transient) cooldown.failed(repository.elapsedMillis())
                if (failure == GithubFailure.Denied) {
                    checkedElapsed = null
                    validator = null
                    checkedAt = 0L
                    bodyUpdatedAt = 0L
                    diskBodyVersion = -1L
                    bodyVersion++
                    repository.recordRecentSize(account, key, this, 0L)
                    mutableState.value = CachedDataState(error = error)
                    ++writeSequence
                } else {
                    mutableState.value = mutableState.value.copy(loading = false, error = error)
                    null
                }
            }
            if (sequence != null && retention == CacheRetention.Snapshot) {
                withContext(NonCancellable) {
                    if (isCurrent(version)) {
                        val session = repository.sessionId(account, generation)
                        val labels = labels()
                        repository.discardSnapshot(account, session, diskKey(session), labels) {
                            mayPersist(version, sequence)
                        }
                    }
                }
            }
            throw error
        }
    }

    // 调用方不持有锁；正文未变时只推进新鲜度与 ETag，不发布状态，页面不因相同数据重组。
    private fun accept(version: Long, fetched: RemoteFetch.Fresh<T>, barrier: Long): T {
        val value = fetched.value
        val unchanged = mutableState.value.data == value
        return repository.locked {
            checkCurrent(version)
            val now = repository.wallMillis().coerceAtLeast(1L)
            val current = mutableState.value
            checkedElapsed = repository.elapsedMillis()
            cooldown.reset()
            checkedAt = now
            validator = fetched.validator
            if (!unchanged) {
                bodyVersion++
                bodyUpdatedAt = now
            }
            val committed = if (unchanged) checkNotNull(current.data) else value
            if (!unchanged || current.invalidated || current.error != null) {
                mutableState.value =
                    current.copy(
                        data = committed,
                        updatedAt = bodyUpdatedAt,
                        error = null,
                        invalidated = false,
                    )
            }
            diskRevision = barrier
            persistInBackground(version)
            fetched.onCommit?.invoke()
            if (!unchanged && current.data != null && isCurrent(version))
                accepted?.invoke(current.data, committed)
            committed
        }
    }

    // 304 只表示服务端表示未变；正文沿用当前内容，失效标记随之清除。
    private fun confirm(version: Long, barrier: Long): T = repository.locked {
        checkCurrent(version)
        val current = mutableState.value
        val value = checkNotNull(current.data) { "A validator is only sent with cached data" }
        checkedElapsed = repository.elapsedMillis()
        cooldown.reset()
        checkedAt = repository.wallMillis().coerceAtLeast(1L)
        if (current.invalidated) mutableState.value = current.copy(invalidated = false)
        diskRevision = barrier
        persistInBackground(version)
        value
    }

    private fun labels() = repository.locked {
        tags.ifEmpty { setOf(CacheTag(DataDomain.Content, key)) }.map { it.diskValue() }
    }

    private suspend fun snapshotRevision(version: Long): Long {
        if (
            retention != CacheRetention.Snapshot ||
                !repository.persistenceEnabled(account, generation)
        )
            return -1L
        val barrier = ignoreStorageFailure {
            repository.invalidationStore.revision(account, labels())
        }
        checkCurrent(version)
        return barrier ?: -1L
    }

    @OptIn(ExperimentalSerializationApi::class)
    private suspend fun hydrate(session: String, version: Long) {
        if (repository.locked { hydrated }) return
        val response =
            if (
                retention == CacheRetention.Snapshot &&
                    repository.persistenceEnabled(account, generation)
            ) {
                ignoreStorageFailure {
                    repository.store
                        .load(session, diskKey(session)) {
                            isCurrent(version) && repository.persistenceEnabled(account, generation)
                        }
                        ?.takeIf {
                            it.tags.toSet() == labels().toSet() &&
                                it.revision == snapshotRevision(version)
                        }
                }
            } else null
        val restored = response?.let {
            ignoreStorageFailure {
                repository.json.decodeFromStream(serializer, it.payload.inputStream())
            }
        }
        repository.locked {
            checkCurrent(version)
            if (hydrated) return@locked
            hydrated = true
            if (
                response == null ||
                    restored == null ||
                    !repository.persistenceEnabled(account, generation)
            )
                return@locked
            bodyUpdatedAt = response.updatedAt
            diskBodyVersion = bodyVersion
            diskRevision = response.revision
            checkedAt = response.checkedAt
            validator = response.etag
            mutableState.value = mutableState.value.copy(data = restored, updatedAt = bodyUpdatedAt)
            rememberSize(response.payload.size.toLong())
        }
    }

    private fun rememberSize(bytes: Long) {
        // 投影只包含默认首窗，不能以首窗长度计费却持有整个已加载通知列表。
        if (snapshotValue != null) return
        measuredBody = bodyVersion
        measuredBytes = bytes
        repository.recordRecentSize(account, key, this, bytes)
    }

    // 持锁时只入队弱引用和代次。取出后才捕获正文，最多两个编码任务持有副本。
    private fun persistInBackground(version: Long) {
        if (retention == CacheRetention.InFlight) return
        if (measuredBody == bodyVersion) {
            repository.recordRecentSize(account, key, this, measuredBytes)
            if (retention == CacheRetention.Memory) return
        } else if (measuredBytes > 0) {
            repository.recordRecentSize(account, key, this, 0L)
        }
        val sequence = ++writeSequence
        val trim = repository.trimVersion
        val owner = WeakReference(this)
        repository.writeQueue.snapshot("resource:$account:$key") {
            owner.get()?.encode(version, sequence, trim)
        }
    }

    private class Frame<T>(
        val value: T,
        val body: Long,
        val indexed: Boolean,
        val updated: Long,
        val checked: Long,
        val revision: Long,
        val etag: String?,
    )

    private suspend fun encode(version: Long, sequence: Long, trim: Long): (suspend () -> Unit)? {
        val frame =
            repository.locked {
                if (!mayPersist(version, sequence)) return@locked null
                mutableState.value.data?.let {
                    Frame(
                        it,
                        bodyVersion,
                        diskBodyVersion == bodyVersion,
                        bodyUpdatedAt,
                        checkedAt,
                        diskRevision,
                        validator,
                    )
                }
            } ?: return null
        val persistent =
            retention == CacheRetention.Snapshot &&
                frame.revision >= 0 &&
                repository.persistenceEnabled(account, generation)
        val valid = {
            mayPersist(version, sequence) && repository.persistenceEnabled(account, generation)
        }
        val disk = repository.store
        val labels = if (persistent) labels() else emptyList()
        val session = if (persistent) repository.sessionId(account, generation) else null
        val identity = session?.let(::diskKey)
        if (frame.indexed && session != null && identity != null) {
            return suspend {
                if (
                    valid() &&
                        repository.invalidationStore.revision(account, labels) == frame.revision &&
                        !disk.touch(
                            session,
                            identity,
                            frame.checked,
                            frame.revision,
                            frame.etag,
                            valid,
                        )
                ) {
                    repository.locked {
                        if (valid()) {
                            diskBodyVersion = -1L
                            persistInBackground(version)
                        }
                    }
                }
            }
        }
        if (session == null) {
            if (snapshotValue != null) return null
            val size = repository.measure(serializer, frame.value)
            repository.locked {
                if (mayPersist(version, sequence) && repository.trimVersion == trim)
                    rememberSize(size)
            }
            return null
        }
        val projection = snapshotValue
        val value = if (projection == null) frame.value else projection(frame.value) ?: return null
        val bytes = ignoreStorageFailure { disk.encode(serializer, value) }
        repository.locked {
            if (mayPersist(version, sequence) && repository.trimVersion == trim)
                rememberSize(bytes?.size?.toLong() ?: 0L)
        }
        if (identity == null || !valid()) return null
        return suspend {
            if (
                valid() && repository.invalidationStore.revision(account, labels) == frame.revision
            ) {
                val saved =
                    bytes != null &&
                        disk.save(
                            session,
                            identity,
                            "resource",
                            bytes,
                            frame.updated,
                            frame.checked,
                            frame.revision,
                            frame.etag,
                            labels,
                            valid,
                        )
                if (saved) {
                    repository.locked { if (valid()) diskBodyVersion = frame.body }
                } else {
                    if (bytes == null) GithubMetrics.rejected()
                    repository.discardSnapshotNow(account, session, identity, labels, valid)
                }
            }
        }
    }

    private fun mayPersist(version: Long, sequence: Long): Boolean = repository.locked {
        isCurrent() && revision == version && writeSequence == sequence
    }

    internal fun matches(invalidations: Set<CacheTag>): Boolean = tags.any { tag ->
        invalidations.any { it.covers(tag) }
    }

    internal fun mergeTags(next: Set<CacheTag>) {
        if (next.isNotEmpty()) tags = tags + next
    }

    private fun diskKey(session: String): String =
        SnapshotStore.key(session, "resource", "1", account, key, serializer.descriptor.toString())

    // 调用方持有仓库锁；fresh 命中不改变 loading/error，也不产生状态通知。
    private fun freshValue(force: Boolean): T? {
        val elapsed = checkedElapsed ?: return null
        val age = repository.elapsedMillis() - elapsed
        return mutableState.value.data?.takeIf {
            hydrated &&
                !force &&
                !mutableState.value.invalidated &&
                mutableState.value.error == null &&
                age in 0 until maxAgeMillis
        }
    }

    // 调用方持有仓库锁；刷新指示器与请求引用同步变化，取消或完成后不会残留。
    private fun setRequest(next: Deferred<T>?) {
        request = next
        mutableState.value = mutableState.value.copy(refreshing = next != null)
    }

    private fun isCurrent(): Boolean = repository.isCurrent(account, generation)

    private fun isCurrent(version: Long): Boolean = repository.locked {
        isCurrent() && revision == version
    }

    private fun checkCurrent(version: Long) {
        if (!isCurrent(version)) throw expiredSession()
    }

    private fun cancelRequest() {
        val previous = request ?: return
        setRequest(null)
        requestObserved = false
        // 完成回调看到 request 已清空会跳过，这里同步清除 loading，避免占位残留。
        mutableState.value = mutableState.value.copy(loading = false)
        previous.cancel()
    }

    internal fun clearSession() {
        revision++
        cancelRequest()
        hydrated = true
        checkedElapsed = null
        accepted = null
        checkedAt = 0L
        validator = null
        mutableState.value = CachedDataState()
    }

    private suspend fun <R> ignoreStorageFailure(block: suspend () -> R): R? =
        try {
            block()
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            null
        }

    @OptIn(ExperimentalForInheritanceCoroutinesApi::class)
    private class ResourceStateFlow<T : Any>(
        private val owner: CachedResource<T>,
        private val delegate: StateFlow<CachedDataState<T>>,
    ) : StateFlow<CachedDataState<T>> by delegate {
        override suspend fun collect(collector: FlowCollector<CachedDataState<T>>): Nothing =
            try {
                delegate.collect(collector)
            } finally {
                Reference.reachabilityFence(owner)
            }
    }
}
