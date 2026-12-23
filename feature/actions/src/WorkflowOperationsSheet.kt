package moe.yumeyuka.yumehub.feature.actions

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.neoruaa.glasmio.core.GlasmioTheme
import io.github.neoruaa.glasmio.ui.*
import io.github.yumeyucca.lucide.Lucide
import io.github.yumeyucca.lucide.X
import kotlinx.coroutines.CancellationException
import moe.yumeyuka.yumehub.data.repository.*
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.ui.component.AppBottomSheet
import moe.yumeyuka.yumehub.ui.component.AppIcon
import moe.yumeyuka.yumehub.ui.component.SectionHeader

internal sealed interface RunAction {
    data object Cancel : RunAction

    data object Rerun : RunAction

    data class Job(val job: WorkflowJobInfo) : RunAction

    data class Review(
        val environment: PendingEnvironment,
        val approve: Boolean,
        val comment: String,
    ) : RunAction

    suspend fun send(ops: WorkflowOperations) =
        when (this) {
            Cancel -> ops.cancel()
            Rerun -> ops.rerun()
            is Job -> ops.rerunJob(job)
            is Review -> ops.review(environment, approve, comment)
        }
}

@Composable
internal fun RunConfirmation(
    action: RunAction,
    run: String,
    dismiss: () -> Unit,
    send: () -> Unit,
) {
    val strings = LocalAppStrings.current
    val labels = strings.Activity
    val title =
        when (action) {
            RunAction.Cancel -> labels.CancelRun
            RunAction.Rerun -> labels.RerunAll
            is RunAction.Job -> labels.RerunJob
            is RunAction.Review ->
                if (action.approve) labels.ApproveDeployment else labels.RejectDeployment
        }
    val target =
        when (action) {
            is RunAction.Job -> "$run\n${action.job.title} · ${action.job.id}"
            is RunAction.Review -> "$run\n${action.environment.name}\n${action.comment}"
            else -> run
        }
    GlasmioAlertDialog(
        visible = true,
        title = title,
        message = target,
        buttons =
            listOf(
                GlasmioAlertButtonSpec(
                    strings.Common.Cancel,
                    dismiss,
                    GlasmioAlertButtonRole.Cancel,
                ),
                GlasmioAlertButtonSpec(labels.ConfirmAction, send, GlasmioAlertButtonRole.Default),
            ),
        onDismissRequest = dismiss,
    )
}

@Composable
private fun RunSheet(
    title: String,
    subtitle: String?,
    dismiss: () -> Unit,
    content: @Composable () -> Unit,
) {
    val close = LocalAppStrings.current.Common.Close
    AppBottomSheet(
        title,
        dismiss,
        topBar = {
            GlasmioTopBar(
                title = title,
                subtitle = subtitle,
                navigation = {
                    GlasmioIconButton(onClick = dismiss) {
                        AppIcon(Lucide.X, contentDescription = close)
                    }
                },
            )
        },
        content = content,
    )
}

@Composable
internal fun WorkflowLogSheet(
    operations: WorkflowOperations,
    check: RepositoryActivityEntry,
    canRerun: Boolean,
    dismiss: () -> Unit,
    rerun: (WorkflowJobInfo) -> Unit,
) {
    val strings = LocalAppStrings.current
    val labels = strings.Activity
    val colors = GlasmioTheme.colors
    var job by remember(operations, check) { mutableStateOf<WorkflowJobInfo?>(null) }
    var logs by remember(operations, check) { mutableStateOf<JobLogs?>(null) }
    var failed by remember { mutableStateOf(false) }
    var retry by remember { mutableIntStateOf(0) }
    LaunchedEffect(operations, check, retry) {
        failed = false
        try {
            val target = operations.job(check)
            job = target
            logs = operations.logs(target.id)
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            failed = true
        }
    }
    RunSheet(labels.JobLogs, check.title, dismiss) {
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(12.dp)) {
            job?.let { info ->
                if (canRerun)
                    item {
                        GlasmioGroupedList {
                            GlasmioListRow(title = labels.RerunJob, onClick = { rerun(info) })
                        }
                    }
                if (info.steps.isNotEmpty()) item { SectionHeader(labels.JobSteps) }
                items(info.steps) { step ->
                    GlasmioListRow(
                        title = step.name,
                        detail = labels.State(step.state),
                        showDisclosure = false,
                    )
                }
            }
            item { SectionHeader(labels.JobLogs) }
            val result = logs
            when {
                failed ->
                    item {
                        GlasmioListRow(
                            title = labels.JobLogFailed,
                            detail = strings.Common.Retry,
                            onClick = { retry++ },
                        )
                    }
                result == null -> item { Text(strings.EditorMenu.Loading, color = colors.content) }
                result.lines.isEmpty() -> item { Text(labels.LogEmpty, color = colors.content) }
                else -> {
                    if (result.truncated) item { Text(labels.LogLimited, color = colors.accent) }
                    items(result.lines) { line ->
                        SelectionContainer {
                            Text(
                                line,
                                color = colors.content,
                                fontFamily = FontFamily.Monospace,
                                fontSize = 12.sp,
                                lineHeight = 17.sp,
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
internal fun DeploymentSheet(
    operations: WorkflowOperations,
    enabled: Boolean,
    dismiss: () -> Unit,
    review: (RunAction.Review) -> Unit,
) {
    val strings = LocalAppStrings.current
    val labels = strings.Activity
    val colors = GlasmioTheme.colors
    var pending by remember(operations) { mutableStateOf<List<PendingEnvironment>?>(null) }
    var failed by remember { mutableStateOf(false) }
    var retry by remember { mutableIntStateOf(0) }
    LaunchedEffect(operations, retry) {
        failed = false
        try {
            pending = operations.deployments()
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            failed = true
        }
    }
    RunSheet(labels.ReviewDeployments, null, dismiss) {
        LazyColumn(
            Modifier.fillMaxSize(),
            contentPadding = PaddingValues(12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            when {
                failed ->
                    item {
                        GlasmioListRow(
                            title = labels.LoadFailed,
                            detail = strings.Common.Retry,
                            onClick = { retry++ },
                        )
                    }
                pending == null -> item { Text(strings.EditorMenu.Loading, color = colors.content) }
                pending.isNullOrEmpty() ->
                    item { Text(labels.NoDeployment, color = colors.content) }
                else ->
                    items(pending.orEmpty(), key = { it.id }) { env ->
                        var reason by remember { mutableStateOf("") }
                        GlasmioGroupedList {
                            GlasmioListRow(title = env.name, showDisclosure = false)
                            GlasmioTextField(
                                value = reason,
                                onValueChange = { if (it.length <= 500) reason = it },
                                placeholder = strings.WorkDetail.Comment,
                                modifier = Modifier.fillMaxWidth().padding(12.dp),
                            )
                            for (approve in listOf(true, false)) GlasmioListRow(
                                title =
                                    if (approve) labels.ApproveDeployment
                                    else labels.RejectDeployment,
                                enabled = enabled && reason.isNotBlank(),
                                onClick = { review(RunAction.Review(env, approve, reason.trim())) },
                            )
                        }
                    }
            }
        }
    }
}
