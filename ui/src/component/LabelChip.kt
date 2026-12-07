package moe.yumeyuka.yumehub.ui.component

import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import io.github.neoruaa.glasmio.core.GlasmioTheme

@Composable
fun labelColor(color: String?): Color =
    color
        ?.takeIf { value ->
            value.length == 6 && value.all { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' }
        }
        ?.toLongOrNull(16)
        ?.let { Color((it or 0xFF000000).toInt()) } ?: GlasmioTheme.colors.secondaryContent
