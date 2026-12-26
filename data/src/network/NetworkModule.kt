package moe.yumeyuka.yumehub.data.network

import android.content.Context
import android.os.Build
import java.io.IOException
import java.net.ProtocolException
import java.time.Duration
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.json.Json
import moe.yumeyuka.yumehub.data.api.GitHubApi
import moe.yumeyuka.yumehub.data.api.GitHubGraphQlApi
import moe.yumeyuka.yumehub.data.api.GitHubGraphQlWire
import moe.yumeyuka.yumehub.data.api.dto.GraphQlRequest
import moe.yumeyuka.yumehub.data.api.dto.GraphQlResponse
import moe.yumeyuka.yumehub.data.auth.SessionFailures
import moe.yumeyuka.yumehub.data.cache.ConfirmedWrites
import moe.yumeyuka.yumehub.data.cache.GithubMetrics
import moe.yumeyuka.yumehub.data.storage.mmkv.SessionHeaders
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore
import okhttp3.Dispatcher
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody
import okhttp3.RequestBody.Companion.toRequestBody
import okio.BufferedSink
import retrofit2.HttpException
import retrofit2.Retrofit
import retrofit2.converter.kotlinx.serialization.asConverterFactory

object SingleSubmission

data class GithubGeneration(val value: Long)

object NetworkModule {
    internal val apiBaseUrl = "https://api.github.com/".toHttpUrl()
    internal val jsonMediaType = "application/json".toMediaType()

    internal fun provideOkHttpClient(
        context: Context,
        tokenStore: TokenStore,
        sessionFailures: SessionFailures,
        policy: GithubRequestPolicy,
    ): OkHttpClient =
        OkHttpClient.Builder()
            .callTimeout(Duration.ofSeconds(30))
            .dispatcher(Dispatcher().apply { maxRequestsPerHost = 8 })
            .addInterceptor(
                githubInterceptor(buildUserAgent(context), tokenStore, sessionFailures, policy),
            )
            .addNetworkInterceptor { chain ->
                val request = chain.request()
                if (request.tag(GithubCall::class.java) != null && request.isApi())
                    GithubMetrics.outbound()
                chain.proceed(request)
            }
            .build()

    internal fun githubInterceptor(
        userAgent: String,
        tokens: TokenStore,
        failures: SessionFailures,
        policy: GithubRequestPolicy,
    ) = Interceptor { chain ->
        val request = chain.request()
        val authorized =
            request
                .newBuilder()
                .header("User-Agent", userAgent)
                .apply {
                    if (request.tag(SingleSubmission::class.java) != null) {
                        val body =
                            request.body
                                ?: if (request.method in BodylessWriteMethods)
                                    ByteArray(0).toRequestBody(null)
                                else null
                        if (body != null) method(request.method, SingleUseBody(body))
                    }
                }
                .build()
        val call = request.tag(GithubCall::class.java)
        if (call == null || !request.isApi()) return@Interceptor chain.proceed(authorized)
        if (call.endpoint == null) call.endpoint = request.url.encodedPath.hashCode()
        val session = tokens.responseCacheSession
        val writes = request.tag(ConfirmedWrites::class.java)
        val token =
            synchronized(session.lock) {
                val current = tokens.accessToken.value
                if (
                    call.generation != session.generation ||
                        current.isBlank() ||
                        request.headers("Authorization") != listOf("Bearer $current")
                ) {
                    val error = IOException("GitHub session changed")
                    throw if (writes != null) GithubNotSent(error) else error
                }
                try {
                    policy.admit(call)
                } catch (error: IOException) {
                    if (error is GithubBackoff) GithubMetrics.blocked()
                    throw if (writes != null) GithubNotSent(error) else error
                }
                current
            }
        try {
            writes?.dispatch()
            val response = chain.proceed(authorized)
            if (response.code == 304) GithubMetrics.notModified()
            if (response.code == 401 && response.request.isApi())
                synchronized(session.lock) {
                    if (
                        session.generation == call.generation && token == tokens.accessToken.value
                    ) {
                        failures.reportUnauthorized(token, call.generation)
                    }
                }
            if (response.request.isApi()) policy.receive(call, response) else response
        } finally {
            if (call.bucket != QuotaBucket.Graphql) policy.finish(call)
        }
    }

    private fun Request.isApi() =
        url.isHttps && url.host == apiBaseUrl.host && url.port == apiBaseUrl.port

    private fun Request.bind(tokens: TokenStore): Request {
        if (!isApi()) return this
        val path = url.encodedPath
        val tagged = tag(GithubCall::class.java)
        // Only the isolated login wire sends an untagged GraphQL request.
        if (path == "/graphql" && tagged == null) return this
        return synchronized(tokens.responseCacheSession.lock) {
            val token = tokens.accessToken.value
            val generation =
                tag(GithubGeneration::class.java)?.value ?: tokens.responseCacheSession.generation
            val bucket = if (path.startsWith("/search/")) QuotaBucket.Search else QuotaBucket.Core
            newBuilder()
                .apply {
                    if (this@bind.tag(SingleSubmission::class.java) != null) {
                        tag(ConfirmedWrites::class.java, ConfirmedWrites.current.get())
                    }
                    if (tagged == null) tag(GithubCall::class.java, GithubCall(generation, bucket))
                    if (this@bind.header("Authorization") == null && token.isNotBlank())
                        header("Authorization", "Bearer $token")
                }
                .build()
        }
    }

    fun provideRetrofit(okHttpClient: OkHttpClient, json: Json, tokens: TokenStore): Retrofit {
        val singleSubmission = singleSubmissionClient(okHttpClient)
        return Retrofit.Builder()
            .baseUrl(apiBaseUrl)
            .callFactory { request ->
                val client =
                    if (request.tag(SingleSubmission::class.java) != null) singleSubmission
                    else okHttpClient
                client.newCall(request.bind(tokens))
            }
            .addConverterFactory(json.asConverterFactory(jsonMediaType))
            .build()
    }

    fun singleSubmissionClient(base: OkHttpClient): OkHttpClient =
        base
            .newBuilder()
            .retryOnConnectionFailure(false)
            .followRedirects(false)
            .followSslRedirects(false)
            .authenticator(okhttp3.Authenticator.NONE)
            .build()

    fun provideGitHubApi(retrofit: Retrofit): GitHubApi = retrofit.create(GitHubApi::class.java)

    internal fun provideGitHubGraphQlApi(
        retrofit: Retrofit,
        tokens: TokenStore,
        policy: GithubRequestPolicy,
        login: Boolean = false,
    ): GitHubGraphQlApi {
        val wire = retrofit.create(GitHubGraphQlWire::class.java)
        val quota = policy
        return object : GitHubGraphQlApi {
            override suspend fun execute(
                request: GraphQlRequest,
                headers: Map<String, String>,
                policy: SingleSubmission?,
            ): GraphQlResponse {
                val session = tokens.responseCacheSession
                val call =
                    if (login) null
                    else
                        synchronized(session.lock) {
                            GithubCall(
                                    (headers as? SessionHeaders)?.generation ?: session.generation,
                                    QuotaBucket.Graphql,
                                )
                                .apply {
                                    endpoint = request.query.hashCode()
                                }
                        }
                var result: GraphQlResponse? = null
                try {
                    val response = wire.execute(request, headers, policy, call)
                    if (!response.isSuccessful) throw HttpException(response)
                    result = response.body() ?: throw ProtocolException("Missing GraphQL response")
                    return result
                } finally {
                    if (call != null) {
                        quota.finish(call, result?.errors)
                        if (tokens.sessionGeneration.value != call.generation)
                            throw CancellationException("GraphQL session changed")
                    }
                }
            }
        }
    }

    private fun buildUserAgent(context: Context): String {
        val version = context.packageManager.getPackageInfo(context.packageName, 0).versionName
        val product = if (version.isNullOrBlank()) "Yumehub" else "Yumehub/$version"
        return "$product (Android ${Build.VERSION.RELEASE}) ${Build.MANUFACTURER} ${Build.MODEL}"
    }

    private val BodylessWriteMethods = setOf("PUT", "DELETE", "POST", "PATCH")
}

private class SingleUseBody(private val body: RequestBody) : RequestBody() {
    override fun contentType() = body.contentType()

    override fun contentLength() = body.contentLength()

    override fun isOneShot() = true

    override fun writeTo(sink: BufferedSink) = body.writeTo(sink)
}
