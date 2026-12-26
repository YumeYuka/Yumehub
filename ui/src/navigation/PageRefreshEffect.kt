package moe.yumeyuka.yumehub.ui.navigation

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.snapshotFlow
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import moe.yumeyuka.yumehub.data.cache.CachedDataRepository
import moe.yumeyuka.yumehub.data.cache.DataDomain
import moe.yumeyuka.yumehub.data.cache.DataFreshness
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore
import org.koin.compose.koinInject

/**
 * 只有真实可见页面校验数据；预测返回露出的下层不会触发刷新。
 *
 * [checksFreshness] 让持有成功校验时钟的资源获得更频繁的机会，不代表立即联网。 [onCheck] 返回 true 表示由数据源负责校验；不支持时仅在完整刷新机会调用
 * [onRefresh]。
 */
@Composable
fun PageRefreshEffect(
    owner: Any,
    vararg domains: DataDomain,
    refreshOnFirstActivation: Boolean = true,
    refreshOnExpiry: Boolean = true,
    enabled: Boolean = true,
    pollWhileVisible: Boolean = false,
    checksFreshness: Boolean = false,
    onCheck: (() -> Boolean)? = null,
    onRefresh: () -> Unit,
) {
    val host = LocalAppPageHost.current
    val page = LocalAppPageState.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val cache: CachedDataRepository = koinInject()
    val tokens: TokenStore = koinInject()
    val account = tokens.accountLogin.state.collectAsState().value
    if (account.isBlank()) return
    val generation = tokens.sessionGeneration.collectAsState().value
    val changes = remember(cache, account, generation) { cache.changes(account) }
    val gate =
        remember(page, owner, changes) { page?.refreshGate(owner to changes) ?: PageRefreshGate() }
    val refresh by rememberUpdatedState(onRefresh)
    val check by rememberUpdatedState(onCheck)
    val domainSet = remember(*domains) { domains.toSet() }
    val refreshEnabled by rememberUpdatedState(enabled)
    val polling = pollWhileVisible && refreshOnExpiry
    val opportunistic = checksFreshness || onCheck != null
    LaunchedEffect(
        gate,
        lifecycle,
        host,
        domainSet,
        polling,
        refreshOnFirstActivation,
        refreshOnExpiry,
        checksFreshness,
        opportunistic,
    ) {
        fun isActive(): Boolean =
            lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED) &&
                host?.isCurrent != false &&
                refreshEnabled &&
                tokens.sessionGeneration.value == generation &&
                tokens.accountLogin.value == account

        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            combine(
                    snapshotFlow { host?.isCurrent != false && refreshEnabled },
                    changes.versions,
                ) { active, versions ->
                    active to versions.filterKeys { it in domainSet }
                }
                .distinctUntilChanged()
                .collectLatest { (active, versions) ->
                    if (!active) return@collectLatest
                    do {
                        when (
                            gate.opportunity(
                                now = monotonicMillis(),
                                current = versions,
                                active = isActive(),
                                refreshInitially = refreshOnFirstActivation,
                                refreshOnExpiry = refreshOnExpiry,
                                opportunistic = opportunistic,
                            )
                        ) {
                            RefreshOpportunity.Refresh -> if (check?.invoke() != true) refresh()
                            RefreshOpportunity.Check ->
                                if (checksFreshness) refresh() else check?.invoke()
                            RefreshOpportunity.None -> Unit
                        }
                        if (polling && isActive()) {
                            delay(gate.millisUntilNextCheck(monotonicMillis(), opportunistic))
                        } else break
                    } while (true)
                }
        }
    }
}

private fun monotonicMillis(): Long = System.nanoTime() / 1_000_000L

internal enum class RefreshOpportunity {
    None,
    Check,
    Refresh,
}

internal class PageRefreshGate {
    private var lastTriggerAt: Long? = null
    private var versions: Map<DataDomain, Long> = emptyMap()

    fun millisUntilNextCheck(now: Long, opportunistic: Boolean = false): Long {
        val untilExpiry = millisUntilExpiry(now).coerceAtLeast(1L)
        // A trigger can precede the actual check by a network round trip. Don't wait a second
        // full TTL when the repository reports that its last confirmed value is still fresh.
        return if (opportunistic) minOf(untilExpiry, 5_000L) else untilExpiry
    }

    private fun millisUntilExpiry(now: Long): Long {
        val previous = lastTriggerAt ?: return 0L
        val elapsed = now - previous
        return if (elapsed < 0L) 0L else (DataFreshness.ActiveMillis - elapsed).coerceAtLeast(0L)
    }

    fun opportunity(
        now: Long,
        current: Map<DataDomain, Long>,
        active: Boolean,
        refreshInitially: Boolean = true,
        refreshOnExpiry: Boolean = true,
        opportunistic: Boolean = false,
    ): RefreshOpportunity {
        if (!active) return RefreshOpportunity.None
        if (lastTriggerAt == null) {
            lastTriggerAt = now
            versions = current
            return if (refreshInitially) RefreshOpportunity.Refresh else RefreshOpportunity.None
        }
        if (current != versions || refreshOnExpiry && millisUntilExpiry(now) == 0L) {
            lastTriggerAt = now
            versions = current
            return RefreshOpportunity.Refresh
        }
        return if (opportunistic && refreshOnExpiry) RefreshOpportunity.Check
        else RefreshOpportunity.None
    }
}
