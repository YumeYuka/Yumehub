package moe.yumeyuka.yumehub.data.repository

import kotlinx.coroutines.CancellationException
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import moe.yumeyuka.yumehub.data.api.GitHubGraphQlApi
import moe.yumeyuka.yumehub.data.cache.CacheTag
import moe.yumeyuka.yumehub.data.cache.CachedDataRepository
import moe.yumeyuka.yumehub.data.cache.DataDomain
import moe.yumeyuka.yumehub.data.cache.MutationCoordinator
import moe.yumeyuka.yumehub.data.cache.MutationRejectedException
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore

@Serializable
data class WorkItemSubscription(
    val id: String,
    val state: String,
    val canSubscribe: Boolean,
    val repositoryState: String?,
    val inherited: Boolean,
) {
    val subscribed: Boolean
        get() = state == "SUBSCRIBED" || state == "UNSUBSCRIBED" && inherited
}

class WorkItemSubscriptionRepository(
    private val api: GitHubGraphQlApi,
    private val cache: CachedDataRepository,
    private val tokens: TokenStore,
) {
    suspend fun mutations(account: String): MutationCoordinator = cache.mutations(account)

    private fun resource(account: String, id: String) =
        cache.resource(
            account,
            "work-subscription.v1:$id",
            WorkItemSubscription.serializer(),
            tags = setOf(CacheTag(DataDomain.Work, null)),
        )

    suspend fun load(account: String, id: String, force: Boolean = false): WorkItemSubscription {
        require(id.isNotBlank())
        val session = GithubGraphQlSession(api, tokens, account)
        val resource = resource(account, id)
        return resource.await(force) { read(session, id) }.also { session.ensureCurrent() }
    }

    suspend fun setSubscription(
        account: String,
        id: String,
        state: String,
    ): WorkItemSubscription {
        require(state in setOf("SUBSCRIBED", "UNSUBSCRIBED", "IGNORED"))
        val session = GithubGraphQlSession(api, tokens, account)
        val resource = resource(account, id)
        val current =
            try {
                resource.await(force = true) { read(session, id) }
            } catch (cancel: CancellationException) {
                throw cancel
            } catch (error: Exception) {
                throw MutationRejectedException(cause = error)
            }
        if (!current.canSubscribe) throw MutationRejectedException("Subscription unavailable")
        val data =
            session.execute(
                SubscriptionMutation,
                buildJsonObject {
                    put("id", id)
                    put("state", state)
                },
                write = true,
            )
        val result =
            (data["updateSubscription"] as? JsonObject)?.get("subscribable") as? JsonObject
                ?: throw WorkItemSubscriptionException()
        if (result.graphText("id") != id || result.graphText("viewerSubscription") != state) {
            throw WorkItemSubscriptionException()
        }
        val confirmed = current.copy(state = state)
        synchronized(tokens.responseCacheSession.lock) {
            session.ensureCurrent()
            resource.update(confirmed)
            cache.changes(account).publish(DataDomain.Work, DataDomain.Notifications)
        }
        return confirmed
    }

    private suspend fun read(session: GithubGraphQlSession, id: String): WorkItemSubscription {
        val data = session.execute(SubscriptionQuery, buildJsonObject { put("id", id) })
        val subject = data.repositoryResource("node")
        val type = subject.graphText("__typename")
        if (subject.graphText("id") != id || type !in setOf("Issue", "PullRequest")) {
            throw WorkItemSubscriptionException()
        }
        val repository = subject.repositoryResource()
        val repositoryState = repository.graphText("viewerSubscription")
        val event = if (type == "Issue") "ISSUE" else "PULL_REQUEST"
        val types =
            (repository["viewerSubscriptionTypes"] as? JsonArray).orEmpty().mapNotNull {
                (it as? JsonPrimitive)?.contentOrNull
            }
        return WorkItemSubscription(
            id = id,
            state =
                subject.graphText("viewerSubscription") ?: throw WorkItemSubscriptionException(),
            canSubscribe =
                (subject["viewerCanSubscribe"] as? JsonPrimitive)?.booleanOrNull
                    ?: throw WorkItemSubscriptionException(),
            repositoryState = repositoryState,
            inherited =
                repositoryState == "SUBSCRIBED" || repositoryState == "CUSTOM" && event in types,
        )
    }
}

class WorkItemSubscriptionException : Exception()

private val SubscriptionQuery =
    """
    query WorkItemSubscription(${'$'}id: ID!) {
        node(id: ${'$'}id) {
            __typename
            ... on Issue {
                id viewerSubscription viewerCanSubscribe
                repository { viewerSubscription viewerSubscriptionTypes }
            }
            ... on PullRequest {
                id viewerSubscription viewerCanSubscribe
                repository { viewerSubscription viewerSubscriptionTypes }
            }
        }
    }
    """
        .trimIndent()

private val SubscriptionMutation =
    """
    mutation WorkItemSubscriptionUpdate(${'$'}id: ID!, ${'$'}state: SubscriptionState!) {
        updateSubscription(input: {subscribableId: ${'$'}id, state: ${'$'}state}) {
            subscribable { id viewerSubscription }
        }
    }
    """
        .trimIndent()
