package moe.yumeyuka.yumehub.feature.profile

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.dp
import io.github.neoruaa.glasmio.ui.GlasmioListRow
import io.github.yumeyucca.lucide.BookMarked
import io.github.yumeyucca.lucide.Building2
import io.github.yumeyucca.lucide.Lucide
import io.github.yumeyucca.lucide.Star
import java.text.NumberFormat
import moe.yumeyuka.yumehub.data.api.dto.ProfileDto
import moe.yumeyuka.yumehub.locale.ProfileStrings
import moe.yumeyuka.yumehub.ui.component.AppIcon
import moe.yumeyuka.yumehub.ui.component.placeholders.LoadingCard
import moe.yumeyuka.yumehub.ui.component.placeholders.ProfileCollectionsPlaceholder
import moe.yumeyuka.yumehub.ui.theme.ProfileColors

@Composable
internal fun ProfileCollectionsCard(
    profile: ProfileDto?,
    strings: ProfileStrings,
    onOpenRepositories: (String, Boolean) -> Unit,
    onOpenStarred: (String) -> Unit,
    onOpenOrganizations: (String) -> Unit,
    modifier: Modifier = Modifier,
) {
    LoadingCard(
        loading = profile == null,
        modifier = modifier,
        placeholder = { ProfileCollectionsPlaceholder() },
    ) {
        if (profile != null) {
            Column {
                ProfileCollectionRow(
                    title = strings.Repositories,
                    count = profile.repositoriesCount,
                    icon = Lucide.BookMarked,
                    color = ProfileColors.repositoriesBackground,
                    showSeparator = false,
                    onClick = { onOpenRepositories(profile.login, profile.isOrganization) },
                )
                if (!profile.isOrganization) {
                    ProfileCollectionRow(
                        title = strings.Starred,
                        count = profile.starredRepositoriesCount,
                        icon = Lucide.Star,
                        color = ProfileColors.starredBackground,
                        filled = true,
                        onClick = { onOpenStarred(profile.login) },
                    )
                    ProfileCollectionRow(
                        title = strings.Organizations,
                        count = profile.organizationsCount,
                        icon = Lucide.Building2,
                        color = ProfileColors.organizationsBackground,
                        onClick = { onOpenOrganizations(profile.login) },
                    )
                }
            }
        }
    }
}

private val CollectionIconShape = RoundedCornerShape(8.dp)

@Composable
private fun ProfileCollectionRow(
    title: String,
    count: Int?,
    icon: ImageVector,
    color: Color,
    filled: Boolean = false,
    showSeparator: Boolean = true,
    onClick: () -> Unit,
) {
    val formattedCount =
        remember(count) { count?.let { NumberFormat.getIntegerInstance().format(it) } }
    GlasmioListRow(
        title = title,
        detail = formattedCount,
        leading = {
            Box(
                Modifier.size(28.dp).background(color, CollectionIconShape),
                contentAlignment = Alignment.Center,
            ) {
                AppIcon(
                    icon,
                    contentDescription = null,
                    size = 16.dp,
                    filled = filled,
                    tint = ProfileColors.collectionIcon,
                )
            }
        },
        showTopSeparator = showSeparator,
        showDisclosure = true,
        onClick = onClick,
    )
}
