package moe.yumeyuka.yumehub.feature.actions

import android.widget.Toast
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import io.github.neoruaa.glasmio.ui.GlasmioGroupedList
import io.github.neoruaa.glasmio.ui.GlasmioListRow
import io.github.yumeyucca.lucide.Download
import io.github.yumeyucca.lucide.ExternalLink
import io.github.yumeyucca.lucide.Lucide
import io.github.yumeyucca.lucide.Package
import io.github.yumeyucca.lucide.RefreshCw
import io.github.yumeyucca.lucide.RotateCcw
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import moe.yumeyuka.yumehub.core.model.GithubWebOrigin
import moe.yumeyuka.yumehub.data.cache.MutationKind
import moe.yumeyuka.yumehub.data.cache.WritePhase
import moe.yumeyuka.yumehub.data.download.DownloadStore
import moe.yumeyuka.yumehub.data.repository.*
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.ui.component.*
import moe.yumeyuka.yumehub.ui.component.placeholders.ReleaseAssetPlaceholder
import moe.yumeyuka.yumehub.ui.component.placeholders.TitleRowPlaceholder
import moe.yumeyuka.yumehub.ui.navigation.*
import moe.yumeyuka.yumehub.ui.platform.rememberExternalUriHandler
import moe.yumeyuka.yumehub.ui.theme.detailTitleStyle
import org.koin.androidx.compose.koinViewModel
import org.koin.compose.koinInject
import org.koin.core.module.dsl.viewModel
import org.koin.core.parameter.parametersOf
import org.koin.dsl.module

data class ActionsRoute(
    val owner: String,
    val name: String,
    val run: Long? = null,
    val suite: String? = null,
    val workflowName: String? = null,
    val runNumber: Int? = null,
) : AppRoute

internal class ActionsDetailModel(
    private val repo: WorkflowRepository,
    private val route: ActionsRoute,
    private val account: String,
) : ViewModel() {
    var detail by mutableStateOf<WorkflowJobs?>(null)
        private set

    var loading by mutableStateOf(false)
        private set

    var failure by mutableStateOf<Throwable?>(null)
        private set

    private var request: kotlinx.coroutines.Job? = null
    private var lastAppend = false
    val appending
        get() = loading && lastAppend

    var artifacts by mutableStateOf<WorkflowArtifacts?>(null)
        private set

    var artifactPageLoading by mutableStateOf<Int?>(null)
        private set

    var artifactFailure by mutableStateOf<Throwable?>(null)
        private set

    var artifactAppendFailed by mutableStateOf(false)
        private set

    private var artifactFirstPage: WorkflowArtifacts? = null

    val commands =
        WorkflowCommands(repo.mutations(account), MutationKind.CHECK_RERUN, viewModelScope)

    private var artifactRequest: kotlinx.coroutines.Job? = null
    private var artifactObserver: kotlinx.coroutines.Job? = null

    private val runId
        get() = route.run ?: detail?.url?.substringAfterLast('/')?.toLongOrNull()

    val waitingForArtifacts: Boolean
        get() =
            artifacts == null &&
                artifactFailure == null &&
                (runId != null || (detail == null && loading))

    init {
        runId?.let(::observeArtifacts)
        load()
    }

    fun operations(run: Long) = repo.runOperations(account, route.owner, route.name, run)

    fun retry() = load(lastAppend)

    fun retryArtifacts() {
        runId?.let(::observeArtifacts)
    }

    fun loadMoreArtifacts() {
        val run = runId ?: return
        val page = artifacts?.next ?: return
        if (artifactPageLoading == null) loadArtifacts(run, page)
    }

    private fun observeArtifacts(run: Long) {
        artifactObserver?.cancel()
        artifactFailure = null
        artifactObserver = viewModelScope.launch {
            repo.observeFirstArtifactPage(account, route.owner, route.name, run).collect { state ->
                if (state.error?.invalidatesCachedContent() == true) {
                    artifactRequest?.cancel()
                    artifacts = null
                    artifactFirstPage = null
                    artifactPageLoading = null
                    artifactAppendFailed = false
                    artifactFailure = state.error
                    return@collect
                }
                state.data?.let { first ->
                    if (first != artifactFirstPage) {
                        artifactRequest?.cancel()
                        artifactPageLoading = null
                        artifactAppendFailed = false
                        artifactFirstPage = first
                        artifacts = first
                    }
                }
                artifactFailure = state.error
            }
        }
    }

    private fun loadArtifacts(run: Long, page: Int) {
        artifactRequest?.cancel()
        artifactPageLoading = page
        artifactAppendFailed = false
        artifactRequest = viewModelScope.launch {
            try {
                val result = repo.artifacts(account, route.owner, route.name, run, page)
                artifacts =
                    result.copy(
                        files = (artifacts?.files.orEmpty() + result.files).distinctBy { it.id },
                    )
            } catch (e: CancellationException) {
                throw e
            } catch (error: Exception) {
                if (error.invalidatesCachedContent()) {
                    artifacts = null
                    artifactFirstPage = null
                    artifactFailure = error
                } else artifactAppendFailed = true
            }
            artifactPageLoading = null
        }
    }

    fun load(append: Boolean = false) {
        if (append && (loading || detail?.next == null)) return
        request?.cancel()
        val previous = detail
        lastAppend = append
        loading = true
        failure = null
        request = viewModelScope.launch {
            try {
                val result =
                    repo.runJobs(
                        account,
                        route.owner,
                        route.name,
                        route.run,
                        previous?.suite ?: route.suite,
                        if (append) previous?.next else null,
                    )
                detail =
                    if (append)
                        result.copy(jobs = (previous!!.jobs + result.jobs).distinctBy { it.id })
                    else result
                if (artifactObserver?.isActive != true) runId?.let(::observeArtifacts)
            } catch (e: CancellationException) {
                throw e
            } catch (error: Exception) {
                if (error.invalidatesCachedContent()) {
                    detail = null
                    lastAppend = false
                    artifactObserver?.cancel()
                    artifactRequest?.cancel()
                    artifacts = null
                    artifactFirstPage = null
                    artifactPageLoading = null
                    artifactAppendFailed = false
                    artifactFailure = error
                }
                failure = error
            }
            loading = false
        }
    }

    fun rerunFailed(suiteId: String, debug: Boolean): Boolean =
        commands.submit(suiteId) { repo.rerunFailed(account, suiteId, debug) }
}

val actionsFeatureModule = module {
    viewModel { (route: ActionsRoute, account: String) ->
        ActionsHistoryModel(get(), get(), route, account)
    }
    viewModel { (route: ActionsRoute, account: String) ->
        ActionsDetailModel(get(), route, account)
    }
}

@Composable
fun ActionsPage(
    route: ActionsRoute,
    account: String,
    open: (ActionsRoute) -> Unit,
) {
    val strings = LocalAppStrings.current
    if (route.run == null && route.suite == null) {
        ActionsHistoryPage(route, account) { row ->
            open(
                route.copy(
                    run = row.url?.substringAfterLast('/')?.toLongOrNull(),
                    suite = row.targetId,
                    workflowName = row.workflowName,
                    runNumber = row.number,
                ),
            )
        }
        return
    }
    val vm: ActionsDetailModel =
        koinViewModel(key = "$account:$route", parameters = { parametersOf(route, account) })
    val detail = vm.detail
    val suite = detail?.suite ?: route.suite
    val command = vm.commands.stateFor(suite)
    val operations = remember(vm, detail?.run) { detail?.let { vm.operations(it.run) } }
    val canManage =
        command?.phase != WritePhase.PENDING &&
            command?.phase != WritePhase.UNCERTAIN &&
            !vm.loading &&
            vm.failure == null
    var selectedJob by remember(vm, suite) { mutableStateOf<RepositoryActivityEntry?>(null) }
    var deployments by remember(vm, suite) { mutableStateOf(false) }
    var action by remember(vm, suite) { mutableStateOf<RunAction?>(null) }
    val downloads: DownloadStore = koinInject()
    val host = requireNotNull(LocalAppPageHost.current)
    var confirm by remember { mutableStateOf(false) }
    val context = LocalContext.current
    LaunchedEffect(vm, context, strings) {
        vm.commands.results.collect { phase ->
            if (phase == WritePhase.IDLE) vm.load()
            val message =
                when (phase) {
                    WritePhase.IDLE -> strings.Activity.ManageSubmitted
                    WritePhase.UNCERTAIN -> strings.Activity.RunUncertain
                    else -> strings.Common.MutationNotSubmitted
                }
            Toast.makeText(context, message, Toast.LENGTH_LONG).show()
        }
    }
    val browser = rememberExternalUriHandler()
    val url =
        detail?.url
            ?: route.run?.let { "$GithubWebOrigin/${route.owner}/${route.name}/actions/runs/$it" }
    val artifacts = vm.artifacts
    val files = artifacts?.files.orEmpty()
    val workflowName = detail?.workflowName ?: route.workflowName
    val runNumber = detail?.runNumber ?: route.runNumber
    val smallTitle =
        if (workflowName != null && runNumber != null) {
            strings.Activity.WorkflowRunTitle(workflowName, runNumber)
        } else null
    AppPage(
        title = workflowName ?: strings.Repository.ActionsTitle,
        smallTitle = smallTitle,
        titleMaxLines = 3,
        titleSuffix = runNumber?.takeIf { workflowName != null }?.let { "#$it" },
        titleStyle = detailTitleStyle(FontWeight.Bold),
        itemSpacing = 0.dp,
        actions = {
            ToolbarActions(
                toolbarIcon(Lucide.RefreshCw, strings.Repository.Refresh) {
                    vm.load()
                    vm.retryArtifacts()
                },
                if (detail?.canRerunFailed == true || command?.phase == WritePhase.UNCERTAIN)
                    toolbarIcon(
                        Lucide.RotateCcw,
                        if (command?.phase == WritePhase.UNCERTAIN) strings.Common.MutationUncertain
                        else strings.Activity.RerunFailed,
                        enabled = canManage || command?.phase == WritePhase.UNCERTAIN,
                    ) {
                        confirm = true
                    }
                else null,
                url?.let {
                    toolbarIcon(Lucide.ExternalLink, strings.Repository.OpenInBrowser) {
                        browser(it)
                    }
                },
            )
        },
    ) {
        if (command?.phase == WritePhase.PENDING || command?.phase == WritePhase.UNCERTAIN) {
            item(key = "rerun-status") {
                GlasmioGroupedList(modifier = Modifier.padding(bottom = 12.dp)) {
                    GlasmioListRow(
                        title =
                            if (command.phase == WritePhase.PENDING) strings.Common.MutationPending
                            else strings.Common.MutationUncertain,
                        onClick =
                            if (command.phase == WritePhase.UNCERTAIN) ({ confirm = true })
                            else null,
                    )
                }
            }
        }
        if (
            detail == null &&
                artifacts == null &&
                !vm.waitingForArtifacts &&
                !vm.loading &&
                vm.failure != null
        ) {
            val offline =
                vm.failure?.isEmptyStateNetworkFailure() == true &&
                    vm.artifactFailure?.isEmptyStateNetworkFailure() != false
            item(key = "run-offline") {
                ReadFailureState(
                    offline = offline,
                    message = strings.Activity.LoadFailed,
                    retry = {
                        vm.retry()
                        if (vm.artifactFailure != null) vm.retryArtifacts()
                    },
                    modifier = Modifier.fillParentMaxHeight(),
                )
            }
            return@AppPage
        }
        if (detail != null && (detail.canWrite || !detail.completed))
            item(key = "run-actions") {
                GlasmioGroupedList(Modifier.padding(bottom = 12.dp)) {
                    if (detail.canWrite)
                        GlasmioListRow(
                            title =
                                if (detail.completed) strings.Activity.RerunAll
                                else strings.Activity.CancelRun,
                            enabled = host.navigationEnabled && canManage,
                            onClick = {
                                action = if (detail.completed) RunAction.Rerun else RunAction.Cancel
                            },
                        )
                    if (!detail.completed)
                        GlasmioListRow(
                            title = strings.Activity.ReviewDeployments,
                            enabled = host.navigationEnabled && canManage,
                            onClick = { deployments = true },
                        )
                }
            }
        val artifactStatus =
            vm.waitingForArtifacts ||
                vm.artifactPageLoading != null ||
                vm.artifactAppendFailed ||
                vm.artifactFailure != null ||
                artifacts?.next != null
        val artifactCount = files.size + if (artifactStatus) 1 else 0
        if (artifactCount > 0)
            item(key = "artifacts-heading") {
                SectionHeader(strings.Release.Artifacts, Modifier.padding(bottom = 8.dp))
            }
        itemsIndexed(
            files,
            key = { _, file -> "artifact:${file.id}" },
            contentType = { _, _ -> "artifact" },
        ) { index, file ->
            LazyGroupedRow(index, artifactCount) {
                ArtifactRow(file, index > 0, host.navigationEnabled) {
                    if (host.navigationEnabled && !file.expired) {
                        try {
                            downloads.enqueueArtifact(account, route.owner, route.name, file)
                        } catch (e: CancellationException) {
                            throw e
                        } catch (_: Exception) {
                            Toast.makeText(
                                    context,
                                    strings.Activity.DownloadFailed,
                                    Toast.LENGTH_LONG,
                                )
                                .show()
                        }
                    }
                }
            }
        }
        if (artifactStatus)
            item(key = "artifacts-status") {
                LazyGroupedRow(files.size, artifactCount) {
                    when {
                        vm.artifactAppendFailed ->
                            GlasmioListRow(
                                title = strings.Activity.LoadFailed,
                                detail = strings.Common.Retry,
                                enabled = host.navigationEnabled,
                                onClick = vm::loadMoreArtifacts,
                            )
                        vm.artifactFailure != null ->
                            GlasmioListRow(
                                title = strings.Release.AssetsLoadFailed,
                                detail = strings.Common.Retry,
                                enabled = host.navigationEnabled,
                                onClick = vm::retryArtifacts,
                            )
                        vm.waitingForArtifacts || vm.artifactPageLoading != null ->
                            ReleaseAssetPlaceholder(showTopSeparator = files.isNotEmpty())
                        artifacts?.next != null ->
                            GlasmioListRow(
                                title = strings.Activity.LoadMoreItems,
                                enabled = host.navigationEnabled,
                                onClick = vm::loadMoreArtifacts,
                            )
                    }
                }
            }
        val jobs = detail?.jobs.orEmpty()
        val jobStatus =
            vm.failure != null ||
                vm.appending ||
                vm.loading && detail == null ||
                detail?.next != null
        val jobCount = jobs.size + if (jobStatus) 1 else 0
        itemsIndexed(jobs, key = { _, job -> "job:${job.id}" }, contentType = { _, _ -> "job" }) {
            index,
            job ->
            LazyGroupedRow(
                index,
                jobCount,
                if (index == 0) Modifier.padding(top = 12.dp) else Modifier,
            ) {
                WorkflowRow(
                    job,
                    onClick = { if (host.navigationEnabled) selectedJob = job },
                    separator = index > 0,
                )
            }
        }
        if (detail != null && jobs.isEmpty() && !jobStatus)
            item(key = "jobs-empty") {
                if (artifactCount == 0) {
                    EmptyState(
                        EmptyScene.Inbox,
                        strings.Activity.NoJobs,
                        modifier = Modifier.fillParentMaxHeight(),
                    )
                } else {
                    GlasmioGroupedList(Modifier.padding(top = 12.dp)) {
                        GlasmioListRow(
                            title = strings.Activity.NoJobs,
                            showDisclosure = false,
                            showTopSeparator = false,
                        )
                    }
                }
            }
        if (jobStatus)
            item(key = "jobs-status") {
                LazyGroupedRow(
                    jobs.size,
                    jobCount,
                    if (jobs.isEmpty()) Modifier.padding(top = 12.dp) else Modifier,
                ) {
                    when {
                        vm.failure != null ->
                            GlasmioListRow(
                                title = strings.Activity.LoadFailed,
                                detail = strings.Common.Retry,
                                enabled = host.navigationEnabled,
                                onClick = vm::retry,
                            )
                        vm.loading && (detail == null || vm.appending) ->
                            TitleRowPlaceholder(showTopSeparator = jobs.isNotEmpty())
                        detail?.next != null ->
                            GlasmioListRow(
                                title = strings.Activity.LoadMoreItems,
                                enabled = host.navigationEnabled && !vm.loading,
                                onClick = { vm.load(append = true) },
                            )
                    }
                }
            }
    }
    if (detail != null && operations != null && host.isCurrent) {
        val enabled = canManage && host.navigationEnabled
        selectedJob?.let { job ->
            WorkflowLogSheet(
                operations,
                job,
                enabled && detail.canWrite && detail.completed,
                { selectedJob = null },
            ) {
                action = RunAction.Job(it)
            }
        }
        if (deployments && !detail.completed)
            DeploymentSheet(operations, enabled, { deployments = false }) { action = it }
        action?.let { pending ->
            val valid =
                when (pending) {
                    is RunAction.Review -> !detail.completed && deployments
                    is RunAction.Job -> detail.canWrite && detail.completed && selectedJob != null
                    RunAction.Cancel -> detail.canWrite && !detail.completed
                    RunAction.Rerun -> detail.canWrite && detail.completed
                }
            if (enabled && valid)
                RunConfirmation(
                    pending,
                    "${route.owner}/${route.name} · ${detail.workflowName} #${detail.runNumber}",
                    { action = null },
                ) {
                    action = null
                    if (vm.commands.submit(detail.suite) { pending.send(operations) }) {
                        selectedJob = null
                        deployments = false
                    }
                }
            else LaunchedEffect(pending) { action = null }
        }
    }
    if (
        confirm &&
            suite != null &&
            (detail?.canRerunFailed == true || command?.phase == WritePhase.UNCERTAIN)
    ) {
        WorkflowRerunSheet(
            busy = command?.phase == WritePhase.PENDING,
            uncertain = command?.phase == WritePhase.UNCERTAIN,
            onClose = { confirm = false },
            onRerun = { debug ->
                if (detail?.canRerunFailed == true && vm.rerunFailed(suite, debug)) confirm = false
            },
            onAcknowledgeUncertain = {
                command?.submissionId?.let {
                    vm.commands.acknowledge(suite, it)
                    confirm = false
                    vm.load()
                }
            },
        )
    }
}

@Composable
private fun ArtifactRow(
    file: WorkflowArtifact,
    separator: Boolean,
    enabled: Boolean,
    onDownload: () -> Unit,
) {
    val strings = LocalAppStrings.current
    DownloadFileRow(
        name = file.name,
        bytes = file.bytes,
        digest = file.digest,
        separator = separator,
        enabled = enabled,
        actionLabel = strings.Release.Download,
        actionIcon = Lucide.Download,
        onAction = onDownload,
        onClick = if (file.expired) null else onDownload,
        leadingIcon = Lucide.Package,
        detail = if (file.expired) strings.Activity.ArtifactExpired else null,
        actionEnabled = !file.expired,
    )
}
