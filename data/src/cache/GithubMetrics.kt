package moe.yumeyuka.yumehub.data.cache

import java.util.concurrent.atomic.AtomicLongArray

/** 仅调试进程启用。固定维度，无账号、请求目标、正文或凭据。 */
internal object GithubMetrics {
    enum class Counter {
        Outbound,
        Merged,
        Blocked,
        NotModified,
        Admitted,
        Rejected,
        Evicted,
        PeakBytes,
        Unknown,
    }

    @Volatile private var values: AtomicLongArray? = null
    val enabled: Boolean
        get() = values != null

    fun enable() {
        values = AtomicLongArray(Counter.entries.size)
    }

    fun snapshot(): Map<Counter, Long> {
        val current = values ?: return emptyMap()
        return Counter.entries.associateWith { current[it.ordinal] }
    }

    private fun count(counter: Counter) {
        values?.incrementAndGet(counter.ordinal)
    }

    fun outbound() = count(Counter.Outbound)

    fun merged() = count(Counter.Merged)

    fun blocked() = count(Counter.Blocked)

    fun notModified() = count(Counter.NotModified)

    fun admitted() = count(Counter.Admitted)

    fun rejected() = count(Counter.Rejected)

    fun evicted() = count(Counter.Evicted)

    fun unknown() = count(Counter.Unknown)

    fun peak(bytes: Long) {
        val counters = values ?: return
        val index = Counter.PeakBytes.ordinal
        while (true) {
            val current = counters[index]
            if (bytes <= current || counters.compareAndSet(index, current, bytes)) return
        }
    }
}
