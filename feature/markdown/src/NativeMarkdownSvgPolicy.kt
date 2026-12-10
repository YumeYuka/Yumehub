package moe.yumeyuka.yumehub.feature.markdown

import java.security.MessageDigest
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

internal data class SvgPixelSize(val width: Int, val height: Int)

internal fun svgPixelSize(cssWidth: Float, cssHeight: Float, density: Float): SvgPixelSize {
    val scale = min(density.toDouble(), 2048.0 / max(cssWidth, cssHeight).toDouble())
    return SvgPixelSize(
        max(1, (cssWidth * scale).roundToInt()),
        max(1, (cssHeight * scale).roundToInt()),
    )
}

internal fun svgBoundarySize(cssPixels: Float): Int = max(1, cssPixels.roundToInt())

internal fun svgContentHash(markup: String): String {
    val digest = MessageDigest.getInstance("SHA-256").digest(markup.toByteArray(Charsets.UTF_8))
    val alphabet = "0123456789abcdef"
    return buildString(64) {
        digest.forEach { byte ->
            val value = byte.toInt() and 255
            append(alphabet[value ushr 4])
            append(alphabet[value and 15])
        }
    }
}

internal fun svgCacheKey(markup: String, pixels: SvgPixelSize): String =
    "${svgContentHash(markup)}:${pixels.width}x${pixels.height}"

internal fun svgCacheKeyFromHash(hash: String, pixels: SvgPixelSize): String =
    "$hash:${pixels.width}x${pixels.height}"

/**
 * Keep the original SVG's CSS coordinate viewport fixed, then fit that entire viewport. Resizing
 * the source root to 100% changes text coordinates in SVGs without a viewBox. The trusted outer
 * viewport scales uniformly (including fonts), not the source root.
 */
internal fun svgViewportHtml(
    markup: String,
    cssWidth: Float,
    cssHeight: Float,
    dark: Boolean = false,
): String {
    val htmlMarkup = restoreCssChildCombinatorsInStyle(markup)
    val colorScheme = if (dark) "dark" else "light"
    return """<!doctype html>
<html><head>
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">
<meta name="color-scheme" content="$colorScheme">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; font-src data:; img-src data:; base-uri 'none'; form-action 'none'">
<style>
html,body{margin:0!important;padding:0!important;width:100%!important;height:100%!important;overflow:hidden!important;overscroll-behavior:none!important;background:transparent!important;-webkit-text-size-adjust:none!important;text-size-adjust:none!important;-webkit-user-select:none!important;user-select:none!important;-webkit-touch-callout:none!important}
body>svg>foreignObject>#yume-svg-viewport>svg{width:100%;height:100%;display:block}
</style></head><body>
<svg xmlns="http://www.w3.org/2000/svg" width="100%" height="100%" viewBox="0 0 $cssWidth $cssHeight" preserveAspectRatio="xMidYMid meet" style="position:absolute!important;inset:0!important;width:100%!important;height:100%!important;display:block!important;visibility:visible!important;opacity:1!important;transform:none!important;animation:none!important;font-size:16px!important">
<foreignObject x="0" y="0" width="$cssWidth" height="$cssHeight" style="x:0!important;y:0!important;width:${cssWidth}px!important;height:${cssHeight}px!important;display:block!important;visibility:visible!important;opacity:1!important;transform:none!important;animation:none!important">
<div xmlns="http://www.w3.org/1999/xhtml" id="yume-svg-viewport" style="display:block!important;width:${cssWidth}px!important;height:${cssHeight}px!important;font:initial!important;visibility:visible!important;opacity:1!important;transform:none!important;animation:none!important">$htmlMarkup</div>
</foreignObject></svg></body></html>"""
}

private val StyleElementPattern =
    Regex(
        "(<style\\b[^>]*>)(.*?)(</style>)",
        setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL),
    )

private fun restoreCssChildCombinatorsInStyle(markup: String): String {
    if (!markup.contains("&gt;") || !markup.contains("<style", ignoreCase = true)) return markup
    return StyleElementPattern.replace(markup) { match ->
        match.groupValues[1] + match.groupValues[2].replace("&gt;", ">") + match.groupValues[3]
    }
}
