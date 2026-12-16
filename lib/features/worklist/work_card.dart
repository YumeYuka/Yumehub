import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/core/utils/time_format.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';

class WorkStatusIcon extends StatelessWidget {
  const WorkStatusIcon(this.item, {super.key, required this.zh});
  final WorkItem item;
  final bool zh;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final closed = item.state == 'closed';
    final muted = YumehubColors.secondaryText(dark),
        purple = YumehubColors.mergedPurple(dark),
        green = YumehubColors.openGreen(dark);
    final (icon, color, label) = switch (item) {
      WorkItem(isMerged: true) => (
        LucideIcons.gitMerge,
        purple,
        zh ? '已合并' : 'Merged',
      ),
      WorkItem(isPullRequest: true) when closed => (
        LucideIcons.gitPullRequestClosed,
        YumehubColors.closedRed(dark),
        zh ? '已关闭' : 'Closed',
      ),
      WorkItem(isPullRequest: true, isDraft: true) => (
        LucideIcons.gitPullRequestDraft,
        muted,
        zh ? '草稿' : 'Draft',
      ),
      WorkItem(isPullRequest: true) => (
        LucideIcons.gitPullRequest,
        green,
        zh ? '开启' : 'Open',
      ),
      _ when closed && item.stateReason?.toLowerCase() == 'not_planned' => (
        LucideIcons.circleSlash,
        muted,
        zh ? '不计划处理' : 'Not planned',
      ),
      _ when closed => (LucideIcons.circleCheck, purple, zh ? '已关闭' : 'Closed'),
      _ => (LucideIcons.circleDot, green, zh ? '开启' : 'Open'),
    };
    return Icon(icon, size: 20, color: color, semanticLabel: label);
  }
}

class WorkCard extends StatelessWidget {
  const WorkCard(this.item, {super.key, required this.zh, required this.onTap});
  final WorkItem item;
  final bool zh;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final muted = YumehubColors.secondaryText(dark);
    final meta = [
      formatRelativeTime(item.updatedAt, isZh: zh),
      item.repoFullName.split('/').last,
      '#${item.number}',
    ].where((v) => v.isNotEmpty).join(' · ');
    final count = item.participantCount,
        avatars = item.participantAvatars.take(3).toList();
    Widget stat(IconData icon, String value) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: muted),
        const SizedBox(width: 4),
        Text(value, style: TextStyle(fontSize: 13, color: muted)),
      ],
    );
    return Material(
      color: YumehubColors.elevatedBackground(dark),
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(27),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  UserAvatar(
                    url: item.authorAvatar,
                    name: item.authorLogin,
                    size: 34,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.authorLogin,
                          style: const TextStyle(fontSize: 15, height: 1.26),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          meta,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.32,
                            color: muted,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  WorkStatusIcon(item, zh: zh),
                ],
              ),
              const SizedBox(height: 13),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    height: 22 / 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(height: 13),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 24),
                child: Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 16,
                        runSpacing: 8,
                        children: [
                          stat(
                            LucideIcons.messageSquare,
                            zh
                                ? '${item.commentsCount} 条评论'
                                : '${item.commentsCount} comments',
                          ),
                          if (count != null)
                            stat(
                              LucideIcons.usersRound,
                              zh ? '$count 位参与者' : '$count participants',
                            ),
                          if (item.subIssuesTotal > 0)
                            stat(
                              LucideIcons.listChecks,
                              '${item.subIssuesDone}/${item.subIssuesTotal}',
                            ),
                        ],
                      ),
                    ),
                    if (avatars.isNotEmpty && (count ?? avatars.length) > 1)
                      SizedBox(
                        height: 24,
                        width: 24 + (avatars.length - 1) * 16.0,
                        child: Stack(
                          children: [
                            for (final (i, url) in avatars.indexed)
                              Positioned(
                                left: i * 16.0,
                                child: UserAvatar(url: url, size: 24),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
