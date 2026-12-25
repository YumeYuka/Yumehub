package moe.yumeyuka.yumehub.data.repository

import java.util.Locale
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import moe.yumeyuka.yumehub.data.api.dto.CollaborationFilterOptions

/** 仓库筛选选项按账号会话缓存；并发读取共享请求，容量不足只淘汰最久未使用项。 */
internal class FilterOptionsCache(
    private val ttlMillis: Long = 5 * 60 * 1000L,
    private val maxEntries: Int = 32,
    private val clock: () -> Long = System::currentTimeMillis,
) {
    private data class Key(
        val account: String,
        val owner: String,
        val name: String,
        val generation: Long,
    )

    private class Entry(val fetchedAt: Long, val value: CollaborationFilterOptions)

    private val entries = LinkedHashMap<Key, Entry>(16, 0.75f, true)
    private val requests = mutableMapOf<Key, CompletableDeferred<CollaborationFilterOptions?>>()
    private val lock = Any()

    init {
        require(ttlMillis >= 0L)
        require(maxEntries > 0)
    }

    suspend fun get(
        account: String,
        owner: String,
        name: String,
        generation: Long,
        load: suspend () -> CollaborationFilterOptions,
    ): CollaborationFilterOptions {
        val key =
            Key(
                account.trim().lowercase(Locale.ROOT),
                owner.lowercase(Locale.ROOT),
                name.lowercase(Locale.ROOT),
                generation,
            )
        // The first reader can leave the screen while another reader still needs the options.
        repeat(2) {
            currentCoroutineContext().ensureActive()
            read(key, load)?.let {
                return it
            }
        }
        throw GithubPageException()
    }

    private suspend fun read(
        key: Key,
        load: suspend () -> CollaborationFilterOptions,
    ): CollaborationFilterOptions? {
        var ownsRequest = false
        val request =
            synchronized(lock) {
                entries[key]?.let { entry ->
                    val age = clock() - entry.fetchedAt
                    if (age >= 0L && age < ttlMillis) return entry.value
                    entries.remove(key)
                }
                requests[key]
                    ?: CompletableDeferred<CollaborationFilterOptions?>().also {
                        requests[key] = it
                        ownsRequest = true
                    }
            }
        if (!ownsRequest) return request.await()
        try {
            val value = load()
            currentCoroutineContext().ensureActive()
            val current =
                synchronized(lock) {
                    if (!requests.remove(key, request)) return@synchronized null
                    entries[key] = Entry(clock(), value)
                    while (entries.size > maxEntries) entries.remove(entries.keys.first())
                    value
                }
            request.complete(current)
            return current
        } catch (error: Throwable) {
            synchronized(lock) { requests.remove(key, request) }
            if (error is CancellationException) request.complete(null)
            else request.completeExceptionally(error)
            throw error
        }
    }

    suspend fun invalidate(owner: String, name: String) {
        fun matches(key: Key) = key.owner.equals(owner, true) && key.name.equals(name, true)
        synchronized(lock) {
            entries.keys.removeAll(::matches)
            requests.keys.removeAll(::matches)
        }
    }
}
