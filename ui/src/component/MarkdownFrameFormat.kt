package moe.yumeyuka.yumehub.ui.component

// The frame decoder keeps multiple canvases at source size. Over-budget inputs must stay on
// Sketch's normal sampled/platform decoder path rather than allocate unbounded frame buffers.
internal const val MarkdownMaxEncodedAnimationBytes = 8 * 1024 * 1024
internal const val MarkdownMaxAnimationChunks = 16_384
private const val MaxFrames = 4096

internal enum class MarkdownFrameFormat(val mime: String) {
    PNG("image/png"),
    GIF("image/gif"),
    WEBP("image/webp"),
}

internal data class MarkdownFrameHeader(
    val format: MarkdownFrameFormat,
    val width: Int,
    val height: Int,
) {
    fun accepts(bytes: ByteArray): Boolean {
        if (bytes.size > MarkdownMaxEncodedAnimationBytes || readMarkdownFrameHeader(bytes) != this)
            return false
        return when (format) {
            MarkdownFrameFormat.PNG -> validateApng(bytes, width, height)
            MarkdownFrameFormat.GIF -> validateGif(bytes, width, height)
            MarkdownFrameFormat.WEBP -> validateWebp(bytes, width, height)
        }
    }
}

internal fun readMarkdownFrameHeader(bytes: ByteArray): MarkdownFrameHeader? {
    val header =
        when {
            bytes.size >= 24 &&
                bytes.has(0, "\u0089PNG\r\n\u001a\n") &&
                bytes.readInt(8) == 13 &&
                bytes.has(12, "IHDR") ->
                MarkdownFrameHeader(MarkdownFrameFormat.PNG, bytes.readInt(16), bytes.readInt(20))
            bytes.size >= 13 && (bytes.has(0, "GIF87a") || bytes.has(0, "GIF89a")) ->
                MarkdownFrameHeader(
                    MarkdownFrameFormat.GIF,
                    bytes.readLittle(6, 2),
                    bytes.readLittle(8, 2),
                )
            bytes.size >= 30 &&
                bytes.has(0, "RIFF") &&
                bytes.has(8, "WEBPVP8X") &&
                bytes.readLittle(16, 4) == 10 &&
                bytes.u8(20) and 2 != 0 ->
                MarkdownFrameHeader(
                    MarkdownFrameFormat.WEBP,
                    bytes.readLittle(24, 3) + 1,
                    bytes.readLittle(27, 3) + 1,
                )
            else -> return null
        }
    return header.takeIf {
        it.width in 1..4096 && it.height in 1..4096 && it.width * it.height <= 2_097_152
    }
}

private fun ByteArray.u8(i: Int) = this[i].toInt() and 255

private fun ByteArray.has(i: Int, s: String) = s.indices.all { u8(i + it) == s[it].code }

private fun ByteArray.readLittle(i: Int, count: Int): Int {
    var result = 0
    for (n in 0 until count) result = result or (u8(i + n) shl (8 * n))
    return result
}

private fun ByteArray.readInt(i: Int) =
    (u8(i) shl 24) or (u8(i + 1) shl 16) or (u8(i + 2) shl 8) or u8(i + 3)

private fun fits(x: Int, y: Int, w: Int, h: Int, canvasW: Int, canvasH: Int) =
    x >= 0 && y >= 0 && w in 1..canvasW && h in 1..canvasH && x <= canvasW - w && y <= canvasH - h

private fun validateApng(data: ByteArray, width: Int, height: Int): Boolean {
    var pos = 8
    var declared = 0
    var frames = 0
    var sequence = 0
    var seenIdat = false
    var frameHasData = false
    repeat(MarkdownMaxAnimationChunks) {
        if (pos > data.size - 12) return false
        val size = data.readInt(pos)
        if (size < 0 || size > data.size - pos - 12) return false
        val body = pos + 8
        when (data.readInt(pos + 4)) {
            0x49484452 -> if (pos != 8 || size != 13) return false // IHDR
            0x6163544c -> { // acTL
                if (size != 8 || seenIdat || declared != 0) return false
                declared = data.readInt(body)
                if (declared !in 1..MaxFrames || data.readInt(body + 4) < 0) return false
            }
            0x6663544c -> { // fcTL
                if (
                    size != 26 ||
                        frames > 0 && !frameHasData ||
                        ++frames > declared ||
                        data.readInt(body) != sequence++ ||
                        data.u8(body + 24) > 2 ||
                        data.u8(body + 25) > 1 ||
                        !fits(
                            data.readInt(body + 12),
                            data.readInt(body + 16),
                            data.readInt(body + 4),
                            data.readInt(body + 8),
                            width,
                            height,
                        )
                )
                    return false
                if (
                    !seenIdat &&
                        (data.readInt(body + 4) != width || data.readInt(body + 8) != height)
                )
                    return false
                frameHasData = false
            }
            0x49444154 -> { // IDAT: the default image may be separate from the first animation
                // frame.
                if (declared == 0 || frames > 1) return false
                seenIdat = true
                if (frames == 1 && size > 0) frameHasData = true
            }
            0x66644154 -> { // fdAT
                if (size < 4 || !seenIdat || frames == 0 || data.readInt(body) != sequence++)
                    return false
                if (size > 4) frameHasData = true
            }
            0x49454e44 ->
                return size == 0 &&
                    body + 4 == data.size &&
                    seenIdat &&
                    frames == declared &&
                    frames > 0 &&
                    frameHasData
        }
        pos = body + size + 4
    }
    return false
}

private fun validateGif(data: ByteArray, width: Int, height: Int): Boolean {
    var pos = 13
    var frames = 0
    val globalPalette = (data.u8(10) and 128) != 0
    if (globalPalette) pos += 3 shl ((data.u8(10) and 7) + 1)
    fun skipBlocks(): Boolean {
        while (pos < data.size) {
            val length = data.u8(pos++)
            if (length == 0) return true
            pos += length
        }
        return false
    }
    repeat(MarkdownMaxAnimationChunks) {
        if (pos >= data.size) return false
        when (data.u8(pos++)) {
            0x3b -> return frames > 1 && pos == data.size
            0x21 -> {
                if (pos > data.size - 2) return false
                val label = data.u8(pos++)
                val blockLength = data.u8(pos)
                if (
                    label == 0xf9 &&
                        (blockLength != 4 || pos > data.size - 6 || data.u8(pos + 5) != 0) ||
                        label == 0xff && blockLength != 11 ||
                        label == 0x01 && blockLength != 12 ||
                        !skipBlocks()
                )
                    return false
            }
            0x2c -> {
                if (
                    pos > data.size - 10 ||
                        ++frames > MaxFrames ||
                        !fits(
                            data.readLittle(pos, 2),
                            data.readLittle(pos + 2, 2),
                            data.readLittle(pos + 4, 2),
                            data.readLittle(pos + 6, 2),
                            width,
                            height,
                        )
                )
                    return false
                val packed = data.u8(pos + 8)
                pos += 9
                val localPalette = packed and 128 != 0
                if (localPalette) pos += 3 shl ((packed and 7) + 1)
                else if (!globalPalette) return false
                if (
                    pos > data.size - 2 ||
                        data.u8(pos++) !in 2..8 ||
                        data.u8(pos) == 0 ||
                        !skipBlocks()
                )
                    return false
            }
            else -> return false
        }
    }
    return false
}

private fun validateWebp(data: ByteArray, width: Int, height: Int): Boolean {
    if (data.readLittle(4, 4) != data.size - 8) return false
    var pos = 12
    var frames = 0
    var animation = false
    repeat(MarkdownMaxAnimationChunks) {
        if (pos == data.size) return animation && frames > 0
        if (pos > data.size - 8) return false
        val size = data.readLittle(pos + 4, 4)
        val body = pos + 8
        if (size < 0 || size > data.size - body - (size and 1)) return false
        when {
            data.has(pos, "VP8X") -> if (pos != 12 || size != 10) return false
            data.has(pos, "ANIM") -> {
                if (animation || size != 6) return false
                animation = true
            }
            data.has(pos, "ANMF") -> {
                if (
                    !animation ||
                        size < 24 ||
                        ++frames > MaxFrames ||
                        !fits(
                            data.readLittle(body, 3) * 2,
                            data.readLittle(body + 3, 3) * 2,
                            data.readLittle(body + 6, 3) + 1,
                            data.readLittle(body + 9, 3) + 1,
                            width,
                            height,
                        )
                )
                    return false
                var chunk = body + 16
                val end = body + size
                var alpha = false
                var image = false
                while (chunk < end) {
                    if (image || chunk > end - 8) return false
                    val length = data.readLittle(chunk + 4, 4)
                    if (length <= 0 || length > end - chunk - 8 - (length and 1)) return false
                    when {
                        data.has(chunk, "ALPH") && !alpha -> alpha = true
                        data.has(chunk, "VP8 ") || data.has(chunk, "VP8L") && !alpha -> image = true
                        else -> return false
                    }
                    chunk += 8 + length + (length and 1)
                }
                if (!image) return false
            }
        }
        pos = body + size + (size and 1)
    }
    return false
}
