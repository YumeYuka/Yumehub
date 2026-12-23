package moe.yumeyuka.yumehub.feature.workspaces

import android.graphics.Bitmap
import android.graphics.pdf.PdfDocument
import androidx.activity.ComponentActivity
import androidx.compose.runtime.Composable
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import io.github.neoruaa.glasmio.core.GlasmioTheme
import io.github.neoruaa.glasmio.glass.GlasmioBackdropProvider
import io.github.neoruaa.glasmio.glass.render.backdrops.rememberCanvasBackdrop
import java.io.ByteArrayOutputStream
import moe.yumeyuka.yumehub.data.repository.WorkspaceEntry
import moe.yumeyuka.yumehub.locale.CurrentAppStrings
import moe.yumeyuka.yumehub.ui.theme.YumehubTheme
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class WorkspacePreviewTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    @Composable
    private fun TestHost(content: @Composable () -> Unit) {
        YumehubTheme {
            GlasmioBackdropProvider(
                rememberCanvasBackdrop(GlasmioTheme.colors.groupedBackground),
                content,
            )
        }
    }

    private fun await(matcher: SemanticsMatcher) {
        compose.waitUntil(8000) { compose.onAllNodes(matcher).fetchSemanticsNodes().isNotEmpty() }
    }

    @Test
    fun directoryBackStopsAtRestoredEntryButNormalBrowsingReachesRoot() {
        val route = WorkspacesRoute("owner", "repo", path = "docs/images")
        route.rememberDirectory("main", "docs/images")
        route.rememberDirectory("main", "docs/images/demo")
        val restored = route.routeForRestoration()
        val state =
            WorkspacesUiState(path = restored.path, entryPath = requireNotNull(restored.entryPath))
        assertEquals(true, state.canNavigateUp)
        assertEquals(false, state.copy(path = "docs/images").canNavigateUp)
        assertEquals(false, state.copy(path = "docs/images2").canNavigateUp)
        assertEquals(true, WorkspacesUiState(path = "docs").canNavigateUp)
        assertEquals(false, WorkspacesUiState().canNavigateUp)
    }

    @Test
    fun newFileRejectsDuplicateAndReturnsNameOnly() {
        var created: String? = null
        val strings = CurrentAppStrings.current
        compose.setContent {
            TestHost {
                NewFileSheet(
                    "docs",
                    "refs/heads/main",
                    listOf(WorkspaceEntry("a.txt", "docs/a.txt", false, false)),
                    {},
                ) {
                    created = it
                }
            }
        }
        await(hasSetTextAction())
        val input = compose.onNode(hasSetTextAction())
        input.performTextReplacement("a.txt")
        compose.onNodeWithText(strings.Workspaces.InvalidName).assertIsDisplayed()
        input.performTextReplacement("b.txt")
        compose.onNodeWithContentDescription(strings.Common.Edit).performClick()
        compose.runOnIdle { assertEquals("b.txt", created) }
    }

    @Test
    fun switchesPdfPagesWithoutNetwork() {
        val output = ByteArrayOutputStream()
        val doc = PdfDocument()
        try {
            repeat(2) { index ->
                val page = doc.startPage(PdfDocument.PageInfo.Builder(240, 320, index + 1).create())
                page.canvas.drawColor(
                    if (index == 0) android.graphics.Color.BLUE else android.graphics.Color.RED,
                )
                doc.finishPage(page)
            }
            doc.writeTo(output)
        } finally {
            doc.close()
        }
        compose.setContent {
            TestHost { WorkspacePreview("sample.pdf", {}) { output.toByteArray() } }
        }
        await(hasContentDescription("sample.pdf"))
        compose.onNodeWithText("1 / 2").assertIsDisplayed()
        compose.onNodeWithContentDescription("sample.pdf").performTouchInput {
            pinch(
                centerLeft * 0.25f + center * 0.75f,
                centerRight * 0.25f + center * 0.75f,
                centerLeft * 0.75f + center * 0.25f,
                centerRight * 0.75f + center * 0.25f,
            )
        }
        compose
            .onNodeWithContentDescription(CurrentAppStrings.current.Workspaces.NextPage)
            .performClick()
        await(hasContentDescription("sample.pdf"))
        compose.onNodeWithText("2 / 2").assertIsDisplayed()
    }

    @Test
    fun retriesBrokenImageWithNativeDecoder() {
        val output = ByteArrayOutputStream()
        Bitmap.createBitmap(32, 32, Bitmap.Config.ARGB_8888)
            .compress(Bitmap.CompressFormat.PNG, 100, output)
        var attempts = 0
        val strings = CurrentAppStrings.current
        compose.setContent {
            TestHost {
                WorkspacePreview("sample.png", {}) {
                    if (++attempts == 1) byteArrayOf() else output.toByteArray()
                }
            }
        }
        await(hasText(strings.Workspaces.PreviewError))
        compose.onNodeWithText(strings.Common.Retry).performClick()
        await(hasContentDescription("sample.png"))
        compose.runOnIdle { assertEquals(2, attempts) }
        compose.onNodeWithText(strings.Workspaces.PreviewError).assertDoesNotExist()
    }
}
