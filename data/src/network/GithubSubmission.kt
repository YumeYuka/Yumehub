package moe.yumeyuka.yumehub.data.network

import java.io.IOException
import kotlinx.coroutines.CancellationException
import moe.yumeyuka.yumehub.data.cache.ConfirmedWrites
import moe.yumeyuka.yumehub.data.cache.isDefiniteMutationRejection

/** Only wrap a known read-only boundary. Absence of a tagged call is not proof of non-delivery. */
internal class GithubNotSent(cause: Throwable) : IOException("Not submitted", cause)

internal suspend inline fun <T> githubPreflight(block: () -> T): T =
    try {
        block()
    } catch (cancel: CancellationException) {
        throw cancel
    } catch (error: Exception) {
        val writes = ConfirmedWrites.current.get()
        if (
            writes == null ||
                writes.dispatched.get() ||
                error is GithubNotSent ||
                error.isDefiniteMutationRejection()
        )
            throw error
        throw GithubNotSent(error)
    }
