package moe.yumeyuka.yumehub.data.auth

import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.receiveAsFlow

data class AuthSession(
    val login: String,
    val scope: String,
    val generation: Long,
)

class AuthException(
    message: String,
    cause: Throwable? = null,
    val isCanceled: Boolean = false,
) : Exception(message, cause)

enum class SessionRecovery {
    Ignored,
    Refreshed,
    Expired,
}

class RejectedToken internal constructor(internal val value: String, internal val generation: Long)

class SessionFailures {
    private val unauthorized = Channel<RejectedToken>(Channel.CONFLATED)
    val rejectedTokens = unauthorized.receiveAsFlow()

    internal fun reportUnauthorized(token: String, generation: Long) {
        unauthorized.trySend(RejectedToken(token, generation))
    }
}
