package moe.yumeyuka.yumehub.ui.component

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import io.github.neoruaa.glasmio.core.GlasmioTheme
import io.github.neoruaa.glasmio.ui.*
import io.github.yumeyucca.lucide.*
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import moe.yumeyuka.yumehub.data.api.dto.RepositoryDto
import moe.yumeyuka.yumehub.data.cache.CommandState
import moe.yumeyuka.yumehub.data.cache.WritePhase
import moe.yumeyuka.yumehub.data.repository.NewRepository
import moe.yumeyuka.yumehub.data.repository.RepositoryCreator
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.ui.navigation.LocalAppPageHost
import org.koin.compose.koinInject

@Composable
fun NewRepositorySheet(account: String, onDismiss: () -> Unit, onCreated: (RepositoryDto) -> Unit) {
    val api: RepositoryCreator = koinInject()
    RepositoryForm(account, onDismiss, onCreated, api::options, api::create)
}

@Composable
internal fun RepositoryForm(
    account: String,
    onDismiss: () -> Unit,
    onCreated: (RepositoryDto) -> Unit,
    load: suspend (String, Boolean) -> List<Pair<String, String>>,
    create: suspend (String, NewRepository) -> CommandState<RepositoryDto>,
) {
    val scope = rememberCoroutineScope()
    val host = LocalAppPageHost.current
    val strings = LocalAppStrings.current.Repository
    val common = LocalAppStrings.current.Common
    val open by rememberUpdatedState(onCreated)
    var name by rememberSaveable(account) { mutableStateOf("") }
    var template by rememberSaveable(account) { mutableStateOf("") }
    var description by rememberSaveable(account) { mutableStateOf("") }
    var privateRepo by rememberSaveable(account) { mutableStateOf(true) }
    var readme by rememberSaveable(account) { mutableStateOf(false) }
    var branches by rememberSaveable(account) { mutableStateOf(false) }
    var ignore by rememberSaveable(account) { mutableStateOf("") }
    var license by rememberSaveable(account) { mutableStateOf("") }
    var pickLicense by remember { mutableStateOf<Boolean?>(null) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val form =
        NewRepository(
            name.trim(),
            description.trim(),
            privateRepo,
            template.trim(),
            branches,
            readme,
            ignore,
            license,
        )
    val canDismiss by rememberUpdatedState(!busy)
    val sheet =
        rememberGlasmioSheetState(skipPartiallyExpanded = true) {
            it != GlasmioSheetValue.Hidden || canDismiss
        }
    LaunchedEffect(form) { error = null }
    val dismiss = { if (!busy && pickLicense == null) onDismiss() }
    fun submit() {
        if (busy || !form.valid || host?.isCurrent == false) return
        busy = true
        error = null
        scope.launch {
            try {
                val result = create(account, form)
                val created = result.result
                if (result.phase == WritePhase.IDLE && created != null) {
                    onDismiss()
                    if (host?.isCurrent != false) open(created)
                } else
                    error =
                        if (result.phase == WritePhase.UNCERTAIN) strings.CreateUncertain
                        else strings.CreateFailed
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                error = strings.CreateFailed
            } finally {
                busy = false
            }
        }
    }
    AppBottomSheet(
        strings.NewRepository,
        dismiss,
        visible = pickLicense == null,
        fitContent = true,
        sheetState = sheet,
        dismissOnBackPress = !busy,
        dismissOnClickOutside = !busy,
        topBar = {
            GlasmioTopBar(
                title = strings.NewRepository,
                subtitle = account,
                navigation = {
                    GlasmioIconButton(onClick = dismiss, enabled = !busy) {
                        AppIcon(Lucide.X, contentDescription = common.Close)
                    }
                },
                actions = {
                    GlasmioIconButton(onClick = ::submit, enabled = form.valid && !busy) {
                        AppIcon(Lucide.Check, contentDescription = strings.Create)
                    }
                },
            )
        },
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            RepoInput(strings.RepoName, name, !busy) { if (it.length <= 100) name = it }
            RepoInput(strings.Description, description, !busy) {
                if (it.length <= 350) description = it
            }
            RepoInput(strings.TemplateRepo, template, !busy) { if (it.length <= 202) template = it }
            GlasmioGroupedList {
                RepoToggle(strings.Private, privateRepo, !busy) { privateRepo = it }
                if (form.template.isNotEmpty())
                    RepoToggle(strings.IncludeBranches, branches, !busy) { branches = it }
                else {
                    RepoToggle(strings.InitReadme, readme, !busy) { readme = it }
                    GlasmioListRow(
                        title = strings.IgnoreTemplate,
                        detail = ignore.ifBlank { strings.NoTemplate },
                        enabled = !busy,
                        onClick = { pickLicense = false },
                    )
                    GlasmioListRow(
                        title = strings.License,
                        detail = license.ifBlank { strings.NoTemplate },
                        enabled = !busy,
                        onClick = { pickLicense = true },
                    )
                }
            }
            val notice =
                when {
                    busy -> common.MutationPending
                    !form.valid && name.isNotBlank() -> strings.CreateInvalid
                    else -> error
                }
            if (notice != null) Text(notice, color = GlasmioTheme.colors.content)
        }
    }
    pickLicense?.let { licenses ->
        var choices by remember { mutableStateOf<List<Pair<String, String>>?>(null) }
        var query by remember { mutableStateOf("") }
        var failed by remember { mutableStateOf(false) }
        var retry by remember { mutableIntStateOf(0) }
        LaunchedEffect(account, licenses, retry) {
            failed = false
            try {
                choices = load(account, licenses)
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                failed = true
            }
        }
        val options =
            listOf("" to strings.NoTemplate) +
                choices.orEmpty().filter {
                    it.second.contains(query, true) || it.first.contains(query, true)
                }
        SearchSelectionSheet(
            true,
            if (licenses) strings.License else strings.IgnoreTemplate,
            common.Search,
            query,
            { query = it },
            { pickLicense = null },
            {},
            showConfirm = false,
            loading = choices == null && !failed,
            loadingPlaceholder = {
                Text(
                    LocalAppStrings.current.EditorMenu.Loading,
                    color = GlasmioTheme.colors.content,
                )
            },
        ) { finish ->
            if (failed)
                item {
                    GlasmioListRow(
                        title = strings.LoadRetry,
                        detail = common.Retry,
                        onClick = { retry++ },
                    )
                }
            items(options, key = { it.first }) { (key, title) ->
                FilterChoiceRow(
                    title,
                    key == if (licenses) license else ignore,
                    onClick = {
                        finish {
                            if (licenses) license = key else ignore = key
                            pickLicense = null
                        }
                    },
                )
            }
        }
    }
}

@Composable
private fun RepoInput(label: String, value: String, enabled: Boolean, onInput: (String) -> Unit) {
    ListSection(label) {
        GlasmioTextField(
            value = value,
            onValueChange = onInput,
            enabled = enabled,
            modifier = Modifier.fillMaxWidth().semantics { contentDescription = label },
        )
    }
}

@Composable
private fun RepoToggle(
    label: String,
    value: Boolean,
    enabled: Boolean,
    onToggle: (Boolean) -> Unit,
) {
    GlasmioListRow(
        title = label,
        showDisclosure = false,
        trailing = {
            GlasmioSwitch(
                checked = value,
                onCheckedChange = onToggle,
                enabled = enabled,
                modifier = Modifier.semantics { contentDescription = label },
            )
        },
    )
}
