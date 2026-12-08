package moe.yumeyuka.markdown.compose

import moe.yumeyuka.markdown.core.HtmlElement
import moe.yumeyuka.markdown.core.HtmlText

/**
 * 把解析层已清洗的 SVG 子树还原成可独立解码的文档文本。
 *
 * 解析层已经移除脚本、事件属性、外链动画与非本地引用，这里只负责按 XML 规则序列化， 不重新解释样式或 URL。
 */
internal fun HtmlElement.svgMarkup(): String? {
    if (tag != "svg") return null
    val output = StringBuilder(512)
    appendSvgElement(output, this, root = true)
    return output.toString()
}

private fun appendSvgElement(output: StringBuilder, element: HtmlElement, root: Boolean) {
    val name = element.tag
    if (!SvgName.matches(name)) return
    output.append('<').append(name)
    var hasNamespace = false
    element.attributes.forEach { (key, value) ->
        if (!SvgName.matches(key)) return@forEach
        if (key == "xlink:href" && "href" in element.attributes) return@forEach
        if (key == "xlink:title" && "title" in element.attributes) return@forEach
        // SVG2 单一 href 让 resvg、Chrome 与 AndroidSVG 都不再依赖 xlink 命名空间声明。
        val name =
            when (key) {
                "xlink:href" -> "href"
                "xlink:title" -> "title"
                else -> key
            }
        if (root && name == "xmlns") hasNamespace = true
        output.append(' ').append(name).append("=\"")
        appendSvgEscaped(output, value, attribute = true)
        output.append('"')
    }
    // 独立解码需要根节点声明命名空间；来源文档若已声明则原样保留。
    if (root && !hasNamespace) output.append(" xmlns=\"http://www.w3.org/2000/svg\"")
    if (element.children.isEmpty()) {
        output.append("/>")
        return
    }
    output.append('>')
    element.children.forEach { child ->
        when (child) {
            is HtmlText -> appendSvgEscaped(output, child.text, attribute = false)
            is HtmlElement -> appendSvgElement(output, child, root = false)
        }
    }
    output.append("</").append(name).append('>')
}

private fun appendSvgEscaped(output: StringBuilder, value: String, attribute: Boolean) {
    value.forEach { character ->
        when (character) {
            '&' -> output.append("&amp;")
            '<' -> output.append("&lt;")
            '>' -> output.append("&gt;")
            '"' -> if (attribute) output.append("&quot;") else output.append(character)
            else -> output.append(character)
        }
    }
}

private val SvgName = Regex("[A-Za-z_][A-Za-z0-9_:.\\-]*")
