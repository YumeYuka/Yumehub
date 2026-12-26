package moe.yumeyuka.yumehub.data.storage.mmkv

import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.OutputStream
import java.nio.file.Files
import java.nio.file.StandardCopyOption.ATOMIC_MOVE
import java.nio.file.StandardCopyOption.REPLACE_EXISTING
import java.security.MessageDigest
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.decodeFromStream
import kotlinx.serialization.json.encodeToStream
import moe.yumeyuka.yumehub.data.cache.GithubMetrics

/** 可重建快照共用的私有文件池。索引是唯一提交点；孤立正文不会被恢复。 */
@OptIn(ExperimentalSerializationApi::class)
internal class SnapshotStore(
    private val directory: File,
    private val json: Json,
    private val before: (Operation, File) -> Unit = { _, _ -> },
) {
    internal enum class Operation {
        Write,
        Move,
        Delete,
    }

    internal data class Response(
        val payload: ByteArray,
        val tags: List<String>,
        val revision: Long,
        val checkedAt: Long,
        val updatedAt: Long,
        val etag: String?,
    )

    @Serializable
    private data class Entry(
        val key: String,
        val session: String,
        val kind: String,
        val body: String,
        val bytes: Int,
        val updatedAt: Long,
        val checkedAt: Long,
        val revision: Long,
        val etag: String?,
        val tags: List<String>,
    )

    @Serializable private data class Index(val version: Int, val entries: List<Entry>)

    private val mutex = Mutex()
    private val index = directory.resolve("index.json")
    private val nextIndex = directory.resolve("index.pending")
    private val nextBody = directory.resolve("body.pending")
    private var initialized = false
    private var indexed = false
    private var entries = LinkedHashMap<String, Entry>()
    private var bodyBytes = 0L
    private var touches = 0
    private var newest: String? = null

    fun <T> encode(serializer: KSerializer<T>, value: T): ByteArray? {
        val body = BodyBuffer()
        return try {
            json.encodeToStream(serializer, value, BoundedOutput(body, MaxBody))
            body.result()
        } catch (_: IOException) {
            null
        } catch (_: IllegalArgumentException) {
            null
        }
    }

    /** 内存候选只计量，不分配用于落盘的正文缓冲区。 */
    fun <T> measure(serializer: KSerializer<T>, value: T, limit: Int): Long {
        val counter = BoundedOutput(null, limit)
        return try {
            json.encodeToStream(serializer, value, counter)
            (limit - counter.remaining).toLong()
        } catch (_: IOException) {
            0L
        } catch (_: IllegalArgumentException) {
            0L
        }
    }

    suspend fun load(session: String, key: String, valid: () -> Boolean): Response? =
        onDisk(null) {
            if (!valid()) return@onDisk null
            val entry = entries[key] ?: return@onDisk null
            if (entry.session != sessionDigest(session)) return@onDisk null
            val file = directory.resolve(entry.body)
            if (!file.isFile || file.length() != entry.bytes.toLong()) return@onDisk null
            val payload = ByteArray(entry.bytes)
            file.inputStream().use { input ->
                var offset = 0
                while (offset < payload.size) {
                    val count = input.read(payload, offset, payload.size - offset)
                    if (count < 0) return@onDisk null
                    offset += count
                }
                if (input.read() != -1) return@onDisk null
            }
            if (!valid()) return@onDisk null
            accessed(entry, valid)
            if (!valid()) return@onDisk null
            Response(
                payload,
                entry.tags,
                entry.revision,
                entry.checkedAt,
                entry.updatedAt,
                entry.etag,
            )
        }

    suspend fun save(
        session: String,
        key: String,
        kind: String,
        payload: ByteArray,
        updatedAt: Long,
        checkedAt: Long,
        revision: Long,
        etag: String?,
        tags: List<String>,
        valid: () -> Boolean,
    ): Boolean {
        val saved =
            if (payload.size !in 1..MaxBody || !digestPattern.matches(key) || kind !in kinds) false
            else
                onDisk(false) {
                    if (!valid()) return@onDisk false
                    val sessionDigest = sessionDigest(session)
                    val old = entries[key]
                    if (
                        old != null &&
                            (old.session != sessionDigest ||
                                old.kind != kind ||
                                old.revision > revision)
                    ) {
                        return@onDisk false
                    }
                    if (!cleanOrphans() || indexLength() > MaxIndex) return@onDisk false
                    if (!reserve(old, payload.size, valid)) return@onDisk false

                    val body = directory.resolve("body-${UUID.randomUUID()}")
                    val entry =
                        Entry(
                            key,
                            sessionDigest,
                            kind,
                            body.name,
                            payload.size,
                            updatedAt,
                            checkedAt,
                            revision,
                            etag,
                            tags,
                        )
                    val replacement = LinkedHashMap(entries)
                    replacement.remove(key)
                    replacement[key] = entry
                    try {
                        if (!valid()) return@onDisk false
                        write(nextBody, MaxBody) { it.write(payload) }
                        move(nextBody, body)
                        if (!commit(replacement, valid)) return@onDisk false
                        if (old != null) delete(directory.resolve(old.body))
                        true
                    } finally {
                        delete(nextBody)
                        if (entries[key]?.body != body.name) delete(body)
                    }
                }
        if (saved) GithubMetrics.admitted() else GithubMetrics.rejected()
        return saved
    }

    suspend fun touch(
        session: String,
        key: String,
        checkedAt: Long,
        revision: Long,
        etag: String?,
        valid: () -> Boolean,
    ): Boolean =
        onDisk(false) {
            if (!valid()) return@onDisk false
            val entry = entries[key] ?: return@onDisk false
            if (entry.session != sessionDigest(session) || entry.revision != revision)
                return@onDisk false
            val body = directory.resolve(entry.body)
            if (!body.isFile || body.length() != entry.bytes.toLong()) return@onDisk false
            if (entry.checkedAt == checkedAt && entry.etag == etag) {
                accessed(entry, valid)
                return@onDisk valid()
            }
            val replacement = LinkedHashMap(entries)
            replacement.remove(key)
            replacement[key] = entry.copy(checkedAt = checkedAt, etag = etag)
            commit(replacement, valid)
        }

    private fun accessed(entry: Entry, valid: () -> Boolean) {
        if (newest == entry.key) return
        entries.remove(entry.key)
        entries[entry.key] = entry
        newest = entry.key
        if (++touches >= TouchBatch) commit(entries, valid)
    }

    suspend fun remove(session: String, key: String, valid: () -> Boolean): Boolean =
        onDisk(false) {
            if (!valid()) return@onDisk false
            val entry = entries[key] ?: return@onDisk true
            if (entry.session != sessionDigest(session)) return@onDisk true
            drop(listOf(entry), valid)
        }

    suspend fun clearOtherSessions(session: String, valid: () -> Boolean) {
        onDisk(false) {
            if (!valid()) return@onDisk false
            val keep = sessionDigest(session)
            drop(entries.values.filter { it.session != keep }, valid)
        }
    }

    private fun sessionDigest(session: String): String = key("session", session)

    private suspend fun <T> onDisk(fallback: T, action: () -> T): T =
        withContext(Dispatchers.IO) {
            mutex.withLock {
                try {
                    open()
                    action()
                } catch (_: IOException) {
                    fallback
                }
            }
        }

    private fun open() {
        if (initialized && indexed == index.isFile) return
        val restored = LinkedHashMap<String, Entry>()
        var bytes = 0L
        val saved =
            if (index.isFile && index.length() in 1L..MaxIndex.toLong()) {
                try {
                    index.inputStream().use { json.decodeFromStream(Index.serializer(), it) }
                } catch (_: IllegalArgumentException) {
                    null
                }
            } else null
        indexed = index.isFile
        if (saved?.version == Version && saved.entries.size <= MaxEntries) {
            val bodies = HashSet<String>()
            for (entry in saved.entries) {
                if (!validMetadata(entry)) continue
                val file = directory.resolve(entry.body)
                if (!file.isFile || file.length() != entry.bytes.toLong()) continue
                if (
                    entry.key in restored ||
                        !bodies.add(entry.body) ||
                        bytes + entry.bytes > MaxBodies
                )
                    continue
                restored[entry.key] = entry
                bytes += entry.bytes
            }
        } else if (indexed && delete(index)) {
            indexed = false
        }
        entries = restored
        bodyBytes = bytes
        touches = 0
        initialized = true
        val files = files()
        if (GithubMetrics.enabled) GithubMetrics.peak(files.sumOf(File::length))
        newest = restored.values.lastOrNull()?.key
        cleanOrphans(files)
    }

    private fun validMetadata(entry: Entry): Boolean =
        digestPattern.matches(entry.key) &&
            digestPattern.matches(entry.session) &&
            entry.kind in kinds &&
            bodyPattern.matches(entry.body) &&
            entry.bytes in 1..MaxBody

    private fun reserve(old: Entry?, size: Int, valid: () -> Boolean): Boolean {
        var bytes = bodyBytes + size - (old?.bytes ?: 0)
        var count = entries.size + if (old == null) 1 else 0
        if (bytes <= MaxBodies && count <= MaxEntries) return true
        val victims = ArrayList<Entry>()
        for (victim in entries.values) {
            if (victim == old) continue
            victims.add(victim)
            bytes -= victim.bytes
            count--
            if (bytes <= MaxBodies && count <= MaxEntries) break
        }
        if (!drop(victims, valid)) return false
        repeat(victims.size) { GithubMetrics.evicted() }
        // 先提交不含淘汰项的索引，再回收旧文件；删不动时不借用临时文件预算。
        return cleanOrphans()
    }

    private fun drop(victims: List<Entry>, valid: () -> Boolean): Boolean {
        if (victims.isEmpty()) return valid()
        val replacement = LinkedHashMap(entries)
        for (entry in victims) replacement.remove(entry.key)
        if (!commit(replacement, valid)) return false
        for (entry in victims) delete(directory.resolve(entry.body))
        return true
    }

    private fun commit(replacement: LinkedHashMap<String, Entry>, valid: () -> Boolean): Boolean {
        if (!valid() || indexLength() > MaxIndex || !delete(nextIndex)) return false
        try {
            write(nextIndex, MaxIndex) {
                json.encodeToStream(
                    Index.serializer(),
                    Index(Version, replacement.values.toList()),
                    it,
                )
            }
            if (!valid()) return false
            move(nextIndex, index, valid)
            indexed = true
            entries = replacement
            bodyBytes = replacement.values.sumOf { it.bytes.toLong() }
            newest = replacement.values.lastOrNull()?.key
            touches = 0
            return true
        } catch (_: IOException) {
            return false
        } finally {
            delete(nextIndex)
        }
    }

    private fun write(file: File, limit: Int, content: (OutputStream) -> Unit) {
        Files.createDirectories(directory.toPath())
        try {
            before(Operation.Write, file)
            FileOutputStream(file).use {
                content(BoundedOutput(it, limit))
                it.fd.sync()
            }
        } finally {
            if (GithubMetrics.enabled) {
                directory.listFiles()?.let { files ->
                    GithubMetrics.peak(files.sumOf(File::length))
                }
            }
        }
    }

    private fun move(source: File, target: File, valid: () -> Boolean = { true }) {
        before(Operation.Move, target)
        if (!valid()) throw IOException("Snapshot expired before commit")
        Files.move(source.toPath(), target.toPath(), ATOMIC_MOVE, REPLACE_EXISTING)
    }

    private fun indexLength(): Long = index.length()

    private fun files(): Array<File> =
        directory.listFiles()
            ?: if (!directory.exists()) emptyArray()
            else throw IOException("Snapshot directory unavailable")

    private fun cleanOrphans(files: Array<File> = files()): Boolean {
        val bodies = entries.values.associateBy { it.body }
        var clean = true
        for (file in files) {
            if (file == index) continue
            val entry = bodies[file.name]
            if ((entry == null || file.length() != entry.bytes.toLong()) && !delete(file))
                clean = false
        }
        return clean
    }

    private fun delete(file: File): Boolean {
        if (!file.exists()) return true
        return try {
            before(Operation.Delete, file)
            Files.deleteIfExists(file.toPath())
            true
        } catch (_: IOException) {
            false
        }
    }

    private class BoundedOutput(private val target: OutputStream?, limit: Int) : OutputStream() {
        var remaining = limit
            private set

        override fun write(b: Int) {
            reserve(1)
            target?.write(b)
        }

        override fun write(b: ByteArray, off: Int, len: Int) {
            reserve(len)
            target?.write(b, off, len)
        }

        private fun reserve(bytes: Int) {
            if (bytes > remaining) throw IOException("Snapshot exceeds size budget")
            remaining -= bytes
        }
    }

    private class BodyBuffer : ByteArrayOutputStream() {
        override fun write(b: Int) {
            grow(count + 1)
            super.write(b)
        }

        override fun write(b: ByteArray, off: Int, len: Int) {
            grow(count + len)
            super.write(b, off, len)
        }

        private fun grow(size: Int) {
            if (size > buf.size) buf = buf.copyOf(maxOf(size, buf.size * 2).coerceAtMost(MaxBody))
        }

        fun result(): ByteArray = if (count == buf.size) buf else toByteArray()
    }

    companion object {
        private const val Version = 1
        private const val MaxEntries = 128
        private const val MaxBody = 1024 * 1024
        private const val MaxBodies = 14L * MaxBody
        private const val MaxIndex = MaxBody / 2
        private const val TouchBatch = 16
        private val digestPattern = Regex("[0-9a-f]{64}")
        private val bodyPattern = Regex("body-[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}")
        private val kinds = setOf("resource", "page")

        // 长度前缀避免分隔符碰撞；磁盘键不暴露账号、URL 或资源名。
        fun key(vararg parts: String): String {
            val digest = MessageDigest.getInstance("SHA-256")
            for (part in parts) {
                val bytes = part.toByteArray(Charsets.UTF_8)
                val length = bytes.size
                digest.update((length ushr 24).toByte())
                digest.update((length ushr 16).toByte())
                digest.update((length ushr 8).toByte())
                digest.update(length.toByte())
                digest.update(bytes)
            }
            return digest.digest().toHexString()
        }
    }
}
