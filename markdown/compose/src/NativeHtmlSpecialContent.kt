package moe.yumeyuka.markdown.compose

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.selection.DisableSelection
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import moe.yumeyuka.markdown.core.HtmlElement

@Composable
internal fun NativeHtmlSvg(
    element: HtmlElement,
    context: NativeHtmlRenderContext,
    modifier: Modifier = Modifier,
) {
    NativeHtmlFailure(
        element.key,
        "SVG_RENDERER_UNAVAILABLE",
        "SVG renderer removed",
        context,
        modifier,
    )
}

@Composable
internal fun NativeHtmlFailure(
    nodeKey: String,
    code: String,
    message: String,
    context: NativeHtmlRenderContext,
    modifier: Modifier = Modifier,
) {
    LaunchedEffect(nodeKey, code, message) {
        context.actions.onError?.invoke(HtmlRenderIssue(nodeKey, code, message))
    }
    DisableSelection {
        BasicText(
            context.style.strings.renderingFailed.ifBlank {
                context.style.strings.unsupportedContent
            },
            modifier
                .heightIn(min = 1.dp)
                .background(context.style.palette.codeBackground)
                .testTag("html-engine:$nodeKey:failed"),
            style = context.textStyle.copy(color = context.style.palette.textSecondary),
        )
    }
}
