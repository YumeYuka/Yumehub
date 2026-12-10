package moe.yumeyuka.markdown.compose

import androidx.compose.ui.graphics.Color
import kotlin.math.roundToInt

/**
 * 解析 HTML `color` / `background-color` 的常见写法。
 *
 * 未知函数或 `var(--…)` 返回 null，让调用方保留继承样式，而不是猜测主题值。
 */
internal fun parseNativeHtmlColor(raw: String): Color? {
    val value = raw.trim().lowercase()
    if (value.isEmpty()) return null
    if (value == "transparent") return Color.Transparent
    if (value.startsWith('#')) return parseHexColor(value.drop(1))
    val functional = CssFunctionalColor.matchEntire(value) ?: return NamedColors[value]
    val parts = functional.groupValues[1].split(',', '/').map(String::trim)
    if (parts.size != 3 && parts.size != 4) return null
    val channels =
        parts.take(3).map { part ->
            val channel =
                if (part.endsWith('%')) {
                    val percent = part.dropLast(1).toFloatOrNull() ?: return null
                    percent / 100f * 255f
                } else {
                    part.toFloatOrNull() ?: return null
                }
            channel.coerceIn(0f, 255f).roundToInt()
        }
    val alpha =
        parts.getOrNull(3)?.let { part ->
            val number = part.removeSuffix("%").toFloatOrNull() ?: return null
            (if (part.endsWith('%')) number / 100f else number).coerceIn(0f, 1f)
        } ?: 1f
    return Color(channels[0], channels[1], channels[2], (alpha * 255f).roundToInt())
}

private fun parseHexColor(digits: String): Color? {
    fun nibble(index: Int): Int = digits[index].digitToIntOrNull(16) ?: -1
    return when (digits.length) {
        3,
        4 -> {
            val r = nibble(0)
            val g = nibble(1)
            val b = nibble(2)
            val a = if (digits.length == 4) nibble(3) else 15
            if (r < 0 || g < 0 || b < 0 || a < 0) null else Color(r * 17, g * 17, b * 17, a * 17)
        }
        6,
        8 -> {
            val r0 = nibble(0)
            val r1 = nibble(1)
            val g0 = nibble(2)
            val g1 = nibble(3)
            val b0 = nibble(4)
            val b1 = nibble(5)
            val a0 = if (digits.length == 8) nibble(6) else 15
            val a1 = if (digits.length == 8) nibble(7) else 15
            if ((r0 or r1 or g0 or g1 or b0 or b1 or a0 or a1) < 0) null
            else Color((r0 shl 4) or r1, (g0 shl 4) or g1, (b0 shl 4) or b1, (a0 shl 4) or a1)
        }
        else -> null
    }
}

private val CssFunctionalColor = Regex("rgba?\\((.*)\\)")

private val NamedColors: Map<String, Color> =
    mapOf(
        "black" to Color(0xFF000000),
        "silver" to Color(0xFFC0C0C0),
        "gray" to Color(0xFF808080),
        "grey" to Color(0xFF808080),
        "white" to Color(0xFFFFFFFF),
        "maroon" to Color(0xFF800000),
        "red" to Color(0xFFFF0000),
        "purple" to Color(0xFF800080),
        "fuchsia" to Color(0xFFFF00FF),
        "magenta" to Color(0xFFFF00FF),
        "green" to Color(0xFF008000),
        "lime" to Color(0xFF00FF00),
        "olive" to Color(0xFF808000),
        "yellow" to Color(0xFFFFFF00),
        "navy" to Color(0xFF000080),
        "blue" to Color(0xFF0000FF),
        "teal" to Color(0xFF008080),
        "aqua" to Color(0xFF00FFFF),
        "cyan" to Color(0xFF00FFFF),
        "orange" to Color(0xFFFFA500),
        "pink" to Color(0xFFFFC0CB),
        "brown" to Color(0xFFA52A2A),
        "gold" to Color(0xFFFFD700),
        "indigo" to Color(0xFF4B0082),
        "violet" to Color(0xFFEE82EE),
    )
