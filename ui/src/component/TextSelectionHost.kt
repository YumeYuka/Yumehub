package moe.yumeyuka.yumehub.ui.component

import androidx.compose.foundation.text.selection.LocalTextSelectionColors
import androidx.compose.foundation.text.selection.TextSelectionColors
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import io.github.neoruaa.glasmio.core.GlasmioTheme
import io.github.neoruaa.glasmio.ui.GlasmioCascadingMenuItem
import moe.yumeyuka.yumehub.locale.EditorMenuStrings
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.ui.component.text.GlasmioTextSelectionHost
import moe.yumeyuka.yumehub.ui.component.text.GlasmioTextSelectionLabels
import moe.yumeyuka.yumehub.ui.component.text.LocalGlasmioTextEditingHost

private class SelectionActions {
    var owner by mutableStateOf<Any?>(null)
        private set

    var items by mutableStateOf(emptyList<GlasmioCascadingMenuItem>())
        private set

    fun activate(owner: Any, items: List<GlasmioCascadingMenuItem>) {
        this.owner = owner
        this.items = items
    }

    fun clear(owner: Any) {
        if (this.owner === owner) {
            this.owner = null
            items = emptyList()
        }
    }
}

private val LocalSelectionActions = staticCompositionLocalOf<SelectionActions?> { null }

/** 窗口只安装一个 Glasmio 编辑宿主，同时接管旧、新两种文本菜单入口。 */
@Composable
fun TextSelectionHost(content: @Composable () -> Unit) {
    val registry = remember { SelectionActions() }
    val strings = LocalAppStrings.current.EditorMenu
    val accent = GlasmioTheme.colors.accent
    val selectionColors =
        remember(accent) {
            TextSelectionColors(
                handleColor = accent,
                backgroundColor = accent.copy(alpha = 0.28f),
            )
        }
    val selectionLabels =
        remember(strings) {
            GlasmioTextSelectionLabels(
                cut = strings.Cut,
                copy = strings.Copy,
                paste = strings.Paste,
                selectAll = strings.SelectAll,
                autofill = strings.Autofill,
                more = strings.More,
                expanded = strings.Expanded,
                collapsed = strings.Collapsed,
            )
        }
    CompositionLocalProvider(
        LocalSelectionActions provides registry,
        LocalTextSelectionColors provides selectionColors,
    ) {
        GlasmioTextSelectionHost(
            labels = selectionLabels,
            additionalItems = registry.items,
            content = content,
        )
    }
}

/** 仅把当前聚焦输入框的动作交给窗口宿主，菜单回调始终使用最新的正文选区。 */
@Composable
fun rememberMarkdownSelectionModifier(
    state: MarkdownEditorState,
    enabled: Boolean,
    onSourceChange: (String) -> Unit,
): Modifier {
    val registry = LocalSelectionActions.current ?: return Modifier
    val owner = remember(state) { Any() }
    val editingHost = LocalGlasmioTextEditingHost.current
    val ownsActions = registry.owner === owner
    val latestEnabled by rememberUpdatedState(enabled)
    val latestOnSourceChange by rememberUpdatedState(onSourceChange)
    val hasSelection by remember(state) { derivedStateOf { !state.value.selection.collapsed } }
    val strings = LocalAppStrings.current.EditorMenu
    val items =
        remember(state, enabled, hasSelection, strings) {
            fun action(symbol: String, operation: MarkdownEditAction) =
                GlasmioCascadingMenuItem(
                    title = operation.label(strings),
                    systemName = symbol,
                    enabled = enabled && (hasSelection || operation in BlockActions),
                    onClick = {
                        if (latestEnabled && registry.owner === owner) {
                            state.apply(operation)
                            latestOnSourceChange(state.value.text)
                        }
                    },
                )
            listOf(
                GlasmioCascadingMenuItem(
                    title = strings.Format,
                    systemName = "textformat",
                    enabled = enabled,
                    children =
                        listOf(
                            action("bold", MarkdownEditAction.Bold),
                            action("italic", MarkdownEditAction.Italic),
                            action("strikethrough", MarkdownEditAction.Strike),
                            action(
                                "chevron.left.forwardslash.chevron.right",
                                MarkdownEditAction.InlineCode,
                            ),
                            action("link", MarkdownEditAction.Link),
                            action("text.quote", MarkdownEditAction.Quote),
                            action("number", MarkdownEditAction.Heading),
                            action("list.bullet", MarkdownEditAction.BulletedList),
                            action("list.number", MarkdownEditAction.NumberedList),
                            action("checklist", MarkdownEditAction.TaskList),
                            action("curlybraces", MarkdownEditAction.CodeBlock),
                        ),
                ),
            )
        }
    SideEffect {
        if (ownsActions) {
            if (enabled) registry.activate(owner, items) else registry.clear(owner)
        }
    }
    DisposableEffect(registry, owner) { onDispose { registry.clear(owner) } }
    return Modifier.onFocusChanged { focus ->
        if (focus.isFocused && enabled) registry.activate(owner, items)
        // 级联菜单接管焦点时保留正文 owner，动作仍应用于 state 的当前选区。
        else if (!enabled || editingHost?.menuOwnsFocus != true) registry.clear(owner)
    }
}

internal fun MarkdownEditAction.label(strings: EditorMenuStrings): String =
    when (this) {
        MarkdownEditAction.Bold -> strings.Bold
        MarkdownEditAction.Italic -> strings.Italic
        MarkdownEditAction.Strike -> strings.Strike
        MarkdownEditAction.InlineCode -> strings.InlineCode
        MarkdownEditAction.Link -> strings.Link
        MarkdownEditAction.Quote -> strings.Quote
        MarkdownEditAction.Heading -> strings.Heading
        MarkdownEditAction.BulletedList -> strings.BulletedList
        MarkdownEditAction.NumberedList -> strings.NumberedList
        MarkdownEditAction.TaskList -> strings.TaskList
        MarkdownEditAction.CodeBlock -> strings.CodeBlock
    }

private val BlockActions =
    setOf(
        MarkdownEditAction.Quote,
        MarkdownEditAction.Heading,
        MarkdownEditAction.BulletedList,
        MarkdownEditAction.NumberedList,
        MarkdownEditAction.TaskList,
        MarkdownEditAction.CodeBlock,
    )
