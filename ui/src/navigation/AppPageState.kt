package moe.yumeyuka.yumehub.ui.navigation

import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.Stable
import androidx.compose.runtime.staticCompositionLocalOf
import java.util.LinkedHashMap
import moe.yumeyuka.yumehub.ui.component.PagingSlotKeys

internal const val MaxKeyedListStates = 16

/** 列表离开组合时的真实位置；分页重新收集数据首帧为空，不能指望 LazyListState 自己保住。 */
internal data class ListScrollAnchor(val index: Int, val offset: Int)

/** 滚动位置随路由子项存活；Glasmio 根据对应列表的位置恢复标题折叠状态。 */
@Stable
class AppPageState {
    val listState = LazyListState()
    val skeletonEntrance = SkeletonEntrance()
    private val refreshGates = lruMap<Any, PageRefreshGate>()

    private val pagingKeys = lruMap<String, PagingSlotKeys>()

    internal fun pagingKeys(key: String): PagingSlotKeys =
        pagingKeys.getOrPut(key) { PagingSlotKeys(key) }

    internal fun refreshGate(owner: Any): PageRefreshGate =
        refreshGates.getOrPut(owner) { PageRefreshGate() }

    private val keyedScrollAnchors = lruMap<String, ListScrollAnchor>()
    private val keyedListStates =
        lruMap<String, LazyListState> { evictedKey, _ ->
            keyedScrollAnchors.remove(evictedKey)
        }

    /** SaveableStateHolder keys must survive recreation; never use the LazyListState instance. */
    internal fun contentStateKey(state: LazyListState): String? =
        if (state === listState) null
        else keyedListStates.entries.firstOrNull { it.value === state }?.key

    /** 按数据源或页面模式复用状态；超出上限时淘汰最久未访问的 key，默认状态不参与淘汰。 */
    fun listState(key: String): LazyListState = keyedListStates.getOrPut(key) { LazyListState() }

    /** 页面离开组合时记下位置；首项回到顶部后不再保留旧锚点。 */
    internal fun rememberScrollAnchor(key: String, listState: LazyListState) {
        val index = listState.firstVisibleItemIndex
        val offset = listState.firstVisibleItemScrollOffset
        if (index == 0 && offset == 0) {
            keyedScrollAnchors.remove(key)
            return
        }
        keyedScrollAnchors[key] = ListScrollAnchor(index, offset)
    }

    internal fun scrollAnchor(key: String): ListScrollAnchor? = keyedScrollAnchors[key]

    /** 只在恢复请求已提交后清除，避免同一锚点被反复应用。 */
    internal fun clearScrollAnchor(key: String, anchor: ListScrollAnchor) {
        if (keyedScrollAnchors[key] === anchor) keyedScrollAnchors.remove(key)
    }
}

private inline fun <K, V> lruMap(
    crossinline onEvict: (K, V) -> Unit = { _, _ -> },
): LinkedHashMap<K, V> =
    object : LinkedHashMap<K, V>(MaxKeyedListStates, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<K, V>?): Boolean {
            if (size <= MaxKeyedListStates || eldest == null) return false
            onEvict(eldest.key, eldest.value)
            return true
        }
    }

val LocalAppPageState = staticCompositionLocalOf<AppPageState?> { null }
