package moe.yumeyuka.yumehub.ui.component

import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import io.github.neoruaa.glasmio.core.GlasmioTheme
import io.github.neoruaa.glasmio.glass.GlasmioBackdropProvider
import io.github.neoruaa.glasmio.glass.render.backdrops.rememberCanvasBackdrop
import moe.yumeyuka.yumehub.data.api.dto.RepositoryDto
import moe.yumeyuka.yumehub.data.cache.CommandState
import moe.yumeyuka.yumehub.data.repository.NewRepository
import moe.yumeyuka.yumehub.data.repository.ThreadDirection
import moe.yumeyuka.yumehub.data.repository.ThreadWindowState
import moe.yumeyuka.yumehub.locale.CurrentAppStrings
import moe.yumeyuka.yumehub.ui.navigation.AppPageHost
import moe.yumeyuka.yumehub.ui.navigation.LocalAppPageHost
import moe.yumeyuka.yumehub.ui.theme.YumehubTheme
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class CollaborationToolsTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    private fun host(content: @Composable () -> Unit) {
        compose.setContent {
            YumehubTheme {
                val page = remember { AppPageHost(0.dp, false, {}, {}) }
                CompositionLocalProvider(LocalAppPageHost provides page) {
                    GlasmioBackdropProvider(
                        rememberCanvasBackdrop(GlasmioTheme.colors.groupedBackground),
                        content,
                    )
                }
            }
        }
    }

    private fun await(matcher: SemanticsMatcher) {
        compose.waitUntil(8000) { compose.onAllNodes(matcher).fetchSemanticsNodes().isNotEmpty() }
    }

    @Test
    fun templateUsesPrivateDefaultAndReturnsNewRepository() {
        var request: NewRepository? = null
        var opened: String? = null
        val labels = CurrentAppStrings.current.Repository
        host {
            RepositoryForm("octo", {}, { opened = it.name }, { _, _ -> emptyList() }) { _, form ->
                request = form
                CommandState(result = RepositoryDto(name = form.name))
            }
        }
        await(hasSetTextAction())
        compose.onAllNodes(hasSetTextAction())[0].performTextReplacement("sample")
        compose.onAllNodes(hasSetTextAction())[2].performTextReplacement("octo/base")
        compose.onNodeWithText(labels.IncludeBranches).assertExists()
        compose.onNodeWithText(labels.InitReadme).assertDoesNotExist()
        compose.onNodeWithContentDescription(labels.Create).performClick()
        compose.runOnIdle {
            assertEquals("sample", opened)
            assertEquals("octo/base", request?.template)
            assertTrue(request!!.privateRepo)
        }
    }

    @Test
    fun licensePickerKeepsFormAndPassesTheLicenseKey() {
        var request: NewRepository? = null
        val labels = CurrentAppStrings.current.Repository
        host {
            RepositoryForm(
                "octo",
                {},
                {},
                { _, license -> if (license) listOf("mit" to "MIT License") else emptyList() },
            ) { _, form ->
                request = form
                CommandState(result = RepositoryDto(name = form.name))
            }
        }
        await(hasSetTextAction())
        compose.onAllNodes(hasSetTextAction())[0].performTextReplacement("my-project")
        compose.onNodeWithText(labels.License).performScrollTo().performClick()
        await(hasText("MIT License"))
        compose.onNodeWithText("MIT License").performClick()
        await(hasText("mit"))
        compose.onNodeWithContentDescription(labels.Create).performClick()
        compose.runOnIdle {
            assertEquals("my-project", request?.name)
            assertEquals("mit", request?.license)
        }
    }

    @Test
    fun insertsMentionAndReplyWithoutSending() {
        var value by mutableStateOf("Hi @oc")
        val label = CurrentAppStrings.current.EditorMenu.SavedReplies
        host {
            CommentAssistContent(
                value,
                TextRange(value.length),
                Modifier,
                { if (it == "oc") listOf("octo") else emptyList() },
                { listOf("Welcome" to "Thank you!") },
            ) { start, end, s ->
                value = value.replaceRange(start, end, s)
            }
        }
        await(hasText("@octo"))
        compose.onNodeWithText("@octo").performClick()
        compose.runOnIdle { assertEquals("Hi @octo ", value) }
        compose.onNodeWithText(label).performClick()
        await(hasText("Welcome"))
        compose.onNodeWithText("Welcome").performClick()
        compose.runOnIdle { assertEquals("Hi @octo Thank you!", value) }
    }

    @Test
    fun anchorFindsAnOlderPageWithDynamicHeaders() {
        var page by
            mutableStateOf(ThreadWindowState((51..75).toList(), before = "older", ready = true))
        val requests = mutableListOf<ThreadDirection>()
        host {
            val list = rememberLazyListState()
            val index = page.items.indexOf(40)
            ThreadAnchor(
                "issuecomment-40",
                list,
                page,
                true,
                page.items.size,
                index,
                if (index >= 0) "thread:40" else null,
            ) { dir ->
                requests.add(dir)
                page = ThreadWindowState((1..75).toList(), ready = true)
            }
            LazyColumn(Modifier.height(300.dp), state = list) {
                items(6) { Text("header $it", Modifier.height(50.dp)) }
                threadItems(page, { it.toString() }, {}, {}, highlight = "40") { value, _ ->
                    Text("message $value", Modifier.height(40.dp))
                }
            }
        }
        await(hasText("message 40"))
        compose.onNodeWithText("message 40").assertIsDisplayed()
        compose.runOnIdle { assertEquals(listOf(ThreadDirection.Older), requests) }
    }
}
