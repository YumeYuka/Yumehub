package moe.yumeyuka.markdown.core

import java.io.StringReader
import java.util.Locale
import javax.xml.parsers.SAXParserFactory
import org.jsoup.Jsoup
import org.jsoup.nodes.Element
import org.jsoup.parser.Parser
import org.xml.sax.Attributes
import org.xml.sax.InputSource
import org.xml.sax.SAXException
import org.xml.sax.helpers.DefaultHandler

private const val MaxSvgBytes = 1_000_000
private const val MaxEmbeddedFontBytes = 262_144

private fun isWellFormedSvgXml(source: String): Boolean = runCatching {
    val factory =
        SAXParserFactory.newInstance().apply {
            isNamespaceAware = true
            isValidating = false
        }
    val handler =
        object : DefaultHandler() {
            private var depth = 0
            private var count = 0

            override fun resolveEntity(publicId: String?, systemId: String?): InputSource =
                InputSource(StringReader(""))

            override fun startElement(
                uri: String?,
                localName: String?,
                qName: String?,
                attributes: Attributes?,
            ) {
                if (++count > 20_000 || ++depth > 129) throw SAXException("SVG tree limit exceeded")
            }

            override fun endElement(uri: String?, localName: String?, qName: String?) {
                depth--
            }

            override fun error(exception: org.xml.sax.SAXParseException) {
                throw exception
            }

            override fun fatalError(exception: org.xml.sax.SAXParseException) {
                throw exception
            }
        }
    factory.newSAXParser().parse(InputSource(StringReader(source)), handler)
    true
}
    .getOrDefault(false)

/** Validates, sanitizes, classifies, and extracts the intrinsic metadata for one SVG source. */
fun sanitizeSvgDocument(source: String): SanitizedSvgDocument? {
    val trimmed = source.removePrefix("\uFEFF")
    if (
        trimmed.isBlank() ||
            trimmed.exceedsUtf8Limit(MaxSvgBytes) ||
            trimmed.any { it.code < 0x09 } ||
            trimmed.contains("<!ENTITY", true)
    )
        return null
    // Exporters commonly emit an external SVG DTD. Strip its declaration before either parser:
    // no external subset is loaded, and internal subsets/entities are never accepted.
    val doctype =
        Regex(
            "<!DOCTYPE\\s+svg(?:\\s+(?:PUBLIC\\s+['\"][^'\"<>\\[\\]]*['\"]\\s+['\"][^'\"<>\\[\\]]*['\"]|SYSTEM\\s+['\"][^'\"<>\\[\\]]*['\"]))?\\s*>",
            RegexOption.IGNORE_CASE,
        )
    val xml = trimmed.replace(doctype, "")
    if (xml.contains("<!DOCTYPE", true) || !isWellFormedSvgXml(xml)) return null
    val parser = Parser.xmlParser()
    val document = runCatching { Jsoup.parse(xml, "", parser) }.getOrNull() ?: return null
    document.outputSettings().prettyPrint(false)
    if (parser.errors.isNotEmpty()) return null
    val root =
        document.children().singleOrNull()?.takeIf { it.normalName() == "svg" } ?: return null
    if (!validateSvgTree(root)) return null
    val browserRequired = booleanArrayOf(false)
    sanitizeSvgSubtree(root, browserRequired)
    root.attr("xmlns", "http://www.w3.org/2000/svg")
    val styles =
        root
            .attr("style")
            .split(';')
            .mapNotNull { declaration ->
                val separator = declaration.indexOf(':')
                if (separator < 0) null
                else
                    declaration.substring(0, separator).trim() to
                        declaration.substring(separator + 1).trim()
            }
            .toMap()
    val width = svgLength(styles["width"] ?: root.attr("width"))
    val height = svgLength(styles["height"] ?: root.attr("height"))
    val viewBox = parseSvgViewBox(root.attr("viewBox"))
    val markup = root.outerHtml()
    if (markup.exceedsUtf8Limit(MaxSvgBytes)) return null
    return SanitizedSvgDocument(markup, width, height, viewBox, browserRequired[0])
}

private fun sanitizeSvgSubtree(root: Element, browserRequired: BooleanArray) {
    val pending = ArrayDeque<Element>()
    pending.add(root)
    while (pending.isNotEmpty()) {
        val element = pending.removeLast()
        val tag = element.normalName()
        if (tag == "foreignobject") {
            sanitizeSvgAttributes(element)
            sanitizeForeignHtmlChildren(element, browserRequired)
            val hasContent =
                element.children().isNotEmpty() || element.textNodes().any { !it.isBlank }
            if (!hasContent) {
                element.remove()
            } else {
                browserRequired[0] = true
            }
            continue
        }
        if (!isAllowedSvgTag(tag)) {
            element.remove()
            continue
        }
        sanitizeSvgAttributes(element)
        if (tag == "style") {
            val cleaned = sanitizeSvgCss(element.wholeText(), browserRequired)
            if (cleaned.isBlank()) element.remove() else element.text(cleaned)
            continue
        }
        if (
            tag.startsWith("animate") ||
                tag == "set" ||
                requiresBrowserForStyle(element.attr("style"))
        ) {
            browserRequired[0] = true
        }
        element.childNodes().toList().forEach { child ->
            when (child) {
                is Element -> pending.add(child)
                is org.jsoup.nodes.TextNode -> Unit
                else -> child.remove()
            }
        }
    }
}

private fun sanitizeForeignHtmlChildren(container: Element, browserRequired: BooleanArray) {
    val pending = ArrayDeque<Element>()
    container.childNodes().toList().forEach { child ->
        when (child) {
            is Element -> pending.add(child)
            is org.jsoup.nodes.TextNode -> Unit
            else -> child.remove()
        }
    }
    while (pending.isNotEmpty()) {
        val element = pending.removeLast()
        val tag = element.normalName()
        if (tag == "svg") {
            sanitizeSvgSubtree(element, browserRequired)
            continue
        }
        if (tag == "style") {
            sanitizeForeignHtmlAttributes(element)
            val cleaned = sanitizeSvgCss(element.wholeText(), browserRequired)
            if (cleaned.isBlank()) element.remove() else element.text(cleaned)
            continue
        }
        if (tag == "a") {
            val children = element.childNodes().toList()
            element.unwrap()
            children.forEach { child ->
                when (child) {
                    is Element -> pending.add(child)
                    is org.jsoup.nodes.TextNode -> Unit
                    else -> child.remove()
                }
            }
            continue
        }
        if (tag !in SafeForeignHtmlTags) {
            element.remove()
            continue
        }
        sanitizeForeignHtmlAttributes(element)
        if (requiresBrowserForStyle(element.attr("style"))) {
            browserRequired[0] = true
        }
        element.childNodes().toList().forEach { child ->
            when (child) {
                is Element -> pending.add(child)
                is org.jsoup.nodes.TextNode -> Unit
                else -> child.remove()
            }
        }
    }
}

private fun sanitizeForeignHtmlAttributes(element: Element) {
    val tag = element.normalName()
    element.attributes().asList().forEach { attribute ->
        val name = attribute.key.lowercase(Locale.ROOT)
        var value = attribute.value
        val allowed =
            name in SafeForeignHtmlAttributes ||
                ((name.startsWith("aria-") || name.startsWith("data-")) &&
                    name.all { it in 'a'..'z' || it in '0'..'9' || it in "_-" })
        val keep =
            when {
                !allowed || name.startsWith("on") -> false
                name == "xmlns" -> value == "http://www.w3.org/1999/xhtml"
                name == "style" -> {
                    value = cleanStyle(value, svg = true)
                    value.isNotEmpty()
                }
                name == "src" -> tag == "img" && isSafeSvgDataImage(value)
                else -> isSafeSvgPresentationValue(value)
            }
        element.removeAttr(attribute.key)
        if (keep) element.attr(name, value)
    }
}

private fun requiresBrowserForStyle(declarations: String): Boolean =
    declarations.isNotEmpty() && BrowserCssFeatures.containsMatchIn(declarations)

private val BrowserCssFeatures =
    Regex(
        "(?:^|;)\\s*(?:animation(?:-|:)|--[A-Za-z0-9_-]+\\s*:|transform-origin\\s*:|transform-box\\s*:|mix-blend-mode\\s*:|filter\\s*:)|var\\s*\\(",
        RegexOption.IGNORE_CASE,
    )

private val SafeForeignHtmlTags =
    setOf(
        "div",
        "span",
        "p",
        "h1",
        "h2",
        "h3",
        "h4",
        "h5",
        "h6",
        "br",
        "hr",
        "strong",
        "b",
        "em",
        "i",
        "u",
        "s",
        "small",
        "sub",
        "sup",
        "code",
        "pre",
        "ul",
        "ol",
        "li",
        "dl",
        "dt",
        "dd",
        "table",
        "thead",
        "tbody",
        "tfoot",
        "tr",
        "th",
        "td",
        "section",
        "header",
        "footer",
        "article",
        "main",
        "aside",
        "figure",
        "figcaption",
        "blockquote",
        "center",
        "mark",
        "abbr",
        "kbd",
        "samp",
        "var",
        "time",
        "img",
    )

private val SafeForeignHtmlAttributes =
    setOf(
        "xmlns",
        "id",
        "class",
        "style",
        "lang",
        "dir",
        "title",
        "role",
        "width",
        "height",
        "colspan",
        "rowspan",
        "align",
        "valign",
        "alt",
        "src",
    )

private val SvgMediaQuery = Regex("@media\\s+[A-Za-z0-9_\\s():.,\\-/]+", RegexOption.IGNORE_CASE)

private fun validateSvgTree(root: Element): Boolean {
    val pending = ArrayDeque<Pair<org.jsoup.nodes.Node, Int>>()
    pending.add(root to 0)
    var count = 0
    while (pending.isNotEmpty()) {
        val (node, depth) = pending.removeLast()
        if (++count > 20_000 || depth > 128) return false
        node.childNodes().forEach { pending.add(it to depth + 1) }
    }
    return true
}

private fun sanitizeSvgCss(raw: String, browserRequired: BooleanArray): String {
    if (raw.length > MaxSvgBytes || raw.any { it == '<' || it == '\\' }) return ""
    val css = stripSvgCssComments(raw)
    val out = StringBuilder()
    for ((selector, body) in svgCssBlocks(css)) {
        when {
            selector.equals("@font-face", true) -> {
                val declarations = sanitizeSvgFontFace(body)
                if (declarations.isNotBlank()) {
                    out.append("@font-face {").append(declarations).append("} ")
                    browserRequired[0] = true
                }
            }
            selector.matches(SvgMediaQuery) && !selector.contains("url(", ignoreCase = true) -> {
                val nested = sanitizeSvgCss(body, browserRequired)
                if (nested.isNotBlank()) {
                    out.append(selector).append(" {").append(nested).append("} ")
                    browserRequired[0] = true
                }
            }
            selector.matches(
                Regex(
                    "@(?:-webkit-)?keyframes\\s+[A-Za-z_][-A-Za-z0-9_]*",
                    RegexOption.IGNORE_CASE,
                ),
            ) -> {
                val frames = StringBuilder()
                for ((step, declarations) in svgCssBlocks(body)) {
                    if (
                        !step.matches(
                            Regex(
                                "(?:from|to|(?:100|[0-9]{1,2})(?:\\.[0-9]+)?%)(?:\\s*,\\s*(?:from|to|(?:100|[0-9]{1,2})(?:\\.[0-9]+)?%))*",
                            ),
                        )
                    )
                        continue
                    val cleaned = cleanStyle(declarations, svg = true, keyframe = true)
                    if (cleaned.isNotEmpty())
                        frames.append(step).append(" {").append(cleaned).append("} ")
                }
                if (frames.isNotEmpty()) {
                    out.append(selector).append(" {").append(frames).append("} ")
                    browserRequired[0] = true
                }
            }
            isAllowedSvgSelector(selector) -> {
                val declarations = cleanStyle(body, svg = true)
                if (declarations.isNotBlank()) {
                    out.append(selector).append(" {").append(declarations).append("} ")
                    if (requiresBrowserForStyle(declarations)) browserRequired[0] = true
                }
            }
        }
    }
    return out.toString().trim()
}

/**
 * Quotes and balanced braces delimit rules; unsupported statement at-rules cannot eat the next
 * rule.
 */
private fun svgCssBlocks(css: String): Sequence<Pair<String, String>> = sequence {
    var pos = 0
    while (pos < css.length) {
        var start = pos
        var open = -1
        var quote: Char? = null
        while (pos < css.length) {
            val ch = css[pos]
            if (quote != null) {
                if (ch == quote) quote = null
            } else
                when (ch) {
                    '\'',
                    '"' -> quote = ch
                    ';' -> start = pos + 1
                    '{' -> {
                        open = pos
                        break
                    }
                }
            pos++
        }
        if (open < 0) break
        var depth = 1
        pos++
        while (pos < css.length && depth > 0) {
            val ch = css[pos]
            if (quote != null) {
                if (ch == quote) quote = null
            } else
                when (ch) {
                    '\'',
                    '"' -> quote = ch
                    '{' -> depth++
                    '}' -> depth--
                }
            pos++
        }
        if (depth != 0 || quote != null) break
        yield(css.substring(start, open).trim() to css.substring(open + 1, pos - 1))
    }
}

private fun sanitizeSvgFontFace(css: String): String {
    val declarations =
        splitSvgDeclarations(css).mapNotNull { part ->
            val split = part.indexOf(':')
            if (split < 1) return@mapNotNull null
            val name = part.substring(0, split).trim().lowercase(Locale.ROOT)
            val value = part.substring(split + 1).trim()
            if (name == "src") {
                val match =
                    Regex(
                            "url\\(\\s*(['\"]?)(data:(?:font/(?:ttf|otf|woff|woff2)|application/(?:font-woff|vnd.ms-fontobject));base64,([A-Za-z0-9+/]+={0,2}))\\1\\s*\\)(?:\\s+format\\(\\s*(['\"])(?:woff2?|truetype|opentype|embedded-opentype)\\4\\s*\\))?",
                            RegexOption.IGNORE_CASE,
                        )
                        .matchEntire(value) ?: return@mapNotNull null
                val encoded = match.groupValues[3]
                val decodedSize =
                    encoded.length.toLong() / 4 * 3 - encoded.takeLast(2).count { it == '=' }
                if (encoded.length % 4 != 0 || decodedSize > MaxEmbeddedFontBytes)
                    return@mapNotNull null
            } else if (
                name !in setOf("font-family", "font-style", "font-weight") ||
                    value.length > 128 ||
                    cleanStyle("$name: $value", svg = true).isEmpty()
            )
                return@mapNotNull null
            "$name: $value"
        }
    return if (declarations.any { it.startsWith("src:") }) declarations.joinToString("; ") else ""
}

internal fun splitSvgDeclarations(css: String): List<String> {
    val result = ArrayList<String>()
    var start = 0
    var depth = 0
    var quote: Char? = null
    var escaped = false
    css.forEachIndexed { index, character ->
        if (quote != null) {
            if (!escaped && character == quote) quote = null
            escaped = !escaped && character == '\\'
        } else
            when (character) {
                '\'',
                '"' -> quote = character
                '(' -> depth++
                ')' -> if (depth > 0) depth--
                ';' ->
                    if (depth == 0) {
                        result += css.substring(start, index)
                        start = index + 1
                    }
            }
    }
    result += css.substring(start)
    return result
}

/** CSS comments are whitespace, except inside quoted font names and other string values. */
internal fun stripSvgCssComments(css: String): String {
    if (!css.contains("/*")) return css
    val out = StringBuilder(css.length)
    var pos = 0
    var quote: Char? = null
    var escaped = false
    while (pos < css.length) {
        val ch = css[pos]
        if (quote != null) {
            out.append(ch)
            if (!escaped && ch == quote) quote = null
            escaped = !escaped && ch == '\\'
            pos++
        } else if (ch == '/' && pos + 1 < css.length && css[pos + 1] == '*') {
            val end = css.indexOf("*/", pos + 2)
            if (end < 0) return ""
            out.append(' ')
            pos = end + 2
        } else {
            if (ch == '\'' || ch == '"') quote = ch
            out.append(ch)
            pos++
        }
    }
    return out.toString()
}

private fun svgLength(value: String): Float? {
    val match =
        Regex(
                "([+]?(?:[0-9]+(?:\\.[0-9]*)?|\\.[0-9]+)(?:[eE][+-]?[0-9]+)?)\\s*(px|pt|pc|in|cm|mm|q)?",
                RegexOption.IGNORE_CASE,
            )
            .matchEntire(value.trim().removeSuffix("!important").trim()) ?: return null
    val scale =
        when (match.groupValues[2].lowercase(Locale.ROOT)) {
            "pt" -> 96.0 / 72
            "pc" -> 16.0
            "in" -> 96.0
            "cm" -> 96.0 / 2.54
            "mm" -> 96.0 / 25.4
            "q" -> 96.0 / 101.6
            else -> 1.0
        }
    return (match.groupValues[1].toDoubleOrNull()?.times(scale)?.toFloat())?.takeIf {
        it.isFinite() && it > 0f
    }
}

private fun parseSvgViewBox(value: String): SvgViewBox? {
    val tokens = value.trim().split(Regex("[,\\s]+"))
    if (tokens.size != 4) return null
    val numbers = tokens.map { it.toFloatOrNull()?.takeIf(Float::isFinite) ?: return null }
    if (numbers[2] <= 0f || numbers[3] <= 0f) return null
    return SvgViewBox(numbers[0], numbers[1], numbers[2], numbers[3])
}

internal fun sanitizeSvgStylesheet(css: String): String = sanitizeSvgCss(css, booleanArrayOf(false))
