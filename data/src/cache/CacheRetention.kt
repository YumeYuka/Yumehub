package moe.yumeyuka.yumehub.data.cache

/** 调用方仍持有的状态始终共享。策略只决定请求结束后，仓库还能主动保留什么。 */
enum class CacheRetention {
    InFlight,
    Memory,
    Snapshot,
}

internal interface CacheTrimmable {
    fun trimMemory()
}
