package moe.yumeyuka.yumehub.ui.navigation

import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.LocalContentColor
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import io.github.neoruaa.glasmio.core.GlasmioTheme
import io.github.neoruaa.glasmio.glass.GlasmioToolbarActionGroup
import io.github.neoruaa.glasmio.glass.GlasmioToolbarActionStyle
import io.github.neoruaa.glasmio.glass.GlassSurfaceStyle
import io.github.neoruaa.glasmio.glass.LocalGlassSurfaceBrightness
import io.github.neoruaa.glasmio.glass.LocalGlassSurfaceStyle
import top.yukonga.miuix.kmp.basic.ScrollBehavior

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

/** 官方 Miuix 顶栏与大小标题联动，只适配原有返回和 Action 槽。 */
@Composable
internal fun PageTopBar(
    title: String,
    backgroundColor: Color,
    scrollBehavior: ScrollBehavior,
    isContentScrolled: Boolean,
    modifier: Modifier = Modifier,
    largeTitle: String = title,
    largeTitleSuffix: String? = null,
    largeTitleOptions: LargeTitleOptions = LargeTitleOptions(),
    contentModifier: Modifier = Modifier,
    navigation: @Composable () -> Unit = {},
    actions: @Composable RowScope.() -> Unit = {},
) {
    val sharedHeader = LocalPageHeader.current != null
    CompositionLocalProvider(
        LocalGlassSurfaceBrightness provides 1f,
        LocalGlassSurfaceStyle provides GlassSurfaceStyle.Navigation,
        LocalContentColor provides GlasmioTheme.colors.content,
    ) {
        MiuixGlassTopAppBar(
            title = if (sharedHeader) "" else title,
            largeTitle = largeTitle,
            largeTitleSuffix = largeTitleSuffix,
            largeTitleOptions = largeTitleOptions,
            backgroundColor = backgroundColor,
            scrollBehavior = scrollBehavior,
            isContentScrolled = isContentScrolled,
            modifier = modifier,
            contentModifier = contentModifier,
            navigationIcon = {
                if (!sharedHeader) {
                    // 只补偿原按钮的 16dp 边距和 27dp 中心，不移动原生标题。
                    GlasmioToolbarActionGroup(
                        modifier = Modifier.padding(start = 4.dp).offset(y = 1.dp),
                        style = GlasmioToolbarActionStyle.Merged,
                    ) {
                        navigation()
                    }
                }
            },
            actions = {
                if (!sharedHeader) {
                    GlasmioToolbarActionGroup(
                        modifier = Modifier.padding(end = 4.dp).offset(y = 1.dp),
                        style = GlasmioToolbarActionStyle.Merged,
                        content = actions,
                    )
                }
            },
        )
    }
}
