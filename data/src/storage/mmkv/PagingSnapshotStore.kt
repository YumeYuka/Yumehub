package moe.yumeyuka.yumehub.data.storage.mmkv

import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.decodeFromStream

/** 保存实际分页边界；不能从经过过滤、去重后的条数推断下一页。 */
@Serializable
data class PagingSnapshotPage<T>(
    val items: List<T>,
    val prevKey: Int?,
    val nextKey: Int?,
    val pageSize: Int,
    val updatedAt: Long,
    val page: Int = 1,
    val totalCount: Int? = null,
    val requestCursor: String? = null,
    val nextCursor: String? = null,
    val pageCursors: Map<Int, String?> = emptyMap(),
)

class PagingSnapshotStore
internal constructor(
    internal val disk: SnapshotStore,
    private val json: Json,
) {
    internal data class Frame<T>(val page: PagingSnapshotPage<T>, val bytes: Int)

    @OptIn(ExperimentalSerializationApi::class)
    internal suspend fun <T : Any> load(
        session: String,
        key: String,
        serializer: KSerializer<T>,
        revision: Long,
        tags: List<String>,
        valid: () -> Boolean,
    ): Frame<T>? {
        val response = disk.load(session, key, valid) ?: return null
        if (response.revision != revision || response.tags != tags) return null
        val page =
            json.decodeFromStream(
                PagingSnapshotPage.serializer(serializer),
                response.payload.inputStream(),
            )
        return Frame(page, response.payload.size)
    }

    internal fun <T : Any> encode(serializer: KSerializer<T>, page: PagingSnapshotPage<T>) =
        disk.encode(PagingSnapshotPage.serializer(serializer), page)

    internal companion object {
        fun key(session: String, query: String, pageSize: Int, serializer: KSerializer<*>): String =
            SnapshotStore.key(
                session,
                "page",
                "1",
                query,
                pageSize.toString(),
                serializer.descriptor.toString(),
            )
    }
}
