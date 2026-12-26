package moe.yumeyuka.yumehub.ui.component.skeleton

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.layoutId
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.util.lerp
import kotlin.time.TimeMark
import kotlin.time.TimeSource
import kotlinx.coroutines.delay
import moe.yumeyuka.yumehub.ui.navigation.LocalCardMotionEnabled
import moe.yumeyuka.yumehub.ui.navigation.LocalRouteEntryReady

/** 骨架交接的唯一时序与曲线；所有 Card、文档正文都从这里取参数。 */
object SkeletonTiming {
    internal const val ShowDelayMillis = 120L
    internal const val MinVisibleMillis = 240L
    internal val SwapSpec =
        spring(dampingRatio = 1.08f, stiffness = 220f, visibilityThreshold = 0.001f)
}

private const val BodySlot = "skeleton-swap-body"
private const val PlaceholderSlot = "skeleton-swap-placeholder"

/**
 * The static skeleton and body crossfade on one spring. Height changes follow that same progress
 * without reflowing, blurring or scaling the text.
 *
 * 已有正文随页面直接呈现；只有真实等待数据时才显示骨架。
 *
 * @param loading Data is not ready; delay the skeleton only when actually waiting on data.
 * @param contentPending 为 true 时暂缓组合正文；需要先挂载测量的文档传 false。
 * @param entrance 入场期间立即显示等待中的骨架，其余加载短暂延迟，避免闪烁。
 * @param reservedHeight Cached pixel height for the loading slot, or 0 to measure the skeleton.
 * @param parentAnimatesHeight Report the target height when the body starts fading in. The parent
 *   animates and clips the frame; neither slot is scaled to fit it.
 */
@Composable
fun SkeletonSwap(
    loading: Boolean,
    modifier: Modifier = Modifier,
    contentPending: Boolean = loading,
    entrance: Boolean = loading && !LocalRouteEntryReady.current,
    reservedHeight: Int = 0,
    parentAnimatesHeight: Boolean = false,
    animate: Boolean = true,
    placeholder: @Composable () -> Unit,
    content: @Composable () -> Unit,
) {
    // A measured document is being remounted. Wait for this renderer, not another entrance.
    val restoring = reservedHeight > 0
    var shownAt by remember { mutableStateOf<TimeMark?>(null) }
    val waiting = loading || contentPending
    val shown = shownAt
    val showSkeleton = (waiting && entrance) || shown != null
    val handoff =
        if (!waiting && shown != null && animate && !restoring && LocalCardMotionEnabled.current)
            remember { Animatable(0f) }
        else null
    if (waiting && shown == null) {
        LaunchedEffect(entrance) {
            if (!entrance) delay(SkeletonTiming.ShowDelayMillis)
            shownAt = TimeSource.Monotonic.markNow()
        }
    } else if (!waiting && shown != null) {
        LaunchedEffect(handoff) {
            if (handoff != null) {
                val remaining =
                    SkeletonTiming.MinVisibleMillis - shown.elapsedNow().inWholeMilliseconds
                if (remaining > 0) delay(remaining)
                handoff.animateTo(1f, SkeletonTiming.SwapSpec)
            }
            shownAt = null
        }
    }
    val hold = waiting || handoff != null
    Layout(
        modifier = if (parentAnimatesHeight) modifier else modifier.clipToBounds(),
        content = {
            if (!contentPending) {
                Column(Modifier.layoutId(BodySlot)) { content() }
            }
            if (hold) {
                // Only a still-waiting slot swallows pointers. Once the body is drawn the fading
                // placeholder is decoration: taps must reach the real row.
                Box(
                    Modifier.layoutId(PlaceholderSlot)
                        .then(
                            if (waiting)
                                Modifier.pointerInput(Unit) {
                                    awaitPointerEventScope {
                                        while (true) awaitPointerEvent()
                                    }
                                }
                            else Modifier,
                        )
                        .clearAndSetSemantics {},
                    propagateMinConstraints = true,
                ) {
                    placeholder()
                }
            }
        },
    ) { measurables, limits ->
        val body = measurables.firstOrNull { it.layoutId == BodySlot }?.measure(limits)
        val skeleton = measurables.firstOrNull { it.layoutId == PlaceholderSlot }?.measure(limits)
        val reserved =
            (reservedHeight.takeIf { it > 0 }
                    ?: skeleton?.height
                    ?: body?.height
                    ?: limits.minHeight)
                .coerceIn(limits.minHeight, limits.maxHeight)
        val target = body?.height ?: reserved
        val width =
            if (waiting) maxOf(body?.width ?: 0, skeleton?.width ?: 0, limits.minWidth)
            else body?.width ?: skeleton?.width ?: limits.minWidth
        val height =
            when {
                waiting -> reserved
                handoff == null || target == reserved -> target
                // Retarget the parent once, when the fade starts after its minimum visible time.
                parentAnimatesHeight -> if (handoff.targetValue == 1f) target else reserved
                else -> lerp(reserved, target, handoff.value.coerceIn(0f, 1f))
            }
        layout(width, height) {
            val progress = handoff?.value?.coerceIn(0f, 1f) ?: 0f
            when {
                // Renderer readiness can depend on placement even before the document can draw.
                waiting && loading -> body?.placeRelativeWithLayer(0, 0) { alpha = 0f }
                handoff != null && progress > 0f ->
                    body?.placeRelativeWithLayer(0, 0) { alpha = progress }
                !hold -> body?.placeRelative(0, 0)
            }
            if (waiting) {
                if (showSkeleton) skeleton?.placeRelative(0, 0)
                else skeleton?.placeRelativeWithLayer(0, 0) { alpha = 0f }
            } else if (handoff != null && progress < 1f) {
                skeleton?.placeRelativeWithLayer(0, 0) { alpha = 1f - progress }
            }
        }
    }
}
