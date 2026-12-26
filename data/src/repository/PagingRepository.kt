package moe.yumeyuka.yumehub.data.repository

import androidx.paging.Pager
import androidx.paging.PagingConfig
import androidx.paging.PagingData
import androidx.paging.PagingSource
import androidx.paging.cachedIn
import java.lang.ref.Reference
import java.lang.ref.ReferenceQueue
import java.lang.ref.WeakReference
import java.net.SocketTimeoutException
import java.util.LinkedHashMap
import java.util.Locale
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.asContextElement
import kotlinx.coroutines.cancel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.FlowCollector
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.KSerializer
import moe.yumeyuka.yumehub.data.cache.CacheRetention
import moe.yumeyuka.yumehub.data.cache.CacheTag
import moe.yumeyuka.yumehub.data.cache.CacheTrimmable
import moe.yumeyuka.yumehub.data.cache.CachedDataRepository
import moe.yumeyuka.yumehub.data.cache.DataDomain
import moe.yumeyuka.yumehub.data.cache.DataFreshness
import moe.yumeyuka.yumehub.data.cache.ReadCooldown
import moe.yumeyuka.yumehub.data.cache.covers
import moe.yumeyuka.yumehub.data.network.GithubFailure
import moe.yumeyuka.yumehub.data.network.automaticRead
import moe.yumeyuka.yumehub.data.network.githubFailure
import moe.yumeyuka.yumehub.data.storage.mmkv.PagingSnapshotPage
import moe.yumeyuka.yumehub.data.storage.mmkv.PagingSnapshotStore

const val StarredRepositoriesPagingKey = "starred:sort=created:direction=desc:size=30"

sealed interface RevalidationState {
    data object Idle : RevalidationState

    data object Checking : RevalidationState

    data class Failed(val error: Throwable) : RevalidationState
}

/** 一个会话只持有一个 registry；VM 只订阅，不拥有 Pager 的缓存生命周期。 */
class PagingRepository(
    private val cache: CachedDataRepository,
    private val snapshotStore: PagingSnapshotStore,
) {
    init {
        cache.addInvalidationListener { account, tags -> registry(account).invalidate(tags) }
    }

    fun <T : Any> snapshot(
        account: String,
        key: String,
        serializer: KSerializer<T>,
        context: PagingContext? = null,
        tags: Set<CacheTag> = emptySet(),
    ): PagingSnapshot<T> = PagingSnapshot(snapshotStore, account, key, serializer, context, tags)

    fun <T : Any> pages(
        account: String,
        key: String,
        config: PagingConfig = defaultPagingConfig(),
        tags: Set<CacheTag> = emptySet(),
        retention: CacheRetention = CacheRetention.InFlight,
        source: (PagingContext) -> PagingSource<Int, T>,
    ): Flow<PagingData<T>> = channelFlow {
        val registry = registry(account)
        val entry =
            registry.acquire(key, tags) { state ->
                PagingEntry(
                    registry.scope,
                    cache,
                    account.lowercase(Locale.ROOT),
                    key,
                    state,
                    registry.generation,
                    config,
                    tags,
                    retention,
                    source,
                )
            }
        val cancellation =
            entry.scope.coroutineContext[Job]!!.invokeOnCompletion {
                cancel(CancellationException("分页会话已结束"))
            }
        try {
            entry.flow.collect { send(it) }
        } finally {
            cancellation.dispose()
            registry.release(key, entry)
        }
    }

    /** Invalidate the stable query even when no Pager currently holds it. */
    fun invalidate(account: String, key: String) {
        cache.invalidateAndPersist(account, setOf(CacheTag(DataDomain.Paging, key)))
    }

    fun revalidation(account: String, key: String): StateFlow<RevalidationState> =
        registry(account).state(key).revalidation

    fun retryRevalidation(account: String, key: String) {
        val entry = registry(account).currentEntry(key) ?: return
        entry.retryRevalidation()
    }

    internal fun revisions(account: String, key: String): StateFlow<Long> =
        registry(account).state(key).version

    internal fun idleStateCount(account: String): Int = registry(account).idleStateCount

    private fun registry(account: String): PagingRegistry =
        cache.sessionResource(account, "paging-registry-v1") { scope ->
            PagingRegistry(scope, cache.sessionGeneration())
        }
}

/** Requests a check without discarding the currently loaded rows. */
fun requestPagingCheck(state: StateFlow<RevalidationState>, force: Boolean = false): Boolean =
    state.pagingOwner()?.entry?.get()?.requestCheck(force) ?: false

/** [index] excludes placeholders; [item] distinguishes pages after leading pages were dropped. */
fun updatePagingAnchor(state: StateFlow<RevalidationState>, index: Int, item: Any? = null) {
    state.pagingOwner()?.entry?.get()?.updateAnchor(index, item)
}

private class PagingStateFlow<T>(
    val owner: PagingKeyState,
    private val delegate: StateFlow<T>,
) : StateFlow<T> by delegate {
    @OptIn(kotlinx.coroutines.InternalCoroutinesApi::class)
    override suspend fun collect(collector: FlowCollector<T>): Nothing =
        try {
            delegate.collect(collector)
        } finally {
            // 调用方只收集而未另存 flow 时，也不能更换正在使用的状态对象。
            Reference.reachabilityFence(owner)
        }
}

private fun StateFlow<RevalidationState>.pagingOwner(): PagingKeyState? =
    (this as? PagingStateFlow<*>)?.owner

internal class PagingKeyState {
    private var first: WeakReference<PagingSnapshotPage<*>>? = null
    private var firstBytes = 0L
    private var stored: WeakReference<PagingSnapshotPage<*>>? = null
    private var storedRevision = -1L
    private var storedGeneration = -1L
    private var diskSuppressed = false
    private var diskRevision = -1L
    private var frameGeneration = -1L
    @Volatile var entry: WeakReference<PagingEntry<*>>? = null

    var checkedAt: Long? = null
    val cooldown = ReadCooldown()
    @Volatile
    var denied = false
        private set

    @Volatile
    var sequence = 0L
        private set

    private val mutableVersion = MutableStateFlow(0L)
    val version: StateFlow<Long> = PagingStateFlow(this, mutableVersion.asStateFlow())
    private val mutableRevalidation = MutableStateFlow<RevalidationState>(RevalidationState.Idle)
    val revalidation: StateFlow<RevalidationState> =
        PagingStateFlow(this, mutableRevalidation.asStateFlow())

    var tags: Set<CacheTag> = emptySet()

    @Synchronized
    fun rotate() {
        sequence++
        mutableVersion.value++
        checkedAt = null
        cooldown.reset()
        if (!denied) mutableRevalidation.value = RevalidationState.Idle
    }

    @Synchronized
    fun supersedeFrameWrite() {
        sequence++
    }

    @Suppress("UNCHECKED_CAST")
    @Synchronized
    fun <T : Any> frame(revision: Long): PagingSnapshotPage<T>? {
        if (denied || revision != diskRevision || frameGeneration != version.value) return null
        return first?.get() as? PagingSnapshotPage<T>
    }

    @Synchronized
    fun remember(page: PagingSnapshotPage<*>, revision: Long, bytes: Long = 0L): Long {
        if (first?.get() !== page) {
            first = WeakReference(page)
            firstBytes = bytes
        } else if (bytes > 0) firstBytes = bytes
        diskRevision = revision
        frameGeneration = version.value
        denied = false
        return ++sequence
    }

    @Synchronized
    fun frameSize(page: PagingSnapshotPage<*>): Long = if (first?.get() === page) firstBytes else 0L

    @Synchronized
    fun measure(page: PagingSnapshotPage<*>, expected: Long, bytes: Long) {
        if (sequence == expected && first?.get() === page) firstBytes = bytes
    }

    @Synchronized
    fun isStored(page: PagingSnapshotPage<*>, revision: Long): Boolean =
        storedRevision == revision && stored?.get() === page

    @Synchronized
    fun canRestore(revision: Long): Boolean =
        !denied &&
            !diskSuppressed &&
            (version.value == 0L ||
                (storedRevision == revision && storedGeneration == version.value))

    @Synchronized
    fun markStored(page: PagingSnapshotPage<*>, revision: Long, expected: Long) {
        if (sequence == expected) {
            if (stored?.get() !== page) stored = WeakReference(page)
            storedRevision = revision
            storedGeneration = version.value
            diskSuppressed = false
        }
    }

    @Synchronized
    fun releaseIdleFrame() {
        first = null
    }

    @Synchronized
    fun forget(): Long {
        first = null
        stored = null
        diskSuppressed = true
        denied = true
        return ++sequence
    }

    @Synchronized
    fun clearDenial() {
        denied = false
    }

    fun updateRevalidation(state: RevalidationState) {
        mutableRevalidation.value = state
    }
}

private class PagingRegistry(val scope: CoroutineScope, val generation: Long) : CacheTrimmable {
    private class StateReference(
        val key: String,
        state: PagingKeyState,
        queue: ReferenceQueue<PagingKeyState>,
    ) : WeakReference<PagingKeyState>(state, queue)

    private val entries = mutableMapOf<String, PagingEntry<*>>()
    private val collected = ReferenceQueue<PagingKeyState>()
    private val states = mutableMapOf<String, StateReference>()
    private val idle = LinkedHashMap<String, PagingKeyState>(32, 0.75f, true)

    val idleStateCount: Int
        get() = synchronized(this) { idle.size }

    @Synchronized
    fun state(key: String): PagingKeyState {
        reap()
        val state =
            states[key]?.get()
                ?: PagingKeyState().also {
                    states[key] = StateReference(key, it, collected)
                }
        if (key !in entries) retainIdle(key, state)
        return state
    }

    private fun reap() {
        while (true) {
            val reference = collected.poll() as? StateReference ?: return
            if (states[reference.key] === reference) states.remove(reference.key)
        }
    }

    private fun retainIdle(key: String, state: PagingKeyState) {
        idle[key] = state
        if (idle.size > 32) idle.remove(idle.keys.first())
    }

    @Synchronized
    override fun trimMemory() {
        reap()
        for ((key, reference) in states) {
            if (key !in entries) reference.get()?.releaseIdleFrame()
        }
        idle.clear()
    }

    fun currentEntry(key: String): PagingEntry<*>? =
        synchronized(this) {
            entries[key]?.takeIf { it.isReusable }
        }

    @Suppress("UNCHECKED_CAST")
    fun <T : Any> acquire(
        key: String,
        tags: Set<CacheTag>,
        create: (PagingKeyState) -> PagingEntry<T>,
    ): PagingEntry<T> {
        val (entry, job) =
            synchronized(this) {
                scope.coroutineContext.ensureActive()
                val entry =
                    entries[key]?.takeIf { it.isReusable } as? PagingEntry<T>
                        ?: create(
                                state(key).also {
                                    it.tags = tags + CacheTag(DataDomain.Paging, key)
                                },
                            )
                            .also {
                                idle.remove(key)
                                entries[key] = it
                                it.state.entry = WeakReference(it)
                            }
                val job = entry.attach()
                entry to job
            }
        job?.start()
        return entry
    }

    fun release(key: String, entry: PagingEntry<*>) {
        synchronized(this) {
            if (entries[key] !== entry) return
            entry.detach()
            if (entry.users != 0) return
            entries.remove(key)
            entry.state.entry = null
            retainIdle(key, entry.state)
            entry.close()
        }
    }

    fun invalidate(tags: Set<CacheTag>) {
        val affected =
            synchronized(this) {
                reap()
                for ((key, reference) in states) {
                    if (key in entries) continue
                    val state = reference.get() ?: continue
                    val keyTag = CacheTag(DataDomain.Paging, key)
                    if (
                        tags.any { change ->
                            change.covers(keyTag) || state.tags.any(change::covers)
                        }
                    )
                        state.rotate()
                }
                entries.values.flatMap { if (it.matches(tags)) it.retire() else emptyList() }
            }
        affected.forEach { it.invalidate() }
    }
}

internal class PagingEntry<T : Any>(
    parent: CoroutineScope,
    val cache: CachedDataRepository,
    val account: String,
    val key: String,
    val state: PagingKeyState,
    val sessionGeneration: Long,
    config: PagingConfig,
    tags: Set<CacheTag>,
    val retention: CacheRetention,
    source: (PagingContext) -> PagingSource<Int, T>,
) {
    val tags = tags + CacheTag(DataDomain.Paging, key)
    private val lock = Any()
    val scope =
        CoroutineScope(parent.coroutineContext + SupervisorJob(parent.coroutineContext[Job]))

    private class Validation(
        val version: Long,
        val source: PagingSource<*, *>,
        val readFirst: suspend () -> PagingValidationPage<*>,
        val readAnchor: (suspend (PagingSnapshotPage<*>) -> PagingValidationPage<*>)?,
        val save: (PagingSnapshotPage<*>) -> Unit,
        val discardDenied: () -> (suspend () -> Unit)?,
    ) {
        var job: Job? = null
        var failure: Throwable? = null
        var firstFailed = false
        var deniedAnchor: PagingSnapshotPage<*>? = null
        var rateLimitedAt: Long? = null
        var head: PagingValidationPage<*>? = null
        var anchor: WeakReference<PresentedPage<*>>? = null
        val presented = LinkedHashMap<Int?, WeakReference<PresentedPage<*>>>()
        val cursorPages = mutableMapOf<String, Int>()
    }

    private class Handoff(
        val head: PagingValidationPage<*>,
        val anchorKey: Int?,
        val pages: MutableMap<Int?, PagingValidationPage<*>>,
    )

    private class Check(
        val head: PagingValidationPage<*>,
        val readHead: Boolean,
        val anchor: PresentedPage<*>?,
        val deniedAnchor: PagingSnapshotPage<*>?,
    )

    private var version = 0L
    private var revalidated = false
    private var handoff: Handoff? = null
    private val sources = mutableSetOf<PagingSource<Int, T>>()
    private var validation: Validation? = null
    var users: Int = 0
        private set

    val isReusable: Boolean
        get() = scope.coroutineContext[Job]?.isActive == true

    val flow: Flow<PagingData<T>>
        get() = checkNotNull(pagingFlow)

    private var pagingFlow: Flow<PagingData<T>>? =
        Pager(config) {
                cache.locked {
                    synchronized(lock) {
                        scope.coroutineContext.ensureActive()
                        version++
                        clearValidation()
                        if (version > 1 && !revalidated) {
                            handoff = null
                            state.supersedeFrameWrite()
                            state.checkedAt = null
                            state.cooldown.reset()
                        }
                        val context = PagingContext(this, version)
                        revalidated = false
                        source(context).also { pagingSource ->
                            sources.add(pagingSource)
                            pagingSource.registerInvalidatedCallback {
                                synchronized(lock) {
                                    sources.remove(pagingSource)
                                    if (validation?.source === pagingSource) clearValidation()
                                }
                            }
                        }
                    }
                }
            }
            .flow
            .cachedIn(scope)

    fun attach(): Job? =
        synchronized(lock) {
            users++
            validation?.let { validationJob(it) }
        }

    fun detach() {
        val job =
            synchronized(lock) {
                users--
                if (users != 0) return
                val task = validation ?: return
                task.anchor = null
                val active = task.job ?: return
                task.job = null
                state.updateRevalidation(
                    task.failure?.let { RevalidationState.Failed(it) } ?: RevalidationState.Idle,
                )
                active
            }
        job.cancel()
    }

    fun ensureCurrent(expected: Long) = cache.locked {
        synchronized(lock) {
            scope.coroutineContext.ensureActive()
            if (version != expected || !cache.isCurrent(account, sessionGeneration))
                throw CancellationException("分页请求已失效")
        }
    }

    fun matches(invalidations: Set<CacheTag>): Boolean = tags.any { tag ->
        invalidations.any { it.covers(tag) }
    }

    fun <R> commit(expected: Long, block: () -> R): R = cache.locked {
        synchronized(lock) {
            ensureCurrent(expected)
            block()
        }
    }

    fun registerValidation(
        expected: Long,
        source: PagingSource<*, *>,
        readFirst: suspend () -> PagingValidationPage<*>,
        readAnchor: (suspend (PagingSnapshotPage<*>) -> PagingValidationPage<*>)?,
        save: (PagingSnapshotPage<*>) -> Unit,
        discardDenied: () -> (suspend () -> Unit)?,
    ) =
        commit(expected) {
            validation =
                Validation(expected, source, readFirst, readAnchor, save, discardDenied).also {
                    it.head = handoff?.head
                }
        }

    fun takeHandoff(expected: Long, key: Int?): PagingValidationPage<*>? =
        commit(expected) {
            val transfer = handoff ?: return@commit null
            val page = transfer.pages.remove(key) ?: return@commit null
            if (transfer.pages.isEmpty()) handoff = null
            page
        }

    fun handoffKey(expected: Long): Int? = commit(expected) { handoff?.anchorKey }

    fun loaded(
        expected: Long,
        source: PagingSource<*, *>,
        presented: PresentedPage<*>,
        checked: Boolean,
        publish: (() -> Unit)?,
    ) {
        val job =
            commit(expected) {
                val task =
                    validation?.takeIf { it.source === source && !source.invalid }
                        ?: return@commit null
                publish?.invoke()
                if (presented.key == null) {
                    task.firstFailed = false
                    task.head = presented.frame
                    if (checked) task.save(presented.frame.page)
                    if (checked) {
                        state.checkedAt = cache.elapsedMillis()
                        succeed(task)
                        state.clearDenial()
                    }
                }
                presented.checkedAt =
                    if (checked) cache.elapsedMillis() else presented.frame.checkedAt
                if (task.readAnchor != null) {
                    presented.frame.page.requestCursor?.let { cursor ->
                        task.cursorPages[cursor] = presented.frame.page.page
                    }
                    task.presented[presented.key] = WeakReference(presented)
                    task.presented.values.removeAll { it.get() == null }
                }
                if (presented.key == null) validationJob(task) else null
            }
        job?.start()
    }

    fun requestCheck(force: Boolean): Boolean {
        val job =
            synchronized(lock) {
                val task = validation ?: return false
                if (users == 0 || task.source.invalid || !isReusable) return false
                if (force && task.firstFailed) return false
                validationJob(task, force)
            }
        job?.start()
        return true
    }

    suspend fun loadFailed(expected: Long, source: PagingSource<*, *>, error: Throwable) {
        val evict =
            commit(expected) {
                val task = validation?.takeIf { it.source === source } ?: return@commit null
                if (task.head == null) task.firstFailed = true
                if (!error.invalidatesCachedContent()) return@commit null
                val remove = task.discardDenied()
                task.failure = error
                state.updateRevalidation(RevalidationState.Failed(error))
                remove
            }
        evict?.invoke()
    }

    fun updateAnchor(index: Int, item: Any?) {
        val job =
            synchronized(lock) {
                val task = validation ?: return
                if (users == 0 || task.readAnchor == null || index < 0) return
                val page =
                    if (item != null) {
                        val current = task.anchor?.get()
                        if (current != null && current.items.any { it === item }) current
                        else
                            task.presented.values.firstNotNullOfOrNull { reference ->
                                reference.get()?.takeIf { page -> page.items.any { it === item } }
                            }
                    } else {
                        val pages = task.presented.values.mapNotNull { it.get() }
                        var offset = index
                        pages
                            .sortedBy { it.key ?: Int.MIN_VALUE }
                            .firstOrNull {
                                if (offset < it.items.size) true
                                else {
                                    offset -= it.items.size
                                    false
                                }
                            }
                    }
                if (page == null) return
                task.anchor = page.takeIf { it.key != null }?.let(::WeakReference)
                validationJob(task)
            }
        job?.start()
    }

    fun retryRevalidation() {
        val job =
            synchronized(lock) {
                val task = validation ?: return
                if (task.failure == null) return
                validationJob(task, force = true)
            }
        job?.start()
    }

    private fun isDue(stamp: Long?, now: Long) =
        stamp == null || now - stamp !in 0 until DataFreshness.ActiveMillis

    // Hold lock until the lazy job can be seen and cancelled by detach or retire.
    private fun validationJob(task: Validation, force: Boolean = false): Job? {
        if (task.job != null || users == 0 || task.source.invalid || !isReusable) return null
        val head = task.head ?: return null
        val now = cache.elapsedMillis()
        if (!force) {
            if (!state.cooldown.ready(now)) return null
            when (task.failure?.githubFailure()) {
                GithubFailure.Denied,
                GithubFailure.Invalid -> return null
                GithubFailure.RateLimited -> if (!isDue(task.rateLimitedAt, now)) return null
                else -> Unit
            }
        }
        val readHead = force || isDue(state.checkedAt, now)
        val anchor = task.anchor?.get()?.takeIf { force || isDue(it.checkedAt, now) }
        if (!readHead && anchor == null) return null
        val check = Check(head, readHead, anchor, task.deniedAnchor)
        val job =
            scope.launch(start = CoroutineStart.LAZY) {
                val owner = checkNotNull(currentCoroutineContext()[Job])
                withContext(automaticRead.asContextElement(!force)) { validate(task, check, owner) }
            }
        task.job = job
        if (!state.denied) state.updateRevalidation(RevalidationState.Checking)
        return job
    }

    private fun ownsValidation(task: Validation, job: Job): Boolean =
        validation === task && task.job === job && !task.source.invalid && task.version == version

    private suspend fun validate(task: Validation, check: Check, job: Job) {
        var attemptedAnchor: PagingSnapshotPage<*>? = null
        try {
            val read = if (check.readHead) pageRead { task.readFirst() } else check.head
            val headChanged =
                check.head.page.changedTo(read.page) || check.head.continuation != read.continuation
            val head = if (headChanged) read else check.head
            val mayCheckAnchor =
                commit(task.version) {
                    if (!ownsValidation(task, job)) return@commit false
                    if (check.readHead) state.checkedAt = cache.elapsedMillis()
                    if ((headChanged || state.denied) && check.deniedAnchor == null) {
                        publishHeadReplacement(task, head)
                        false
                    } else true
                }
            if (!mayCheckAnchor) return
            val anchor = check.anchor
            val previous = check.deniedAnchor ?: anchor?.frame?.page
            if (previous != null) {
                attemptedAnchor = previous
                val updated =
                    try {
                        pageRead { checkNotNull(task.readAnchor)(previous) }
                    } catch (error: Exception) {
                        if (!error.isInvalidCursor()) throw error
                        null
                    }
                commit(task.version) {
                    if (!ownsValidation(task, job)) return@commit
                    if (state.denied || headChanged) {
                        publishHeadReplacement(task, head)
                    } else {
                        if (check.readHead) task.save(head.page)
                        if (
                            updated == null ||
                                updated.page.requestCursor != previous.requestCursor ||
                                hasPrecedingCursor(task, previous, updated.page.nextCursor)
                        ) {
                            replace(task, Handoff(head, null, mutableMapOf(null to head)))
                        } else if (anchor != null && previous.changedTo(updated.page)) {
                            replace(task, transfer(task, head, anchor, updated))
                        } else {
                            anchor?.checkedAt = cache.elapsedMillis()
                            succeed(task)
                        }
                    }
                }
            } else {
                commit(task.version) {
                    if (ownsValidation(task, job)) {
                        if (check.readHead) task.save(head.page)
                        succeed(task)
                    }
                }
            }
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            job.ensureActive()
            val evict =
                commit(task.version) {
                    if (!ownsValidation(task, job)) return@commit null
                    val now = cache.elapsedMillis()
                    when (error.githubFailure()) {
                        GithubFailure.Transient -> state.cooldown.failed(now)
                        GithubFailure.RateLimited -> task.rateLimitedAt = now
                        else -> Unit
                    }
                    val failure = task.failure?.takeIf { it.invalidatesCachedContent() } ?: error
                    task.failure = failure
                    val remove =
                        if (error.invalidatesCachedContent()) {
                            task.deniedAnchor = attemptedAnchor ?: task.deniedAnchor
                            task.discardDenied()
                        } else null
                    task.job = null
                    state.updateRevalidation(RevalidationState.Failed(failure))
                    remove
                }
            evict?.invoke()
        } finally {
            synchronized(lock) {
                if (ownsValidation(task, job)) {
                    task.job = null
                    state.updateRevalidation(
                        task.failure?.let { RevalidationState.Failed(it) }
                            ?: RevalidationState.Idle,
                    )
                }
            }
        }
    }

    private fun publishHeadReplacement(task: Validation, head: PagingValidationPage<*>) {
        task.save(head.page)
        replace(task, Handoff(head, null, mutableMapOf(null to head)))
    }

    private fun hasPrecedingCursor(
        task: Validation,
        previous: PagingSnapshotPage<*>,
        cursor: String?,
    ): Boolean = cursor != null && task.cursorPages[cursor]?.let { it <= previous.page } == true

    private fun transfer(
        task: Validation,
        head: PagingValidationPage<*>,
        anchor: PresentedPage<*>,
        updated: PagingValidationPage<*>,
    ): Handoff {
        val pages = mutableMapOf(anchor.key to updated.copy(checkedAt = cache.elapsedMillis()))
        var nextKey = anchor.key
        val preceding = task.presented.values.mapNotNull { it.get() }.associateBy { it.nextKey }
        while (nextKey != null) {
            val previous = preceding[nextKey] ?: break
            if (previous.key in pages) break
            pages[nextKey] = pages.getValue(nextKey).withPredecessor(previous.key ?: 1)
            pages[previous.key] = previous.frame.copy(checkedAt = previous.checkedAt)
            nextKey = previous.key
        }
        pages[nextKey] = pages.getValue(nextKey).withPredecessor(null)
        return Handoff(head, anchor.key, pages)
    }

    private fun succeed(task: Validation) {
        task.failure = null
        task.deniedAnchor = null
        task.rateLimitedAt = null
        state.cooldown.reset()
        state.updateRevalidation(RevalidationState.Idle)
    }

    private fun replace(task: Validation, transfer: Handoff) {
        state.clearDenial()
        task.job = null
        handoff = transfer
        revalidated = true
        succeed(task)
        task.source.invalidate()
    }

    fun retire(): List<PagingSource<Int, T>> =
        synchronized(lock) {
            version++
            revalidated = false
            handoff = null
            state.rotate()
            clearValidation()
            sources.toList()
        }

    private fun clearValidation() {
        val old = validation
        validation = null
        if (!state.denied) state.updateRevalidation(RevalidationState.Idle)
        old?.job?.cancel()
    }

    fun close() {
        // 释放页面分页不能使其他页面共享的业务响应失效。
        scope.cancel()
        synchronized(lock) {
            clearValidation()
            handoff = null
            sources.clear()
            pagingFlow = null
        }
    }
}

/** 单个 PagingSource 的请求令牌；失效后旧结果不能更新内存、快照或 UI。 */
class PagingContext
internal constructor(
    private val entry: PagingEntry<*>,
    private val version: Long,
) {
    fun ensureCurrent() = entry.ensureCurrent(version)

    internal val state
        get() = entry.state

    internal val cache
        get() = entry.cache

    internal val snapshotTags
        get() = entry.tags

    internal val retention
        get() = entry.retention

    internal val sessionGeneration
        get() = entry.sessionGeneration

    internal suspend fun sessionId() = cache.sessionId(entry.account, entry.sessionGeneration)

    internal fun <R> commit(block: () -> R): R = entry.commit(version, block)

    suspend fun <T : Any> await(
        key: String,
        serializer: KSerializer<T>,
        force: Boolean = false,
        maxAgeMillis: Long = 60_000L,
        tags: Set<CacheTag> = emptySet(),
        loader: suspend () -> T,
    ): T {
        currentCoroutineContext().ensureActive()
        ensureCurrent()
        val namespace = entry.key
        val resource =
            entry.cache.resource(
                entry.account,
                "paging:$namespace:$key",
                serializer,
                maxAgeMillis,
                entry.tags + tags,
            )
        ensureCurrent()
        val value = resource.awaitWhileNeeded(force = force, loader = loader)
        currentCoroutineContext().ensureActive()
        ensureCurrent()
        return value
    }

    internal fun persistenceEnabled(): Boolean =
        entry.cache.persistenceEnabled(entry.account, entry.sessionGeneration)

    internal fun registerValidation(
        source: PagingSource<*, *>,
        readFirst: suspend () -> PagingValidationPage<*>,
        readAnchor: (suspend (PagingSnapshotPage<*>) -> PagingValidationPage<*>)?,
        save: (PagingSnapshotPage<*>) -> Unit,
        discardDenied: () -> (suspend () -> Unit)?,
    ) = entry.registerValidation(version, source, readFirst, readAnchor, save, discardDenied)

    internal fun handoffKey(): Int? = entry.handoffKey(version)

    internal fun takeHandoff(key: Int?): PagingValidationPage<*>? = entry.takeHandoff(version, key)

    internal suspend fun loadFailed(source: PagingSource<*, *>, error: Throwable) =
        entry.loadFailed(version, source, error)

    internal fun loaded(
        source: PagingSource<*, *>,
        presented: PresentedPage<*>,
        checked: Boolean,
        publish: (() -> Unit)?,
    ) = entry.loaded(version, source, presented, checked, publish)
}

/** One deadline for the full cursor walk and mapping, not one timeout per HTTP call. */
suspend fun <T : Any> pageRead(load: suspend () -> T): T =
    withContext(Dispatchers.IO) {
        withTimeoutOrNull(30_000L) { load() } ?: throw SocketTimeoutException("Page read timed out")
    }

fun defaultPagingConfig(pageSize: Int = 30): PagingConfig =
    PagingConfig(
        pageSize = pageSize,
        initialLoadSize = pageSize,
        enablePlaceholders = false,
        maxSize = pageSize * 10,
    )
