package moe.yumeyuka.yumehub.ui.component

import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.TextRange
import io.github.neoruaa.glasmio.core.GlasmioTheme
import io.github.neoruaa.glasmio.ui.GlasmioListRow
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import moe.yumeyuka.yumehub.data.repository.CommentSuggestions
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import org.koin.compose.koinInject

internal data class Mention(val start: Int, val end: Int, val prefix: String)

internal fun activeMention(text: CharSequence, selection: TextRange): Mention? {
    if (!selection.collapsed || selection.start !in 1..text.length) return null
    val caret = selection.start
    fun valid(c: Char) = c in 'a'..'z' || c in 'A'..'Z' || c in '0'..'9' || c == '-'
    var start = caret - 1
    while (start >= 0 && caret - start <= 40 && valid(text[start])) start--
    if (start < 0 || caret - start > 40 || text[start] != '@') return null
    if (start > 0 && !text[start - 1].isWhitespace() && text[start - 1] !in "([{:，。！：") return null
    var end = caret
    while (end < text.length && end - start <= 40 && valid(text[end])) end++
    if (end - start > 40) return null
    return Mention(start, end, text.subSequence(start + 1, caret).toString())
}

@Composable
fun CommentAssist(owner: String, repo: String, field: TextFieldState) {
    CommentAssist(owner, repo, field.text, field.selection) { start, end, insert ->
        field.edit {
            replace(start, end, insert)
            selection = TextRange(start + insert.length)
        }
    }
}

@Composable
fun CommentAssist(
    owner: String,
    repo: String,
    text: CharSequence,
    selection: TextRange,
    modifier: Modifier = Modifier,
    replace: (Int, Int, String) -> Unit,
) {
    val source: CommentSuggestions = koinInject()
    val session = remember(source, owner, repo) { lazy { source.session() } }
    key(session) {
        CommentAssistContent(
            text,
            selection,
            modifier,
            { session.value.mentions(owner, repo, it) },
            { session.value.replies() },
            replace,
        )
    }
}

@Composable
internal fun CommentAssistContent(
    text: CharSequence,
    selection: TextRange,
    modifier: Modifier,
    mentions: suspend (String) -> List<String>,
    saved: suspend () -> List<Pair<String, String>>,
    replace: (Int, Int, String) -> Unit,
) {
    val labels = LocalAppStrings.current.EditorMenu
    val colors = GlasmioTheme.colors
    val mention = activeMention(text, selection)
    var replies by remember { mutableStateOf(false) }
    val currentReplace by rememberUpdatedState(replace)
    Row(
        modifier
            .fillMaxWidth()
            .background(colors.elevatedBackground)
            .horizontalScroll(key(mention) { rememberScrollState() }),
        verticalAlignment = androidx.compose.ui.Alignment.CenterVertically,
    ) {
        if (mention != null)
            key(mention) {
                var users by remember { mutableStateOf<List<String>>(emptyList()) }
                var retry by remember { mutableIntStateOf(0) }
                var failed by remember { mutableStateOf(false) }
                LaunchedEffect(retry) {
                    failed = false
                    delay(200)
                    try {
                        users = mentions(mention.prefix)
                    } catch (e: CancellationException) {
                        throw e
                    } catch (_: Exception) {
                        failed = true
                    }
                }
                if (failed)
                    TextButton(onClick = { retry++ }) {
                        Text(labels.AssistError, color = colors.accent)
                    }
                users.forEach { login ->
                    TextButton(
                        onClick = {
                            val space =
                                if (text.getOrNull(mention.end)?.isWhitespace() == true) "" else " "
                            currentReplace(mention.start, mention.end, "@$login$space")
                        },
                    ) {
                        Text("@$login", color = colors.accent)
                    }
                }
            }
        TextButton(onClick = { replies = true }) {
            Text(labels.SavedReplies, color = colors.accent)
        }
    }
    if (replies) {
        var choices by remember { mutableStateOf<List<Pair<String, String>>?>(null) }
        var failed by remember { mutableStateOf(false) }
        var query by remember { mutableStateOf("") }
        var retry by remember { mutableIntStateOf(0) }
        LaunchedEffect(retry) {
            failed = false
            try {
                choices = saved()
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                failed = true
            }
        }
        val matches =
            choices.orEmpty().filter {
                it.first.contains(query, true) || it.second.contains(query, true)
            }
        SearchSelectionSheet(
            true,
            labels.SavedReplies,
            LocalAppStrings.current.Common.Search,
            query,
            { query = it },
            { replies = false },
            {},
            showConfirm = false,
        ) { finish ->
            when {
                failed -> item { GlasmioListRow(title = labels.AssistError, onClick = { retry++ }) }
                choices == null -> item { Text(labels.Loading, color = colors.content) }
                choices.isNullOrEmpty() ->
                    item { Text(labels.EmptyReplies, color = colors.content) }
                matches.isEmpty() ->
                    item {
                        Text(LocalAppStrings.current.EditorSearch.NoMatches, color = colors.content)
                    }
                else ->
                    items(matches) { (title, body) ->
                        GlasmioListRow(
                            title = title,
                            subtitle = body.take(100),
                            onClick = {
                                finish {
                                    currentReplace(selection.min, selection.max, body)
                                    replies = false
                                }
                            },
                        )
                    }
            }
        }
    }
}
