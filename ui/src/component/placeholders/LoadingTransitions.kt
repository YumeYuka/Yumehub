package moe.yumeyuka.yumehub.ui.component.placeholders

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.IntSize
import io.github.neoruaa.glasmio.ui.GlasmioGroupedList
import kotlin.math.roundToInt
import moe.yumeyuka.yumehub.ui.component.LocalReadingReceipt
import moe.yumeyuka.yumehub.ui.component.skeleton.SkeletonSwap
import moe.yumeyuka.yumehub.ui.navigation.LocalAppPageHost
import moe.yumeyuka.yumehub.ui.navigation.LocalCardMotionEnabled

// Apple UnitCurve curves: easeOut (0, 0, 0.58, 1) and easeIn (0.42, 0, 1, 1).
private val IosEaseOut = CubicBezierEasing(0f, 0f, 0.58f, 1f)
private val IosEaseIn = CubicBezierEasing(0.42f, 0f, 1f, 1f)

internal val CardEnterSpec = tween<Float>(360, easing = IosEaseOut)
val CardSizeSpec =
    spring<IntSize>(dampingRatio = 1f, stiffness = 320f, visibilityThreshold = IntSize(1, 1))
private val CardContentEnterSpec = tween<Float>(300, easing = IosEaseOut)
private val CardContentExitSpec = tween<Float>(200, delayMillis = 60, easing = IosEaseIn)

/**
 * 首次显示时使用同一套骨架交接。
 *
 * 只有数据未到才暂缓正文；路由入场结束不再是组合条件，缓存行随页面一起滑入并立即可点。 重内容（Markdown、diff、分页列表）各自在自己的渲染器里按入场状态决定挂载时机。
 */
@Composable
fun LoadingContent(
    loading: Boolean,
    modifier: Modifier = Modifier,
    placeholder: @Composable () -> Unit,
    content: @Composable () -> Unit,
) {
    SkeletonSwap(
        loading = loading,
        modifier = modifier,
        contentPending = loading,
        placeholder = placeholder,
        content = content,
    )
}

@Composable
fun LoadingCard(
    loading: Boolean,
    modifier: Modifier = Modifier,
    grouped: Boolean = true,
    placeholder: @Composable () -> Unit,
    content: @Composable () -> Unit,
) {
    if (grouped) {
        GlasmioGroupedList(modifier = modifier) {
            LoadingContent(loading, placeholder = placeholder, content = content)
        }
    } else {
        LoadingContent(
            loading = loading,
            modifier = modifier,
            placeholder = placeholder,
            content = content,
        )
    }
}

/** Owned by the bounded route document cache. No pixels, View or Compose state are retained. */
class DocumentGeometry {
    private var environment: Any? = null
    private var width = 0
    private var height = 0

    fun heightFor(width: Int, environment: Any): Int =
        if (this.width == width && this.environment == environment) height else 0

    internal fun drawn(width: Int, height: Int, environment: Any) {
        this.width = width
        this.height = height
        this.environment = environment
    }
}

/** 文档正文先挂载，加载期间按缓存或骨架高度占位。渲染器可画后，正文与槽高同一拍交接。 */
@Composable
fun LoadingOverlay(
    loading: Boolean,
    documentKey: Any,
    modifier: Modifier = Modifier,
    geometry: DocumentGeometry? = null,
    layoutKey: Any,
    reservedHeight: Int,
    layoutWidth: Int,
    visible: Boolean = true,
    animateReveal: Boolean = true,
    onPresented: (() -> Unit)? = null,
    placeholder: @Composable () -> Unit,
    content: @Composable () -> Unit,
) {
    val receipt = LocalReadingReceipt.current
    val owner = remember(documentKey, loading) { Any() }
    DisposableEffect(receipt, owner) {
        onDispose { if (receipt != null && receipt.drawnBy === owner) receipt.drawnBy = null }
    }
    val active = LocalAppPageHost.current?.isCurrent != false
    val width = layoutWidth
    var presented by remember(owner) { mutableStateOf(false) }
    LaunchedEffect(owner, presented) { if (presented) onPresented?.invoke() }
    SkeletonSwap(
        loading = loading,
        modifier = modifier,
        contentPending = false,
        reservedHeight = reservedHeight,
        animate = animateReveal && LocalCardMotionEnabled.current,
        placeholder = placeholder,
    ) {
        Box(
            Modifier.then(
                    if (loading || !visible) Modifier.clearAndSetSemantics {} else Modifier,
                )
                .drawWithContent {
                    if (!loading) {
                        drawContent()
                        if (visible && size.width > 0f && size.height > 0f) {
                            if (active) {
                                geometry?.drawn(width, size.height.roundToInt(), layoutKey)
                                if (!presented) presented = true
                            }
                            if (receipt != null && receipt.drawnBy !== owner)
                                receipt.drawnBy = owner
                        }
                    }
                },
            propagateMinConstraints = true,
        ) {
            content()
        }
    }
}

/** Only presence changes animate; a cached field is composed at full size on its first frame. */
@Composable
fun <T : Any> AnimatedCardField(
    value: T?,
    expand: Boolean = true,
    content: @Composable (T) -> Unit,
) {
    val animate = LocalCardMotionEnabled.current
    val enter =
        when {
            !animate -> EnterTransition.None
            expand -> fadeIn(CardContentEnterSpec) + expandVertically(CardSizeSpec, Alignment.Top)
            // 行内的计数与头像只做淡入，和卡片条目的入场保持同一节奏。
            else -> fadeIn(CardEnterSpec)
        }
    val exit =
        when {
            !animate -> ExitTransition.None
            expand -> fadeOut(CardContentExitSpec) + shrinkVertically(CardSizeSpec, Alignment.Top)
            else -> fadeOut(CardContentExitSpec)
        }
    AnimatedVisibility(
        visible = value != null,
        enter = enter,
        exit = exit,
        label = "card-field",
    ) {
        // Keep the outgoing value for its fade; forget it when the field leaves composition.
        var last by remember { mutableStateOf(value) }
        if (value != null && value != last) SideEffect { last = value }
        (value ?: last)?.let { content(it) }
    }
}
