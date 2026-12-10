package moe.yumeyuka.yumehub.feature.explore

internal data class FeedOptions(val filters: Set<FeedFilter>, val sort: FeedSort)

/**
 * 探索动态只保留六类高信号活动。
 *
 * 对应官方 Dashboard Feed 的讨论、发布、星标、仓库、关注和推荐事件。
 */
internal enum class FeedFilter(val serverGroup: String) {
    Announcements("ANNOUNCEMENTS"),
    Releases("RELEASES"),
    Stars("STARS"),
    Repositories("REPOSITORIES"),
    Follows("FOLLOWS"),
    Suggestions("RECOMMENDATIONS"),
}

internal enum class FeedSort {
    Newest,
    Oldest,
}
