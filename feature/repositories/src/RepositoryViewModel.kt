package moe.yumeyuka.yumehub.feature.repositories

import androidx.lifecycle.ViewModel
import androidx.paging.PagingData
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import moe.yumeyuka.yumehub.data.api.dto.RepositoryDto
import moe.yumeyuka.yumehub.data.cache.CacheRetention
import moe.yumeyuka.yumehub.data.cache.CacheTag
import moe.yumeyuka.yumehub.data.cache.DataDomain
import moe.yumeyuka.yumehub.data.repository.MyRepositoriesPageSize
import moe.yumeyuka.yumehub.data.repository.MyRepositoriesRepository
import moe.yumeyuka.yumehub.data.repository.PagingRepository
import moe.yumeyuka.yumehub.data.repository.RepositoryPagingSource
import moe.yumeyuka.yumehub.data.repository.RevalidationState
import moe.yumeyuka.yumehub.data.repository.defaultPagingConfig

internal data class RepositoryFilters(
    val type: String = "all",
    val sort: String = "updated",
    val language: String? = null,
    val query: String = "",
)

internal data class RepositoryListing(
    val filters: RepositoryFilters,
    val pages: Flow<PagingData<RepositoryDto>>,
    val revalidation: StateFlow<RevalidationState>,
)

private fun repositoryPagingKey(filter: RepositoryFilters): String =
    "my-repositories:v4:type=${filter.type}:sort=${filter.sort}:" +
        "size=$MyRepositoriesPageSize:language=${filter.language}:query=${filter.query}"

private fun repositoryPages(
    repositories: MyRepositoriesRepository,
    login: String,
    pagingRepository: PagingRepository,
    filter: RepositoryFilters,
): Flow<PagingData<RepositoryDto>> {
    val key = repositoryPagingKey(filter)
    return pagingRepository.pages(
        login,
        key,
        defaultPagingConfig(MyRepositoriesPageSize),
        tags = setOf(CacheTag(DataDomain.Repositories, "my-repositories")),
        retention =
            if (filter == RepositoryFilters()) CacheRetention.Snapshot else CacheRetention.InFlight,
    ) { context ->
        RepositoryPagingSource(
            repositories,
            login,
            MyRepositoriesPageSize,
            pagingRepository.snapshot(
                login,
                key,
                RepositoryDto.serializer(),
                context,
                tags = setOf(CacheTag(DataDomain.Repositories, "my-repositories")),
            ),
            type = filter.type,
            sort = filter.sort,
            query = filter.query,
            language = filter.language,
        )
    }
}

internal sealed interface RepositoryLanguages {
    data object Loading : RepositoryLanguages

    data object Failed : RepositoryLanguages

    data class Loaded(val values: List<String>) : RepositoryLanguages
}

internal class RepositoryViewModel(
    private val repositories: MyRepositoriesRepository,
    private val login: String,
    private val pagingRepository: PagingRepository,
) : ViewModel() {
    private val mutableListing = MutableStateFlow(createListing(RepositoryFilters()))
    val listing = mutableListing.asStateFlow()
    private val mutableLanguages = MutableStateFlow<RepositoryLanguages?>(null)
    val languages = mutableLanguages.asStateFlow()

    private fun createListing(filter: RepositoryFilters) =
        RepositoryListing(
            filter,
            repositoryPages(repositories, login, pagingRepository, filter),
            pagingRepository.revalidation(login, repositoryPagingKey(filter)),
        )

    fun retryRevalidation() {
        pagingRepository.retryRevalidation(login, repositoryPagingKey(listing.value.filters))
    }

    private fun changeFilters(next: RepositoryFilters) {
        if (next == mutableListing.value.filters) return
        // 替换页面订阅；共享 Pager 自行缓存已加载的分页。
        mutableListing.value = createListing(next)
    }

    fun setFilters(type: String, sort: String, language: String?) =
        changeFilters(listing.value.filters.copy(type = type, sort = sort, language = language))

    fun setQuery(value: String) = changeFilters(listing.value.filters.copy(query = value.trim()))

    suspend fun loadLanguages() {
        val previous = mutableLanguages.value
        mutableLanguages.value = RepositoryLanguages.Loading
        try {
            if (previous == RepositoryLanguages.Failed) repositories.invalidateLanguages(login)
            val values = repositories.languages(login)
            currentCoroutineContext().ensureActive()
            mutableLanguages.value = RepositoryLanguages.Loaded(values)
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            currentCoroutineContext().ensureActive()
            mutableLanguages.value = RepositoryLanguages.Failed
        } finally {
            if (mutableLanguages.value == RepositoryLanguages.Loading)
                mutableLanguages.value = previous as? RepositoryLanguages.Loaded
        }
    }
}
