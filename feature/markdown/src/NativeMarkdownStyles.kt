package moe.yumeyuka.yumehub.feature.markdown

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.sp
import io.github.neoruaa.glasmio.core.GlasmioTheme
import moe.yumeyuka.markdown.compose.HtmlStrings
import moe.yumeyuka.markdown.compose.HtmlStyles
import moe.yumeyuka.markdown.compose.HtmlTypography
import moe.yumeyuka.markdown.compose.MarkdownDefaults
import moe.yumeyuka.yumehub.locale.LocalAppStrings

@Composable
internal fun rememberNativeMarkdownStyles(
    transparentBackground: Boolean = false,
    compactBodyTypography: Boolean = false,
): HtmlStyles {
    val colors = GlasmioTheme.colors
    val dark = colors.isDark
    val background = if (transparentBackground) Color.Transparent else colors.elevatedBackground
    val bodyFont = GlasmioTheme.typography.bodyLarge.fontFamily ?: FontFamily.Default
    val strings = LocalAppStrings.current
    return remember(dark, background, bodyFont, compactBodyTypography, strings) {
        HtmlStyles(
            palette =
                MarkdownDefaults.githubPalette(dark)
                    .copy(background = background, tableHeaderBackground = background),
            typography =
                HtmlTypography(
                    bodyFontFamily = bodyFont,
                    bodyFontSize = if (compactBodyTypography) 14.sp else 16.sp,
                ),
            strings =
                HtmlStrings(
                    applySuggestion = strings.Markdown.ApplySuggestion,
                    applyingSuggestion = strings.Markdown.ApplyingSuggestion,
                    detailsExpand = strings.Markdown.DetailsExpand,
                    detailsCollapse = strings.Markdown.DetailsCollapse,
                    renderingFailed = strings.Markdown.RenderingFailed,
                    unsupportedContent = strings.Markdown.UnsupportedContent,
                    retry = strings.Common.Retry,
                    copyCode = strings.Markdown.CopyCode,
                    copiedCode = strings.Markdown.CopiedCode,
                    wrapCode = strings.Markdown.WrapCode,
                    unwrapCode = strings.Markdown.UnwrapCode,
                ),
        )
    }
}
