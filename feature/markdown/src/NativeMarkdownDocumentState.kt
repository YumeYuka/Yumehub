package moe.yumeyuka.yumehub.feature.markdown

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewmodel.compose.viewModel
import io.github.neoruaa.glasmio.core.GlasmioTheme
import java.util.LinkedHashMap
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.isActive
import kotlinx.coroutines.withContext
import moe.yumeyuka.markdown.core.Document
import moe.yumeyuka.markdown.core.DocumentParser
import moe.yumeyuka.markdown.core.HtmlElement
import moe.yumeyuka.markdown.core.HtmlNode
import moe.yumeyuka.markdown.core.HtmlParseOptions
import moe.yumeyuka.yumehub.core.model.GithubLinkTarget
import moe.yumeyuka.yumehub.core.model.parseGithubLink
import moe.yumeyuka.yumehub.data.markdown.GithubMarkdownRepository
import moe.yumeyuka.yumehub.ui.component.MarkdownContent
import moe.yumeyuka.yumehub.ui.component.isEmptyStateNetworkFailure
import moe.yumeyuka.yumehub.ui.component.placeholders.DocumentGeometry
import moe.yumeyuka.yumehub.ui.navigation.LocalRouteEntryReady
import okhttp3.OkHttpClient
import org.koin.compose.koinInject

/** 引用身份区分 A → B → A 的内容更新，不把相同原文误认为同一轮请求。 */
internal class NativeMarkdownRevision

internal data class NativeMarkdownDocument(
    val request: MarkdownContent,
    val revision: NativeMarkdownRevision,
    val content: Document,
    val geometry: DocumentGeometry,
    val cacheNamespace: String,
    val viewport: MarkdownImageViewport? = null,
)

internal enum class NativeMarkdownFailure {
    FETCH,
    NETWORK,
    PARSE,
}

internal data class NativeMarkdownDocumentState(
    val request: MarkdownContent,
    val revision: NativeMarkdownRevision,
    val document: NativeMarkdownDocument?,
    val loading: Boolean,
    val failure: NativeMarkdownFailure?,
    val interactionEnabled: Boolean,
    val mediaActive: Boolean,
    val retry: () -> Unit,
) {
    fun owns(document: NativeMarkdownDocument): Boolean =
        this.document === document && revision === document.revision && request == document.request

    fun allowsInteraction(document: NativeMarkdownDocument): Boolean =
        interactionEnabled && owns(document) && !loading && failure == null
}

private val processId = java.util.UUID.randomUUID().toString()
private const val MaxRetainedMarkdownDocuments = 6
private const val MaxRetainedMarkdownHtmlCharacters = 4 * 1024 * 1024

private data class NativeMarkdownDocumentCacheKey(
    val request: MarkdownContent,
    val viewerLogin: String?,
)

internal data class CachedNativeMarkdownDocument(
    val html: String,
    val content: Document,
    val geometry: DocumentGeometry = DocumentGeometry(),
)

internal class NativeMarkdownDocumentCacheViewModel : ViewModel() {
    val documents = NativeMarkdownDocumentCache()
}

// 只共享由业务缓存提供完整 HTML 的 README。
private val readmeDocuments = NativeMarkdownDocumentCache()

internal class NativeMarkdownDocumentCache {
    private val documents =
        LinkedHashMap<NativeMarkdownDocumentCacheKey, CachedNativeMarkdownDocument>(
            MaxRetainedMarkdownDocuments,
            0.75f,
            true,
        )
    private var cachedLogin: String? = null
    private var cachedSession: Long? = null
    private var cachedHtmlCharacters = 0

    init {
        NativeMarkdownResources.register(this)
    }

    @Synchronized
    fun trim(clear: Boolean) {
        evictOldDocuments(if (clear) 0 else documents.size / 2)
    }

    @Synchronized
    fun bindSession(session: Long) {
        if (cachedSession == session) return
        documents.clear()
        cachedHtmlCharacters = 0
        cachedSession = session
    }

    @Synchronized
    fun get(request: MarkdownContent, viewerLogin: String?): CachedNativeMarkdownDocument? {
        clearForAccount(viewerLogin)
        return documents[NativeMarkdownDocumentCacheKey(request, viewerLogin)]
    }

    @Synchronized
    fun put(
        request: MarkdownContent,
        viewerLogin: String?,
        html: String,
        content: Document,
    ): CachedNativeMarkdownDocument {
        clearForAccount(viewerLogin)
        val key = NativeMarkdownDocumentCacheKey(request, viewerLogin)
        val previous = documents.remove(key)
        previous?.let { cachedHtmlCharacters -= it.html.length }
        val cached =
            CachedNativeMarkdownDocument(
                html,
                content,
                previous?.takeIf { it.html == html }?.geometry ?: DocumentGeometry(),
            )
        if (html.length <= MaxRetainedMarkdownHtmlCharacters) {
            documents[key] = cached
            cachedHtmlCharacters += html.length
        }
        evictOldDocuments()
        return cached
    }

    private fun clearForAccount(viewerLogin: String?) {
        if (cachedLogin == viewerLogin) return
        documents.clear()
        cachedHtmlCharacters = 0
        cachedLogin = viewerLogin
    }

    private fun evictOldDocuments(limit: Int = MaxRetainedMarkdownDocuments) {
        while (documents.size > limit || cachedHtmlCharacters > MaxRetainedMarkdownHtmlCharacters) {
            val oldest = documents.entries.iterator()
            val entry = oldest.next()
            cachedHtmlCharacters -= entry.value.html.length
            oldest.remove()
        }
    }
}

/** 编辑预览只保留在当前视口；已发布正文仍沿用官方 HTML 及原有缓存。 */
@Composable
internal fun rememberNativeMarkdownDocument(
    content: MarkdownContent,
    repository: GithubMarkdownRepository,
    isCurrentAccount: () -> Boolean,
    requestEnabled: Boolean = true,
    virtualized: Boolean = false,
    preview: Boolean = false,
): NativeMarkdownDocumentState {
    val request = content.copy(scrollToAnchor = null)
    val viewerLogin = repository.viewerLogin
    val dark = GlasmioTheme.colors.isDark
    val documentCache =
        if (preview) {
            null
        } else if (
            virtualized && request.readme && !request.renderTextOnly && request.html != null
        ) {
            readmeDocuments
        } else {
            viewModel<NativeMarkdownDocumentCacheViewModel>(key = "github-markdown-document-cache")
                .documents
        }
    val session = repository.sessionRevision.value
    var retry by remember(request) { mutableIntStateOf(0) }
    val revision =
        remember(request, retry, viewerLogin, dark, session, virtualized, preview) {
            NativeMarkdownRevision()
        }
    val cacheNamespace =
        remember(session, retry, dark, viewerLogin) {
            val partition = repository.storageNamespace
            if (retry == 0 && partition != null) "persist:$partition:$session:$dark"
            else "volatile:$session:$dark:$retry:$processId"
        }
    val cachedDocument =
        remember(request, viewerLogin, retry, documentCache, session) {
            documentCache?.bindSession(session)
            if (retry == 0) documentCache?.get(request, viewerLogin) else null
        }
    fun mount(content: Document, geometry: DocumentGeometry) =
        NativeMarkdownDocument(
            request,
            revision,
            content,
            geometry,
            cacheNamespace,
            if (virtualized && content.hasRemoteImages) MarkdownImageViewport() else null,
        )
    val latestRevision = rememberUpdatedState(revision)
    val latestAccount = rememberUpdatedState(isCurrentAccount)
    var document by
        remember(revision) {
            mutableStateOf(cachedDocument?.let { mount(it.content, it.geometry) })
        }
    var loading by remember(revision) { mutableStateOf(cachedDocument == null) }
    var failure by remember(revision) { mutableStateOf<NativeMarkdownFailure?>(null) }
    var finished by remember(revision) { mutableStateOf(cachedDocument != null) }

    LaunchedEffect(revision, requestEnabled) {
        if (!requestEnabled) return@LaunchedEffect
        if (finished) return@LaunchedEffect
        loading = true
        failure = null
        var stage = NativeMarkdownFailure.FETCH
        try {
            val parsed: Document
            val html: String?
            if (preview) {
                stage = NativeMarkdownFailure.PARSE
                parsed = parseNativeMarkdownPreview(request, viewerLogin)
                html = null
            } else {
                var officialHtml =
                    request.html?.takeUnless { request.renderTextOnly }
                        ?: repository.render(
                            text = request.text,
                            pageUrl = request.pageUrl,
                            repositoryRootUrl = request.repositoryRootUrl,
                            nodeId = request.nodeId,
                            readme = request.readme,
                            ref = request.ref,
                            renderTextOnly = request.renderTextOnly,
                            forceRefresh = retry > 0,
                        )
                ensureActive()
                stage = NativeMarkdownFailure.PARSE
                val options = request.parseOptions(viewerLogin)
                suspend fun parse(value: String) =
                    withContext(Dispatchers.Default) { DocumentParser.Html.parse(value, options) }
                var officialDocument = parse(officialHtml)
                if (shouldUnfurlNativeMarkdownReferences(request, officialDocument)) {
                    // REST body_html 只有 #编号；使用现有官方字段取得标题与实时状态图标。
                    stage = NativeMarkdownFailure.FETCH
                    officialHtml =
                        repository.render(
                            text = request.text,
                            pageUrl = request.pageUrl,
                            repositoryRootUrl = request.repositoryRootUrl,
                            nodeId = request.nodeId,
                            forceRefresh = retry > 0,
                        )
                    ensureActive()
                    stage = NativeMarkdownFailure.PARSE
                    officialDocument = parse(officialHtml)
                }
                parsed = officialDocument
                html = officialHtml
            }
            ensureActive()
            if (latestAccount.value() && latestRevision.value === revision) {
                val cached = html?.let { documentCache?.put(request, viewerLogin, it, parsed) }
                document = mount(parsed, cached?.geometry ?: DocumentGeometry())
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (error: Exception) {
            if (latestAccount.value() && latestRevision.value === revision) {
                failure =
                    if (stage == NativeMarkdownFailure.FETCH && error.isEmptyStateNetworkFailure())
                        NativeMarkdownFailure.NETWORK
                    else stage
            }
        } finally {
            if (
                currentCoroutineContext().isActive &&
                    latestAccount.value() &&
                    latestRevision.value === revision
            ) {
                loading = false
                finished = true
            }
        }
    }
    // 请求和后台解析与转场并行；交互、图片预取和媒体播放仍等页面稳定。
    val interactionEnabled = requestEnabled && LocalRouteEntryReady.current
    val mediaActive = interactionEnabled && rememberNativeMarkdownResumed()
    val viewport = document?.viewport
    if (viewport != null && mediaActive) {
        val context = LocalContext.current.applicationContext
        val client: OkHttpClient = koinInject()
        val density = LocalDensity.current.density
        val width = LocalConfiguration.current.screenWidthDp.toFloat().coerceAtLeast(1f)
        LaunchedEffect(viewport, dark, density, width) {
            if (latestAccount.value())
                prefetchMarkdownImages(
                    context,
                    client,
                    cacheNamespace,
                    viewport,
                    dark,
                    density,
                    width,
                )
        }
    }
    val onRetry: () -> Unit = remember(request) { { retry++ } }
    return remember(
        request,
        revision,
        document,
        loading,
        failure,
        interactionEnabled,
        mediaActive,
        onRetry,
    ) {
        NativeMarkdownDocumentState(
            request = request,
            revision = revision,
            document = document,
            loading = loading,
            failure = failure,
            interactionEnabled = interactionEnabled,
            mediaActive = mediaActive,
            retry = onRetry,
        )
    }
}

internal suspend fun parseNativeMarkdownPreview(
    request: MarkdownContent,
    viewerLogin: String,
): Document =
    withContext(Dispatchers.Default) {
        val options = request.parseOptions(viewerLogin)
        val html = request.html
        if (html == null) DocumentParser.Gfm.parse(request.text, options)
        else DocumentParser.Html.parse(html, options)
    }

private fun MarkdownContent.parseOptions(viewerLogin: String) =
    HtmlParseOptions(
        pageUrl = pageUrl,
        repositoryRootUrl = repositoryRootUrl,
        readme = readme,
        ref = ref,
        viewerLogin = viewerLogin,
    )

internal fun shouldUnfurlNativeMarkdownReferences(
    request: MarkdownContent,
    document: Document,
): Boolean {
    if (request.html == null || request.renderTextOnly || request.readme) return false
    // 评论调用方也会传父议题 URL；没有对象 ID 时不能用父正文替换评论。
    if (request.nodeId.isNullOrBlank()) return false
    // Release 的 descriptionHTML 无展开参数，不能用工作项正文查询替换。
    if (request.pageUrl?.let(::parseGithubLink) is GithubLinkTarget.Releases) return false
    fun hasExpandedReference(nodes: List<HtmlNode>): Boolean = nodes.any { node ->
        node is HtmlElement &&
            (node.tag == "svg" ||
                node.hasClass("issue-shorthand") ||
                hasExpandedReference(node.children))
    }
    fun needsUnfurl(nodes: List<HtmlNode>): Boolean = nodes.any { node ->
        node is HtmlElement &&
            ((node.tag == "a" &&
                node.hasClass("issue-link") &&
                !hasExpandedReference(node.children)) || needsUnfurl(node.children))
    }
    return needsUnfurl(document.children)
}
