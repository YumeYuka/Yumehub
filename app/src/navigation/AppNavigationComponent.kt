package moe.yumeyuka.yumehub.navigation

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import moe.yumeyuka.yumehub.core.model.githubWebUri

/** 配置变更保留条目与编辑会话；进程重建只恢复已校验账号的轻量路由参数。 */
internal class AppNavigationComponent(restored: RestoredNavigation?) : ViewModel() {
    val state = AppNavigationState()
    var navigator by mutableStateOf(AppNavigator(state, restored))
        private set

    private var sessionLogin: String? = null
    private var session: NavigationSession? = null
    val navigationSessionId: String?
        get() = session?.navigationSessionId

    var pendingLink by mutableStateOf<String?>(null)
        private set

    private var activityLinkInitialized = false

    fun initializeLink(url: String?) {
        if (activityLinkInitialized) return
        activityLinkInitialized = true
        url?.let(::receiveLink)
    }

    /** 只保留最新的系统请求，冷启动时等待账号恢复，提交期间等待解锁。 */
    fun receiveLink(url: String) {
        pendingLink = githubWebUri(url)?.toASCIIString() ?: return
    }

    fun consumeLink(url: String): Boolean {
        if (pendingLink != url || state.locked) return false
        pendingLink = null
        return true
    }

    fun bindSession(session: NavigationSession, login: String) {
        if (this.session === session) return
        val previousSession = this.session
        val accountChanged = sessionLogin != null && sessionLogin != login
        if (previousSession != null) pendingLink = null
        this.session = session
        sessionLogin = login
        if (previousSession != null || accountChanged) resetStacks()
    }

    fun endSession(session: NavigationSession) {
        if (this.session !== session) return
        pendingLink = null
        this.session = null
        sessionLogin = null
        resetStacks()
    }

    private fun resetStacks() {
        navigator.clearDetails()
        state.locked = false
        state.mainListStates.clear()
        navigator = AppNavigator(state, restored = null)
    }

    override fun onCleared() {
        navigator.clearDetails()
    }
}

/** 只由当前账号的 owner 结束会话，旧账号延迟销毁不能清空新栈。 */
internal class NavigationSession(
    private val component: AppNavigationComponent,
    login: String,
    val navigationSessionId: String?,
) : ViewModel() {
    init {
        component.bindSession(this, login)
    }

    override fun onCleared() {
        component.endSession(this)
    }
}
