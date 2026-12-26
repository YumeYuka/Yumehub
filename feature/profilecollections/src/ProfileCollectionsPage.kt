package moe.yumeyuka.yumehub.feature.profilecollections

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.unit.dp
import io.github.neoruaa.glasmio.ui.GlasmioListRow
import io.github.yumeyucca.lucide.Lucide
import io.github.yumeyucca.lucide.Plus
import moe.yumeyuka.yumehub.data.api.dto.RepositoryDto
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.ui.component.NewRepositorySheet
import moe.yumeyuka.yumehub.ui.component.PagingContent
import moe.yumeyuka.yumehub.ui.component.RepositoryLoadingCard
import moe.yumeyuka.yumehub.ui.component.ToolbarActions
import moe.yumeyuka.yumehub.ui.component.UserAvatar
import moe.yumeyuka.yumehub.ui.component.collaborationPagingStatus
import moe.yumeyuka.yumehub.ui.component.pagingItems
import moe.yumeyuka.yumehub.ui.component.placeholders.AvatarPlaceholder
import moe.yumeyuka.yumehub.ui.component.placeholders.LoadingCard
import moe.yumeyuka.yumehub.ui.component.placeholders.OrganizationRowPlaceholder
import moe.yumeyuka.yumehub.ui.component.rememberPagingSlots
import moe.yumeyuka.yumehub.ui.component.toolbarIcon
import moe.yumeyuka.yumehub.ui.navigation.AppPage
import org.koin.androidx.compose.koinViewModel
import org.koin.core.parameter.parametersOf

@Composable
fun ProfileCollectionsPage(
    route: ProfileCollectionsRoute,
    onOpenRepository: (RepositoryDto) -> Unit,
    onOpenOrganization: (login: String, avatarUrl: String?, name: String?) -> Unit,
) {
    val strings = LocalAppStrings.current
    val viewModel: ProfileCollectionsViewModel = koinViewModel(parameters = { parametersOf(route) })
    val title =
        when (route.kind) {
            ProfileCollectionsRoute.Kind.Repositories -> strings.Profile.Repositories
            ProfileCollectionsRoute.Kind.Starred -> strings.Profile.Starred
            ProfileCollectionsRoute.Kind.Organizations -> strings.Profile.Organizations
        }
    val ownRepos =
        route.kind == ProfileCollectionsRoute.Kind.Repositories &&
            !route.organization &&
            route.login.equals(viewModel.account, true)
    var creating by rememberSaveable(route) { mutableStateOf(false) }
    if (ownRepos && creating)
        NewRepositorySheet(route.login, { creating = false }, onOpenRepository)
    val organizations = route.kind == ProfileCollectionsRoute.Kind.Organizations
    PagingContent(
        viewModel.entries,
        contentKey = viewModel.account to route,
        revalidation = viewModel.revalidation,
        onRetryRevalidation = viewModel::retryRevalidation,
    ) { paging ->
        val pages = paging.items
        val slots =
            rememberPagingSlots(
                pages,
                "profile-collection",
                paging.initialLoading,
                pollWhileVisible = true,
            ) { entry ->
                when (entry) {
                    is ProfileCollectionEntry.Repository ->
                        entry.value.id?.toString() ?: entry.value.fullName
                    is ProfileCollectionEntry.Organization ->
                        entry.value.id?.toString() ?: entry.value.login
                }
            }
        AppPage(
            title = title,
            actions = {
                if (ownRepos)
                    ToolbarActions(
                        toolbarIcon(Lucide.Plus, strings.Repository.NewRepository) {
                            creating = true
                        },
                    )
            },
            listState = paging.listState,
            itemSpacing = 12.dp,
        ) {
            pagingItems(slots, contentType = "profile-collection") { entry ->
                if (organizations) {
                    val organization = (entry as? ProfileCollectionEntry.Organization)?.value
                    LoadingCard(
                        loading = entry == null,
                        placeholder = { OrganizationRowPlaceholder() },
                    ) {
                        GlasmioListRow(
                            title =
                                organization?.name?.takeIf(String::isNotBlank)
                                    ?: organization?.login.orEmpty(),
                            subtitle = organization?.login,
                            leading = {
                                UserAvatar(
                                    organization?.avatarUrl,
                                    organization?.login,
                                    type = "Organization",
                                    size = 40.dp,
                                    placeholder = {
                                        AvatarPlaceholder(40.dp, type = "Organization")
                                    },
                                )
                            },
                            showTopSeparator = false,
                            showDisclosure = true,
                            onClick =
                                organization?.login?.takeIf(String::isNotBlank)?.let { login ->
                                    {
                                        onOpenOrganization(
                                            login,
                                            organization.avatarUrl,
                                            organization.name,
                                        )
                                    }
                                },
                        )
                    }
                } else {
                    val repository = (entry as? ProfileCollectionEntry.Repository)?.value
                    RepositoryLoadingCard(
                        repository,
                        onClick = repository?.let { { onOpenRepository(it) } },
                    )
                }
            }
            collaborationPagingStatus(
                slots,
                title,
                emptyMessage = strings.Profile.CollectionEmpty(title),
            )
        }
    }
}
