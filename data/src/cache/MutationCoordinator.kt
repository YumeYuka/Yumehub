package moe.yumeyuka.yumehub.data.cache

import java.lang.ref.Reference
import java.lang.ref.ReferenceQueue
import java.lang.ref.WeakReference
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Job
import kotlinx.coroutines.asContextElement
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.FlowCollector
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import moe.yumeyuka.yumehub.data.network.GithubNotSent
import moe.yumeyuka.yumehub.data.network.SingleSubmission
import moe.yumeyuka.yumehub.data.repository.GithubPageException
import moe.yumeyuka.yumehub.data.repository.WorkDetailCommentChangedException
import moe.yumeyuka.yumehub.data.repository.WorkDetailReviewChangedException
import moe.yumeyuka.yumehub.data.storage.mmkv.MarkerPhase
import moe.yumeyuka.yumehub.data.storage.mmkv.MutationLimitException
import moe.yumeyuka.yumehub.data.storage.mmkv.MutationMarker
import moe.yumeyuka.yumehub.data.storage.mmkv.PendingMutationStore
import retrofit2.HttpException

/** 稳定序列化枚举：只能追加，不能重排或重命名。 */
enum class MutationKind {
    STAR,
    FOLLOW,
    REACTION,
    VIEWER_STATUS,
    DASHBOARD_PINS,
    REPO_SUBSCRIPTION,
    REPO_DESCRIPTION,
    REPO_LISTS,
    WORK_SUBSCRIPTION,
    NOTIFICATION,
    DISCUSSION_UPVOTE,
    DISCUSSION_ANSWER,
    DISCUSSION_VOTE,
    WORK_FIELD,
    ISSUE_FIELD,
    WORK_PROPERTY,
    COMMENT,
    REVIEW,
    MERGE,
    WORK_CREATE,
    DISCUSSION_CREATE,
    LIST_CREATE,
    FILE_COMMIT,
    FORK,
    WORKFLOW_DISPATCH,
    CHECK_RERUN,
    FEED_FILTERS,
    TWO_FACTOR_DECISION,
    REPOSITORY_CREATE,
}

enum class WritePhase {
    IDLE,
    PENDING,
    UNCERTAIN,
    REJECTED,
}

/** 相同 kind/target 的 serializer 只用于校验数据类型，不构成第二个锁。 */
data class MutationKey<T : Any>(
    val kind: MutationKind,
    val target: String,
    val serializer: KSerializer<T>,
) {
    init {
        require(target.isNotBlank()) { "A mutation target is required" }
    }
}

data class WriteState<T : Any>(
    val confirmed: T? = null,
    val desired: T? = null,
    val phase: WritePhase = WritePhase.IDLE,
    val message: String? = null,
) {
    /** An uncertain intent is a hint, not an observed remote value. */
    val visible: T?
        get() = if (phase == WritePhase.PENDING) desired ?: confirmed else confirmed
}

/** The outcome of one submission, separate from the latest state of its target. */
sealed interface WriteOutcome {
    data object Confirmed : WriteOutcome

    data class Rejected(val message: String) : WriteOutcome

    data object Uncertain : WriteOutcome

    data object NotSent : WriteOutcome
}

data class CommandState<R : Any>(
    val result: R? = null,
    val phase: WritePhase = WritePhase.IDLE,
    val message: String? = null,
    val submissionId: String? = null,
)

data class PendingMutationSummary(
    val operationId: String,
    val kind: MutationKind,
    val target: String,
    val startedAtMillis: Long,
)

/** 区分“期望清空”与“无期望”，供可清空字段的投影使用。 */
@Serializable data class NullableValue<T : Any>(val value: T?)

/** 无返回实体的确认型命令，不把 Unit 或 null 当作服务端实体。 */
@Serializable data object CommandAccepted

class MutationReadStamp
internal constructor(
    val sessionGeneration: Long,
    val kind: MutationKind,
    val target: String,
    val epoch: Long,
    val sequence: Long,
    internal val owner: Any,
)

private val DefiniteRejectionHttpCodes = setOf(400, 401, 403, 404, 409, 422)

/** 服务端明确未执行（本地校验失败或响应证明没有写入）；超时、断线、5xx、解析失败都不是拒绝。 */
open class MutationRejectedException(message: String? = null, cause: Throwable? = null) :
    Exception(message, cause)

internal fun Throwable.isDefiniteMutationRejection(): Boolean =
    when (this) {
        is MutationRejectedException,
        is WorkDetailReviewChangedException,
        is WorkDetailCommentChangedException -> true
        is GithubPageException -> definiteRejection
        is moe.yumeyuka.yumehub.data.twofactor.TwoFactorException -> definiteRejection
        is HttpException ->
            code() in DefiniteRejectionHttpCodes &&
                response()?.raw()?.request?.tag(SingleSubmission::class.java) != null
        else -> false
    }

/** 跟踪一次写入的发送、分步确认和提交后的清理，不依赖可重建快照。 */
internal class ConfirmedWrites(val operationId: String) {
    internal val dispatched = AtomicBoolean()
    private val attempts = AtomicInteger()

    fun dispatch() {
        dispatched.set(true)
        attempts.incrementAndGet()
    }

    fun failure(error: Exception): WriteOutcome {
        if (checkpointed || attempts.get() > 1) return WriteOutcome.Uncertain
        if (
            !dispatched.get() &&
                generateSequence<Throwable>(error) { it.cause }.any { it is GithubNotSent }
        )
            return WriteOutcome.NotSent
        return if (error.isDefiniteMutationRejection())
            WriteOutcome.Rejected(error.message ?: MutationCoordinator.MutationNotSubmitted)
        else WriteOutcome.Uncertain
    }

    var checkpointed = false

    private var cleanups: MutableList<() -> Unit>? = null

    fun onCommit(cleanup: () -> Unit) {
        synchronized(this) {
            (cleanups ?: mutableListOf<() -> Unit>().also { cleanups = it }).add(cleanup)
        }
    }

    fun committed() {
        synchronized(this) { cleanups }?.forEach { it() }
    }

    companion object {
        val current = ThreadLocal<ConfirmedWrites?>()
    }
}

/**
 * 会话级写状态与未确认操作恢复。
 *
 * 乐观投影只存在这里；UI 订阅对应 slot。请求、marker 写入和缓存失效屏障都在会话 scope 内串行依赖； 页面离开不取消，账号换代由
 * [CachedDataRepository.isCurrent] 校验。
 */
class MutationCoordinator
internal constructor(
    private val account: String,
    private val generation: Long,
    private val cache: CachedDataRepository,
    private val store: PendingMutationStore,
    private val json: Json,
    private val scope: CoroutineScope,
) : CacheTrimmable {
    private abstract class ObservedSlot(val id: String) {
        abstract val busy: Boolean
    }

    private class SlotStateFlow<V>(
        private val owner: ObservedSlot,
        private val upstream: StateFlow<V>,
    ) : StateFlow<V> by upstream {
        @OptIn(kotlinx.coroutines.InternalCoroutinesApi::class)
        override suspend fun collect(collector: FlowCollector<V>): Nothing =
            try {
                upstream.collect(collector)
            } finally {
                // 即使调用方不再持有 flow，正在收集的协程也仍使用同一个槽。
                Reference.reachabilityFence(owner)
            }
    }

    /** 闲置槽有界；flow、读戳和运行中的协程可通过弱索引找到原槽。 */
    private class SlotIndex<S : ObservedSlot> {
        private class Entry<S : ObservedSlot>(slot: S, dead: ReferenceQueue<S>) :
            WeakReference<S>(slot, dead) {
            val id = slot.id
        }

        private val dead = ReferenceQueue<S>()
        private val index = mutableMapOf<String, Entry<S>>()
        private val active = mutableMapOf<String, S>()
        private val idle = LinkedHashMap<String, S>(IdleSlotLimit, 0.75f, true)

        private fun reap() {
            while (true) {
                val entry = dead.poll() as? Entry<*> ?: return
                if (index[entry.id] === entry) index.remove(entry.id)
            }
        }

        operator fun get(id: String): S? {
            reap()
            return index[id]?.get()
        }

        fun add(slot: S) {
            index[slot.id] = Entry(slot, dead)
        }

        fun retain(slot: S) {
            if (slot.busy) {
                idle.remove(slot.id)
                active[slot.id] = slot
            } else {
                active.remove(slot.id)
                rememberIdle(slot)
            }
        }

        fun settle() {
            val iterator = active.values.iterator()
            while (iterator.hasNext()) {
                val slot = iterator.next()
                if (slot.busy) continue
                iterator.remove()
                rememberIdle(slot)
            }
            reap()
        }

        fun live(): Sequence<S> {
            reap()
            return index.values.asSequence().mapNotNull { it.get() }
        }

        fun active(): Collection<S> = active.values

        val idleCount: Int
            get() = idle.size

        fun trim() {
            settle()
            idle.clear()
        }

        private fun rememberIdle(slot: S) {
            idle[slot.id] = slot
            if (idle.size > IdleSlotLimit) idle.remove(idle.keys.first())
        }
    }

    private class Slot<T : Any>(id: String, val key: MutationKey<T>) : ObservedSlot(id) {
        val state = MutableStateFlow(WriteState<T>())
        val observed = SlotStateFlow(this, state)
        var epoch = 0L
        var readSequence = 0L
        var confirmedKnown = false
        var requiresFreshRead = false
        var inFlight = false
        var operationId: String? = null
        var tags: Set<CacheTag> = emptySet()
        var markerTags: List<String> = emptyList()
        var startedAt: Long = 0L
        var pending: Pending<T>? = null
        var reconciling: Job? = null
        override val busy: Boolean
            get() = inFlight || operationId != null || pending != null

        fun takePending(): Pending<T>? = pending.also { pending = null }
    }

    private class Pending<T : Any>(
        val desired: T,
        val tags: Set<CacheTag>,
        val send: suspend (T) -> T,
        val readBack: suspend () -> T,
        val outcome: CompletableDeferred<WriteOutcome>?,
    )

    private class CommandSlot<R : Any>(id: String, val key: MutationKey<R>) : ObservedSlot(id) {
        val state = MutableStateFlow(CommandState<R>())
        val observed = SlotStateFlow(this, state)
        var inFlight = false
        var operationId: String? = null
        var tags: Set<CacheTag> = emptySet()
        var markerTags: List<String> = emptyList()
        var startedAt: Long = 0L
        var pending: CommandPending<R>? = null
        var reconciling: Job? = null
        override val busy: Boolean
            get() = inFlight || operationId != null || pending != null
    }

    private class CommandPending<R : Any>(
        val id: String,
        val tags: Set<CacheTag>,
        val result: CompletableDeferred<CommandState<R>>,
        val onConfirmed: ((R) -> Unit)?,
        val send: suspend () -> R,
        val readBack: suspend () -> R?,
    )

    private val lock = Any()
    private val syncMarkers: () -> Unit = store::sync
    private val slots = SlotIndex<Slot<*>>()
    private val commands = SlotIndex<CommandSlot<*>>()
    // 恢复出的未知项在页面首次订阅前也必须出现在待核对列表。
    private val recovered = mutableMapOf<String, MutationMarker>()
    private val mutableReady = MutableStateFlow(false)
    val ready: StateFlow<Boolean> = mutableReady.asStateFlow()
    private val mutableRecoveryFailed = MutableStateFlow(false)
    val recoveryFailed: StateFlow<Boolean> = mutableRecoveryFailed.asStateFlow()
    private val mutablePending = MutableStateFlow<List<PendingMutationSummary>>(emptyList())
    val pending: StateFlow<List<PendingMutationSummary>> = mutablePending.asStateFlow()
    private var recovering: Job? = null

    init {
        startRecovery()
    }

    fun <T : Any> observe(key: MutationKey<T>): StateFlow<WriteState<T>> = slot(key).observed

    fun <T : Any> current(key: MutationKey<T>): WriteState<T> = slot(key).state.value

    fun <R : Any> observeCommand(key: MutationKey<R>): StateFlow<CommandState<R>> =
        commandSlot(key).observed

    fun <R : Any> currentCommand(key: MutationKey<R>): CommandState<R> =
        commandSlot(key).state.value

    internal fun <T : Any> watch(key: MutationKey<T>): Flow<WriteState<T>> = flow {
        emitAll(observe(key))
    }

    internal fun <T : Any> watchCommand(key: MutationKey<T>): Flow<CommandState<T>> = flow {
        emitAll(observeCommand(key))
    }

    override fun trimMemory() {
        synchronized(lock) {
            slots.trim()
            commands.trim()
        }
    }

    internal fun idleSlotCounts(): Pair<Int, Int> =
        synchronized(lock) { slots.idleCount to commands.idleCount }

    /** Dynamic field definitions are only known after the query. Never stamp a slot after I/O. */
    internal fun beginKnownReads(
        kind: MutationKind,
        prefix: String,
    ): Map<String, MutationReadStamp> =
        synchronized(lock) {
            slots
                .live()
                .filter { it.key.kind == kind && it.key.target.startsWith(prefix) }
                .associate { it.key.target to beginRead(it) }
        }

    /** 同步登记并立即投影 desired；返回 false 表示因未知结果未发送。 真正的网络发送、marker 与失效屏障都在会话 scope 中串行完成。 */
    fun <T : Any> submit(
        key: MutationKey<T>,
        confirmed: T?,
        desired: T,
        tags: Set<CacheTag>,
        send: suspend (T) -> T,
        readBack: suspend () -> T,
    ): Boolean = submitWrite(key, confirmed, desired, tags, send, readBack, outcome = null)

    /** Observe only this intent's outcome, not another write to the same target. */
    fun <T : Any> submitForOutcome(
        key: MutationKey<T>,
        confirmed: T?,
        desired: T,
        tags: Set<CacheTag>,
        send: suspend (T) -> T,
        readBack: suspend () -> T,
    ): Deferred<WriteOutcome> {
        val outcome = CompletableDeferred<WriteOutcome>(scope.coroutineContext[Job])
        submitWrite(key, confirmed, desired, tags, send, readBack, outcome)
        return outcome
    }

    private fun <T : Any> submitWrite(
        key: MutationKey<T>,
        confirmed: T?,
        desired: T,
        tags: Set<CacheTag>,
        send: suspend (T) -> T,
        readBack: suspend () -> T,
        outcome: CompletableDeferred<WriteOutcome>?,
    ): Boolean {
        if (!isCurrent()) {
            outcome?.complete(WriteOutcome.NotSent)
            return false
        }
        val slot = slot(key)
        return synchronized(lock) {
            if (slot.state.value.phase == WritePhase.UNCERTAIN) {
                // The previous action may still complete. An unaccepted tap is not a new intent.
                outcome?.complete(WriteOutcome.NotSent)
                return@synchronized false
            }
            if (!slot.confirmedKnown && !slot.requiresFreshRead && confirmed != null) {
                slot.confirmedKnown = true
                slot.state.value = slot.state.value.copy(confirmed = confirmed)
            }
            slot.epoch++
            slot.tags = tags
            slot.startedAt = System.currentTimeMillis()
            val pending = Pending(desired, tags, send, readBack, outcome)
            val superseded = slot.pending
            if (slot.inFlight) {
                // 同一 key 最多一个在途；只保留最新 desired，确认后再发。
                slot.pending = pending
                slot.state.value =
                    slot.state.value.copy(
                        desired = desired,
                        phase = WritePhase.PENDING,
                        message = null,
                    )
                superseded?.outcome?.complete(WriteOutcome.NotSent)
                return@synchronized true
            }
            if (mutableRecoveryFailed.value) {
                slot.pending = null
                slot.state.value =
                    WriteState(
                        confirmed = slot.state.value.confirmed,
                        desired = null,
                        phase = WritePhase.REJECTED,
                        message = MutationRecoveryFailed,
                    )
                superseded?.outcome?.complete(WriteOutcome.NotSent)
                outcome?.complete(WriteOutcome.Rejected(MutationRecoveryFailed))
                return@synchronized false
            }
            slot.pending = pending
            slots.retain(slot)
            superseded?.outcome?.complete(WriteOutcome.NotSent)
            slot.state.value =
                WriteState(
                    confirmed = slot.state.value.confirmed,
                    desired = desired,
                    phase = WritePhase.PENDING,
                    message = null,
                )
            if (!mutableReady.value) {
                // 恢复完成后再决定是否发送，避免恢复出未知结果时误发。
                return@synchronized true
            }
            start(slot)
            true
        }
    }

    /**
     * The slot describes the target; the returned receipt settles exactly this submission, even
     * after another writer arrives.
     */
    fun <R : Any> submitCommand(
        key: MutationKey<R>,
        tags: Set<CacheTag>,
        onConfirmed: ((R) -> Unit)? = null,
        send: suspend () -> R,
        readBack: suspend () -> R?,
    ): Deferred<CommandState<R>>? {
        if (!isCurrent()) return null
        val slot = commandSlot(key)
        return synchronized(lock) {
            if (
                slot.state.value.phase == WritePhase.UNCERTAIN ||
                    slot.operationId != null ||
                    slot.inFlight ||
                    slot.pending != null
            )
                return@synchronized null
            val submissionId = UUID.randomUUID().toString()
            if (mutableRecoveryFailed.value) {
                slot.pending = null
                slot.state.value =
                    CommandState(
                        phase = WritePhase.REJECTED,
                        message = MutationRecoveryFailed,
                        submissionId = submissionId,
                    )
                return@synchronized null
            }
            slot.tags = tags
            slot.startedAt = System.currentTimeMillis()
            val result = CompletableDeferred<CommandState<R>>(scope.coroutineContext[Job])
            slot.pending = CommandPending(submissionId, tags, result, onConfirmed, send, readBack)
            commands.retain(slot)
            slot.state.value = CommandState(phase = WritePhase.PENDING, submissionId = submissionId)
            if (mutableReady.value) startCommand(slot)
            result
        }
    }

    /** 强制只读核对；同一 key 去重。读回值不自动证明写请求已执行。 */
    fun <T : Any> reconcile(key: MutationKey<T>, readBack: suspend () -> T): Job {
        val slot = slot(key)
        synchronized(lock) {
            slot.reconciling
                ?.takeIf { it.isActive }
                ?.let {
                    return it
                }
            val job = scope.launch {
                if (!isCurrent()) return@launch
                val stamp = synchronized(lock) { beginRead(slot) }
                val value =
                    try {
                        readBack()
                    } catch (error: CancellationException) {
                        throw error
                    } catch (_: Exception) {
                        null
                    } ?: return@launch
                publishConfirmed(key, stamp, value)
            }
            slot.reconciling = job
            return job
        }
    }

    fun <R : Any> reconcileCommand(key: MutationKey<R>, readBack: suspend () -> R?): Job {
        val slot = commandSlot(key)
        synchronized(lock) {
            slot.reconciling
                ?.takeIf { it.isActive }
                ?.let {
                    return it
                }
            val job = scope.launch {
                if (!isCurrent()) return@launch
                val value =
                    try {
                        readBack()
                    } catch (error: CancellationException) {
                        throw error
                    } catch (_: Exception) {
                        null
                    } ?: return@launch
                synchronized(lock) {
                    if (slot.state.value.phase == WritePhase.UNCERTAIN) {
                        slot.state.value = slot.state.value.copy(result = value)
                    }
                }
            }
            slot.reconciling = job
            return job
        }
    }

    /** 人工确认：先持久化失效屏障，再删除并同步 marker；失败保留提示。 */
    fun acknowledge(operationId: String): Job = scope.launch {
        val snapshot =
            synchronized(lock) {
                val slot = slots.active().firstOrNull { it.operationId == operationId }
                val command = commands.active().firstOrNull { it.operationId == operationId }
                val marker =
                    recovered.entries.firstOrNull { it.value.operationId == operationId }?.value
                if (
                    !isCurrent() ||
                        (marker == null &&
                            slot?.state?.value?.phase != WritePhase.UNCERTAIN &&
                            command?.state?.value?.phase != WritePhase.UNCERTAIN)
                ) {
                    null
                } else {
                    val tags = slot?.tags.orEmpty() + command?.tags.orEmpty()
                    AcknowledgeSnapshot(slot, command, marker, tags)
                }
            } ?: return@launch
        val (slot, command, marker, tags) = snapshot
        try {
            if (tags.isNotEmpty()) cache.persistInvalidation(account, tags)
            val markerTags = marker?.tags ?: slot?.markerTags ?: command?.markerTags
            cache.writeQueue.run {
                if (!markerTags.isNullOrEmpty()) {
                    cache.invalidationStore.markDigests(
                        account,
                        markerTags,
                        System.currentTimeMillis(),
                    )
                }
                cache.syncCacheStores()
                store.remove(account, operationId)
            }
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            @Suppress("UNCHECKED_CAST") val known = slot as? Slot<Any>
            if (known != null) {
                synchronized(lock) {
                    known.state.value =
                        known.state.value.copy(
                            message = error.message ?: MutationNotSubmitted,
                        )
                }
            }
            @Suppress("UNCHECKED_CAST") val knownCmd = command as? CommandSlot<Any>
            if (knownCmd != null) {
                synchronized(lock) {
                    knownCmd.state.value =
                        knownCmd.state.value.copy(
                            message = error.message ?: MutationNotSubmitted,
                        )
                }
            }
            return@launch
        }
        synchronized(lock) {
            recovered.entries.removeIf { it.value.operationId == operationId }
            slots
                .active()
                .firstOrNull { it.operationId == operationId }
                ?.let { known ->
                    known.operationId = null
                    known.pending = null
                    known.epoch++
                    known.confirmedKnown = false
                    known.requiresFreshRead = true
                    @Suppress("UNCHECKED_CAST") val typed = known as Slot<Any>
                    typed.state.value = WriteState()
                }
            commands
                .active()
                .firstOrNull { it.operationId == operationId }
                ?.let { known ->
                    known.operationId = null
                    known.pending = null
                    @Suppress("UNCHECKED_CAST")
                    (known as CommandSlot<Any>).state.value = CommandState()
                }
        }
        publishPending()
    }

    fun retryRecovery(): Job {
        synchronized(lock) {
            recovering
                ?.takeIf { it.isActive }
                ?.let {
                    return it
                }
        }
        return startRecovery()
    }

    fun <T : Any> beginRead(key: MutationKey<T>): MutationReadStamp =
        synchronized(lock) { beginRead(slot(key)) }

    private fun beginRead(slot: Slot<*>): MutationReadStamp =
        MutationReadStamp(
            generation,
            slot.key.kind,
            slot.key.target,
            slot.epoch,
            ++slot.readSequence,
            slot,
        )

    /**
     * A verified intermediate response owns only the active request's baseline, not a newer intent.
     */
    fun <T : Any> confirmStep(key: MutationKey<T>, confirmed: T) {
        val writes = checkNotNull(ConfirmedWrites.current.get())
        if (!isCurrent()) throw expiredSession()
        val slot = slot(key)
        synchronized(lock) {
            check(slot.operationId == writes.operationId && slot.inFlight)
            slot.epoch++
            slot.confirmedKnown = true
            slot.state.value = slot.state.value.copy(confirmed = confirmed)
            writes.checkpointed = true
        }
    }

    /** Hydration may seed a new slot, but never supersedes a network read or a user intent. */
    fun <T : Any> seedFromCache(key: MutationKey<T>, value: T) {
        if (!isCurrent()) return
        val slot = slot(key)
        synchronized(lock) {
            if (
                slot.epoch == 0L &&
                    !slot.confirmedKnown &&
                    slot.state.value.phase == WritePhase.IDLE
            ) {
                slot.confirmedKnown = true
                slot.state.value = slot.state.value.copy(confirmed = value)
            }
        }
    }

    fun <T : Any> publishConfirmed(
        key: MutationKey<T>,
        stamp: MutationReadStamp,
        value: T,
    ): Boolean {
        if (!isCurrent() || stamp.sessionGeneration != generation) return false
        return synchronized(lock) {
            val slot = slots[slotKey(key.kind, key.target)] ?: return@synchronized false
            if (
                stamp.kind != key.kind ||
                    stamp.target != key.target ||
                    stamp.owner !== slot ||
                    stamp.epoch != slot.epoch ||
                    stamp.sequence != slot.readSequence
            )
                return@synchronized false
            require(slot.key.serializer.descriptor == key.serializer.descriptor) {
                "The same mutation target must use the same serializer"
            }
            @Suppress("UNCHECKED_CAST") val typed = slot as Slot<T>
            typed.confirmedKnown = true
            typed.requiresFreshRead = false
            typed.state.value = typed.state.value.copy(confirmed = value)
            true
        }
    }

    private fun startRecovery(): Job =
        synchronized(lock) {
            recovering = scope.launch {
                try {
                    val markers = store.markers(account)
                    markers
                        .filter { it.phase == MarkerPhase.PREPARED }
                        .forEach { cache.writeQueue.run { store.remove(account, it.operationId) } }
                    val unconfirmed =
                        markers
                            .filter { it.phase == MarkerPhase.MAY_HAVE_SENT }
                            .sortedBy { it.startedAt }
                    synchronized(lock) {
                        for (marker in unconfirmed) {
                            val kind = MutationKindByName[marker.kind] ?: continue
                            val id = slotKey(kind, marker.target)
                            recovered[id] = marker
                            slots[id]?.let { slot ->
                                applyRecovered(slot, marker)
                                slots.retain(slot)
                            }
                            commands[id]?.let { command ->
                                applyRecoveredCommand(command, marker)
                                commands.retain(command)
                            }
                        }
                    }
                    val digests = unconfirmed.flatMap { it.tags }.distinct()
                    if (digests.isNotEmpty()) {
                        cache.writeQueue.run {
                            cache.invalidationStore.markDigests(
                                account,
                                digests,
                                System.currentTimeMillis(),
                            )
                            cache.syncCacheStores()
                        }
                    }
                    publishPending()
                    mutableRecoveryFailed.value = false
                    mutableReady.value = true
                    flushPending()
                } catch (error: CancellationException) {
                    throw error
                } catch (_: Exception) {
                    synchronized(lock) {
                        mutableRecoveryFailed.value = true
                        slots.active().toList().forEach { slot ->
                            val pending = slot.takePending()
                            if (slot.state.value.phase == WritePhase.PENDING) {
                                @Suppress("UNCHECKED_CAST") val typed = slot as Slot<Any>
                                typed.state.value =
                                    typed.state.value.copy(
                                        desired = null,
                                        phase = WritePhase.REJECTED,
                                        message = MutationRecoveryFailed,
                                    )
                            }
                            pending
                                ?.outcome
                                ?.complete(WriteOutcome.Rejected(MutationRecoveryFailed))
                        }
                        commands.active().toList().forEach { cmd ->
                            if (cmd.state.value.phase == WritePhase.PENDING) {
                                @Suppress("UNCHECKED_CAST") val typed = cmd as CommandSlot<Any>
                                typed.state.value =
                                    typed.state.value.copy(
                                        phase = WritePhase.REJECTED,
                                        message = MutationRecoveryFailed,
                                    )
                                typed.pending?.result?.complete(typed.state.value)
                            }
                            cmd.pending = null
                        }
                    }
                    publishPending()
                    mutableReady.value = true
                }
            }
            recovering!!
        }

    private fun <T : Any> applyRecovered(slot: Slot<T>, marker: MutationMarker) {
        val pending = slot.takePending()
        slot.epoch++
        slot.operationId = marker.operationId
        slot.confirmedKnown = false
        slot.markerTags = marker.tags
        slot.startedAt = marker.startedAt
        slot.state.value = WriteState(phase = WritePhase.UNCERTAIN, message = MutationUncertain)
        pending?.outcome?.complete(WriteOutcome.NotSent)
    }

    private fun <R : Any> applyRecoveredCommand(slot: CommandSlot<R>, marker: MutationMarker) {
        slot.operationId = marker.operationId
        slot.markerTags = marker.tags
        slot.startedAt = marker.startedAt
        slot.state.value =
            CommandState(
                phase = WritePhase.UNCERTAIN,
                message = MutationUncertain,
                submissionId = marker.operationId,
            )
        slot.pending?.result?.complete(slot.state.value)
        slot.pending = null
    }

    private fun <T : Any> start(slot: Slot<T>) {
        val pending =
            synchronized(lock) {
                if (slot.inFlight || slot.operationId != null) return
                val next = slot.takePending() ?: return
                slot.inFlight = true
                next
            }
        scope.launch {
            var latest: Pending<T>? = pending
            while (latest != null) {
                val submission = latest
                val stopLoop =
                    try {
                        !perform(slot, submission)
                    } catch (error: CancellationException) {
                        synchronized(lock) {
                            slot.inFlight = false
                            slot.takePending()?.outcome?.complete(WriteOutcome.NotSent)
                        }
                        if (isCurrent()) {
                            if (slot.operationId == null)
                                reject(slot, submission, error, notSent = true)
                            else markUnknown(slot, submission, checkRemote = false)
                        } else submission.outcome?.complete(WriteOutcome.Uncertain)
                        synchronized(lock) { slots.retain(slot) }
                        throw error
                    } catch (error: Exception) {
                        // A failed durability fence must never look like a server rejection.
                        markUnknown(slot, submission)
                        true
                    }
                latest =
                    synchronized(lock) {
                        slot.inFlight = false
                        if (stopLoop) {
                            slot.takePending()?.outcome?.complete(WriteOutcome.NotSent)
                            null
                        } else {
                            val next = slot.takePending()
                            if (next != null) {
                                if (
                                    slot.confirmedKnown &&
                                        next.desired == slot.state.value.confirmed
                                ) {
                                    slot.state.value =
                                        slot.state.value.copy(
                                            desired = null,
                                            phase = WritePhase.IDLE,
                                            message = null,
                                        )
                                    next.outcome?.complete(WriteOutcome.Confirmed)
                                    null
                                } else {
                                    slot.inFlight = true
                                    next
                                }
                            } else {
                                slot.state.value =
                                    slot.state.value.copy(desired = null, phase = WritePhase.IDLE)
                                null
                            }
                        }
                    }
                submission.outcome?.complete(
                    if (stopLoop) WriteOutcome.NotSent else WriteOutcome.Confirmed,
                )
            }
            publishPending()
        }
    }

    private suspend fun <T : Any> perform(slot: Slot<T>, pending: Pending<T>): Boolean {
        if (!isCurrent()) return false
        if (synchronized(lock) { !slot.confirmedKnown || slot.requiresFreshRead }) {
            // 首次无 confirmed：立即显示提交中，强读 baseline；读失败不发送。
            val stamp = beginRead(slot.key)
            val baseline =
                try {
                    pending.readBack()
                } catch (error: CancellationException) {
                    throw error
                } catch (error: Exception) {
                    reject(slot, pending, error, notSent = true)
                    return false
                }
            if (!isCurrent()) return false
            val accepted =
                publishConfirmed(slot.key, stamp, baseline) ||
                    synchronized(lock) {
                        // A tap during baseline I/O changes the intent, not the remote baseline.
                        if (slot.pending != null && stamp.sequence == slot.readSequence) {
                            slot.confirmedKnown = true
                            slot.requiresFreshRead = false
                            slot.state.value = slot.state.value.copy(confirmed = baseline)
                            true
                        } else false
                    }
            if (!accepted) {
                if (synchronized(lock) { slot.pending != null }) {
                    pending.outcome?.complete(WriteOutcome.NotSent)
                    return true
                }
                if (synchronized(lock) { !slot.confirmedKnown }) {
                    reject(slot, pending, MutationRejectedException(MutationNotSubmitted))
                    return false
                }
            }
        }
        synchronized(lock) {
            if (slot.pending != null) {
                pending.outcome?.complete(WriteOutcome.NotSent)
                return true
            }
            if (slot.confirmedKnown && slot.state.value.confirmed == pending.desired) return true
        }
        val key = slot.key
        val operationId = UUID.randomUUID().toString()
        val marker =
            MutationMarker(
                operationId = operationId,
                kind = key.kind.name,
                target = key.target,
                tags = pending.tags.map { it.diskValue() },
                desiredDigest = digest(pending.desired, key.serializer),
                startedAt = System.currentTimeMillis(),
                phase = MarkerPhase.PREPARED,
            )
        try {
            cache.writeQueue.run { store.put(account, marker) }
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            reject(slot, pending, error)
            return false
        }
        synchronized(lock) {
            slot.operationId = operationId
            slot.markerTags = marker.tags
        }
        try {
            // 发送前必须等失效屏障持久完成。
            cache.prepareInvalidation(account, pending.tags)
            cache.writeQueue.run(syncMarkers) {
                store.updatePhase(account, operationId, MarkerPhase.MAY_HAVE_SENT)
            }
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            // 屏障/marker 未完成：请求未发送，回滚并明确失败。
            abortSubmission(slot, pending, operationId, error, notSent = true)
            return false
        }
        val writes = ConfirmedWrites(operationId)
        val confirmed =
            try {
                withContext(ConfirmedWrites.current.asContextElement(writes)) {
                    pending.send(pending.desired)
                }
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                if (writes.checkpointed && isCurrent()) {
                    cache.invalidate(account, pending.tags)
                    publish(pending.tags)
                }
                val outcome = writes.failure(error)
                if (outcome != WriteOutcome.Uncertain) {
                    abortSubmission(
                        slot,
                        pending,
                        operationId,
                        error,
                        outcome == WriteOutcome.NotSent,
                    )
                    return false
                }
                if (writes.checkpointed) persistMarkerInvalidation(pending.tags)
                markUnknown(slot, pending)
                return false
            }
        if (!isCurrent()) {
            pending.outcome?.complete(WriteOutcome.Uncertain)
            return false
        }
        synchronized(lock) {
            slot.epoch++
            slot.confirmedKnown = true
            val queued = slot.pending?.desired?.takeIf { it != confirmed }
            slot.state.value = WriteState(confirmed, queued, WritePhase.PENDING)
        }
        cache.invalidate(account, pending.tags)
        publish(pending.tags)
        try {
            finishMarker(operationId, pending.tags)
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            synchronized(lock) {
                unknown(slot.state.value.phase)
                slot.state.value =
                    WriteState(
                        confirmed = confirmed,
                        phase = WritePhase.UNCERTAIN,
                        message = MutationUncertain,
                    )
                slot.takePending()?.outcome?.complete(WriteOutcome.NotSent)
            }
            publishPending()
            pending.outcome?.complete(WriteOutcome.Uncertain)
            return false
        }
        synchronized(lock) { slot.operationId = null }
        writes.committed()
        return true
    }

    private suspend fun <T : Any> abortSubmission(
        slot: Slot<T>,
        pending: Pending<T>,
        id: String,
        error: Exception,
        notSent: Boolean,
    ) {
        try {
            cache.writeQueue.run { store.remove(account, id) }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (_: Exception) {
            markUnknown(slot, pending, checkRemote = false)
            return
        }
        reject(slot, pending, error, notSent)
    }

    private suspend fun persistMarkerInvalidation(
        tags: Set<CacheTag>,
        operationId: String? = null,
    ) {
        cache.writeQueue.run {
            if (tags.isNotEmpty())
                cache.invalidationStore.mark(account, tags, System.currentTimeMillis())
            cache.syncCacheStores()
            if (operationId != null) store.remove(account, operationId)
        }
    }

    private suspend fun finishMarker(operationId: String, tags: Set<CacheTag>) =
        persistMarkerInvalidation(tags, operationId)

    private fun unknown(previous: WritePhase) {
        if (previous != WritePhase.UNCERTAIN) GithubMetrics.unknown()
    }

    private fun <T : Any> markUnknown(
        slot: Slot<T>,
        pending: Pending<T>,
        checkRemote: Boolean = true,
    ) {
        synchronized(lock) {
            unknown(slot.state.value.phase)
            slot.state.value =
                WriteState(
                    confirmed = slot.state.value.confirmed,
                    desired = pending.desired,
                    phase = WritePhase.UNCERTAIN,
                    message = MutationUncertain,
                )
        }
        publishPending()
        if (checkRemote && isCurrent()) reconcile(slot.key, pending.readBack)
        pending.outcome?.complete(WriteOutcome.Uncertain)
    }

    private fun <T : Any> reject(
        slot: Slot<T>,
        pending: Pending<T>,
        error: Exception,
        notSent: Boolean = false,
    ) {
        val message =
            when (error) {
                is MutationLimitException -> "$MutationNotSubmitted: $MutationLimit"
                else -> if (notSent) MutationNotSubmitted else error.message ?: MutationNotSubmitted
            }
        synchronized(lock) {
            val unsent = slot.takePending()
            slot.operationId = null
            slot.epoch++
            slot.state.value =
                WriteState(
                    confirmed = slot.state.value.confirmed,
                    desired = null,
                    phase = WritePhase.REJECTED,
                    message = message,
                )
            unsent?.outcome?.complete(WriteOutcome.NotSent)
        }
        publishPending()
        pending.outcome?.complete(
            if (notSent) WriteOutcome.NotSent else WriteOutcome.Rejected(message),
        )
    }

    private fun <R : Any> startCommand(slot: CommandSlot<R>) {
        val pending =
            synchronized(lock) {
                if (slot.inFlight || slot.operationId != null) return
                val next = slot.pending ?: return
                slot.pending = null
                slot.inFlight = true
                next
            }
        scope.launch {
            val id = pending.id
            val writes = ConfirmedWrites(id)
            var prepared = false
            var mayHaveSent = false
            var committed = false
            var confirmed: R? = null
            fun finish(phase: WritePhase, message: String? = null) {
                synchronized(lock) {
                    if (phase == WritePhase.UNCERTAIN) unknown(slot.state.value.phase)
                    if (phase != WritePhase.UNCERTAIN) slot.operationId = null
                    slot.inFlight = false
                    slot.state.value = CommandState(confirmed, phase, message, id)
                    pending.result.complete(slot.state.value)
                }
            }
            try {
                if (!isCurrent()) return@launch
                val marker =
                    MutationMarker(
                        id,
                        slot.key.kind.name,
                        slot.key.target,
                        pending.tags.map { it.diskValue() },
                        null,
                        System.currentTimeMillis(),
                        MarkerPhase.PREPARED,
                    )
                cache.writeQueue.run { store.put(account, marker) }
                prepared = true
                synchronized(lock) {
                    slot.operationId = id
                    slot.markerTags = marker.tags
                    slot.startedAt = marker.startedAt
                }
                cache.prepareInvalidation(account, pending.tags)
                cache.writeQueue.run(syncMarkers) {
                    store.updatePhase(account, id, MarkerPhase.MAY_HAVE_SENT)
                }
                mayHaveSent = true
                confirmed =
                    withContext(ConfirmedWrites.current.asContextElement(writes)) { pending.send() }
                if (!isCurrent()) return@launch
                cache.invalidate(account, pending.tags)
                publish(pending.tags)
                finishMarker(id, pending.tags)
                committed = true
            } catch (error: CancellationException) {
                if (isCurrent())
                    finish(
                        if (prepared) WritePhase.UNCERTAIN else WritePhase.REJECTED,
                        if (prepared) MutationUncertain else MutationNotSubmitted,
                    )
                throw error
            } catch (error: Exception) {
                val outcome =
                    if (confirmed == null) writes.failure(error) else WriteOutcome.Uncertain
                val rejected = !mayHaveSent || outcome != WriteOutcome.Uncertain
                val cleared =
                    if (rejected && prepared) {
                        try {
                            cache.writeQueue.run { store.remove(account, id) }
                            true
                        } catch (cancel: CancellationException) {
                            if (isCurrent()) finish(WritePhase.UNCERTAIN, MutationNotSubmitted)
                            throw cancel
                        } catch (_: Exception) {
                            false
                        }
                    } else !prepared
                if (rejected && cleared) {
                    finish(
                        WritePhase.REJECTED,
                        if (error is MutationLimitException) "$MutationNotSubmitted: $MutationLimit"
                        else if (!mayHaveSent || outcome == WriteOutcome.NotSent)
                            MutationNotSubmitted
                        else error.message ?: MutationNotSubmitted,
                    )
                } else {
                    finish(
                        WritePhase.UNCERTAIN,
                        if (rejected) MutationNotSubmitted else MutationUncertain,
                    )
                    if (!rejected && confirmed == null && isCurrent())
                        reconcileCommand(slot.key, pending.readBack)
                }
            } finally {
                if (committed) {
                    try {
                        writes.committed()
                        pending.onConfirmed?.invoke(checkNotNull(confirmed))
                    } finally {
                        finish(WritePhase.IDLE)
                        publishPending()
                    }
                } else publishPending()
            }
        }
    }

    private fun flushPending() {
        val (targets, cmdTargets) =
            synchronized(lock) { slots.active().toList() to commands.active().toList() }
        targets.forEach { slot ->
            val shouldStart =
                synchronized(lock) {
                    !slot.inFlight && slot.operationId == null && slot.pending != null
                }
            if (shouldStart) {
                @Suppress("UNCHECKED_CAST") start(slot as Slot<Any>)
            }
        }
        cmdTargets.forEach { slot ->
            val shouldStart =
                synchronized(lock) {
                    !slot.inFlight && slot.operationId == null && slot.pending != null
                }
            if (shouldStart) {
                @Suppress("UNCHECKED_CAST") startCommand(slot as CommandSlot<Any>)
            }
        }
    }

    private fun publish(tags: Set<CacheTag>) {
        val domains = tags.map { it.domain }.distinct()
        if (domains.isNotEmpty()) cache.changes(account).publish(*domains.toTypedArray())
    }

    private fun publishPending() {
        synchronized(lock) {
            slots.settle()
            commands.settle()
            val result = ArrayList<PendingMutationSummary>()
            for (slot in slots.active()) {
                if (slot.state.value.phase != WritePhase.UNCERTAIN) continue
                val operationId = slot.operationId ?: continue
                result.add(
                    PendingMutationSummary(
                        operationId,
                        slot.key.kind,
                        slot.key.target,
                        slot.startedAt,
                    ),
                )
            }
            for (cmd in commands.active()) {
                if (cmd.state.value.phase != WritePhase.UNCERTAIN) continue
                val operationId = cmd.operationId ?: continue
                result.add(
                    PendingMutationSummary(
                        operationId,
                        cmd.key.kind,
                        cmd.key.target,
                        cmd.startedAt,
                    ),
                )
            }
            for ((key, marker) in recovered) {
                if (slots[key] != null || commands[key] != null) continue
                val kind = MutationKindByName[marker.kind] ?: MutationKind.COMMENT
                result.add(
                    PendingMutationSummary(
                        marker.operationId,
                        kind,
                        marker.target,
                        marker.startedAt,
                    ),
                )
            }
            result.sortWith(compareBy({ it.startedAtMillis }, { it.operationId }))
            mutablePending.value = result
        }
    }

    private data class AcknowledgeSnapshot(
        val slot: Slot<*>?,
        val command: CommandSlot<*>?,
        val marker: MutationMarker?,
        val tags: Set<CacheTag>,
    )

    private fun <T : Any> slot(key: MutationKey<T>): Slot<T> =
        synchronized(lock) {
            val id = slotKey(key.kind, key.target)
            val existing = slots[id]
            val slot =
                if (existing != null) {
                    require(existing.key.serializer.descriptor == key.serializer.descriptor) {
                        "The same mutation target must use the same serializer"
                    }
                    @Suppress("UNCHECKED_CAST") (existing as Slot<T>)
                } else {
                    Slot(id, key).also { slots.add(it) }
                }
            recovered[id]?.let { marker ->
                if (slot.state.value.phase != WritePhase.UNCERTAIN) {
                    applyRecovered(slot, marker)
                }
            }
            slots.retain(slot)
            slot
        }

    private fun <R : Any> commandSlot(key: MutationKey<R>): CommandSlot<R> =
        synchronized(lock) {
            val id = slotKey(key.kind, key.target)
            val existing = commands[id]
            val slot =
                if (existing != null) {
                    require(existing.key.serializer.descriptor == key.serializer.descriptor) {
                        "The same mutation target must use the same serializer"
                    }
                    @Suppress("UNCHECKED_CAST") (existing as CommandSlot<R>)
                } else {
                    CommandSlot(id, key).also { commands.add(it) }
                }
            recovered[id]?.let { marker ->
                if (slot.state.value.phase != WritePhase.UNCERTAIN) {
                    applyRecoveredCommand(slot, marker)
                }
            }
            commands.retain(slot)
            slot
        }

    private fun slotKey(kind: MutationKind, target: String): String = "${kind.name}\u0000$target"

    private fun isCurrent(): Boolean = cache.isCurrent(account, generation)

    private fun <T : Any> digest(value: T, serializer: KSerializer<T>): String =
        MessageDigest.getInstance("SHA-256")
            .digest(json.encodeToString(serializer, value).toByteArray(Charsets.UTF_8))
            .toHexString()

    internal companion object {
        const val MutationUncertain = "Result unconfirmed"
        const val MutationNotSubmitted = "Not submitted"
        const val MutationLimit = "Review unconfirmed actions first"
        const val MutationRecoveryFailed = "Not submitted: unable to recover unconfirmed actions"
        private const val IdleSlotLimit = 64
        private val MutationKindByName = MutationKind.entries.associateBy { it.name }
    }
}
