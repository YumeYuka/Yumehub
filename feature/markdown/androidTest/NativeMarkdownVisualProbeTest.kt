package moe.yumeyuka.yumehub.feature.markdown

import android.graphics.Bitmap
import androidx.activity.ComponentActivity
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import io.github.neoruaa.glasmio.core.GlasmioTheme
import java.io.File
import kotlinx.coroutines.runBlocking
import moe.yumeyuka.markdown.compose.NativeHtmlActions
import moe.yumeyuka.markdown.compose.NativeHtmlDocument
import moe.yumeyuka.markdown.compose.NativeHtmlSlots
import moe.yumeyuka.markdown.core.GithubHtmlParser
import moe.yumeyuka.markdown.core.HtmlParseOptions
import moe.yumeyuka.yumehub.ui.component.initializeImageLoader
import okhttp3.OkHttpClient
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.koin.compose.KoinApplication
import org.koin.dsl.module

/** Temporary visual probe: renders production slots and dumps the surface as PNG. */
@RunWith(AndroidJUnit4::class)
class NativeMarkdownVisualProbeTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    @Test
    fun typographyAndBlocks() = probe("typography", TYPOGRAPHY, expectedImages = 0)

    @Test
    fun badgesAndAnimatedGif() = probe("badges", BADGES, expectedImages = 3)

    @Test
    fun inlineSvgAndDetails() = probe("inline", INLINE, expectedImages = 0)

    private fun probe(name: String, html: String, expectedImages: Int) {
        val client = OkHttpClient()
        val loaded = mutableStateListOf<Pair<String, Int>>()
        compose.setContent {
            KoinApplication(application = { modules(module { single { client } }) }) {
                GlasmioTheme {
                    initializeImageLoader(
                        InstrumentationRegistry.getInstrumentation().targetContext,
                        client,
                    )
                    val styles = rememberNativeMarkdownStyles().styles
                    if (styles == null) {
                        Box(Modifier.width(360.dp).background(Color.White).testTag("probe"))
                        return@GlasmioTheme
                    }
                    val real =
                        rememberNativeMarkdownSlots(
                            isCurrentDocument = { true },
                            isInteractive = { true },
                            mediaActive = true,
                            resourceRevision = "visual-probe-$name",
                        )
                    val slots =
                        NativeHtmlSlots(
                            image = { request, modifier ->
                                real.image!!.invoke(
                                    request.copy(
                                        onIntrinsicSize = { w, h ->
                                            request.onIntrinsicSize?.invoke(w, h)
                                            loaded += (request.url to w)
                                        },
                                        onError = { message ->
                                            request.onError?.invoke(message)
                                            loaded += (request.url to -1)
                                        },
                                    ),
                                    modifier,
                                )
                            },
                            media = real.media,
                            icon = real.icon,
                            actionButton = real.actionButton,
                        )
                    NativeHtmlDocument(
                        content =
                            GithubHtmlParser.parse(
                                html,
                                HtmlParseOptions(
                                    pageUrl = "https://github.com/probe/repo",
                                    repositoryRootUrl = "https://github.com/probe/repo",
                                    readme = true,
                                ),
                            ),
                        style = styles,
                        actions = NativeHtmlActions(),
                        slots = slots,
                        modifier =
                            Modifier.width(360.dp)
                                .background(Color.White)
                                .padding(16.dp)
                                .testTag("probe"),
                    )
                }
            }
        }
        compose.waitForIdle()
        if (expectedImages > 0) {
            runCatching {
                compose.waitUntil(20_000) {
                    loaded.count { it.second != 0 } >= expectedImages
                }
            }
        }
        compose.waitForIdle()
        val image = compose.onNodeWithTag("probe").captureToImage()
        val file =
            File(
                InstrumentationRegistry.getInstrumentation().targetContext.getExternalFilesDir(null),
                "probe-$name.png",
            )
        file.parentFile?.mkdirs()
        file.outputStream().use {
            image.asAndroidBitmap().compress(Bitmap.CompressFormat.PNG, 100, it)
        }
        println("PROBE_FILE $file")
        println("PROBE_IMAGES ${loaded.joinToString { "${it.second}:${it.first}" }}")
    }

    private companion object {
        val TYPOGRAPHY =
            """
            <h1>Heading one</h1>
            <p>Paragraph with <strong>bold</strong>, <code>inline()</code>,
            <kbd>Ctrl</kbd>+<kbd>C</kbd>, x<sup>2</sup>, H<sub>2</sub>O,
            <del>deleted</del>, <mark>marked</mark> and a <a href="https://example.com">link</a>.</p>
            <ul class="contains-task-list">
              <li class="task-list-item"><input type="checkbox" class="task-list-item-checkbox" checked disabled> checked task</li>
              <li class="task-list-item"><input type="checkbox" class="task-list-item-checkbox" disabled> unchecked task</li>
            </ul>
            <ul><li>first bullet</li><li>second bullet<ul><li>nested bullet</li></ul></li></ul>
            <pre><code class="language-kotlin">fun main() {
    println("hello")
}</code></pre>
            <table><thead><tr><th>Key</th><th>Value</th></tr></thead>
            <tbody><tr><td>alpha</td><td>1</td></tr><tr><td>beta</td><td>2</td></tr></tbody></table>
            """.trimIndent()

        val BADGES =
            """
            <p><a href="https://github.com"><img src="https://img.shields.io/badge/build-passing-brightgreen" alt="build"></a>
            <img src="https://img.shields.io/github/stars/JetBrains/compose-multiplatform?style=flat" alt="stars"></p>
            <p><img src="https://img.shields.io/badge/Android-33-3DDC84?logo=android&logoColor=white" alt="android"></p>
            <p><img src="https://upload.wikimedia.org/wikipedia/commons/2/2c/Rotating_earth_%28large%29.gif" width="120" height="120" alt="gif"></p>
            """.trimIndent()

        val INLINE =
            """
            <details open><summary>Summary line</summary><p>Details body text.</p></details>
            <p>Inline icon before text:
            <svg class="octicon octicon-check" viewBox="0 0 16 16" width="16" height="16" aria-hidden="true"><path d="M13.78 4.22a.75.75 0 0 1 0 1.06l-7.25 7.25a.75.75 0 0 1-1.06 0L2.22 9.28a.751.751 0 0 1 .018-1.042.751.751 0 0 1 1.042-.018L6 10.94l6.72-6.72a.75.75 0 0 1 1.06 0Z"></path></svg>
            and after.</p>
            <blockquote><p>Quoted paragraph</p></blockquote>
            <div class="markdown-alert markdown-alert-note"><p class="markdown-alert-title">Note</p><p>Alert text</p></div>
            <p align="center"><img src="https://img.shields.io/badge/SVG-inline-blue" alt="center"></p>
            """.trimIndent()
    }
}