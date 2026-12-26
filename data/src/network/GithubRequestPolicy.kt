package moe.yumeyuka.yumehub.data.network

import java.io.IOException
import java.net.ProtocolException
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import moe.yumeyuka.yumehub.data.api.dto.GraphQlError
import moe.yumeyuka.yumehub.data.repository.DashboardFeedException
import moe.yumeyuka.yumehub.data.repository.GithubPageException
import moe.yumeyuka.yumehub.data.repository.ProfileUnavailableException
import moe.yumeyuka.yumehub.data.repository.RepositoryAccessLost
import moe.yumeyuka.yumehub.data.repository.WorkDetailTypeMismatchException
import moe.yumeyuka.yumehub.data.repository.WorkspacesFileNotFound
import moe.yumeyuka.yumehub.data.repository.failureType
import okhttp3.Headers
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import retrofit2.HttpException

internal enum class GithubFailure {
    Denied,
    RateLimited,
    Transient,
    Invalid,
}

internal enum class QuotaBucket {
    Core,
    Search,
    Graphql,
    Shared,
}

internal class GithubBackoff(val retryAtMillis: Long) : IOException("GitHub request deferred")

internal val automaticRead = ThreadLocal<Boolean>()

internal data class GithubCall(val generation: Long, val bucket: QuotaBucket) {
    var endpoint: Int? = null
    val automatic = automaticRead.get() == true
    // A GraphQL permit spans both the HTTP exchange and Retrofit decoding.
    internal var finished = false
    internal var headers: Headers? = null
}

private val deniedTypes =
    setOf("FORBIDDEN", "UNAUTHORIZED", "UNAUTHENTICATED", "INSUFFICIENT_SCOPES", "NOT_FOUND")

private fun String?.secondary() = this?.contains("secondary rate limit", true) == true

private fun String?.limited() =
    secondary() || this?.contains("API rate limit exceeded", true) == true

private fun GraphQlError.limited() = failureType == "RATE_LIMITED" || message.limited()

private fun List<GraphQlError>.failure(): GithubFailure =
    when {
        any { !it.limited() && it.failureType in deniedTypes && (it.path?.size ?: 0) <= 1 } ->
            GithubFailure.Denied
        any { it.limited() } -> GithubFailure.RateLimited
        any {
            it.failureType in
                setOf("INTERNAL", "INTERNAL_SERVER_ERROR", "SERVICE_UNAVAILABLE", "TIMEOUT")
        } -> GithubFailure.Transient
        else -> GithubFailure.Invalid
    }

internal fun Throwable.githubFailure(): GithubFailure {
    val errors =
        when (this) {
            is CancellationException -> throw this
            is GithubBackoff -> return GithubFailure.RateLimited
            is RepositoryAccessLost,
            is ProfileUnavailableException,
            is WorkDetailTypeMismatchException,
            is WorkspacesFileNotFound -> return GithubFailure.Denied
            is HttpException ->
                return response()?.raw()?.let {
                    it.request.tag(GithubFailure::class.java) ?: it.failure()
                } ?: GithubFailure.Invalid
            is GithubPageException -> errors
            is DashboardFeedException -> errors
            else -> null
        }
    if (!errors.isNullOrEmpty()) return errors.failure()
    cause?.let {
        return it.githubFailure()
    }
    return if (this is IOException && this !is ProtocolException) GithubFailure.Transient
    else GithubFailure.Invalid
}

private fun Response.failure(message: String? = null): GithubFailure =
    when (code) {
        403 ->
            if (
                header("Retry-After") != null ||
                    header("X-RateLimit-Remaining") == "0" ||
                    message.limited()
            )
                GithubFailure.RateLimited
            else GithubFailure.Denied
        429 -> GithubFailure.RateLimited
        401,
        404,
        410 -> GithubFailure.Denied
        408,
        in 500..599 -> GithubFailure.Transient
        else -> GithubFailure.Invalid
    }

internal fun Response.httpException(): HttpException =
    HttpException(retrofit2.Response.error<Any>(ByteArray(0).toResponseBody(), this))

private fun String?.millis(): Long? =
    this?.toLongOrNull()?.takeIf { it in 1..Long.MAX_VALUE / 1000 }?.times(1000)

/** Lock only around admission and accounting; never wait for a quota or hold the lock over I/O. */
internal class GithubRequestPolicy(
    private val wallMillis: () -> Long = System::currentTimeMillis,
    private val elapsedMillis: () -> Long = { System.nanoTime() / 1_000_000 },
) {
    private class Window(var until: Long = 0, var failures: Int = 0, var probe: GithubCall? = null)

    private var generation = -1L
    private val windows = mutableMapOf<QuotaBucket, Window>()

    private val polls = linkedMapOf<Int, Long>()

    @Synchronized
    fun admit(call: GithubCall) {
        if (call.generation < generation || call.finished) throw IOException("Expired GitHub call")
        if (generation != call.generation) {
            generation = call.generation
            windows.clear()
            polls.clear()
        }
        val now = elapsedMillis()
        if (call.automatic)
            call.endpoint?.let { key ->
                polls[key]?.let { if (now < it) throw GithubBackoff(it) }
            }
        val shared = windows[QuotaBucket.Shared]
        val local = windows[call.bucket]
        val until = maxOf(shared?.until ?: Long.MIN_VALUE, local?.until ?: Long.MIN_VALUE)
        if (now < until || shared?.probe != null || local?.probe != null) throw GithubBackoff(until)
        shared?.probe = call
        local?.probe = call
    }

    fun receive(call: GithubCall, response: Response): Response {
        val message =
            if (
                response.code == 403 &&
                    response.header("Retry-After") == null &&
                    response.header("X-RateLimit-Remaining") != "0"
            ) {
                try {
                    val json =
                        Json.parseToJsonElement(response.peekBody(8192).string()) as? JsonObject
                    (json?.get("message") as? JsonPrimitive)?.content
                } catch (_: IllegalArgumentException) {
                    null
                } catch (_: IOException) {
                    null
                }
            } else null
        val failure = response.failure(message)
        synchronized(this) {
            if (call.generation == generation && !call.finished) {
                val poll = response.header("X-Poll-Interval").millis()
                val key = call.endpoint
                if (key != null && poll != null && poll <= Long.MAX_VALUE - elapsedMillis()) {
                    if (polls.size == 128 && key !in polls) polls.remove(polls.keys.first())
                    polls[key] = elapsedMillis() + poll
                }
                if (call.bucket == QuotaBucket.Graphql && response.isSuccessful)
                    call.headers = response.headers
                else {
                    account(
                        call,
                        response.headers,
                        failure == GithubFailure.RateLimited,
                        message.secondary(),
                        response.isSuccessful || response.code == 304,
                    )
                }
            }
        }
        if (response.isSuccessful || response.code == 304) return response
        val tagged = response.request.newBuilder().tag(GithubFailure::class.java, failure).build()
        return response.newBuilder().request(tagged).build()
    }

    @Synchronized
    fun finish(call: GithubCall, errors: List<GraphQlError>? = null) {
        if (call.finished) return
        call.finished = true
        if (generation != call.generation) return
        call.headers?.let { headers ->
            account(
                call,
                headers,
                errors?.any { it.limited() } == true,
                errors?.any { it.message.secondary() } == true,
                errors != null && errors.isEmpty(),
            )
            call.headers = null
        }
        windows.values.forEach { if (it.probe === call) it.probe = null }
    }

    private fun account(
        call: GithubCall,
        headers: Headers,
        limited: Boolean,
        secondary: Boolean,
        success: Boolean,
    ) {
        val now = elapsedMillis()
        val exhausted = headers["X-RateLimit-Remaining"] == "0"
        if (success && !limited)
            windows.entries.removeAll { it.value.probe === call && it.value.until <= now }
        if (!limited && !exhausted) return
        val bucket =
            if (!exhausted || secondary) QuotaBucket.Shared
            else
                when (headers["X-RateLimit-Resource"]?.lowercase()) {
                    "search",
                    "code_search" -> QuotaBucket.Search
                    "graphql" -> QuotaBucket.Graphql
                    "core" -> QuotaBucket.Core
                    else -> call.bucket
                }
        val window = windows.getOrPut(bucket) { Window(until = now) }
        val reset =
            if (exhausted) headers["X-RateLimit-Reset"].millis()?.minus(wallMillis()) else null
        val wait = maxOf(reset ?: 0, headers["Retry-After"].millis() ?: 0)
        val delay =
            if (wait > 0 && now <= Long.MAX_VALUE - wait) wait
            else {
                val step = window.failures
                if (bucket == QuotaBucket.Shared && window.until <= now)
                    window.failures = (step + 1).coerceAtMost(4)
                minOf(900_000L, 60_000L shl step)
            }
        window.until = maxOf(window.until, now + delay)
    }
}
