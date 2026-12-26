package moe.yumeyuka.yumehub.data.repository

import androidx.paging.PagingData
import java.util.Locale
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.launchIn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.launch
import moe.yumeyuka.yumehub.core.model.CollaborationKind
import moe.yumeyuka.yumehub.core.model.WorkTarget
import moe.yumeyuka.yumehub.data.api.GitHubApi
import moe.yumeyuka.yumehub.data.api.GitHubGraphQlApi
import moe.yumeyuka.yumehub.data.api.dto.CollaborationCommentDto
import moe.yumeyuka.yumehub.data.api.dto.CollaborationItemDto
import moe.yumeyuka.yumehub.data.api.dto.IssueField
import moe.yumeyuka.yumehub.data.api.dto.IssueFieldValue
import moe.yumeyuka.yumehub.data.api.dto.IssueFields
import moe.yumeyuka.yumehub.data.api.dto.IssuePropertyChoices
import moe.yumeyuka.yumehub.data.api.dto.PullRequestCheckRunDto
import moe.yumeyuka.yumehub.data.api.dto.PullRequestFileDto
import moe.yumeyuka.yumehub.data.api.dto.PullRequestReviewDto
import moe.yumeyuka.yumehub.data.api.dto.WorkProperty
import moe.yumeyuka.yumehub.data.api.dto.WorkPropertyOption
import moe.yumeyuka.yumehub.data.api.dto.canMerge
import moe.yumeyuka.yumehub.data.cache.CacheRetention
import moe.yumeyuka.yumehub.data.cache.CachedDataRepository
import moe.yumeyuka.yumehub.data.cache.CachedResource
import moe.yumeyuka.yumehub.data.cache.DataDomain
import moe.yumeyuka.yumehub.data.cache.DataFreshness
import moe.yumeyuka.yumehub.data.cache.MutationCoordinator
import moe.yumeyuka.yumehub.data.cache.MutationKind
import moe.yumeyuka.yumehub.data.cache.NullableValue
import moe.yumeyuka.yumehub.data.cache.RemoteFetch
import moe.yumeyuka.yumehub.data.cache.WritePhase
import moe.yumeyuka.yumehub.data.cache.repositoryCacheTag
import moe.yumeyuka.yumehub.data.cache.workCacheTag
import moe.yumeyuka.yumehub.data.cache.workListCacheTag
import moe.yumeyuka.yumehub.data.network.githubPreflight
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore

data class InlineReview(val login: String?, val path: String, val line: Int?, val body: String)

data class WorkMergeMessage(val headline: String, val body: String)

/** 只缓存服务端 DTO；草稿、选区、分节及提交状态仍由页面持有。 */
class WorkDetailRepository(
    private val api: GitHubGraphQlApi,
    private val cache: CachedDataRepository,
    private val paging: PagingRepository,
    private val diffs: GithubDiffRepository,
    private val tokens: TokenStore,
    private val rest: GitHubApi,
) {
    fun resource(
        account: String,
        owner: String,
        repository: String,
        kind: CollaborationKind,
        number: Int,
    ): CachedResource<CollaborationItemDto> {
        val target = "${owner.lowercase(Locale.ROOT)}/${repository.lowercase(Locale.ROOT)}/$number"
        return cache
            .resource(
                account = account,
                key = "work-detail-graphql.v2:${kind.name}:$target",
                serializer = CollaborationItemDto.serializer(),
                maxAgeMillis = DataFreshness.ActiveMillis,
                tags = setOf(workCacheTag(kind.name, owner, repository, number)),
                retention = CacheRetention.Snapshot,
            )
            .onAccepted { previous, current ->
                val nodeId = previous.nodeId
                if (nodeId == null || nodeId != current.nodeId) return@onAccepted
                val timelineChanged =
                    previous.updatedAt != current.updatedAt ||
                        previous.commentsCount != current.commentsCount
                val previousHead = previous.head?.sha
                val headChanged = previousHead != current.head?.sha
                if (timelineChanged) paging.invalidate(account, timelineKey(kind, target))
                if (headChanged && !previousHead.isNullOrBlank()) {
                    invalidateHeadPages(account, target, previousHead)
                }
                if (timelineChanged || headChanged) {
                    cache.invalidateAndPersist(account, setOf(workListCacheTag(owner, repository)))
                }
            }
    }

    private fun invalidateHeadPages(account: String, target: String, head: String) {
        paging.invalidate(account, commitsKey(target, head))
        paging.invalidate(account, filesKey(target, head))
        paging.invalidate(account, checksKey(target, head))
    }

    fun detail(
        account: String,
        owner: String,
        repository: String,
        kind: CollaborationKind,
        number: Int,
    ): Detail = Detail(account, owner, repository, kind, number)

    suspend fun mutations(account: String): MutationCoordinator = cache.mutations(account)

    fun rowProjection(account: String, target: WorkTarget): Flow<WorkRowProjection> {
        val base = resource(account, target.owner, target.repository, target.kind, target.number)
        val confirmed = channelFlow {
            // Replay disk state independently of live writes and never fetch full detail from a
            // row.
            if (base.cached == null) launch { base.restore() }
            base.state.collect { send(it.data) }
        }
            .distinctUntilChanged()
        return workRowProjection(cache, account, target, confirmed)
    }

    inner class Detail
    internal constructor(
        private val account: String,
        private val owner: String,
        private val repository: String,
        private val kind: CollaborationKind,
        private val number: Int,
    ) {
        suspend fun inlineReview(id: Long): InlineReview {
            require(kind == CollaborationKind.PullRequest && id > 0)
            val generation = tokens.sessionGeneration.value
            val comment =
                rest.inlineReview(
                    owner,
                    repository,
                    id,
                    tokens.authorization(account, generation).getValue("Authorization"),
                )
            tokens.requireSession(account, generation)
            check(
                comment.graphRequiredText("id").toLong() == id &&
                    comment
                        .graphRequiredText("pull_request_url")
                        .equals(
                            "https://api.github.com/repos/$owner/$repository/pulls/$number",
                            true,
                        ),
            )
            return InlineReview(
                (comment["user"] as? kotlinx.serialization.json.JsonObject)?.graphText("login"),
                comment.graphRequiredText("path"),
                (comment.graphText("line") ?: comment.graphText("original_line"))?.toIntOrNull(),
                comment.graphText("body").orEmpty(),
            )
        }

        private val graph by lazy {
            WorkDetailGraphQl(
                GithubGraphQlSession(api, tokens, account),
                owner,
                repository,
                kind,
                number,
            )
        }
        private val target =
            "${owner.lowercase(Locale.ROOT)}/${repository.lowercase(Locale.ROOT)}/$number"
        val workTarget: String = "${kind.name.lowercase(Locale.ROOT)}:$target"
        val keys = WorkMutationKeys(workTarget)
        val mutationTags =
            setOf(
                workCacheTag(kind.name, owner, repository, number),
                repositoryCacheTag(owner, repository),
                workListCacheTag(owner, repository),
                moe.yumeyuka.yumehub.data.cache.CacheTag(DataDomain.Notifications, null),
            )
        private val workTag = workCacheTag(kind.name, owner, repository, number)
        private val resource: CachedResource<CollaborationItemDto> =
            this@WorkDetailRepository.resource(account, owner, repository, kind, number)
        val state = resource.state
        private val timelineKey = timelineKey(kind, target)

        fun mutations(): MutationCoordinator = cache.mutations(account)

        suspend fun readDetail(): CollaborationItemDto = load()

        suspend fun readComment(commentNodeId: String): CollaborationCommentDto =
            graph.readComment(commentNodeId)

        fun commentWrites(id: String): Flow<WorkCommentWrite> {
            val coord = mutations()
            return combine(
                coord.watch(keys.comment(id)),
                coord.watchCommand(keys.deleteComment(id)),
                coord.pending,
            ) { edit, deletion, pending ->
                val marker =
                    if (edit.phase == WritePhase.UNCERTAIN)
                        pending.firstOrNull { it.kind == MutationKind.COMMENT && it.target == id }
                    else null
                WorkCommentWrite(edit, deletion, marker?.operationId)
            }
        }

        fun commitsPagingKey(head: String): String = commitsKey(target, head)

        fun filesPagingKey(head: String): String = filesKey(target, head)

        fun checksPagingKey(head: String): String = checksKey(target, head)

        fun revalidation(key: String) = paging.revalidation(account, key)

        fun retryRevalidation(key: String) = paging.retryRevalidation(account, key)

        fun accepts(item: CollaborationItemDto): Boolean =
            item.number == number &&
                when (kind) {
                    CollaborationKind.Issue -> item.pullRequest == null && item.head == null
                    CollaborationKind.PullRequest -> item.head != null
                }

        fun refresh(force: Boolean = false): Job =
            resource.refreshConfirmed(force) { readForDisplay() }

        fun refreshEntries() {
            paging.invalidate(account, timelineKey)
            if (kind == CollaborationKind.PullRequest) {
                resource.cached?.head?.sha?.takeUnless(String::isBlank)?.let { head ->
                    invalidateHeadPages(account, target, head)
                }
            }
        }

        private suspend fun readForDisplay(): RemoteFetch.Fresh<CollaborationItemDto> {
            val coord = mutations()
            val title = coord.beginRead(keys.title)
            val body = coord.beginRead(keys.body)
            val base = coord.beginRead(keys.base)
            val locked = coord.beginRead(keys.locked)
            val state = coord.beginRead(keys.state)
            val item = load()
            return RemoteFetch.Fresh(item) {
                coord.publishConfirmed(keys.title, title, item.title)
                coord.publishConfirmed(keys.body, body, item.body.orEmpty())
                item.baseRefName?.let { coord.publishConfirmed(keys.base, base, it) }
                coord.publishConfirmed(keys.locked, locked, item.locked)
                coord.publishConfirmed(keys.state, state, item.state)
            }
        }

        private fun patchConfirmed(transform: (CollaborationItemDto) -> CollaborationItemDto) {
            cache.locked {
                val old = resource.cached ?: return@locked
                val next = transform(old)
                if (old != next) resource.update(next)
            }
        }

        private suspend fun load(): CollaborationItemDto {
            val item = graph.detail()
            if (!accepts(item)) throw WorkDetailTypeMismatchException()
            return item
        }

        private suspend inline fun writeTarget(accept: (CollaborationItemDto) -> Boolean): String =
            githubPreflight {
                val latest = resource.awaitConfirmed(force = true) { readForDisplay() }
                if (!accept(latest)) throw WorkDetailReviewChangedException()
                requireNotNull(latest.nodeId)
            }

        suspend fun editPullRequest(
            snapshot: CollaborationItemDto,
            field: String,
            value: String,
        ): String {
            val id = writeTarget { latest ->
                kind == CollaborationKind.PullRequest &&
                    latest.nodeId == snapshot.nodeId &&
                    latest.viewerCanEdit &&
                    latest.updatedAt == snapshot.updatedAt &&
                    (field != "baseRefName" || latest.viewerCanChangeBase && latest.state == "open")
            }
            return graph.editPullRequest(id, field, value).also { actual ->
                patchConfirmed {
                    if (field == "title") it.copy(title = actual) else it.copy(baseRefName = actual)
                }
                changed()
            }
        }

        suspend fun editBody(snapshot: CollaborationItemDto, body: String): String {
            val id = writeTarget { latest ->
                latest.nodeId == snapshot.nodeId &&
                    latest.viewerCanEdit &&
                    latest.updatedAt == snapshot.updatedAt
            }
            return graph.editBody(id, body).also { actual ->
                patchConfirmed { it.copy(body = actual, bodyHtml = null) }
                changed()
            }
        }

        suspend fun editTitle(snapshot: CollaborationItemDto, title: String): String {
            val id = writeTarget { latest ->
                latest.nodeId == snapshot.nodeId &&
                    latest.viewerCanEdit &&
                    latest.updatedAt == snapshot.updatedAt
            }
            return graph.editTitle(id, title).also { actual ->
                patchConfirmed { it.copy(title = actual) }
                changed()
            }
        }

        suspend fun setLocked(snapshot: CollaborationItemDto, locked: Boolean): Boolean {
            val id = writeTarget { latest ->
                latest.nodeId == snapshot.nodeId &&
                    latest.viewerCanModerate &&
                    latest.locked == snapshot.locked
            }
            return graph.setLocked(id, locked).also { actual ->
                patchConfirmed { it.copy(locked = actual) }
                changed()
            }
        }

        suspend fun closePullRequest(snapshot: CollaborationItemDto): String {
            val id = writeTarget { latest ->
                kind == CollaborationKind.PullRequest &&
                    latest.viewerCanClose &&
                    latest.state == "open" &&
                    latest.head?.sha == snapshot.head?.sha &&
                    !latest.merged
            }
            return graph.closePullRequest(id).also { actual ->
                patchConfirmed { it.copy(state = actual) }
                changed()
            }
        }

        suspend fun closeIssue(snapshot: CollaborationItemDto): String {
            val id = writeTarget { latest ->
                kind == CollaborationKind.Issue &&
                    latest.viewerCanClose &&
                    latest.state == "open" &&
                    latest.updatedAt == snapshot.updatedAt
            }
            return graph.closeIssue(id).also { actual ->
                patchConfirmed { it.copy(state = actual) }
                changed()
            }
        }

        suspend fun properties() =
            mutations().let { coord ->
                val stamps =
                    WorkProperty.entries.associateWith { coord.beginRead(keys.property(it)) }
                graph.properties().also { props ->
                    props.values.forEach { (property, options) ->
                        coord.publishConfirmed(
                            keys.property(property),
                            stamps.getValue(property),
                            options,
                        )
                    }
                }
            }

        fun submitProperty(
            property: WorkProperty,
            original: List<WorkPropertyOption>,
            selected: List<WorkPropertyOption>,
            issueId: String? = null,
        ): Boolean {
            val coord = mutations()
            val key = keys.property(property)
            return coord.submit(
                key,
                original,
                selected,
                mutationTags,
                send = { desired ->
                    val candidates by
                        lazy(LazyThreadSafetyMode.NONE) {
                            (original + desired).associateBy { it.id }
                        }
                    graph.saveProperty(property, original, desired, expectedIssueId = issueId) { ids
                        ->
                        val partial = ids.map(candidates::getValue)
                        coord.confirmStep(key, partial)
                        patchConfirmed { it.withProperty(property, partial) }
                    }
                    afterWorkWrite { graph.propertyValues(property) }
                        .also { actual ->
                            patchConfirmed { it.withProperty(property, actual) }
                        }
                },
                readBack = { readProperty(property) },
            )
        }

        suspend fun readProperty(property: WorkProperty) = graph.propertyValues(property)

        fun projectProperties(base: CollaborationItemDto): CollaborationItemDto {
            val coord = mutations()
            var item = base
            for (property in WorkProperty.entries) {
                val write = coord.current(keys.property(property))
                if (write.phase == WritePhase.PENDING || write.phase == WritePhase.UNCERTAIN) {
                    write.visible?.let { item = item.withProperty(property, it) }
                }
            }
            val type = coord.current(keys.issueType)
            if (type.phase == WritePhase.PENDING || type.phase == WritePhase.UNCERTAIN)
                type.visible?.let {
                    item = item.copy(issueType = it.value?.title, issueTypeColor = it.value?.color)
                }
            return item
        }

        suspend fun crossReferences() = graph.crossReferences()

        suspend fun linkedOptions(query: String, after: String?) = graph.linkedOptions(query, after)

        suspend fun subIssueOptions(query: String, after: String?) =
            graph.subIssueOptions(query, after)

        suspend fun propertyOptions(property: WorkProperty) = graph.propertyOptions(property)

        suspend fun reviewRequests() =
            mutations().let { coord ->
                val key = keys.property(WorkProperty.Reviewers)
                val stamp = coord.beginRead(key)
                graph.reviewRequests().also { coord.publishConfirmed(key, stamp, it.requested) }
            }

        suspend fun reviewerCandidates(query: String, after: String?) =
            graph.reviewerCandidates(query, after)

        suspend fun issueTypes() =
            mutations().let { coord ->
                val stamp = coord.beginRead(keys.issueType)
                graph.issueMetadata().types().also {
                    coord.publishConfirmed(
                        keys.issueType,
                        stamp,
                        NullableValue(it.selected.singleOrNull()),
                    )
                }
            }

        suspend fun issueFields(): IssueFields {
            val coord = mutations()
            val stamps = coord.beginKnownReads(MutationKind.ISSUE_FIELD, keys.fieldPrefix)
            return graph.issueMetadata().fields().also { result ->
                result.fields.forEach { field ->
                    val key = keys.field(field.id)
                    stamps[key.target]?.let {
                        coord.publishConfirmed(key, it, NullableValue(field.value))
                    }
                }
            }
        }

        fun projectedFields(base: IssueFields): Flow<IssueFields> {
            if (base.fields.isEmpty()) return flowOf(base)
            val coord = mutations()
            return combine(base.fields.map { field -> coord.observe(keys.field(field.id)) }) {
                writes ->
                base.copy(
                    fields =
                        base.fields.mapIndexed { index, field ->
                            val shown = writes[index].visible
                            if (shown == null || shown.value == field.value) field
                            else field.copy(value = shown.value)
                        },
                )
            }
        }

        suspend fun issueAssignees() =
            mutations().let { coord ->
                val key = keys.property(WorkProperty.Assignees)
                val stamp = coord.beginRead(key)
                graph.issueAssignees().also { coord.publishConfirmed(key, stamp, it.selected) }
            }

        suspend fun saveIssueType(
            baseline: IssuePropertyChoices,
            selected: WorkPropertyOption?,
        ): NullableValue<WorkPropertyOption> {
            graph
                .issueMetadata()
                .saveType(baseline.issueId, baseline.selected.singleOrNull()?.id, selected?.id)
            patchConfirmed {
                it.copy(issueType = selected?.title, issueTypeColor = selected?.color)
            }
            return NullableValue(selected)
        }

        suspend fun saveIssueField(
            issueId: String,
            field: IssueField,
            value: IssueFieldValue?,
        ): IssueFieldValue? {
            graph.issueMetadata().saveField(issueId, field, value)
            return afterWorkWrite { readFieldValue(issueId, field.id) }
        }

        suspend fun readFieldValue(issueId: String, fieldId: String) =
            graph.issueMetadata().fieldValue(issueId, fieldId)

        suspend fun readIssueType() =
            NullableValue(graph.issueMetadata().types().selected.singleOrNull())

        // A denied verification read does not prove that the preceding successful mutation was
        // denied.
        private suspend fun <T> afterWorkWrite(read: suspend () -> T): T =
            try {
                read()
            } catch (cancel: kotlinx.coroutines.CancellationException) {
                throw cancel
            } catch (error: Exception) {
                throw java.io.IOException("Could not confirm the updated work item", error)
            }

        fun reactionUpdates(): GithubReactionUpdates =
            this@WorkDetailRepository.cache.reactionUpdates(account)

        suspend fun headerProjects() {
            val key = keys.property(WorkProperty.Projects)
            val coord = mutations()
            val stamp = coord.beginRead(key)
            try {
                coord.publishConfirmed(key, stamp, graph.propertyValues(WorkProperty.Projects))
            } catch (error: kotlinx.coroutines.CancellationException) {
                throw error
            } catch (_: Exception) {
                /* Optional permission: retain the last known projects. */
            }
        }

        suspend fun toggleReaction(
            subjectId: String,
            content: GithubReactionContent,
            reacted: Boolean,
        ): List<GithubReactionGroup> = graph.toggleReaction(subjectId, content, reacted)

        fun timeline(scope: CoroutineScope): ThreadWindow<WorkTimelineEntry> =
            ThreadWindow(scope, WorkTimelineEntry::key) { direction, cursor ->
                    graph.timeline(direction, cursor)
                }
                .also { window ->
                    paging
                        .revisions(account, timelineKey)
                        .onEach { window.load(ThreadDirection.Latest) }
                        .launchIn(scope)
                }

        fun commits(head: String) =
            githubGraphQlPager(
                account,
                commitsPagingKey(head),
                paging,
                RepositoryActivityEntry::id,
                serializer = RepositoryActivityEntry.serializer(),
                tags = setOf(workTag),
            ) {
                { after -> graph.commits(head, after) }
            }

        fun files(head: String): Flow<PagingData<PullRequestFileDto>> =
            paging.pages(account, filesPagingKey(head), tags = setOf(workTag)) { context ->
                PullRequestDiffPagingSource(
                    context,
                    diffs.createPullRequestPageLoader(account, owner, repository, number, head),
                )
            }

        fun checks(head: String): Flow<PagingData<PullRequestCheckRunDto>> =
            githubGraphQlPager(
                account,
                checksPagingKey(head),
                paging,
                { it.id },
                serializer = PullRequestCheckRunDto.serializer(),
                tags = setOf(workTag),
            ) {
                { after -> graph.checks(head, after) }
            }

        private suspend fun requireHead(head: String): CollaborationItemDto {
            val latest = resource.awaitConfirmed(force = true) { readForDisplay() }
            if (latest.head?.sha != head) throw WorkDetailReviewChangedException()
            return latest
        }

        suspend fun mergeMessage(id: String, method: String): WorkMergeMessage =
            graph.mergeMessage(id, method)

        suspend fun merge(head: String, base: String?, method: String, message: WorkMergeMessage?) {
            val id = githubPreflight {
                val latest = requireHead(head)
                val allowed =
                    when (method) {
                        "MERGE" -> latest.mergeCommitAllowed
                        "SQUASH" -> latest.squashMergeAllowed
                        "REBASE" -> latest.rebaseMergeAllowed
                        else -> false
                    }
                if (
                    kind != CollaborationKind.PullRequest ||
                        latest.baseRefName != base ||
                        !latest.canMerge() ||
                        !allowed
                )
                    throw WorkDetailReviewChangedException()
                requireNotNull(latest.nodeId)
            }
            graph.merge(id, head, method, message)
            confirmMergedLocal()
        }

        suspend fun checkMerge(): moe.yumeyuka.yumehub.data.cache.CommandAccepted? {
            if (!readDetail().merged) return null
            confirmMergedLocal()
            return moe.yumeyuka.yumehub.data.cache.CommandAccepted
        }

        private fun confirmMergedLocal() {
            patchConfirmed { it.copy(merged = true, state = "closed") }
            cache.changes(account).confirmMerged(WorkTarget(owner, repository, number, kind))
            changed()
        }

        suspend fun createComment(body: String): CollaborationCommentDto {
            val id = githubPreflight { requireNotNull(state.value.data?.nodeId) }
            val created = graph.createComment(id, body)
            changed()
            return created
        }

        suspend fun updateComment(
            comment: CollaborationCommentDto,
            body: String,
        ): CollaborationCommentDto {
            val id = requireUnchanged(comment)
            val updated = graph.updateComment(id, body)
            changed()
            return updated
        }

        suspend fun deleteComment(comment: CollaborationCommentDto) {
            val id = requireUnchanged(comment)
            graph.deleteComment(id)
            changed()
        }

        suspend fun minimizeComment(comment: CollaborationCommentDto, classifier: String) {
            val id = requireUnchanged(comment)
            graph.minimizeComment(id, classifier)
            changed()
        }

        private suspend fun requireUnchanged(comment: CollaborationCommentDto): String =
            githubPreflight {
                val id = requireNotNull(comment.nodeId)
                val latest = graph.readComment(id)
                if (latest.body != comment.body || latest.updatedAt != comment.updatedAt) {
                    paging.invalidate(account, timelineKey)
                    throw WorkDetailCommentChangedException()
                }
                id
            }

        suspend fun createReview(
            commit: String,
            event: String,
            body: String?,
        ): PullRequestReviewDto {
            val id = githubPreflight {
                val latest = requireHead(commit)
                if (latest.state != "open" || latest.draft || latest.locked) {
                    paging.invalidate(account, timelineKey)
                    throw WorkDetailReviewChangedException()
                }
                requireNotNull(latest.nodeId)
            }
            val created = graph.createReview(id, commit, event, body)
            changed(checksPagingKey(commit))
            return created
        }

        private fun changed(vararg keys: String) {
            // A confirmed write supersedes any display read that started before it.
            resource.invalidate()
            refresh()
            paging.invalidate(account, timelineKey)
            keys.forEach { paging.invalidate(account, it) }
            cache.invalidateAndPersist(
                account,
                setOf(repositoryCacheTag(owner, repository)),
            )
            cache
                .changes(account)
                .publish(DataDomain.Work, DataDomain.Notifications, DataDomain.Repositories)
        }
    }

    private companion object {
        fun timelineKey(kind: CollaborationKind, target: String) =
            "work-timeline-graphql.v1:${kind.name}:$target"

        fun commitsKey(target: String, head: String) = "work-commits.v1:$target:$head"

        fun filesKey(target: String, head: String) =
            "files-graphql.v1:${CollaborationKind.PullRequest.name}:$target:$head"

        fun checksKey(target: String, head: String) =
            "checks-graphql.v1:${CollaborationKind.PullRequest.name}:$target:$head"
    }
}

class WorkDetailTypeMismatchException(val actualKind: CollaborationKind? = null) : Exception()

class WorkDetailReviewChangedException : Exception()

class WorkDetailCommentChangedException : Exception()
