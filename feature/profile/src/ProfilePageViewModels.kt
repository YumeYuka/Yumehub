package moe.yumeyuka.yumehub.feature.profile

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.paging.Pager
import androidx.paging.PagingConfig
import androidx.paging.cachedIn
import java.util.Locale
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.builtins.serializer
import moe.yumeyuka.yumehub.data.api.GitHubGraphQlApi
import moe.yumeyuka.yumehub.data.api.dto.ProfileDto
import moe.yumeyuka.yumehub.data.cache.CacheTag
import moe.yumeyuka.yumehub.data.cache.DataDomain
import moe.yumeyuka.yumehub.data.cache.MutationCoordinator
import moe.yumeyuka.yumehub.data.cache.MutationKey
import moe.yumeyuka.yumehub.data.cache.MutationKind
import moe.yumeyuka.yumehub.data.cache.RemoteFetch
import moe.yumeyuka.yumehub.data.cache.WriteOutcome
import moe.yumeyuka.yumehub.data.cache.WritePhase
import moe.yumeyuka.yumehub.data.cache.relationshipCacheTag
import moe.yumeyuka.yumehub.data.repository.DashboardFeedRepository
import moe.yumeyuka.yumehub.data.repository.ProfileRepository
import moe.yumeyuka.yumehub.data.repository.ProfileUnavailableException
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore
import moe.yumeyuka.yumehub.locale.CurrentAppStrings

private val FollowPagingConfig =
    PagingConfig(pageSize = FollowPageSize, prefetchDistance = 5, enablePlaceholders = false)

internal class FollowViewModel(
    private val api: GitHubGraphQlApi,
    private val login: String,
    private val tokens: TokenStore,
) : ViewModel() {
    private val generation = tokens.sessionGeneration.value
    private val account = tokens.accountLogin.value

    private fun pages(following: Boolean) =
        Pager(FollowPagingConfig) {
                FollowPagingSource(api, login, following, tokens, account, generation)
            }
            .flow
            .cachedIn(viewModelScope)

    val following = pages(true)
    val followers = pages(false)
}

internal data class UserProfileState(
    val profile: ProfileDto? = null,
    val failure: Throwable? = null,
    val unavailable: Boolean = false,
    val following: Boolean? = null,
    val followSubmitting: Boolean = false,
    val followPhase: WritePhase = WritePhase.IDLE,
    val followUncertain: Boolean = false,
    val readmeRetrying: Boolean = false,
)

internal class UserProfileViewModel(
    private val repository: ProfileRepository,
    private val login: String,
    private val nodeId: String?,
    private val dashboard: DashboardFeedRepository,
) : ViewModel() {
    private val account = repository.account
    private val resource = repository.userResource(account, login, nodeId)
    private val mutableState = MutableStateFlow(UserProfileState(profile = resource.cached))
    val state = mutableState.asStateFlow()
    private val mutableFollowMessages = Channel<String>(Channel.BUFFERED)
    val followMessages = mutableFollowMessages.receiveAsFlow()
    private val confirmedProfile: ProfileDto?
        get() = resource.cached

    private var coordinator: MutationCoordinator? = null
    private var followObserverJob: Job? = null
    private var observedTargetLogin: String? = null
    private var loadJob: Job? = null
    private var readmeJob: Job? = null
    val isSelf: Boolean
        get() = (state.value.profile?.login ?: login).equals(account, ignoreCase = true)

    init {
        viewModelScope.launch {
            resource.state.collect { snapshot ->
                val profile = snapshot.data
                if (profile == null) {
                    followObserverJob?.cancel()
                    mutableState.value =
                        UserProfileState(
                            failure = snapshot.error,
                            unavailable = snapshot.error is ProfileUnavailableException,
                        )
                } else {
                    ensureFollowObserver(profile.login)
                    projectProfile()
                }
            }
        }
        viewModelScope.launch {
            val loaded =
                try {
                    repository.mutations(account)
                } catch (error: CancellationException) {
                    throw error
                } catch (_: Exception) {
                    null
                }
            if (repository.account == account && loaded != null) {
                coordinator = loaded
                confirmedProfile?.let {
                    ensureFollowObserver(it.login)
                    projectProfile()
                }
            }
        }
        load(force = false)
    }

    private fun followKeyFor(targetLogin: String): MutationKey<Boolean> =
        MutationKey(
            MutationKind.FOLLOW,
            targetLogin.lowercase(Locale.ROOT),
            Boolean.serializer(),
        )

    private fun ensureFollowObserver(targetLogin: String) {
        val coord = coordinator ?: return
        val normalized = targetLogin.lowercase(Locale.ROOT)
        if (observedTargetLogin == normalized && followObserverJob?.isActive == true) return
        observedTargetLogin = normalized
        followObserverJob?.cancel()
        val key = followKeyFor(normalized)
        followObserverJob = viewModelScope.launch {
            val following = repository.followingResource(account, targetLogin)
            launch { following.state.collect { projectProfile() } }
            coord.observe(key).collect { projectProfile() }
        }
    }

    // 缓存恢复、网络回包和写入状态都从同一个已确认基线投影，不能对已加减过的计数再次应用差值。
    private fun projectProfile() {
        if (repository.account != account) return
        val profile = confirmedProfile ?: return
        val write = coordinator?.current(followKeyFor(profile.login))
        val base = profile.viewerIsFollowing
        val selected =
            write?.visible ?: base ?: repository.followingResource(account, profile.login).cached
        val projected = if (selected == null) profile else profile.withFollowing(selected)
        mutableState.update {
            it.copy(
                profile = projected,
                failure = resource.state.value.error,
                unavailable = false,
                following = selected,
                followSubmitting = write?.phase == WritePhase.PENDING,
                followPhase = write?.phase ?: WritePhase.IDLE,
                followUncertain = write?.phase == WritePhase.UNCERTAIN,
            )
        }
    }

    fun load() = load(force = true)

    fun load(force: Boolean) {
        if (loadJob?.isActive == true || repository.account != account) return
        if (login.isBlank() && nodeId == null) {
            mutableState.value = UserProfileState(unavailable = true)
            return
        }
        if (!force && readmeJob?.isActive == true) return
        if (force) readmeJob?.cancel()
        loadJob = viewModelScope.launch {
            val coord = coordinator
            val request =
                resource.refreshConfirmed(force) {
                    val previous = resource.cached
                    val target = previous?.login ?: login.takeIf(String::isNotBlank)
                    val key = target?.let(::followKeyFor)
                    val stamp = key?.let { coord?.beginRead(it) }
                    val loaded = repository.loadUserForAccount(account, login, nodeId)
                    val selected = loaded.viewerIsFollowing
                    RemoteFetch.Fresh(loaded.keepReadmeFrom(previous)) {
                        if (
                            selected != null &&
                                !loaded.isOrganization &&
                                !loaded.login.equals(account, true) &&
                                coord != null &&
                                key != null &&
                                stamp != null &&
                                key.target == loaded.login.lowercase(Locale.ROOT) &&
                                coord.publishConfirmed(key, stamp, selected)
                        ) {
                            repository.followingResource(account, loaded.login).update(selected)
                        }
                    }
                }
            request.join()
            val profile = confirmedProfile ?: return@launch
            if (!profile.isOrganization || repository.account != account) return@launch
            val key = followKeyFor(profile.login)
            repository.followingResource(account, profile.login).refreshConfirmed(force) {
                val stamp = coord?.beginRead(key)
                val selected = dashboard.organizationFollowing(account, profile.login)
                RemoteFetch.Fresh(selected) {
                    if (coord != null && stamp != null) coord.publishConfirmed(key, stamp, selected)
                }
            }
        }
    }

    fun retryReadme() {
        val profile = confirmedProfile ?: return
        if (
            resource.state.value.refreshing ||
                readmeJob?.isCompleted == false ||
                profile.readmeResolved
        )
            return
        readmeJob = viewModelScope.launch {
            mutableState.update { it.copy(readmeRetrying = true) }
            try {
                val result = repository.loadProfileReadme(account, profile)
                if (
                    repository.account != account ||
                        confirmedProfile !== profile ||
                        resource.state.value.refreshing ||
                        !result.readmeResolved
                )
                    return@launch
                resource.update(profile.withReadme(result))
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                // Keep the profile and leave the README retry available.
            } finally {
                mutableState.update { it.copy(readmeRetrying = false) }
            }
        }
    }

    fun toggleFollowing() {
        val current = state.value
        val selected = current.following ?: return
        val profile = current.profile ?: return
        val userId = profile.nodeId ?: return
        if (isSelf || current.unavailable || repository.account != account) return
        val initial = coordinator?.current(followKeyFor(profile.login))
        if (initial?.phase == WritePhase.UNCERTAIN) {
            reconcileFollowing()
            return
        }
        val target = !(initial?.visible ?: selected)
        viewModelScope.launch {
            val coord =
                coordinator
                    ?: try {
                        repository.mutations(account).also { coordinator = it }
                    } catch (error: CancellationException) {
                        throw error
                    } catch (_: Exception) {
                        if (repository.account == account) {
                            mutableFollowMessages.trySend(
                                CurrentAppStrings.current.Profile.FollowFailed,
                            )
                        }
                        return@launch
                    }
            if (repository.account != account) return@launch
            ensureFollowObserver(profile.login)
            val key = followKeyFor(profile.login)
            val outcome =
                coord.submitForOutcome(
                    key,
                    confirmed = confirmedProfile?.viewerIsFollowing ?: selected,
                    desired = target,
                    tags =
                        setOf(
                            CacheTag(DataDomain.Profile, profile.login.lowercase(Locale.ROOT)),
                            relationshipCacheTag(profile.login),
                        ),
                    send = { nextFollowing ->
                        val updated =
                            if (profile.isOrganization) {
                                dashboard.setOrganizationFollowing(
                                    account,
                                    profile.login,
                                    nextFollowing,
                                )
                            } else {
                                repository.setFollowing(account, userId, nextFollowing)
                            }
                        repository.followingResource(account, profile.login).update(updated)
                        val current = resource.cached
                        if (
                            current != null && current.nodeId == userId && !current.isOrganization
                        ) {
                            resource.update(current.withFollowing(updated))
                        }
                        updated
                    },
                    readBack = {
                        if (profile.isOrganization) {
                            dashboard.organizationFollowing(account, profile.login)
                        } else {
                            requireNotNull(
                                repository
                                    .loadUserForAccount(account, profile.login, userId)
                                    .viewerIsFollowing,
                            )
                        }
                    },
                )
            val message =
                when (outcome.await()) {
                    is WriteOutcome.Rejected -> CurrentAppStrings.current.Profile.FollowFailed
                    WriteOutcome.Uncertain -> CurrentAppStrings.current.Common.MutationUncertain
                    WriteOutcome.Confirmed,
                    WriteOutcome.NotSent -> null
                }
            if (repository.account == account && message != null)
                mutableFollowMessages.trySend(message)
        }
    }

    fun reconcileFollowing() {
        val profile = state.value.profile ?: return
        val coord = coordinator ?: return
        coord.reconcile(followKeyFor(profile.login)) {
            if (profile.isOrganization) {
                dashboard.organizationFollowing(account, profile.login)
            } else {
                requireNotNull(
                    repository
                        .loadUserForAccount(account, profile.login, profile.nodeId)
                        .viewerIsFollowing,
                )
            }
        }
    }
}

private fun ProfileDto.withFollowing(selected: Boolean): ProfileDto {
    if (isOrganization || viewerIsFollowing == selected) return this
    val delta = if (viewerIsFollowing == null) 0 else if (selected) 1 else -1
    return copy(viewerIsFollowing = selected, followers = (followers + delta).coerceAtLeast(0))
}

internal fun ProfileDto.withReadme(document: ProfileDto): ProfileDto =
    copy(
        readmeHtml = document.readmeHtml,
        readmePath = document.readmePath,
        readmeResolved = document.readmeResolved,
    )

/** A partial profile refresh must not replace a readable document with an unresolved one. */
internal fun ProfileDto.keepReadmeFrom(previous: ProfileDto?): ProfileDto =
    if (
        !readmeResolved &&
            readmeHtml.isNullOrBlank() &&
            previous != null &&
            previous.login.equals(login, ignoreCase = true) &&
            previous.nodeId == nodeId &&
            previous.isOrganization == isOrganization &&
            !previous.readmeHtml.isNullOrBlank()
    ) {
        copy(readmeHtml = previous.readmeHtml, readmePath = previous.readmePath)
    } else this
