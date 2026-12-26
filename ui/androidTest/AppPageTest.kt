package moe.yumeyuka.yumehub.ui.navigation

import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import io.github.neoruaa.glasmio.core.GlasmioTheme
import io.github.neoruaa.glasmio.glass.GlasmioBackdropProvider
import io.github.neoruaa.glasmio.glass.render.backdrops.rememberCanvasBackdrop
import io.github.neoruaa.glasmio.scaffold.GlasmioNavigationScaffold
import io.github.neoruaa.glasmio.scaffold.GlasmioPageTitle
import io.github.neoruaa.glasmio.scaffold.navigation.GlasmioNavHeaderMotion
import moe.yumeyuka.yumehub.ui.theme.YumehubTheme
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class AppPageTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    private fun host(blur: Boolean, content: @Composable () -> Unit) {
        compose.setContent {
            YumehubTheme(topBarBlurEnabled = blur) {
                val host = remember { AppPageHost(0.dp, false, {}, {}) }
                CompositionLocalProvider(LocalAppPageHost provides host) {
                    GlasmioBackdropProvider(
                        rememberCanvasBackdrop(GlasmioTheme.colors.groupedBackground),
                        content,
                    )
                }
            }
        }
    }

    @Test
    fun sharedTitleFollowsTheSelectedListAndPreservesHeaderOrder() {
        val header = PageHeader()
        val first = LazyListState()
        val second = LazyListState()
        var selected by mutableStateOf(first)
        var opened = false
        host(blur = true) {
            GlasmioNavigationScaffold(
                motion = remember { GlasmioNavHeaderMotion("page") },
                header = { header.spec },
            ) {
                CompositionLocalProvider(LocalPageHeader provides header) {
                    AppPage(
                        title = "Repository",
                        smallTitle = "Compact",
                        back = false,
                        titleOnClick = { opened = true },
                        listState = selected,
                        contentHeader = { Text("Filters") },
                    ) {
                        items(50) { Text("Row $it", Modifier.height(60.dp)) }
                    }
                    GlasmioPageTitle("page")
                }
            }
        }
        val title = compose.onNodeWithText("Repository")
        val filters = compose.onNodeWithText("Filters")
        title.performClick()
        compose.runOnIdle { assertTrue(opened) }
        assertTrue(
            title.getUnclippedBoundsInRoot().bottom <= filters.getUnclippedBoundsInRoot().top,
        )
        assertTrue(
            filters.getUnclippedBoundsInRoot().bottom <=
                compose.onNodeWithText("Row 0").getUnclippedBoundsInRoot().top,
        )
        compose.onNode(hasScrollToIndexAction()).performScrollToIndex(10)
        compose.onNodeWithText("Compact").assertIsDisplayed()
        compose.runOnIdle {
            assertEquals(1f, header.spec.scrollState!!.collapseProgress(), 0.01f)
            selected = second
        }
        title.assertIsDisplayed()
        compose.runOnIdle {
            assertEquals(0f, header.spec.scrollState!!.collapseProgress(), 0.01f)
            selected = first
        }
        compose.onNodeWithText("Row 8").assertIsDisplayed()
        compose.runOnIdle { assertEquals(1f, header.spec.scrollState!!.collapseProgress(), 0.01f) }
    }

    @Test
    fun editorUsesOnlyItsCustomTitleAndKeepsFirstLineBelowIt() {
        host(blur = false) {
            AppPage(
                title = "Fallback",
                back = false,
                editorTitle = { Text("file.kt") },
                editorContent = {
                    Box(
                        Modifier.fillMaxSize()
                            .then(LocalEditorBackdropSource.current)
                            .padding(LocalEditorContentInsets.current),
                    ) {
                        Text("First line")
                    }
                },
            )
        }
        compose.onNodeWithText("Fallback").assertDoesNotExist()
        val title = compose.onNodeWithText("file.kt").assertIsDisplayed().getUnclippedBoundsInRoot()
        val line =
            compose.onNodeWithText("First line").assertIsDisplayed().getUnclippedBoundsInRoot()
        assertTrue(title.bottom <= line.top)
    }
}
