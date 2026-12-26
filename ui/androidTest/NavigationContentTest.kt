package moe.yumeyuka.yumehub.ui.navigation

import androidx.activity.ComponentActivity
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.unit.dp
import androidx.paging.PagingData
import androidx.test.ext.junit.runners.AndroidJUnit4
import kotlinx.coroutines.flow.MutableSharedFlow
import moe.yumeyuka.yumehub.ui.component.PagingContent
import moe.yumeyuka.yumehub.ui.component.pagingItems
import moe.yumeyuka.yumehub.ui.component.placeholders.LoadingContent
import moe.yumeyuka.yumehub.ui.component.rememberPagingSlots
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class NavigationContentTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    private val source = MutableSharedFlow<PagingData<String>>(extraBufferCapacity = 1)
    private var active by mutableStateOf(true)
    private var denied by mutableStateOf(false)
    private var filter by mutableStateOf("all")

    private fun mountList() {
        val host = AppPageHost(0.dp, false, {}, {}, isCurrentPage = { active })
        val page = AppPageState()
        compose.setContent {
            CompositionLocalProvider(
                LocalAppPageHost provides host,
                LocalAppPageState provides page,
            ) {
                PagingContent(source, contentKey = filter) { paging ->
                    val slots =
                        rememberPagingSlots(
                            paging.items,
                            "feed",
                            autoRefresh = false,
                            accessDenied = denied,
                        ) {
                            it
                        }
                    LazyColumn(Modifier.height(160.dp), state = paging.listState) {
                        pagingItems(slots, "event") { row ->
                            BasicText(row ?: "pending", Modifier.height(40.dp))
                        }
                    }
                }
            }
        }
        showRows()
        compose.onNodeWithText("row-0").assertIsDisplayed()
    }

    private fun showRows() {
        compose.runOnIdle {
            assertEquals(1, source.subscriptionCount.value)
            assertTrue(source.tryEmit(PagingData.from(List(40) { "row-$it" })))
        }
        compose.waitForIdle()
    }

    @Test
    fun retainedListStopsCollectingWithoutLosingRowsOrOverridingNewScroll() {
        mountList()
        compose.onNode(hasScrollToIndexAction()).performScrollToIndex(15)
        compose.runOnIdle { active = false }
        compose.onNodeWithText("row-15").assertIsDisplayed()
        compose.runOnIdle {
            assertEquals(0, source.subscriptionCount.value)
            active = true
        }
        compose.onNodeWithText("row-15").assertIsDisplayed()
        compose.onNode(hasScrollToIndexAction()).performScrollToIndex(23)
        showRows()
        compose.onNodeWithText("row-23").assertIsDisplayed()
    }

    @Test
    fun retainedRowsCannotSurviveDenialOrCrossFilters() {
        mountList()
        compose.runOnIdle { active = false }
        compose.runOnIdle { denied = true }
        compose.onNodeWithText("row-0").assertDoesNotExist()
        compose.runOnIdle {
            denied = false
            active = true
        }
        compose.onNodeWithText("row-0").assertDoesNotExist()
        showRows()
        compose.onNodeWithText("row-0").assertIsDisplayed()
        compose.runOnIdle { filter = "other" }
        compose.onNodeWithText("row-0").assertDoesNotExist()
    }

    @Test
    fun readyCardsAreInteractiveWhileOnlyMissingDataShowsASkeleton() {
        var loading by mutableStateOf(true)
        var clicked = false
        compose.setContent {
            CompositionLocalProvider(
                LocalRouteEntryReady provides false,
                LocalCardMotionEnabled provides false,
            ) {
                Column {
                    LoadingContent(
                        loading = false,
                        placeholder = { BasicText("cached placeholder") },
                    ) {
                        BasicText("cached", Modifier.clickable { clicked = true })
                    }
                    LoadingContent(loading = loading, placeholder = { BasicText("waiting") }) {
                        BasicText("loaded")
                    }
                }
            }
        }
        compose.onNodeWithText("cached placeholder", useUnmergedTree = true).assertDoesNotExist()
        compose.onNodeWithText("waiting", useUnmergedTree = true).assertIsDisplayed()
        compose.onNodeWithText("cached").performClick()
        compose.runOnIdle {
            assertTrue(clicked)
            loading = false
        }
        compose.onNodeWithText("loaded").assertIsDisplayed()
        compose.onNodeWithText("waiting", useUnmergedTree = true).assertDoesNotExist()
    }
}
