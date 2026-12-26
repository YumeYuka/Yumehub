package moe.yumeyuka.yumehub.data.repository

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import moe.yumeyuka.yumehub.data.cache.RemoteFetch
import moe.yumeyuka.yumehub.data.network.GithubCall
import moe.yumeyuka.yumehub.data.network.NetworkModule
import moe.yumeyuka.yumehub.data.network.QuotaBucket
import moe.yumeyuka.yumehub.data.network.httpException
import moe.yumeyuka.yumehub.data.network.useResponse
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response

@Serializable
data class WorkflowArtifact(
    val id: Long,
    val name: String,
    val bytes: Long,
    val digest: String?,
    val expired: Boolean,
)

@Serializable
data class WorkflowArtifacts(val files: List<WorkflowArtifact>, val total: Int, val next: Int?)

internal fun workflowApi(owner: String, name: String) =
    NetworkModule.apiBaseUrl
        .newBuilder()
        .addPathSegment("repos")
        .addPathSegment(owner)
        .addPathSegment(name)
        .addPathSegment("actions")

internal suspend fun <T> OkHttpClient.workflowRequest(
    tokens: TokenStore,
    account: String,
    url: HttpUrl,
    validator: String? = null,
    generation: Long = tokens.sessionGeneration.value,
    read: (Response) -> T,
): T {
    val call = GithubCall(generation, QuotaBucket.Core)
    val headers = tokens.authorization(account, generation)
    val request =
        Request.Builder()
            .url(url)
            .tag(GithubCall::class.java, call)
            .header("Accept", "application/vnd.github+json")
            .apply {
                headers.forEach { (key, value) -> header(key, value) }
                // ETag 只与同一 URL 的缓存正文配对；服务端未变时返回 304。
                validator?.let { header("If-None-Match", it) }
            }
            .build()
    try {
        return newCall(request).useResponse { response ->
            tokens.requireSession(account, generation)
            read(response)
        }
    } finally {
        tokens.requireSession(account, generation)
    }
}

internal suspend fun listWorkflowArtifacts(
    client: OkHttpClient,
    tokens: TokenStore,
    account: String,
    owner: String,
    name: String,
    run: Long,
    page: Int,
    validator: String? = null,
): RemoteFetch<WorkflowArtifacts> {
    require(run > 0 && page > 0)
    val url =
        workflowApi(owner, name)
            .addPathSegments("runs/$run/artifacts")
            .addQueryParameter("page", page.toString())
            .addQueryParameter("per_page", "100")
            .build()
    return client.workflowRequest(tokens, account, url, validator) { response ->
        if (response.code == 304) return@workflowRequest RemoteFetch.NotModified
        if (!response.isSuccessful) throw GithubPageException(cause = response.httpException())
        val data = Json.parseToJsonElement(response.body.string()).jsonObject
        val files =
            data.getValue("artifacts").jsonArray.map {
                val file = it.jsonObject
                WorkflowArtifact(
                    file.getValue("id").jsonPrimitive.long,
                    file.graphRequiredText("name"),
                    file.getValue("size_in_bytes").jsonPrimitive.long,
                    file.graphText("digest"),
                    file.getValue("expired").jsonPrimitive.boolean,
                )
            }
        RemoteFetch.Fresh(
            WorkflowArtifacts(
                files,
                data.getValue("total_count").jsonPrimitive.int,
                (page + 1).takeIf { response.header("Link").orEmpty().contains("rel=\"next\"") },
            ),
            validator = response.header("ETag"),
        )
    }
}

internal suspend fun workflowArtifactDownload(
    client: OkHttpClient,
    tokens: TokenStore,
    account: String,
    owner: String,
    name: String,
    id: Long,
): String {
    require(id > 0)
    return client.workflowRequest(
        tokens,
        account,
        workflowApi(owner, name).addPathSegments("artifacts/$id/zip").build(),
    ) {
        if (it.code == 410) throw WorkflowArtifactExpired()
        if (it.code != 302) {
            throw GithubPageException(cause = if (it.isSuccessful) null else it.httpException())
        }
        val location = it.header("Location")?.toHttpUrlOrNull() ?: throw GithubPageException()
        if (!location.isHttps || location.username.isNotEmpty() || location.password.isNotEmpty())
            throw GithubPageException()
        location.toString()
    }
}

class WorkflowArtifactExpired : Exception()
