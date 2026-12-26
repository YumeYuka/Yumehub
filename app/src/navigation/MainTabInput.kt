package moe.yumeyuka.yumehub.navigation

import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerType
import androidx.compose.ui.input.pointer.pointerInput

/** 在 Glasmio 的 Main 阶段之前取消拖选，点击反馈和无障碍操作仍由原控件处理。 */
internal fun Modifier.mainTabTapOnly(): Modifier =
    pointerInput(Unit) {
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
            // 与 Glasmio 的 awaitHorizontalControlGesture 使用相同的鼠标和触屏阈值。
            val slop =
                viewConfiguration.touchSlop / if (down.type == PointerType.Mouse) 144f else 1f
            do {
                val event = awaitPointerEvent(PointerEventPass.Initial)
                val change = event.changes.firstOrNull { it.id == down.id } ?: break
                if ((change.position - down.position).getDistance() >= slop) {
                    change.consume()
                    break
                }
            } while (change.pressed)
        }
    }
