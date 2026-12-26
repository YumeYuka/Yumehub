package moe.yumeyuka.yumehub.feature.markdown

import android.content.Context
import androidx.activity.ComponentActivity
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.unit.dp
import moe.yumeyuka.markdown.compose.HtmlPalette
import moe.yumeyuka.markdown.compose.HtmlStrings
import moe.yumeyuka.markdown.compose.HtmlStyles
import moe.yumeyuka.markdown.compose.NativeHtmlActions
import moe.yumeyuka.markdown.compose.NativeHtmlDocument
import moe.yumeyuka.markdown.compose.NativeHtmlSlots
import moe.yumeyuka.markdown.compose.NativeHtmlViewport
import moe.yumeyuka.markdown.compose.nativeHtmlHeadings
import moe.yumeyuka.markdown.compose.rememberNativeSvgElapsed
import moe.yumeyuka.markdown.core.Document
import moe.yumeyuka.markdown.core.GithubHtmlParser
import moe.yumeyuka.yumehub.ui.component.MarkdownContent
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class NativeMarkdownBlocksTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()
    private val style =
        HtmlStyles(
            HtmlPalette(Color.Black, Color.Gray, Color.White, Color.Blue, Color.Gray, Color.White),
            strings = HtmlStrings(copyCode = "Copy"),
        )

    @Test
    fun localPreviewReplacesSavedHtmlWithFormattedDraft() {
        val request = mutableStateOf(MarkdownContent("", html = "<p>Saved file</p>"))
        compose.setContent {
            val content = request.value
            val parsed by
                produceState<Document?>(null, content) {
                    value = parseNativeMarkdownPreview(content, viewerLogin = "octocat")
                }
            parsed?.let { NativeHtmlViewport(it, style) }
        }
        fun awaitText(text: String) {
            compose.waitUntil(10_000) {
                compose.onAllNodesWithText(text).fetchSemanticsNodes().isNotEmpty()
            }
            compose.onNodeWithText(text).assertIsDisplayed()
        }
        awaitText("Saved file")
        compose.runOnIdle { request.value = MarkdownContent("# Local draft\n\n**Changed**") }
        awaitText("Local draft")
        compose.onNodeWithText("Changed").assertIsDisplayed()
        compose.onNodeWithText("Saved file").assertDoesNotExist()
    }

    @Test
    fun visibleSubscribersPauseIndependentlyAndResumeOnLifecycleChange() {
        val doc =
            GithubHtmlParser.parse(
                "<p><img src='https://fixture.invalid/a.svg'/></p><p><img src='https://fixture.invalid/b.svg'/></p>",
            )
        val first = mutableStateOf(true)
        val clocks = mutableMapOf<String, () -> Long>()
        val slots =
            NativeHtmlSlots(
                image = { request, modifier ->
                    val resumed = rememberNativeMarkdownResumed()
                    val name = request.url.substringAfterLast('/')
                    val time = rememberNativeSvgElapsed(resumed && (name != "a.svg" || first.value))
                    SideEffect { clocks[name] = time }
                    Box(modifier.width(50.dp))
                },
            )
        compose.mainClock.autoAdvance = false
        compose.setContent { NativeHtmlViewport(doc, style, slots = slots) }
        compose.mainClock.advanceTimeBy(300)
        fun elapsed(name: String) = compose.runOnIdle { clocks.getValue(name).invoke() }
        assertTrue(elapsed("a.svg") > 0)
        compose.runOnIdle { first.value = false }
        compose.mainClock.advanceTimeBy(50)
        val frozen = elapsed("a.svg")
        val running = elapsed("b.svg")
        compose.mainClock.advanceTimeBy(400)
        assertEquals(frozen, elapsed("a.svg"))
        assertTrue(elapsed("b.svg") > running)
        val scenario = compose.activityRule.scenario
        scenario.moveToState(androidx.lifecycle.Lifecycle.State.STARTED)
        compose.mainClock.advanceTimeBy(64)
        val paused = elapsed("b.svg")
        compose.mainClock.advanceTimeBy(400)
        assertEquals(paused, elapsed("b.svg"))
        scenario.moveToState(androidx.lifecycle.Lifecycle.State.RESUMED)
        compose.runOnIdle { first.value = true }
        compose.mainClock.advanceTimeBy(160)
        assertTrue(elapsed("a.svg") in (frozen + 1)..(frozen + 200))
        assertTrue(elapsed("b.svg") > paused)
        compose.runOnIdle { first.value = false }
        compose.mainClock.autoAdvance = true
    }

    @Test
    fun restoresEditedPageByHeadingAndDoesNotReplayAnchorOnStyleChange() {
        val namespace = "test-" + System.nanoTime()
        val url = "https://github.com/example/repo"
        val key = readingKey(namespace, url, "main", true)
        val prefs = compose.activity.getSharedPreferences("markdown-reading", Context.MODE_PRIVATE)
        val html = "<p>New</p>".repeat(6) + "<h2 id='usage'>Usage</h2>" + "<p>Body</p>".repeat(100)
        val request = MarkdownContent("", html = html, pageUrl = url, ref = "main", readme = true)
        val doc = GithubHtmlParser.parse(html)
        val original =
            ReadingSections(
                listOf(moe.yumeyuka.markdown.compose.NativeHtmlHeading("Usage", 2, 1, emptyList())),
            )
        prefs.edit().putString(key, original.encode(4, 7)).apply()
        val list = LazyListState()
        val anchor = mutableStateOf<String?>(null)
        val enabled = mutableStateOf(true)
        val color = mutableStateOf(Color.Blue)
        compose.setContent {
            if (enabled.value) {
                NativeHtmlViewport(
                    doc,
                    style.copy(palette = style.palette.copy(link = color.value)),
                    listState = list,
                    scrollToAnchor = anchor.value,
                    tools = { blocks ->
                        val sections =
                            remember(blocks.slices) {
                                ReadingSections(nativeHtmlHeadings(blocks.slices, false))
                            }
                        MarkdownReadingPositionEffect(
                            blocks,
                            sections,
                            request,
                            namespace,
                            list,
                            0,
                            anchor.value,
                        ) {
                            true
                        }
                    },
                )
            }
        }
        try {
            compose.waitUntil(5000) { list.firstVisibleItemIndex == 9 }
            compose.runOnIdle {
                assertEquals(7, list.firstVisibleItemScrollOffset)
                anchor.value = "#usage"
            }
            compose.waitForIdle()
            compose.runOnIdle {
                assertEquals(6, list.firstVisibleItemIndex)
                list.requestScrollToItem(20)
            }
            compose.runOnIdle { color.value = Color.Red }
            compose.runOnIdle { assertEquals(20, list.firstVisibleItemIndex) }
        } finally {
            compose.runOnIdle { enabled.value = false }
            compose.waitForIdle()
            prefs.edit().remove(key).apply()
        }
    }

    @Test
    fun plainSelfLinkedInlineAndFloatingImagesChooseOneActionPerGesture() {
        val doc =
            GithubHtmlParser.parse(
                """<p><img alt="plain" src="https://example.org/plain.png" width="60" height="40"></p>
            <p><a href="https://github.com/a/b/blob/main/a.png"><img alt="self" src="https://raw.githubusercontent.com/a/b/main/a.png" width="60" height="40"></a></p>
            <p>Before <a href="https://example.org/target">go <img alt="badge" src="https://example.org/icon.svg" width="50" height="30"> now</a></p>
            <p><a href="https://example.org/f.png"><img align="right" alt="float" src="https://example.org/f.png" width="60" height="40"></a>Alongside</p>""",
            )
        val gestures = mutableListOf<String>()
        compose.setContent {
            NativeHtmlDocument(
                doc,
                style,
                Modifier.width(320.dp),
                actions = NativeHtmlActions(onOpenLink = { gestures += it }),
                slots =
                    NativeHtmlSlots(
                        handlesImageGestures = true,
                        image = { request, modifier ->
                            val name = requireNotNull(request.alt)
                            Box(
                                modifier.testTag(name).background(Color.Blue).imageViewerGestures(
                                    "view",
                                    request.onOpenLink,
                                ) {
                                    gestures += name
                                },
                            )
                        },
                    ),
            )
        }
        for (name in listOf("plain", "self", "float", "badge")) {
            compose.onNodeWithTag(name, useUnmergedTree = true).performTouchInput { click() }
        }
        val badge = compose.onNodeWithTag("badge", useUnmergedTree = true)
        badge.performTouchInput { longClick() }
        badge.performTouchInput { swipeUp() }
        compose.runOnIdle {
            assertEquals(
                listOf("plain", "self", "float", "https://example.org/target", "badge"),
                gestures,
            )
        }
    }

    @Test
    fun customImageSlotWithoutViewerRetainsTheOriginalLink() {
        val target = "https://github.com/user-attachments/assets/example"
        val content =
            GithubHtmlParser.parse(
                """<p>Before <a href="$target"><img src="$target" width="80" height="40"></a> after</p>""",
            )
        val visits = mutableListOf<String>()
        compose.setContent {
            NativeHtmlDocument(
                content,
                style,
                actions = NativeHtmlActions(onOpenLink = { visits += it }),
                slots = NativeHtmlSlots(image = { _, modifier -> Box(modifier.testTag("custom")) }),
            )
        }
        compose.onNodeWithTag("custom", useUnmergedTree = true).performTouchInput { click() }
        compose.runOnIdle { assertEquals(listOf(target), visits) }
    }

    @Test
    fun linkedImageTapOpensLinkAndLongPressOpensViewerOnly() {
        val content =
            GithubHtmlParser.parse(
                """<p>Before</p><p><a href="https://github.com/example"><img src="https://example.org/a.svg" width="120" height="64"></a></p><p>After</p>""",
            )
        var links = 0
        compose.setContent {
            NativeHtmlDocument(
                content,
                style,
                actions = NativeHtmlActions(onOpenLink = { links++ }),
                slots =
                    NativeHtmlSlots(
                        handlesImageGestures = true,
                        image = { request, modifier ->
                            var open by remember { mutableStateOf(false) }
                            Box(
                                modifier
                                    .testTag("linked-image")
                                    .background(Color.Blue)
                                    .imageViewerGestures("view", request.onOpenLink) {
                                        open = true
                                    },
                            )
                            if (open)
                                MarkdownImageViewer({ open = false }, { true }) { target, size ->
                                    LaunchedEffect(Unit) { size(120, 64) }
                                    Box(target.testTag("full-image").background(Color.Blue))
                                }
                        },
                    ),
            )
        }
        val image = compose.onNodeWithTag("linked-image", useUnmergedTree = true)
        image.performTouchInput { click() }
        compose.runOnIdle { assertEquals(1, links) }
        image.performTouchInput { longClick() }
        compose.onNodeWithTag("full-image").assertIsDisplayed()
        compose.runOnIdle { assertEquals(1, links) }
    }

    @Test
    fun githubHighlightAndMathProduceNativeGraphics() {
        val content =
            GithubHtmlParser.parse(
                """<p><math-renderer class="js-display-math">\frac{a}{b}</math-renderer></p>
            <div class="highlight highlight-source-mermaid"><pre><span>graph</span> LR
A--&gt;B</pre></div>
            <pre class="mermaid">sequenceDiagram
A-&gt;&gt;B: Request</pre>""",
            )
        compose.setContent { NativeHtmlDocument(content, style, Modifier.width(320.dp)) }
        for (label in listOf("\\frac{a}{b}", "graph LR", "sequenceDiagram")) {
            compose
                .onNodeWithContentDescription(label, substring = true, useUnmergedTree = true)
                .assertIsDisplayed()
        }
    }

    @Test
    fun longCodeScrollsHorizontallyWithoutMovingTheCopyButton() {
        val line = "val sample = " + "1234567890".repeat(6)
        val content =
            GithubHtmlParser.parse("""<pre><code class="language-kotlin">$line</code></pre>""")
        compose.setContent { NativeHtmlDocument(content, style, Modifier.width(220.dp)) }
        val copy = compose.onNodeWithContentDescription("Copy")
        val before = copy.assertIsDisplayed().fetchSemanticsNode().boundsInRoot
        val key = SemanticsProperties.HorizontalScrollAxisRange
        val code = compose.onNode(SemanticsMatcher.keyIsDefined(key))
        code.performTouchInput { swipeLeft() }
        compose.waitForIdle()
        assertTrue(code.fetchSemanticsNode().config[key].value() > 0f)
        assertEquals(before, copy.fetchSemanticsNode().boundsInRoot)
    }

    @Test
    fun wideTableExposesHorizontalScrollRange() {
        val cells = (1..10).joinToString("") { "<td>Column $it</td>" }
        val content = GithubHtmlParser.parse("<table><tr>$cells</tr></table>")
        compose.setContent { NativeHtmlDocument(content, style, Modifier.width(220.dp)) }
        val key = SemanticsProperties.HorizontalScrollAxisRange
        val table = compose.onNode(SemanticsMatcher.keyIsDefined(key))
        assertTrue(table.fetchSemanticsNode().config[key].maxValue() > 0f)
        table.performTouchInput { swipeLeft() }
        compose.waitForIdle()
        assertTrue(table.fetchSemanticsNode().config[key].value() > 0f)
    }
}
