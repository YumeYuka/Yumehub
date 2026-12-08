package moe.yumeyuka.yumehub.ui.navigation

import androidx.compose.foundation.lazy.LazyItemScope
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.runtime.Composable

/** 与普通 item 相同的 key、类型与作用域契约，宿主据此区分正文和列表文字。 */
fun LazyListScope.readingItem(
    key: Any? = null,
    contentType: Any? = null,
    content: @Composable LazyItemScope.() -> Unit,
) = item(key, contentType, content)

/** 与 count 版 items 保持同一 paging/key/type 契约，不提前读取任何条目。 */
fun LazyListScope.readingItems(
    count: Int,
    key: ((Int) -> Any)? = null,
    contentType: (Int) -> Any? = { null },
    itemContent: @Composable LazyItemScope.(Int) -> Unit,
) = items(count, key, contentType, itemContent)
