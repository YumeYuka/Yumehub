package moe.yumeyuka.yumehub.data.storage.mmkv

import java.io.File
import java.nio.file.Files
import java.util.concurrent.ConcurrentHashMap
import kotlinx.serialization.json.Json

private val temporaryRoot by lazy {
    Files.createTempDirectory("github-cache-tests").toFile().also { root ->
        Runtime.getRuntime().addShutdownHook(Thread { root.deleteRecursively() })
    }
}

internal fun testSnapshots(
    json: Json,
    directory: File = Files.createTempDirectory(temporaryRoot.toPath(), "snapshots").toFile(),
): PagingSnapshotStore = PagingSnapshotStore(SnapshotStore(directory, json), json)

internal open class MemoryStorage : KeyValueStorage {
    private val values = ConcurrentHashMap<String, Any>()

    override fun decodeString(key: String) = values[key] as? String

    override fun encode(key: String, value: String) = store(key, value)

    override fun decodeBool(key: String, defaultValue: Boolean) =
        values[key] as? Boolean ?: defaultValue

    override fun encode(key: String, value: Boolean) = store(key, value)

    override fun decodeFloat(key: String, defaultValue: Float) =
        values[key] as? Float ?: defaultValue

    override fun encode(key: String, value: Float) = store(key, value)

    override fun decodeInt(key: String, defaultValue: Int) = values[key] as? Int ?: defaultValue

    override fun encode(key: String, value: Int) = store(key, value)

    @Suppress("UNCHECKED_CAST")
    override fun decodeStringSet(key: String) = values[key] as? Set<String>

    override fun encode(key: String, value: Set<String>) = store(key, value)

    private fun store(key: String, value: Any): Boolean {
        values[key] = value
        return true
    }

    override fun removeValueForKey(key: String) {
        values.remove(key)
    }

    override fun removeValuesForKeys(keys: Array<String>) = keys.forEach(::removeValueForKey)

    override fun allKeys() = values.keys.toTypedArray()

    override fun getValueActualSize(key: String) = decodeString(key)?.encodeToByteArray()?.size ?: 0

    override fun sync() = Unit
}
