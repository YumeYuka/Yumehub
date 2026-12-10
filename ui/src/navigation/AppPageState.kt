package moe.yumeyuka.yumehub.ui.navigation

import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.Stable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.paging.ItemSnapshotList
import java.util.LinkedHashMap
import moe.yumeyuka.yumehub.ui.component.PagingSlotKeys
import top.yukonga.miuix.kmp.basic.TopAppBarState

internal const val MaxKeyedListStates = 16

/** 列表离开组合时的真实位置；分页重新收集数据首帧为空，不能指望 LazyListState 自己保住。 */
internal data class ListScrollAnchor(val index: Int, val offset: Int)

/**
 * 滚动状态随路由子项存活，不因页面暂时移出组合而重置。
 *
 * 顶栏折叠偏移按列表身份保存：页面被覆盖后回来，顶栏与正文位置一起恢复，不会出现大标题 展开而正文已经在中间的状态。
 */
@Stable
class AppPageState {
    val listState = LazyListState()
    val skeletonEntrance = SkeletonEntrance()
    private val refreshGates = lruMap<Any, PageRefreshGate>()

    internal fun forgetPagingFrame(key: String) {
        pagingFrames.remove(key)
    }

    private val pagingFrames = lruMap<String, List<Any?>>()
    private val pagingKeys = lruMap<String, PagingSlotKeys>()

    internal fun pagingKeys(key: String): PagingSlotKeys =
        pagingKeys.getOrPut(key) { PagingSlotKeys(key) }

    internal fun refreshGate(owner: Any): PageRefreshGate =
        refreshGates.getOrPut(owner) { PageRefreshGate() }

    @Suppress("UNCHECKED_CAST")
    internal fun <T : Any> pagingFrame(key: String): List<T?>? = pagingFrames[key] as? List<T?>

    internal fun retainPagingFrame(key: String, items: ItemSnapshotList<*>) {
        pagingFrames[key] = items
    }

    private val keyedTopBarStates = lruMap<LazyListState, TopAppBarState>()
    private val keyedScrollAnchors = lruMap<String, ListScrollAnchor>()
    private val keyedListStates =
        lruMap<String, LazyListState> { evictedKey, evictedState ->
            keyedTopBarStates.remove(evictedState)
            keyedScrollAnchors.remove(evictedKey)
        }

    /** SaveableStateHolder keys must survive recreation; never use the LazyListState instance. */
    internal fun contentStateKey(state: LazyListState): String? =
        if (state === listState) null
        else keyedListStates.entries.firstOrNull { it.value === state }?.key

    /** 按数据源或页面模式复用状态；超出上限时淘汰最久未访问的 key，默认状态不参与淘汰。 */
    fun listState(key: String): LazyListState = keyedListStates.getOrPut(key) { LazyListState() }

    /** 顶栏折叠状态与列表一一对应，同一列表回到组合时沿用上次的偏移。 */
    internal fun topBarState(listState: LazyListState): TopAppBarState =
        keyedTopBarStates.getOrPut(listState) {
            TopAppBarState(
                initialHeightOffsetLimit = -Float.MAX_VALUE,
                initialHeightOffset = 0f,
                initialContentOffset = 0f,
            )
        }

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
