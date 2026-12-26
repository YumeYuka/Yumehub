package moe.yumeyuka.yumehub.ui.navigation

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.text.TextStyle
import io.github.neoruaa.glasmio.scaffold.glasmioAdaptiveContent
import io.github.neoruaa.glasmio.ui.GlasmioToolbarDefaults
import io.github.neoruaa.glasmio.ui.GlasmioTopBar

@Immutable
internal data class LargeTitleOptions(
    val loading: Boolean = false,
    val leading: (@Composable () -> Unit)? = null,
    val subtitle: String? = null,
    val maxLines: Int = 1,
    val style: TextStyle? = null,
    val eyebrow: (@Composable () -> Unit)? = null,
    val trailing: (@Composable () -> Unit)? = null,
    val footer: (@Composable () -> Unit)? = null,
    val onClick: (() -> Unit)? = null,
)

/** 导航栈已绘制 GlasmioPageTitle 和共享按钮；独立页面才需要自己的 GlasmioTopBar。 */
@Composable
internal fun PageTopBar(
    title: String,
    modifier: Modifier = Modifier,
    collapseProgress: () -> Float = { 1f },
    scrollEdgeProgress: () -> Float = { 1f },
    solidBackground: Color? = null,
    titleContent: (@Composable () -> Unit)? = null,
    navigation: @Composable () -> Unit = {},
    actions: @Composable RowScope.() -> Unit = {},
) {
    Box(modifier.fillMaxWidth().glasmioAdaptiveContent()) {
        if (solidBackground != null) {
            Box(
                Modifier.matchParentSize()
                    .graphicsLayer { alpha = scrollEdgeProgress().coerceIn(0f, 1f) }
                    .background(solidBackground),
            )
        }
        Box(
            Modifier.fillMaxWidth()
                .windowInsetsPadding(WindowInsets.systemBars.only(WindowInsetsSides.Top))
                .height(GlasmioToolbarDefaults.Height),
            contentAlignment = Alignment.Center,
        ) {
            if (LocalPageHeader.current == null) {
                GlasmioTopBar(
                    title = if (titleContent == null) title else "",
                    collapseProgressProvider = collapseProgress,
                    navigation = navigation,
                    actions = actions,
                )
            }
            titleContent?.invoke()
        }
    }
}
