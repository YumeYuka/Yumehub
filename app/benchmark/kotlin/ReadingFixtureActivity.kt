package moe.yumeyuka.yumehub

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.lifecycleScope
import io.github.neoruaa.glasmio.core.GlasmioTheme
import kotlinx.coroutines.launch
import moe.yumeyuka.yumehub.feature.markdown.nativeMarkdownRenderer
import moe.yumeyuka.yumehub.ui.component.MarkdownActions
import moe.yumeyuka.yumehub.ui.component.MarkdownContent

/** Test build only. No launch arguments, account data, network resources or custom renderer. */
class ReadingFixtureActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        lifecycleScope.launch {
            (application as App).awaitStorage()
            val html = buildString {
                repeat(80) { index ->
                    append("<h2 id='section-$index'>Markdown $index</h2>")
                    append(
                        "<p>Long document <strong>Compose</strong> <em>SVG</em> <code>Android</code></p>",
                    )
                    append(
                        """<svg viewBox="0 0 360 70" width="360" height="70"><rect y="15" x="0" width="32" height="32" fill="#3366ff"><animate attributeName="x" from="0" to="320" dur="2s" repeatCount="indefinite"/></rect></svg>""",
                    )
                    append("<pre><code>val section = $index</code></pre>")
                    append("<ul><li>Alpha</li><li>Beta</li></ul>")
                    append("<table><tr><th>Language</th><td>Kotlin</td></tr></table>")
                }
            }
            val content = MarkdownContent(text = "", html = html, readme = true)
            setContent {
                GlasmioTheme {
                    nativeMarkdownRenderer.Preview(
                        content,
                        true,
                        PaddingValues(16.dp),
                        Modifier.systemBarsPadding(),
                        MarkdownActions(onOpenLink = {}),
                    )
                }
            }
        }
    }
}
