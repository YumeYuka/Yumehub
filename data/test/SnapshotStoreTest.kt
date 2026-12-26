package moe.yumeyuka.yumehub.data.storage.mmkv

import java.io.File
import java.io.IOException
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class SnapshotStoreTest {
    @get:Rule val temporary = TemporaryFolder()

    @Test
    fun trimsOldestOf129AcrossKindsAndSessions() = runBlocking {
        val pool = Pool()
        val disk = pool.disk()
        val sessions = listOf("a", "b", "c")
        repeat(128) { i ->
            assertTrue(
                disk.put(sessions[i % 3], "$i", kind = if (i % 2 == 0) "page" else "resource"),
            )
            pool.checkUsage()
        }
        assertNotNull(disk.get("a", "0"))
        assertTrue(disk.put("c", "128"))
        pool.checkUsage()
        assertEquals(128, pool.bodies().size)
        val reopened = pool.disk()
        assertNotNull(reopened.get("a", "0"))
        assertNull(reopened.get("b", "1"))
        assertNotNull(reopened.get("c", "2"))
        assertNotNull(reopened.get("c", "128"))
        assertNull(reopened.load("b", diskKey("a", "0"), current))
    }

    @Test
    fun byteQuotaIncludesBothIndexesAndBothBodiesWhileReplacing() = runBlocking {
        val pool = Pool()
        val disk = pool.disk()
        val body = ByteArray(MiB) { 'x'.code.toByte() }
        val largeValidator = "v".repeat(MiB / 2 - 8192)
        val sessions = listOf("a", "b", "c")
        repeat(14) { i ->
            assertTrue(
                disk.put(
                    sessions[i % 3],
                    "$i",
                    payload = body,
                    etag = if (i == 13) largeValidator else null,
                ),
            )
            pool.checkUsage()
        }
        assertEquals(14L * MiB, pool.bodies().sumOf(File::length))
        assertTrue(disk.put("b", "13", payload = body, etag = largeValidator, revision = 2))
        pool.checkUsage()
        assertEquals(15L * MiB, pool.bodiesWhenBothIndexesExist)
        assertTrue("实际峰值 ${pool.peak}", pool.peak > 16L * MiB - 16 * 1024)
        assertEquals(14, pool.bodies().size)
        assertEquals(2L, disk.get("b", "13")?.revision)

        assertTrue(disk.put("c", "14", payload = body))
        pool.checkUsage()
        assertNull(disk.get("a", "0"))
        assertNotNull(disk.get("b", "1"))
        assertNotNull(disk.get("c", "14"))
        assertEquals(14L * MiB, pool.bodies().sumOf(File::length))
        val names = pool.bodies().map { it.name }.toSet()
        assertFalse(disk.put("c", "14", payload = ByteArray(MiB + 1)))
        assertEquals(names, pool.bodies().map { it.name }.toSet())
    }

    @Test
    fun streamsUtf8UntilExactlyOneMiB() = runBlocking {
        val pool = Pool()
        val disk = pool.disk()
        val serializer = String.serializer()
        val exact = "é".repeat((MiB - 2) / 2)
        val encoded = checkNotNull(disk.encode(serializer, exact))
        assertEquals(MiB, encoded.size)
        assertNull(disk.encode(serializer, exact + "a"))
        assertTrue(disk.put("a", "boundary", encoded))
        pool.checkUsage()
        assertArrayEquals(encoded, pool.disk().get("a", "boundary")?.payload)
    }

    @Test
    fun restartsFromOldIndexAfterInterruptedReplacement() = runBlocking {
        val pool = Pool()
        var interrupt = false
        val disk = pool.disk { op, file ->
            if (interrupt && op == SnapshotStore.Operation.Move && file.name == "index.json") {
                assertEquals(2, pool.bodies().size)
                assertTrue(pool.directory.resolve("index.pending").isFile)
                throw IOException("interrupted before index replace")
            }
            if (interrupt && op == SnapshotStore.Operation.Delete)
                throw IOException("process stopped before cleanup")
        }
        assertTrue(disk.put("a", "key", byteArrayOf(1)))
        interrupt = true
        assertFalse(disk.put("a", "key", byteArrayOf(2), revision = 2))
        pool.checkUsage()
        assertEquals(2, pool.bodies().size)
        assertTrue(pool.directory.resolve("index.pending").isFile)
        val reopened = pool.disk()
        assertArrayEquals(byteArrayOf(1), reopened.get("a", "key")?.payload)
        assertEquals(1, pool.bodies().size)
        assertFalse(pool.directory.resolve("index.pending").exists())
    }

    @Test
    fun committedIndexWinsOverAnUndeletableOldBody() = runBlocking {
        val pool = Pool()
        var undeletable: File? = null
        val disk = pool.disk { op, file ->
            if (op == SnapshotStore.Operation.Delete && file == undeletable)
                throw IOException("can't delete old body")
        }
        assertTrue(disk.put("a", "key", byteArrayOf(1)))
        undeletable = pool.bodies().single()
        assertTrue(disk.put("a", "key", byteArrayOf(2), revision = 2))
        assertEquals(2, pool.bodies().size)
        val reopened = pool.disk()
        assertArrayEquals(byteArrayOf(2), reopened.get("a", "key")?.payload)
        assertEquals(1, pool.bodies().size)
        assertFalse(checkNotNull(undeletable).exists())
    }

    @Test
    fun deleteFailurePreventsAdmissionWithoutRestoringTheEviction() = runBlocking {
        val pool = Pool()
        var blocked: File? = null
        val disk = pool.disk { op, file ->
            if (op == SnapshotStore.Operation.Delete && file == blocked)
                throw IOException("can't reclaim file")
        }
        val body = ByteArray(MiB)
        assertTrue(disk.put("a", "oldest", body))
        blocked = pool.bodies().single()
        repeat(13) { assertTrue(disk.put("b", "$it", body)) }
        assertFalse(disk.put("c", "new", body))
        pool.checkUsage()
        assertTrue(checkNotNull(blocked).isFile)
        assertEquals(14, pool.bodies().size)
        assertNull(disk.get("a", "oldest"))
        assertNull(disk.get("c", "new"))
        blocked = null
        val reopened = pool.disk()
        assertNull(reopened.get("a", "oldest"))
        assertTrue(reopened.put("c", "new", body))
        assertEquals(14, pool.bodies().size)
    }

    @Test
    fun diskFullAndLargeIndexAreOptionalFailuresAndDoNotPublishPartialData() = runBlocking {
        val pool = Pool()
        var failWrite = false
        val disk = pool.disk { op, file ->
            if (failWrite && op == SnapshotStore.Operation.Write && file.name == "body.pending") {
                file.writeBytes(byteArrayOf(42))
                pool.checkUsage()
                throw IOException("ENOSPC")
            }
        }
        assertTrue(disk.put("a", "key", byteArrayOf(1)))
        failWrite = true
        assertFalse(disk.put("a", "key", byteArrayOf(2), revision = 2))
        assertFalse(pool.directory.resolve("body.pending").exists())
        failWrite = false
        assertFalse(disk.put("a", "key", byteArrayOf(2), revision = 2, etag = "x".repeat(MiB / 2)))
        pool.checkUsage()
        assertEquals(1, pool.bodies().size)
        assertArrayEquals(byteArrayOf(1), pool.disk().get("a", "key")?.payload)
    }

    @Test
    fun confirmationRevisionAndSessionAreRecheckedBeforeChangingIndex() = runBlocking {
        val pool = Pool()
        var changed = false
        var valid = true
        val disk = pool.disk { op, file ->
            if (changed && op == SnapshotStore.Operation.Move && file.name == "index.json")
                valid = false
        }
        val key = diskKey("a", "key")
        assertTrue(disk.put("a", "key", byteArrayOf(1), revision = 4, etag = "old"))
        assertFalse(disk.put("a", "key", byteArrayOf(2), revision = 3))
        assertFalse(disk.touch("a", key, 30L, 3L, "stale", current))
        val body = pool.bodies().single()
        assertTrue(disk.touch("a", key, 30L, 4L, "new", current))
        assertEquals(body, pool.bodies().single())
        val touched = checkNotNull(pool.disk().get("a", "key"))
        assertEquals(30L, touched.checkedAt)
        assertEquals(10L, touched.updatedAt)
        assertEquals("new", touched.etag)
        assertArrayEquals(byteArrayOf(1), touched.payload)

        changed = true
        assertFalse(disk.put("a", "key", byteArrayOf(2), revision = 5, valid = { valid }))
        assertFalse(valid)
        assertNull(disk.load("a", key) { valid })
        assertEquals(4L, pool.disk().get("a", "key")?.revision)
        pool.checkUsage()
    }

    @Test
    fun unreadableIndexesAndIncompleteBodiesAreMisses() = runBlocking {
        val pool = Pool()
        val index = pool.directory.resolve("index.json")
        assertTrue(pool.disk().put("a", "key", byteArrayOf(1, 2)))
        pool.bodies().single().writeBytes(byteArrayOf(1))
        assertNull(pool.disk().get("a", "key"))
        assertTrue(pool.bodies().isEmpty())

        assertTrue(pool.disk().put("a", "key"))
        index.writeText("{broken")
        assertNull(pool.disk().get("a", "key"))
        assertTrue(pool.bodies().isEmpty())

        assertTrue(pool.disk().put("a", "key"))
        index.writeText(index.readText().replace("\"version\":1", "\"version\":999"))
        assertNull(pool.disk().get("a", "key"))
        assertTrue(pool.bodies().isEmpty())

        val disk = pool.disk()
        assertTrue(disk.put("a", "key"))
        assertTrue(pool.directory.deleteRecursively())
        assertNull(disk.get("a", "key"))
        assertTrue(disk.put("a", "recreated"))
        assertNotNull(disk.get("a", "recreated"))
    }

    @Test
    fun storedIdentityIsScopedAndOnlyDigestsAreVisible() = runBlocking {
        val pool = Pool()
        val disk = pool.disk()
        val session = "private-session"
        val request = "private-query"
        assertNotEquals(SnapshotStore.key("ab", "c"), SnapshotStore.key("a", "bc"))
        assertTrue(disk.put(session, request))
        assertTrue(disk.put("second", request))
        val index = pool.directory.resolve("index.json").readText()
        assertFalse(index.contains(session))
        assertFalse(index.contains(request))
        assertTrue(disk.remove("second", diskKey(session, request), current))
        assertNotNull(disk.get(session, request))
        disk.clearOtherSessions("second") { false }
        assertNotNull(disk.get(session, request))
        disk.clearOtherSessions("second", current)
        val reopened = pool.disk()
        assertNull(reopened.get(session, request))
        assertNotNull(reopened.get("second", request))
        assertEquals(1, pool.bodies().size)
    }

    private inner class Pool {
        val directory = temporary.newFolder()
        var peak = 0L
            private set

        var bodiesWhenBothIndexesExist = 0L
            private set

        fun disk(hook: (SnapshotStore.Operation, File) -> Unit = { _, _ -> }): SnapshotStore =
            SnapshotStore(directory, Json) { operation, file ->
                checkUsage()
                hook(operation, file)
            }

        fun bodies(): List<File> =
            directory.listFiles().orEmpty().filter { it.name.startsWith("body-") }

        fun checkUsage() {
            val files = directory.listFiles().orEmpty()
            val used = files.sumOf(File::length)
            peak = maxOf(peak, used)
            assertTrue("目录使用 $used 字节", used <= 16L * MiB)
            for (file in files) {
                val limit = if (file.name.startsWith("index.")) MiB / 2 else MiB
                assertTrue("${file.name} 使用 ${file.length()} 字节", file.length() <= limit)
            }
            if (files.any { it.name == "index.json" } && files.any { it.name == "index.pending" }) {
                bodiesWhenBothIndexesExist =
                    maxOf(bodiesWhenBothIndexesExist, bodies().sumOf(File::length))
            }
        }
    }

    private suspend fun SnapshotStore.put(
        session: String,
        id: String,
        payload: ByteArray = byteArrayOf(1),
        kind: String = "resource",
        etag: String? = null,
        revision: Long = 1L,
        valid: () -> Boolean = current,
    ): Boolean =
        save(
            session,
            diskKey(session, id),
            kind,
            payload,
            10L,
            20L,
            revision,
            etag,
            emptyList(),
            valid,
        )

    private suspend fun SnapshotStore.get(session: String, id: String): SnapshotStore.Response? =
        load(session, diskKey(session, id), current)

    private fun diskKey(session: String, id: String): String =
        SnapshotStore.key(session, "test", "1", id)

    private companion object {
        const val MiB = 1024 * 1024
        val current: () -> Boolean = { true }
    }
}
