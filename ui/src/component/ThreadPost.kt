package moe.yumeyuka.yumehub.ui.component

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.unit.dp

internal fun shouldVirtualizeThreadPost(text: String?, html: String?): Boolean {
    val source = html?.takeIf { it.isNotBlank() } ?: text.orEmpty()
    return source.length >= 4096 ||
        source.count { it == '\n' } >= 32 ||
        source.count { it == '<' } >= 64
}

val ThreadBodyPadding = PaddingValues(horizontal = 16.dp, vertical = 6.dp)

/**
 * Keep short posts on the regular renderer, without issuing a second HTML request to count blocks.
 * A long body is owned by the thread's list, never a nested scrolling container.
 */
@Composable
fun rememberLongThreadPost(
    list: LazyListState,
    text: String?,
    html: String?,
    pageUrl: String?,
    nodeId: String? = null,
    discussion: Boolean = false,
): MarkdownBlockDocument? {
    if (!remember(text, html) { shouldVirtualizeThreadPost(text, html) }) return null
    var anchor by remember(list, pageUrl, nodeId, html, text) { mutableStateOf<String?>(null) }
    val post =
        rememberMarkdownBlockDocument(
            text = text.orEmpty(),
            html = html,
            pageUrl = pageUrl,
            nodeId = nodeId,
            renderTextOnly = nodeId == null && html == null,
            transparentBackground = true,
            compactBodyTypography = discussion,
            onJumpToAnchor = { anchor = it },
        )
    LaunchedEffect(anchor, post) {
        val target = anchor ?: return@LaunchedEffect
        if (post == null || !post.ready) return@LaunchedEffect
        val block = post.anchorBlockIndex(target) ?: return@LaunchedEffect
        // The counts of recovery banners, status rows and pinned headers can change at runtime.
        val start =
            list.layoutInfo.visibleItemsInfo.firstNotNullOfOrNull { item ->
                val key = item.key as? String ?: return@firstNotNullOfOrNull null
                if (!key.startsWith("thread-post:block:")) return@firstNotNullOfOrNull null
                val local = key.removePrefix("thread-post:block:")
                val index =
                    (0 until post.blockCount).firstOrNull { post.blockKey(it).toString() == local }
                index?.let { item.index - it }
            } ?: return@LaunchedEffect
        post.expandAncestorsForAnchor(target)
        list.scrollToItem(start + block)
        anchor = null
    }
    return post
}
