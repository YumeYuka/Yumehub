package moe.yumeyuka.yumehub.data.storage.mmkv

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import moe.yumeyuka.yumehub.data.cache.CacheTag
import moe.yumeyuka.yumehub.data.cache.DataDomain
import moe.yumeyuka.yumehub.data.cache.diskValue
import org.junit.Assert.assertEquals
import org.junit.Test

class CacheInvalidationStoreTest {
    @Test
    fun overflowPersistsTheOldestRevisionAsAnAccountWideFloor() = runBlocking {
        val storage = MemoryStorage()
        val provider = MMKVProvider.inMemory { storage }
        val store = CacheInvalidationStore(provider, Json)
        val oldest = CacheTag(DataDomain.Work, "work-0")
        val remaining = (1..256).map { CacheTag(DataDomain.Work, "work-$it") }
        val untouched = CacheTag(DataDomain.Repositories, "untouched")
        val globalWork = CacheTag(DataDomain.Work)

        store.mark("alice", setOf(oldest), 100L)
        store.mark("alice", remaining.toSet(), 99L)
        store.sync()

        val accountKey = storage.allKeys().single()
        val marks =
            Json.parseToJsonElement(checkNotNull(storage.decodeString(accountKey))).jsonObject
        assertEquals(256, marks.getValue("subjects").jsonObject.size)

        val reopened = CacheInvalidationStore(provider, Json)
        assertEquals(100L, reopened.revision("ALICE", listOf(oldest.diskValue())))
        assertEquals(100L, reopened.revision("alice", listOf(untouched.diskValue())))
        assertEquals(100L, reopened.revision("alice", emptyList()))
        assertEquals(101L, reopened.revision("alice", listOf(remaining.first().diskValue())))
        assertEquals(101L, reopened.revision("alice", listOf(globalWork.diskValue())))
        assertEquals(0L, reopened.revision("bob", listOf(oldest.diskValue())))

        reopened.mark("alice", setOf(globalWork), 98L)
        assertEquals(102L, reopened.revision("alice", listOf(oldest.diskValue())))
        assertEquals(100L, reopened.revision("alice", listOf(untouched.diskValue())))
    }
}
