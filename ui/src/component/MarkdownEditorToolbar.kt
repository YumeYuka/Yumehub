package moe.yumeyuka.yumehub.ui.component

import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.rememberScrollState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.neoruaa.glasmio.core.GlasmioTheme
import io.github.neoruaa.glasmio.ui.GlasmioIconButton
import io.github.yumeyucca.lucide.*
import moe.yumeyuka.yumehub.locale.LocalAppStrings

val LocalEditorFocusReady = staticCompositionLocalOf { true }

@Composable
fun MarkdownEditorToolbar(
    hasSelection: Boolean,
    enabled: Boolean,
    onAction: (MarkdownEditAction) -> Unit,
    modifier: Modifier = Modifier,
    actionSize: Dp = EditorDockActionSize,
) {
    val strings = LocalAppStrings.current.EditorMenu
    val actions =
        if (hasSelection) MarkdownEditAction.entries
        else
            listOf(
                MarkdownEditAction.CodeBlock,
                MarkdownEditAction.Quote,
                MarkdownEditAction.BulletedList,
                MarkdownEditAction.NumberedList,
                MarkdownEditAction.TaskList,
                MarkdownEditAction.Heading,
                MarkdownEditAction.Bold,
                MarkdownEditAction.Italic,
                MarkdownEditAction.Strike,
                MarkdownEditAction.InlineCode,
                MarkdownEditAction.Link,
            )
    Row(
        modifier = modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        actions.forEach { action ->
            val icon =
                when (action) {
                    MarkdownEditAction.Bold -> Lucide.Bold
                    MarkdownEditAction.Italic -> Lucide.Italic
                    MarkdownEditAction.Strike -> Lucide.Strikethrough
                    MarkdownEditAction.InlineCode -> Lucide.Code
                    MarkdownEditAction.Link -> Lucide.Link
                    MarkdownEditAction.Quote -> Lucide.Quote
                    MarkdownEditAction.BulletedList -> Lucide.List
                    MarkdownEditAction.NumberedList -> Lucide.ListOrdered
                    MarkdownEditAction.TaskList -> Lucide.ListChecks
                    MarkdownEditAction.Heading -> Lucide.Heading
                    MarkdownEditAction.CodeBlock -> Lucide.SquareCode
                }
            GlasmioIconButton(
                onClick = { onAction(action) },
                enabled = enabled,
                // 与外层胶囊使用同一不透明兜底，避免透明黑被强制转成纯黑。
                navigationSurfaceColor =
                    if (GlasmioTheme.appearance.reduceTransparency) GlasmioTheme.colors.container
                    else Color.Transparent,
                sampleBackdrop = false,
                size = actionSize,
            ) {
                AppIcon(
                    icon,
                    contentDescription = action.label(strings),
                    size = 20.dp,
                    tint = GlasmioTheme.colors.content,
                )
            }
        }
    }
}
