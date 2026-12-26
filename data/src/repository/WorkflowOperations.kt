package moe.yumeyuka.yumehub.data.repository

import kotlinx.serialization.json.*
import moe.yumeyuka.yumehub.core.model.GithubWebOrigin
import moe.yumeyuka.yumehub.data.api.GitHubApi
import moe.yumeyuka.yumehub.data.network.githubPreflight
import moe.yumeyuka.yumehub.data.network.httpException
import moe.yumeyuka.yumehub.data.network.useResponse
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okio.BufferedSource

data class WorkflowJobInfo(val id: Long, val title: String, val steps: List<WorkflowStep>)

data class WorkflowStep(val name: String, val state: String)

data class JobLogs(val lines: List<String>, val truncated: Boolean)

data class PendingEnvironment(val id: Long, val name: String)

internal fun workflowJobId(url: String?, owner: String, name: String, run: Long): Long? {
    val path =
        url?.toHttpUrlOrNull()?.newBuilder()?.query(null)?.fragment(null)?.build()?.toString()
            ?: return null
    val job = path.substringAfterLast('/').toLongOrNull()?.takeIf { it > 0 } ?: return null
    return job.takeIf {
        path.equals("$GithubWebOrigin/$owner/$name/actions/runs/$run/job/$job", true)
    }
}

internal fun parseWorkflowJob(
    node: JsonObject,
    run: Long,
    check: RepositoryActivityEntry,
    expected: Long?,
): WorkflowJobInfo? {
    val id = node.graphText("id")?.toLongOrNull()?.takeIf { it > 0 } ?: return null
    if (node.graphText("run_id")?.toLongOrNull() != run || expected != null && id != expected)
        return null
    // Never infer a job ID from a name. Matrix jobs can have identical display names.
    if (
        node.graphText("node_id") != check.id &&
            (expected == null || node.graphText("name") != check.title)
    )
        return null
    val steps =
        (node["steps"] as? JsonArray).orEmpty().map {
            val step = it.jsonObject
            WorkflowStep(
                step.graphRequiredText("name"),
                (step.graphText("conclusion") ?: step.graphRequiredText("status")).uppercase(),
            )
        }
    return WorkflowJobInfo(id, node.graphRequiredText("name"), steps)
}

internal fun pendingEnvironment(node: JsonObject): PendingEnvironment? {
    if (node.graphText("current_user_can_approve") != "true") return null
    val env = node.graphObject("environment")
    val id = env.graphText("id")?.toLongOrNull()?.takeIf { it > 0 } ?: return null
    return PendingEnvironment(id, env.graphRequiredText("name"))
}

internal fun deploymentReview(
    env: PendingEnvironment,
    approve: Boolean,
    comment: String,
): JsonObject {
    require(comment.isNotBlank() && env.id > 0)
    return buildJsonObject {
        putJsonArray("environment_ids") { add(env.id) }
        put("state", if (approve) "approved" else "rejected")
        put("comment", comment)
    }
}

class WorkflowOperations
internal constructor(
    private val api: GitHubApi,
    private val client: OkHttpClient,
    private val tokens: TokenStore,
    private val account: String,
    private val owner: String,
    private val name: String,
    private val run: Long,
) {
    private val generation = tokens.sessionGeneration.value

    private fun auth() = tokens.authorization(account, generation).getValue("Authorization")

    private fun checkSession() = tokens.requireSession(account, generation)

    init {
        require(run > 0)
    }

    suspend fun job(check: RepositoryActivityEntry): WorkflowJobInfo {
        val id = workflowJobId(check.url, owner, name, run)
        if (id != null) {
            val node = api.workflowJob(owner, name, id, auth())
            checkSession()
            return parseWorkflowJob(node, run, check, id) ?: throw GithubPageException()
        }
        for (page in 1..10) {
            val nodes = api.workflowJobs(owner, name, run, page, auth()).getValue("jobs").jsonArray
            checkSession()
            nodes
                .firstNotNullOfOrNull { parseWorkflowJob(it.jsonObject, run, check, null) }
                ?.let {
                    return it
                }
            if (nodes.size < 100) break
        }
        throw GithubPageException()
    }

    suspend fun logs(job: Long): JobLogs {
        require(job > 0)
        checkSession()
        val url = workflowApi(owner, name).addPathSegments("jobs/$job/logs").build()
        var redirect: HttpUrl? = null
        val result =
            client.workflowRequest(tokens, account, url, generation = generation) { response ->
                if (response.code == 302) {
                    redirect =
                        logDownloadUrl(response.header("Location")) ?: throw GithubPageException()
                    null
                } else {
                    if (!response.isSuccessful) {
                        throw GithubPageException(cause = response.httpException())
                    }
                    readLogs(response)
                }
            }
        checkSession()
        // The one-use download URL must not receive the API Authorization header.
        val logs =
            result
                ?: client
                    .newCall(Request.Builder().url(requireNotNull(redirect)).build())
                    .useResponse(::readLogs)
        checkSession()
        return logs
    }

    suspend fun deployments(): List<PendingEnvironment> {
        val pending =
            api.pendingDeployments(owner, name, run, auth()).mapNotNull(::pendingEnvironment)
        checkSession()
        return pending
    }

    suspend fun review(env: PendingEnvironment, approve: Boolean, comment: String) {
        val review = githubPreflight { deploymentReview(env, approve, comment) }
        api.reviewDeployment(owner, name, run, auth(), review)
        checkSession()
    }

    suspend fun cancel() {
        api.cancelWorkflow(owner, name, run, auth())
        checkSession()
    }

    suspend fun rerun() {
        api.rerunWorkflow(owner, name, run, auth())
        checkSession()
    }

    suspend fun rerunJob(job: WorkflowJobInfo) {
        api.rerunJob(owner, name, job.id, auth())
        checkSession()
    }
}

internal fun logDownloadUrl(raw: String?): HttpUrl? =
    raw?.toHttpUrlOrNull()?.takeIf {
        it.isHttps &&
            it.port == 443 &&
            it.username.isEmpty() &&
            it.password.isEmpty() &&
            (it.host.endsWith(".blob.core.windows.net") ||
                it.host.endsWith(".actions.githubusercontent.com") ||
                it.host == "objects.githubusercontent.com" ||
                it.host.endsWith(".actions.github.com"))
    }

private fun readLogs(response: Response): JobLogs {
    if (response.code != 200) throw GithubPageException()
    return decodeJobLogs(response.body.source())
}

private val ansiEscape = Regex("\u001B\\[[0-9;?]*[ -/]*[@-~]")

internal fun decodeJobLogs(source: BufferedSource): JobLogs {
    val limit = 2L * 1024 * 1024
    var truncated = source.request(limit + 1)
    val raw = if (truncated) source.readUtf8(limit) else source.readUtf8()
    val lines = ArrayList<String>()
    for (line in raw.removePrefix("\uFEFF").lineSequence()) {
        if (lines.size >= 20000) {
            truncated = true
            break
        }
        if (line.length > 4096) truncated = true
        lines.add(
            ansiEscape.replace(line.take(4096), "").filter { it == '\t' || !it.isISOControl() },
        )
    }
    return JobLogs(if (raw.isBlank()) emptyList() else lines, truncated)
}
