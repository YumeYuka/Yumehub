package moe.yumeyuka.yumehub.feature.notifications

import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.neoruaa.glasmio.core.GlasmioTheme
import io.github.yumeyucca.lucide.*
import moe.yumeyuka.yumehub.core.model.CollaborationKind
import moe.yumeyuka.yumehub.core.model.WorkTarget
import moe.yumeyuka.yumehub.data.api.dto.NotificationDto
import moe.yumeyuka.yumehub.data.api.dto.NotificationPreviewDto
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.ui.component.AppIcon
import moe.yumeyuka.yumehub.ui.component.UserAvatar
import moe.yumeyuka.yumehub.ui.component.WorkStatusTokens
import moe.yumeyuka.yumehub.ui.component.WorkflowStatusIcon
import moe.yumeyuka.yumehub.ui.component.formatRelativeTime
import moe.yumeyuka.yumehub.ui.component.placeholders.AnimatedCardField
import moe.yumeyuka.yumehub.ui.component.placeholders.LoadingCard
import moe.yumeyuka.yumehub.ui.component.placeholders.NotificationRowPlaceholder
import moe.yumeyuka.yumehub.ui.component.placeholders.NotificationRowTokens
import moe.yumeyuka.yumehub.ui.component.rememberWorkRowProjection
import moe.yumeyuka.yumehub.ui.component.titleOpticalCenter
import moe.yumeyuka.yumehub.ui.component.workMergeProgress
import moe.yumeyuka.yumehub.ui.theme.ActivityColors
import moe.yumeyuka.yumehub.ui.theme.WorkColors

@Composable
internal fun NotificationCard(
    notification: NotificationDto?,
    preview: NotificationPreviewDto?,
    onClick: (() -> Unit)?,
    onLongClick: (() -> Unit)?,
) {
    LoadingCard(
        loading = notification == null,
        placeholder = { NotificationRowPlaceholder() },
    ) {
        if (notification != null) {
            NotificationCardContent(
                notification,
                preview,
                onClick,
                onLongClick,
            )
        }
    }
}

@Composable
private fun NotificationCardContent(
    notification: NotificationDto,
    preview: NotificationPreviewDto?,
    onClick: (() -> Unit)?,
    onLongClick: (() -> Unit)?,
) {
    val strings = LocalAppStrings.current.Notifications
    val colors = GlasmioTheme.colors
    val styles = GlasmioTheme.textStyles
    val metadataStyle =
        remember(styles.footnote) {
            styles.footnote.copy(
                fontSize = NotificationRowTokens.MetadataSize,
                lineHeight = NotificationRowTokens.MetadataLineHeight,
            )
        }
    val titleStyle =
        remember(styles.body) {
            styles.body.copy(
                fontSize = NotificationRowTokens.TitleSize,
                lineHeight = NotificationRowTokens.TitleLineHeight,
                fontWeight = FontWeight.Medium,
            )
        }
    val work =
        remember(notification) {
            when (val target = notification.toTarget()) {
                is NotificationTarget.Issue ->
                    WorkTarget(
                        target.owner,
                        target.repository,
                        target.number,
                        CollaborationKind.Issue,
                    )
                is NotificationTarget.PullRequest ->
                    WorkTarget(
                        target.owner,
                        target.repository,
                        target.number,
                        CollaborationKind.PullRequest,
                    )
                else -> null
            }
        }
    val write = rememberWorkRowProjection(work)
    val title =
        write.title
            ?: write.confirmed?.title
            ?: notification.subject?.title?.takeIf(String::isNotBlank)
            ?: strings.Untitled
    val statusSlotSize =
        maxOf(
            WorkStatusTokens.IconSize,
            with(LocalDensity.current) { titleStyle.lineHeight.toDp() },
        )
    val statusAlignment = with(LocalDensity.current) { statusSlotSize.roundToPx() / 2 }
    val number = work?.number
    val repository = notification.repository?.fullName ?: strings.Repository
    val activity = preview?.takeIf { it.author != null || !it.body.isNullOrBlank() }
    Column(
        Modifier.fillMaxWidth()
            .then(
                if (onClick != null || onLongClick != null) {
                    Modifier.combinedClickable(
                        onClick = onClick ?: {},
                        onLongClick = onLongClick,
                        onLongClickLabel = strings.ThreadActions,
                    )
                } else Modifier,
            )
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(3.dp),
    ) {
        Row(
            Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(NotificationRowTokens.ContentGap),
            verticalAlignment = Alignment.Top,
        ) {
            Column(
                Modifier.width(statusSlotSize).alignBy { statusAlignment },
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Box(Modifier.height(statusSlotSize), contentAlignment = Alignment.Center) {
                    NotificationSubjectIcon(
                        notification.subject?.type,
                        preview,
                        WorkStatusTokens.IconSize,
                        merged = write.merged || write.confirmed?.merged == true,
                        state = write.state ?: write.confirmed?.state,
                    )
                }
                if (notification.unread) {
                    Box(
                        Modifier.size(10.dp)
                            .background(ActivityColors.accent, CircleShape)
                            .semantics { contentDescription = strings.Unread },
                    )
                }
            }
            Column(
                Modifier.weight(1f).alignBy(titleOpticalCenter(title, titleStyle)),
            ) {
                Text(
                    title,
                    style = titleStyle,
                    color = colors.content,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                Row(
                    Modifier.fillMaxWidth().padding(top = 3.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        if (number == null) repository else "$repository #$number",
                        Modifier.weight(1f),
                        style = metadataStyle,
                        color = colors.secondaryContent,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    val relativeTime =
                        remember(notification.updatedAt, strings) {
                            formatRelativeTime(notification.updatedAt, strings)
                        }
                    relativeTime?.let { time ->
                        Text(
                            time,
                            style = metadataStyle,
                            color = colors.secondaryContent,
                            maxLines = 1,
                        )
                    }
                }
                workMergeProgress(write.mergePhase)?.let {
                    Text(
                        it,
                        modifier = Modifier.padding(top = 3.dp),
                        style = metadataStyle,
                        color = colors.secondaryContent,
                    )
                }
                AnimatedCardField(activity) { shown ->
                    NotificationPreviewContent(
                        preview = shown,
                        metadataStyle = metadataStyle,
                    )
                }
            }
        }
    }
}

@Composable
private fun NotificationPreviewContent(
    preview: NotificationPreviewDto,
    metadataStyle: TextStyle,
) {
    Row(
        Modifier.fillMaxWidth().padding(top = 3.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        preview.author?.let { actor ->
            UserAvatar(
                url = actor.avatarUrl,
                login = actor.login,
                type = actor.type,
                size = NotificationRowTokens.AvatarSize,
                modifier =
                    Modifier.clearAndSetSemantics { contentDescription = actor.login.orEmpty() },
            )
        }
        preview.body?.takeIf(String::isNotBlank)?.let { text ->
            Text(
                text,
                style = metadataStyle,
                color = GlasmioTheme.colors.secondaryContent,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
private fun NotificationSubjectIcon(
    type: String?,
    preview: NotificationPreviewDto?,
    iconSize: Dp,
    merged: Boolean,
    state: String?,
) {
    if (type == "CheckSuite" || type == "WorkflowRun") {
        WorkflowStatusIcon(preview?.state, contentDescription = null, size = iconSize)
        return
    }
    val pullRequest = type == "PullRequest"
    val closed = (state ?: preview?.state).equals("CLOSED", ignoreCase = true)
    val completed = closed && preview?.stateReason == "COMPLETED"
    val icon =
        when {
            pullRequest && (merged || preview?.merged == true) -> Lucide.GitMerge
            pullRequest && closed -> Lucide.GitPullRequestClosed
            pullRequest && preview?.draft == true -> Lucide.GitPullRequestDraft
            pullRequest -> Lucide.GitPullRequest
            type == "Issue" && completed -> Lucide.CircleCheck
            type == "Issue" && closed -> Lucide.CircleSlash
            type == "Issue" -> Lucide.CircleDot
            type == "Release" -> Lucide.Tag
            type == "Discussion" -> Lucide.MessageSquare
            type == "Commit" -> Lucide.GitCommitHorizontal
            type == "Gist" -> Lucide.Code
            type == "RepositoryInvitation" || type == "MemberFeatureRequestNotification" ->
                Lucide.UserPlus
            type == "RepositoryVulnerabilityAlert" ||
                type == "RepositoryAdvisory" ||
                type == "RepositoryDependabotAlertsThread" ||
                type == "SecurityAdvisory" -> Lucide.ShieldAlert
            else -> Lucide.Bell
        }
    val color =
        when {
            pullRequest && (merged || preview?.merged == true) || completed -> WorkColors.merged
            pullRequest && closed -> WorkColors.closed
            closed || preview?.draft == true -> WorkColors.draft
            (type == "Issue" || pullRequest) && preview?.state == "OPEN" -> WorkColors.open
            else -> GlasmioTheme.colors.secondaryContent
        }
    AppIcon(icon, contentDescription = null, tint = color, size = iconSize)
}
