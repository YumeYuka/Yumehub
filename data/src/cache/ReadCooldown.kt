package moe.yumeyuka.yumehub.data.cache

/** Called under the resource/entry lock. No timer or scheduled retry is created. */
internal class ReadCooldown {
    private var delay = 0L
    private var failedAt = 0L

    fun failed(now: Long) {
        failedAt = now
        delay = if (delay == 0L) 2_000L else minOf(delay * 2, DataFreshness.ActiveMillis)
    }

    fun ready(now: Long): Boolean = delay == 0L || now - failedAt !in 0 until delay

    fun reset() {
        delay = 0L
    }
}
