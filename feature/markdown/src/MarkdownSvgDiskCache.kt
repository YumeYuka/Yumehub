package moe.yumeyuka.yumehub.feature.markdown

import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import moe.yumeyuka.markdown.core.SanitizedSvgDocument
import moe.yumeyuka.markdown.core.sanitizeSvgDocument

/**
 * Only sanitized, bounded XML is written. Compiled timelines and bitmaps stay in memory. Call on an
 * IO worker. Revalidate on every read, including after a sanitizer upgrade.
 */
internal class MarkdownSvgDiskCache(
    private val directory: File,
    private val budget: Long = 16L * 1024 * 1024,
    private val now: () -> Long = System::currentTimeMillis,
) {
    private fun file(namespace: String, url: String) =
        File(directory, svgContentHash("svg-v1\n$namespace\n$url") + ".svgc")

    fun read(namespace: String, url: String): SanitizedSvgDocument? {
        val entry = file(namespace, url)
        val markup =
            synchronized(lock) {
                if (!entry.isFile) return null
                try {
                    val length = entry.length() - HeaderBytes
                    if (length !in 1L..MaxBytes.toLong()) throw IOException()
                    DataInputStream(entry.inputStream().buffered()).use { input ->
                        val remaining = input.readLong() - now()
                        if (remaining !in 1..MaxAgeMillis) throw IOException()
                        val digest = input.readUTF()
                        val text =
                            ByteArray(length.toInt())
                                .also(input::readFully)
                                .decodeToString(throwOnInvalidSequence = true)
                        if (input.read() != -1 || svgContentHash(text) != digest)
                            throw IOException()
                        entry.setLastModified(now())
                        text
                    }
                } catch (_: IOException) {
                    entry.delete()
                    return null
                }
            }
        return sanitizeSvgDocument(markup)
            ?: run {
                synchronized(lock) { entry.delete() }
                null
            }
    }

    fun write(namespace: String, url: String, document: SanitizedSvgDocument, ttlMillis: Long) {
        if (ttlMillis <= 0) return
        val bytes = document.markup.encodeToByteArray()
        if (bytes.size !in 1..MaxBytes || bytes.size + HeaderBytes > budget) return
        val hash = svgContentHash(document.markup)
        synchronized(lock) {
            try {
                if (!directory.isDirectory && !directory.mkdirs()) return
                val temp = File.createTempFile("svg-", ".tmp", directory)
                try {
                    DataOutputStream(temp.outputStream().buffered()).use {
                        it.writeLong(now() + ttlMillis.coerceAtMost(MaxAgeMillis))
                        it.writeUTF(hash)
                        it.write(bytes)
                    }
                    Files.move(
                        temp.toPath(),
                        file(namespace, url).toPath(),
                        StandardCopyOption.ATOMIC_MOVE,
                        StandardCopyOption.REPLACE_EXISTING,
                    )
                } finally {
                    temp.delete()
                }
                trim()
            } catch (_: IOException) {
                // A full or evicted cache directory must never turn a valid response into a
                // failure.
            }
        }
    }

    private fun trim() {
        val files = directory.listFiles() ?: return
        val entries =
            files
                .mapNotNull {
                    if (it.extension == "tmp") it.delete()
                    if (it.extension == "svgc") it to it.lastModified() else null
                }
                .sortedByDescending { it.second }
        var retained = 0L
        entries.forEachIndexed { index, (file, _) ->
            val bytes = file.length()
            if (index >= 256 || retained + bytes > budget) file.delete() else retained += bytes
        }
    }

    companion object {
        private val lock = Any()
        private const val MaxAgeMillis = 3_600_000L
        private const val MaxBytes = 1_000_000
        private const val HeaderBytes = 8 + 2 + 64
    }
}
