package moe.yumeyuka.markdown.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class MathAndMermaidTest {
    @Test
    fun proseDelimitersLeavePricesEscapesAndCodeAlone() {
        val html =
            """<p>Price $5 to $10, \$12. Formula &#36;x_i^2$ and \(a+b\). <code>&#36;x$</code></p>
            <p>$$\frac{1}{2}$$</p><pre>&#36;x$</pre>"""
        val (p, display, pre) =
            GithubHtmlParser.parse(html).children.filterIsInstance<HtmlElement>()
        val children = p.children.filterIsInstance<HtmlElement>()
        assertEquals(
            listOf(HtmlMath("x_i^2", false), HtmlMath("a+b", false)),
            children.mapNotNull { it.semantic.math },
        )
        assertEquals("code", children.last().tag)
        assertEquals(
            HtmlMath("""\frac{1}{2}""", true),
            (display.children.single() as HtmlElement).semantic.math,
        )
        assertIs<HtmlText>(pre.children.single())
    }

    @Test
    fun mathFenceAndInlineRendererKeepDifferentLayoutModes() {
        val html =
            """<pre><code class="language-math">\begin{bmatrix}1 &amp; \sqrt[3]{x}\\0 &amp; 1\end{bmatrix}</code></pre>
            <math-renderer class="js-inline-math"><span class="math">\(x_i^2\)</span></math-renderer>"""
        val (block, inline) = GithubHtmlParser.parse(html).children.filterIsInstance<HtmlElement>()
        val math = assertNotNull(block.semantic.math)
        assertTrue(math.display)
        val matrix = assertIs<MathExpression.Delimited>(parseMathExpression(math.source))
        val rows = assertIs<MathExpression.Grid>(matrix.body).rows
        assertEquals(2, rows.size)
        assertEquals(MathExpression.Text("3"), assertIs<MathExpression.Root>(rows[0][1]).degree)
        assertEquals(HtmlMath("x_i^2", false), inline.semantic.math)
    }

    @Test
    fun nestedEquationsKeepLimitsAndRejectIncompleteInput() {
        assertNotNull(parseMathExpression("""\sum_{i=1}^n \left(\frac{x_i}{n}\right)^2"""))
        assertNotNull(
            parseMathExpression("""f(x)=\begin{cases}x & x \ge 0\\ -x & x < 0\end{cases}"""),
        )
        assertNotNull(
            parseMathExpression(
                """\begin{aligned}x&=1\\y&=\left|a\rightarrow b\right|\end{aligned}""",
            ),
        )
        assertNull(parseMathExpression("""\begin{matrix}a&b\\c\end{matrix}"""))
        assertNull(parseMathExpression("""\left(x"""))
        assertNull(parseMathExpression("""\sqrt[3{x}"""))
        assertNull(parseMathExpression("""\input{file}"""))
        assertNull(parseMathExpression("""\left(""".repeat(32) + "x" + """\right)""".repeat(32)))
    }

    @Test
    fun branchesAndRetryEdgesSurviveGithubHtml() {
        val html =
            """<pre lang="mermaid">flowchart TD
            start-here([开始]) --&gt; B{通过?}
            B -- 是 --&gt; C &amp; D
            C &amp; D ==&gt; E((结束))
            B --&gt;|否| start-here
            B -.-&gt; E</pre>"""
        val block = GithubHtmlParser.parse(html).children.single() as HtmlElement
        val diagram =
            assertNotNull(parseMermaidDiagram(assertNotNull(block.semantic.mermaid).source))
        assertEquals(7, diagram.edges.size)
        assertEquals(listOf(0, 1, 2, 2, 3), diagram.nodes.map { it.rank })
        assertEquals(MermaidDiagram.Shape.CIRCLE, diagram.nodes.last().shape)
        assertEquals("否", diagram.edges[5].label)
        assertTrue(diagram.edges.last().dashed)
        assertNull(parseMermaidDiagram("graph LR; A-->B; click A href"))
        assertNull(
            parseMermaidDiagram("graph LR; A" + " & B".repeat(8) + " --> C" + " & D".repeat(8)),
        )
    }
}
