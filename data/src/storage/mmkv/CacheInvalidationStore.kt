package moe.yumeyuka.yumehub.data.storage.mmkv

import java.security.MessageDigest
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import moe.yumeyuka.yumehub.data.cache.CacheTag
import moe.yumeyuka.yumehub.data.cache.diskDigest
import moe.yumeyuka.yumehub.data.cache.diskDomain
import moe.yumeyuka.yumehub.data.cache.diskIsGlobal
import moe.yumeyuka.yumehub.data.cache.diskValue

/** 持久失效屏障。快照必须与当前 revision 相等；不保存账号、凭据或正文。 */
internal class CacheInvalidationStore(provider: MMKVProvider, private val json: Json) {
    private val storage by lazy { provider.getStorage("cache-invalidation-v1") }
    private val mutex = Mutex()
    private val marks = mutableMapOf<String, Marks>()

    @Serializable
    private data class Marks(
        val subjects: Map<String, Long> = emptyMap(),
        val domainAll: Map<String, Long> = emptyMap(),
        val domainAnySubject: Map<String, Long> = emptyMap(),
        val revision: Long = 0L,
        val floor: Long = 0L,
    )

    suspend fun mark(account: String, tags: Set<CacheTag>, at: Long) =
        markDigests(account, tags.map { it.diskValue() }, at)

    /** 只持有磁盘标签摘要的恢复路径：按原摘要推进同一屏障。 */
    suspend fun markDigests(account: String, diskTags: List<String>, at: Long) {
        if (diskTags.isEmpty()) return
        withContext(Dispatchers.IO) {
            mutex.withLock {
                val key = accountKey(account)
                val current = marks[key] ?: load(key)
                val version = maxOf(at, current.revision + 1L)
                val subjects = LinkedHashMap(current.subjects)
                val all = current.domainAll.toMutableMap()
                val anySubject = current.domainAnySubject.toMutableMap()
                var floor = current.floor
                diskTags.forEach { value ->
                    val domain = diskDomain(value)
                    if (diskIsGlobal(value)) {
                        all[domain] = version
                    } else {
                        val digest = diskDigest(value)
                        subjects.remove(digest)
                        subjects[digest] = version
                        if (subjects.size > MaxSubjects) {
                            val oldest = subjects.entries.iterator()
                            floor = maxOf(floor, oldest.next().value)
                            oldest.remove()
                        }
                        anySubject[domain] = version
                    }
                }
                val next =
                    Marks(
                        subjects = subjects,
                        domainAll = all,
                        domainAnySubject = anySubject,
                        revision = version,
                        floor = floor,
                    )
                check(storage.encode(key, json.encodeToString(Marks.serializer(), next))) {
                    "Unable to persist cache invalidation"
                }
                marks[key] = next
            }
        }
    }

    suspend fun revision(account: String, diskTags: List<String>): Long =
        withContext(Dispatchers.IO) {
            val current = mutex.withLock {
                val key = accountKey(account)
                marks[key] ?: load(key).also { marks[key] = it }
            }
            maxOf(
                current.floor,
                diskTags.maxOfOrNull { value ->
                    val domain = diskDomain(value)
                    val subjectMark = current.subjects[diskDigest(value)] ?: 0L
                    val globalMark = current.domainAll[domain] ?: 0L
                    val anySubject = current.domainAnySubject[domain] ?: 0L
                    maxOf(subjectMark, globalMark, if (diskIsGlobal(value)) anySubject else 0L)
                } ?: 0L,
            )
        }

    fun sync() = storage.sync()

    private fun load(key: String): Marks =
        storage.decodeString(key)?.let { json.decodeFromString(Marks.serializer(), it).ordered() }
            ?: Marks()

    private fun Marks.ordered(): Marks {
        // 旧索引的目标顺序不一定等于 revision 顺序；按最旧版本淘汰且不让屏障后退。
        val sorted = subjects.entries.sortedBy { it.value }
        val excess = (sorted.size - MaxSubjects).coerceAtLeast(0)
        val kept =
            buildMap(sorted.size - excess) {
                for (index in excess until sorted.size) {
                    val (digest, version) = sorted[index]
                    put(digest, version)
                }
            }
        return copy(
            subjects = kept,
            floor = maxOf(floor, sorted.getOrNull(excess - 1)?.value ?: 0L),
        )
    }

    private fun accountKey(account: String): String {
        val digest = MessageDigest.getInstance("SHA-256")
        digest.update(account.trim().lowercase(Locale.ROOT).toByteArray(Charsets.UTF_8))
        return "marks:${digest.digest().toHexString()}"
    }

    private companion object {
        const val MaxSubjects = 256
    }
}
