package moe.yumeyuka.yumehub.ui.component

import android.widget.Toast
import androidx.compose.foundation.interaction.DragInteraction
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.platform.LocalContext
import moe.yumeyuka.yumehub.data.repository.ThreadDirection
import moe.yumeyuka.yumehub.data.repository.ThreadWindowState
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.ui.navigation.LocalAppPageHost
import moe.yumeyuka.yumehub.ui.navigation.LocalRouteEntryReady

/** ThreadItems finishes the list, preceded by a variable number of header and body blocks. */
internal fun threadAnchorIndex(total: Int, rows: Int, match: Int, newer: Boolean): Int? {
    val first = total - rows - if (newer) 1 else 0
    return (first + match).takeIf { first >= 0 && match in 0 until rows }
}

@Composable
fun ThreadAnchor(
    anchor: String,
    list: LazyListState,
    window: ThreadWindowState<*>,
    bodyReady: Boolean,
    rows: Int,
    match: Int,
    matchKey: String?,
    load: (ThreadDirection) -> Unit,
) {
    var done by rememberSaveable(anchor) { mutableStateOf(false) }
    if (done) return
    val active = LocalAppPageHost.current?.isCurrent == true && LocalRouteEntryReady.current
    val message = LocalAppStrings.current.Activity.CommentNotFound
    val context = LocalContext.current
    val seen = remember(anchor) { mutableSetOf<Pair<ThreadDirection, String>>() }
    LaunchedEffect(list, anchor) {
        list.interactionSource.interactions.collect {
            if (it is DragInteraction.Start) done = true
        }
    }
    LaunchedEffect(active, bodyReady, anchor, window, match, rows) {
        if (!active || !bodyReady || !window.ready || window.loading != null) return@LaunchedEffect
        if (matchKey != null) {
            // Wait for the new page's lazy items, not the previous frame's list size.
            repeat(3) {
                withFrameNanos {}
                val index =
                    threadAnchorIndex(
                        list.layoutInfo.totalItemsCount,
                        rows,
                        match,
                        window.after != null,
                    ) ?: return@repeat
                list.scrollToItem(index)
                if (list.layoutInfo.visibleItemsInfo.any { it.key == matchKey }) {
                    done = true
                    return@LaunchedEffect
                }
            }
        } else if (window.failed == null && seen.size < 6) {
            val next =
                window.before?.let { ThreadDirection.Older to it }
                    ?: window.after?.let { ThreadDirection.Newer to it }
            if (next != null && seen.add(next)) {
                load(next.first)
                return@LaunchedEffect
            }
        }
        done = true
        if (window.error == null) Toast.makeText(context, message, Toast.LENGTH_SHORT).show()
    }
}
