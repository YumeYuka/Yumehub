package moe.yumeyuka.yumehub.feature.workspaces

import moe.yumeyuka.yumehub.core.model.GithubRepositoryLocation
import moe.yumeyuka.yumehub.ui.navigation.AppRoute

/** 仓库代码浏览页；目录切换只改页面内部状态，不新增路由。 */
data class WorkspacesRoute(
    val owner: String,
    val name: String,
    val ref: String? = null,
    val path: String = "",
    val file: Boolean = false,
    val anchor: String? = null,
    val gitObject: GithubRepositoryLocation.GitObject? = null,
    val linkUrl: String? = null,
    val license: Boolean = false,
    val entryPath: String? = null,
) : AppRoute {
    // The launch intent is immutable. Once resolved, save the directory owned by this entry.
    private var directory: Pair<String, String>? = null
    private var firstDirectory = entryPath

    internal fun rememberDirectory(ref: String, path: String) {
        if (firstDirectory == null) firstDirectory = path
        directory = ref to path
    }

    fun routeForRestoration(): WorkspacesRoute {
        val (ref, path) = directory ?: return this
        return WorkspacesRoute(owner, name, ref, path, entryPath = firstDirectory)
    }
}

/** 当前分支的提交历史页面。 */
data class CommitHistoryRoute(
    val owner: String,
    val name: String,
    val ref: String,
) : AppRoute
